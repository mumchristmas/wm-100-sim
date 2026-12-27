//! Native library writes run off the GUI thread. A saved design may still be
//! incomplete. Report that separately from a failed local save.
use super::*;
use crate::{
    mount,
    xrfixture::{self, Body, Point},
};
use std::{
    sync::atomic::{AtomicBool, Ordering},
    thread::JoinHandle,
};

#[path = "contact.rs"]
pub(super) mod contact;
#[path = "hub_library.rs"]
mod library;
pub(crate) use library::annotate;

#[derive(Default)]
pub(crate) struct Worker {
    job: Option<JoinHandle<Result<Value, String>>>,
    topic: String,
}
impl Drop for Worker {
    fn drop(&mut self) {
        self.stop();
    }
}
impl Worker {
    pub(crate) fn stop(&mut self) {
        // An accepted save must finish even when the panel closes before polling.
        if let Some(job) = self.job.take() {
            let _ = job.join();
        }
    }
    pub(crate) fn invoke(&mut self, cmd: &str, payload: &str, ready: bool) -> String {
        let topic = if cmd == "placement.nativePoll" && !self.topic.is_empty() {
            self.topic.clone()
        } else {
            cmd.to_owned()
        };
        let mut body = self
            .request(cmd, payload, ready)
            .unwrap_or_else(|e| json!({"error":e.to_string()}));
        body["topic"] = json!(topic);
        body.to_string()
    }
    fn request(&mut self, cmd: &str, payload: &str, ready: bool) -> ResultX<Value> {
        ensure(ready, "请先核对 Hub 版本和机型资源。")?;
        if cmd != "placement.nativePoll" {
            if self.job.as_ref().is_some_and(|j| j.is_finished()) {
                self.stop();
            }
            ensure(self.job.is_none(), "正在同步夹具，请稍候。")?;
            ensure(payload.len() <= 131072, "方案参数过大。")?;
            let v: Value = serde_json::from_str(payload)?;
            ensure(v.is_object(), "方案参数异常。")?;
            if cmd != "placement.savePlan" {
                for k in ["id", "signature"] {
                    ensure(
                        v[k].as_str().is_some_and(mount::good_id),
                        "请选择已保存的方案。",
                    )?;
                }
            }
            self.topic = cmd.to_owned();
            let action = self.topic.clone();
            self.job = Some(
                std::thread::Builder::new()
                    .name("wm-hub-sync".into())
                    .spawn(move || transact(&action, &v).map_err(|e| e.to_string()))?,
            );
        }
        if !self.job.as_ref().ok_or("当前没有同步任务。")?.is_finished() {
            return Ok(json!({"busy":true}));
        }
        Ok(self
            .job
            .take()
            .unwrap()
            .join()
            .map_err(|_| "同步已中断。请刷新方案。")??)
    }
}

fn transact(cmd: &str, v: &Value) -> ResultX<Value> {
    let _lock = library::lock()?;
    if cmd == "placement.deletePlan" {
        ensure(v["confirmed"] == true, "请确认删除方案。")?;
        let row = catalog::selected_record(v)?;
        store::check_native()?;
        return library::remove(&row);
    }
    let saved = match cmd {
        "placement.savePlan" => {
            let mut viewer = Viewer::default();
            if model(v)? == 4 {
                viewer.current = Some(importer::cached(v["key"].as_str().ok_or("缺少模型。")?)?);
            }
            catalog::save(&viewer, v)?["saved"].take()
        }
        "placement.renamePlan" => catalog::rename_plan(v)?,
        "placement.native" => {
            let row = catalog::saved(v)?;
            ensure(row["label"] == v["label"], "方案已更名，请刷新。")?;
            return publish(&row);
        }
        _ => return Err("未知的同步操作。".into()),
    };
    let sync = publish(&saved).unwrap_or_else(
        |e| json!({"synced":false, "message":e.to_string(), "state":library::status(&saved)}),
    );
    Ok(json!({"saved":saved, "id":saved["id"], "label":saved["label"], "sync":sync}))
}

fn publish(row: &Value) -> ResultX<Value> {
    store::check_native()?;
    let (bytes, mut result) = build(row, &AtomicBool::new(false))?;
    let current = catalog::saved(row)?;
    ensure(
        current["label"] == row["label"],
        "同步期间方案已更名，请刷新。",
    )?;
    library::install(row, &bytes, &mut result)?;
    Ok(result)
}

fn direction(pose: &Pose, local: V) -> Point {
    let [x, y, z] = apply(pose.r, local);
    [y as f64, -(x as f64), z as f64]
}
fn axes_for(g: usize, parts: &[layers::Part], pose: &Pose) -> ResultX<Vec<Point>> {
    let axes = if (5..=10).contains(&g) || matches!(g, 2 | 3) {
        vec![
            direction(pose, [0., 1., 0.]),
            direction(pose, [0., -1., 0.]),
        ]
    } else {
        let p = parts.iter().find(|p| !p.joints.is_empty()).ok_or(
            "Hub 原生仿真需要两爪或三爪。请点「卡爪分组」指定活动组。单一固定件可点「导出配置」保存 ZIP。",
        )?;
        p.joints.iter().map(|&(_, d)| direction(pose, d)).collect()
    };
    ensure(
        matches!(axes.len(), 2 | 3)
            && axes
                .iter()
                .all(|a| a[2].abs() < 1e-4 && (a[0].hypot(a[1]) - 1.).abs() < 1e-4),
        "Hub 原生包只支持平行于台面的双爪或三爪。",
    )?;
    Ok(axes)
}
fn slot_map(part: &layers::Part, pose: &Pose, axes: &[Point]) -> ResultX<Vec<usize>> {
    ensure(
        part.joints.len() == axes.len(),
        "Hub 仅支持一套运动方向，无法合并双爪和三爪。",
    )?;
    // Slide and jaw layers may label the same physical direction differently.
    // Merge only parallel, co-directed axes after all assembly rotations.
    let mut slots = vec![];
    for &(_, a) in &part.joints {
        let v = direction(pose, a);
        let slot = axes
            .iter()
            .position(|p| (0..3).all(|i| (p[i] - v[i]).abs() < 1e-4))
            .ok_or("各层的开合方向不一致，无法无损合并成一套原生卡爪。")?
            + 1;
        ensure(!slots.contains(&slot), "同层卡爪方向重复。")?;
        slots.push(slot);
    }
    Ok(slots)
}
// Estimate Hub's post-stock placement on a disposable render selection. The
// saved shifts, STEP asset, partition, export mesh and calibration stay intact.
pub(super) fn fit(
    viewer: &Viewer,
    g: usize,
    c: &Value,
    sel: &mut layers::Selection<'_>,
    pose: &Pose,
) -> Value {
    fit_frame(viewer, g, c, sel, pose).unwrap_or(Value::Null)
}

// Project the clipped triangle onto its outward axis. As in xrfixture::side_gap,
// the support face below the stock must not hide a gap at the gripping height.
fn clipped_min(points: [(f64, f64); 3], lo: f64, hi: f64, best: &mut f64) {
    if points.iter().all(|p| p.1 < lo) || points.iter().all(|p| p.1 > hi) {
        return;
    }
    for i in 0..3 {
        let (a, z0) = points[i];
        let (b, z1) = points[(i + 1) % 3];
        if (lo..=hi).contains(&z0) {
            *best = best.min(a);
        }
        for z in [lo, hi] {
            if (z0 < z && z < z1) || (z1 < z && z < z0) {
                *best = best.min(a + (b - a) * (z - z0) / (z1 - z0));
            }
        }
    }
}

fn fit_frame(
    viewer: &Viewer,
    g: usize,
    c: &Value,
    sel: &mut layers::Selection<'_>,
    pose: &Pose,
) -> Option<Value> {
    let blank = &c["blank"];
    let entries = layers::items(c);
    let release = store::release_133();
    let master_jaws = release && matches!(g, 5 | 6 | 9 | 10);
    if !(master_jaws || matches!(g, 11 | 12))
        || !blank.is_object()
        || blank["included"] == false
        || entries.len() != sel.parts.len()
    {
        return None;
    }
    let round = blank["round"].as_bool()?;
    let mut axes = axes_for(g, &sel.parts, pose).ok()?;
    let n = axes.len();
    if n == 3 && !round {
        return None;
    }
    motion::validate(c).ok()?;
    let w = number(&blank["w"], 150.).ok()?;
    let d = if round {
        w
    } else {
        number(&blank["d"], 190.).ok()?
    };
    let h = number(&blank["h"], 120.).ok()?;
    let support = number(&blank["support"], 150.).ok()?;
    if support < 0. || w <= 0. || d <= 0. || h <= 0. {
        return None;
    }
    let [x, y, bottom] = pose.stock_position(blank, support).ok()?;
    let stock = [x, y];
    // Hub 1.3.3 flat jaws: use the STL vertices on/above the stock datum,
    // including the step edge, in simulation float precision. Off-axis pads
    // and pads above the stock still move the jaws. Side clearances below
    // are a separate, height-clipped geometric check. Never offset the stock.
    let from_bottom = release && n == 2;
    let datum = f64::from(bottom as f32);
    let eps = 0.01_f64.min(h * 0.1);
    let (lo, hi) = (bottom + eps, bottom + h - eps);
    // Normalize in the same machine frame used by the package writer.
    for a in &mut axes {
        let norm = a[0].hypot(a[1]);
        let unit = |v: f64| {
            if (v / norm).abs() < 1e-6 {
                0.
            } else {
                v / norm
            }
        };
        *a = [unit(a[0]), unit(a[1]), 0.];
    }
    let width = |a: Point| {
        if round {
            w
        } else {
            w * a[0].abs() + d * a[1].abs()
        }
    };
    let target = width(axes[0]);
    let sim = |p| pose.deck.sim(add(apply(pose.r, p), pose.t)).map(f64::from);
    let sources = viewer.components.try_borrow().ok()?;
    let masters = sel.len().checked_sub(sel.parts.len())?;
    let (mut base_lo, mut base_hi) = ([f64::INFINITY; 2], [f64::NEG_INFINITY; 2]);
    let mut has_base = false;
    let mut fixed = |points: &[V]| {
        has_base |= !points.is_empty();
        if n == 3 {
            for &p in points {
                let q = sim(p);
                for i in 0..2 {
                    base_lo[i] = base_lo[i].min(q[i]);
                    base_hi[i] = base_hi[i].max(q[i]);
                }
            }
        }
    };
    for s in scene().solids.iter().filter(|s| s.group == g) {
        if !s.faces.is_empty() {
            fixed(&s.points);
        }
    }
    // Partition ranges own disjoint vertices, even where two STEP bodies touch.
    // Keep only projected (distance, height) pairs, never serialize a render STL.
    let mut spans = Vec::new();
    let mut projected = Vec::new();
    let mut full = [f64::INFINITY; 3];
    let mut contact = [f64::INFINITY; 3];
    let (mut zmin, mut zmax) = (f64::INFINITY, f64::NEG_INFINITY);
    let mut pair = None;
    // The shipped parallel jaw kits are already positioned by stack::travel.
    // Treat that as their initial pose, exactly as in the exported STL.
    for (index, solid) in sel[..masters].iter().enumerate() {
        let role = master_role(g, index);
        if role == 0 {
            if !solid.faces.is_empty() {
                fixed(&solid.points);
            }
            continue;
        }
        let side = role - 1;
        let axis = *axes.get(side)?;
        let start = projected.len();
        for &p in &solid.points {
            let [x, y, z] = sim(p);
            let a = (x - stock[0]) * axis[0] + (y - stock[1]) * axis[1];
            full[side] = full[side].min(a);
            projected.push((a, z));
        }
        let local = &projected[start..];
        for face in &solid.faces {
            clipped_min(face.map(|i| local[i]), lo, hi, &mut contact[side]);
        }
        let shift = [0., if side == 0 { 1. } else { -1. }, 0.];
        spans.push((index, 0..solid.points.len(), shift, side, start));
    }
    for (i, (part, entry)) in sel.parts.iter().zip(entries).enumerate() {
        if entry["id"].as_str()? != part.id {
            return None;
        }
        let index = masters + i;
        let solid = &sel[index];
        if part.joints.is_empty() {
            fixed(&solid.points);
            continue;
        }
        let slots = slot_map(part, pose, &axes).ok()?;
        let asset = sources.get(&part.asset)?;
        let partition = &asset.partition;
        let groups = entry["motion"]["groups"].as_array()?;
        if groups.len() != partition.ranges.len() || solid.faces.len() != partition.body.len() {
            return None;
        }
        if n == 2 && part.motion["kind"] == "insert" {
            if let Some(parent) = sel.parts[..i].iter().position(|p| {
                entry["on"] == p.id && p.motion["kind"] == "slide" && !p.joints.is_empty()
            }) {
                pair = Some((entries[parent]["id"].as_str()?, entry["id"].as_str()?));
            }
        }
        let offset = projected.len();
        projected.resize(offset + solid.points.len(), (0., 0.));
        let mut sides = Vec::with_capacity(groups.len());
        for (group, range) in groups.iter().zip(&partition.ranges) {
            let points = solid.points.get(range.clone())?;
            let id = group.as_i64()?;
            if id == -1 {
                sides.push(None);
                fixed(points);
                continue;
            }
            let joint = usize::try_from(id).ok()?;
            let side = *slots.get(joint)? - 1;
            let axis = axes[side];
            sides.push(Some(side));
            let start = offset + range.start;
            for (out, &p) in projected[start..start + points.len()]
                .iter_mut()
                .zip(points)
            {
                let [x, y, z] = sim(p);
                let a = (x - stock[0]) * axis[0] + (y - stock[1]) * axis[1];
                if !a.is_finite() || !z.is_finite() {
                    return None;
                }
                zmin = zmin.min(z);
                zmax = zmax.max(z);
                full[side] = full[side].min(a);
                *out = (a, z);
            }
            spans.push((index, range.clone(), part.joints[joint].1, side, start));
        }
        let local = &projected[offset..];
        for (face, &body) in solid.faces.iter().zip(&partition.body) {
            if let Some(side) = *sides.get(body)? {
                let [a, b, c] = *face;
                let tri = [*local.get(a)?, *local.get(b)?, *local.get(c)?];
                clipped_min(tri, lo, hi, &mut contact[side]);
            }
        }
    }
    if !has_base || !full[..n].iter().all(|x| x.is_finite()) {
        return None;
    }
    let cutoff = if from_bottom {
        datum
    } else {
        zmax - ((zmax - zmin) * 0.05).clamp(0.5, 2.) - 1e-6
    };
    let mut band = [f64::INFINITY; 3];
    // The UI stores the datum to 0.001 mm. Compare both neighbouring
    // settings for a discontinuity without applying either to the fixture.
    let mut below = [f64::INFINITY; 3];
    let mut above = [f64::INFINITY; 3];
    for (_, range, _, side, start) in &spans {
        for &(a, z) in &projected[*start..*start + range.len()] {
            if z >= cutoff {
                band[*side] = band[*side].min(a);
            }
            if from_bottom {
                if z >= datum - 0.001 {
                    below[*side] = below[*side].min(a);
                }
                if z >= datum + 0.001 {
                    above[*side] = above[*side].min(a);
                }
            }
        }
    }
    for j in 0..n {
        if !band[j].is_finite() {
            if from_bottom {
                // No sample on this jaw above the stock datum. Never
                // infer travel from an unrelated lower part of the slide.
                return None;
            }
            band[j] = full[j];
        }
    }
    // For three jaws the estimated bore is about the fixed base center. Side
    // gaps below are always relative to the actual (possibly eccentric) stock.
    let aperture = |projection: &[f64; 3]| {
        if n == 2 {
            return projection[0] + projection[1];
        }
        let x = (base_lo[0] + base_hi[0]) * 0.5 - stock[0];
        let y = (base_lo[1] + base_hi[1]) * 0.5 - stock[1];
        2. * axes
            .iter()
            .enumerate()
            .map(|(j, a)| projection[j] - x * a[0] - y * a[1])
            .fold(f64::INFINITY, f64::min)
    };
    let step_change = if from_bottom && above[..n].iter().all(|x| x.is_finite()) {
        aperture(&above) - aperture(&below)
    } else {
        0.
    };
    let measured = aperture(&band);
    if !measured.is_finite() {
        return None;
    }
    let reference = if measured <= 0.01 { target } else { measured };
    let delta = (target - reference) * 0.5;
    let opening = contact[..n]
        .iter()
        .all(|p| p.is_finite())
        .then(|| aperture(&contact) + 2. * delta);
    let gaps: Vec<_> = axes
        .iter()
        .enumerate()
        .map(|(j, &axis)| {
            contact[j]
                .is_finite()
                .then(|| contact[j] + delta - width(axis) * 0.5)
        })
        .collect();
    let min_gap = gaps.iter().flatten().copied().reduce(f64::min);
    let result = json!({
        "groupCount":n, "paired":pair.is_some(), "reference":reference, "target":target,
        "fromBottom":from_bottom, "stepChange":step_change,
        "delta":delta, "opening":opening, "minGap":min_gap, "sideGaps":gaps,
        "slide":pair.map(|p|p.0), "insert":pair.map(|p|p.1)
    });

    // Commit only after validating every layer. Shifts are assembly-local so
    // the normal render transform applies the global rotation exactly once.
    let mesh = sel.mesh.to_mut();
    for (index, range, axis, _, _) in spans {
        let shift = axis.map(|v| v * delta as f32);
        for p in &mut mesh[index].points[range] {
            *p = add(*p, shift);
        }
    }
    Some(result)
}

// These indices apply only to our immutable, SHA-pinned STEP masters.
// User-supplied models always use the explicit partition map below.
fn master_role(g: usize, i: usize) -> usize {
    if matches!(g, 2 | 3) {
        return match i {
            3 | 4 => 2,
            5 | 6 => 1,
            _ => 0,
        };
    }
    if !(5..=10).contains(&g) {
        return 0;
    }
    match i {
        2 => 1,
        3 => 2,
        0 | 1 | 4 => 0,
        _ if g == 7 => 1 + (i - 5) / 2, // V insert travels with the corresponding jaw.
        _ => 1 + (i - 5),
    }
}
// The picker and exporter must resolve a triangle to the same physical jaw.
struct Roles<'a> {
    fixed: usize,
    bodies: Option<(&'a [usize], Vec<usize>)>,
}
impl Roles<'_> {
    fn at(&self, face: usize) -> ResultX<usize> {
        Ok(match &self.bodies {
            None => self.fixed,
            Some((ids, map)) => *map
                .get(*ids.get(face).ok_or("接触面已失效。")?)
                .ok_or("实体分组无效。")?,
        })
    }
}
fn roles<'a>(
    sources: &'a std::collections::HashMap<String, importer::Import>,
    g: usize,
    c: &Value,
    sel: &layers::Selection<'_>,
    pose: &Pose,
    axes: &[Point],
    i: usize,
    s: &Solid,
) -> ResultX<Roles<'a>> {
    let masters = sel.len() - sel.parts.len();
    let mut fixed_role = master_role(g, i);
    let mut per_body = None;
    if g >= 5 && i >= masters {
        let index = i - masters;
        let part = sel.parts.get(index).ok_or("装配层索引异常。")?;
        let entry = &layers::items(c)[index];
        fixed_role = 0;
        if !part.joints.is_empty() {
            let slots = slot_map(part, pose, axes)?;
            let asset = sources.get(&part.asset).ok_or("找不到分组原件。")?;
            let groups = entry["motion"]["groups"]
                .as_array()
                .ok_or("请先分配活动组。")?;
            let mut mapping = Vec::with_capacity(groups.len());
            for group in groups {
                let v = group.as_i64().ok_or("卡爪分组异常。")?;
                mapping.push(if v == -1 {
                    0
                } else {
                    *slots.get(v as usize).ok_or("卡爪分组失效。")?
                });
            }
            let ids = asset.partition.body.as_slice();
            ensure(ids.len() == s.faces.len(), "实体分组已变化，请重新标定。")?;
            per_body = Some((ids, mapping));
        }
    }
    Ok(Roles {
        fixed: fixed_role,
        bodies: per_body,
    })
}
// Mirror the top of the exported base.stl, including all fixed stack
// layers and excluding even the fixed-looking portions of a moving jaw.
// Return it in table coordinates so the designer can edit stockRefBottomZ.
pub(super) fn base_top(
    viewer: &Viewer,
    g: usize,
    c: &Value,
    sel: &layers::Selection<'_>,
    pose: &Pose,
) -> ResultX<f64> {
    let axes = axes_for(g, &sel.parts, pose)?;
    let sources = viewer.components.borrow();
    let mut top = f32::NEG_INFINITY;
    for (i, s) in seat::solids(g, sel).enumerate() {
        let map = roles(&sources, g, c, sel, pose, &axes, i, s)?;
        let world_z = |p: V| dot(pose.r[2], p) + pose.t[2];
        if map.bodies.is_none() {
            if map.fixed == 0 {
                for &p in &s.points {
                    top = top.max(world_z(p));
                }
            }
        } else {
            for (j, tri) in s.faces.iter().enumerate() {
                if map.at(j)? == 0 {
                    for &k in tri {
                        top = top.max(world_z(s.points[k]));
                    }
                }
            }
        }
    }
    ensure(top.is_finite(), "请先指定固定底座。")?;
    let sim_z = pose.deck.sim([0., 0., top])[2] as f64;
    Ok(((sim_z - pose.deck.origin()[2]) * 1e6).round() / 1e6)
}
fn partition(
    viewer: &Viewer,
    g: usize,
    c: &Value,
    sel: &layers::Selection<'_>,
    pose: &Pose,
    cancel: &AtomicBool,
) -> ResultX<Vec<Body>> {
    let axes = axes_for(g, &sel.parts, pose)?;
    let mut bodies: Vec<_> = std::iter::once(None)
        .chain(axes.iter().copied().map(Some))
        .map(|axis| Body {
            stl: export::header(),
            axis,
        })
        .collect();
    let sources = viewer.components.borrow();
    let fixed = scene().solids.iter().filter(|s| s.group == g);
    let mut base_touches = false;
    for (i, s) in fixed.chain(sel.iter()).enumerate() {
        ensure(!cancel.load(Ordering::Acquire), "导出已取消。")?;
        let roles = roles(&sources, g, c, sel, pose, &axes, i, s)?;
        let pts: Vec<_> = s
            .points
            .iter()
            .map(|&p| add(apply(pose.r, p), pose.t))
            .collect();
        for (n, face) in s.faces.iter().enumerate() {
            let role = roles.at(n)?;
            let xyz = face.map(|j| pts[j]);
            if role == 0 && !base_touches {
                base_touches = if pose.deck.xm() {
                    landing::touches(pose, xyz)
                } else {
                    xyz.iter()
                        .any(|&[x, y, z]| z.abs() <= 0.001 && x * x + y * y <= 78. * 78.)
                };
            }
            let body = bodies.get_mut(role).ok_or("部件数与钳口母件不符。")?;
            // Vertices have already received individual jaw shifts in layers::build.
            ensure(
                export::triangle(&mut body.stl, xyz.map(|p| pose.deck.sim(p))),
                "原生网格中存在退化面，请检查导入精度。",
            )?;
        }
    }
    for (i, b) in bodies.iter_mut().enumerate() {
        let n = (b.stl.len() - 84) / 50;
        ensure(
            n > 0,
            if i == 0 {
                "缺少固定底座，请把不动的零件分到固定组。"
            } else {
                "卡爪没有有效实体。"
            },
        )?;
        b.stl[80..84].copy_from_slice(&(n as u32).to_le_bytes());
        mount::stl_count(&b.stl)?;
    }
    if pose.deck.xm() {
        ensure(base_touches, landing::UNSEATED)?;
    } else {
        export::validate_contact(&bodies[0].stl[84..], base_touches)?;
    }
    Ok(bodies)
}
fn thumbnail(g: usize, pose: &Pose, sel: &layers::Selection<'_>) -> ResultX<Vec<u8>> {
    // The exchange thumbnail shows the fixture alone. No C table, sphere, stock or exploded offsets.
    let mut cam = Camera::new(
        &json!({"width":480,"height":320,"pitch":32,"yaw":121}),
        pose,
        false,
    );
    let mut lo = [f32::INFINITY; 2];
    let mut hi = [f32::NEG_INFINITY; 2];
    for solid in scene()
        .solids
        .iter()
        .chain(sel.iter())
        .filter(|s| s.group == g)
    {
        for &p in &solid.points {
            let q = apply(cam.axes, add(apply(pose.r, p), pose.t));
            for i in 0..2 {
                lo[i] = lo[i].min(q[i]);
                hi[i] = hi[i].max(q[i]);
            }
        }
    }
    cam.scale =
        (cam.w as f32 / (hi[0] - lo[0]).max(1.)).min(cam.h as f32 / (hi[1] - lo[1]).max(1.)) * 0.9;
    cam.cx = (cam.w as f32 - cam.scale * (lo[0] + hi[0])) * 0.5;
    cam.cy = (cam.h as f32 + cam.scale * (lo[1] + hi[1])) * 0.5;
    let img = draw(g, pose, &cam, true, sel, None)?;
    Ok(STANDARD.decode(img.split_once(',').ok_or("缩略图生成失败。")?.1)?)
}
// A design can encode independent starting positions in the meshes. The
// native package has no corresponding fixed-side or independent-motion flag.
fn review(row: &Value) -> &'static str {
    if layers::items(&row["config"]).iter().any(|item| {
        matches!(
            item["motion"]["mode"].as_str(),
            Some("fixA" | "fixB" | "free")
        )
    }) {
        "此方案只写入各爪的初始位置，Hub 未确认会保留固定侧或独立动作。"
    } else {
        ""
    }
}

fn build(row: &Value, cancel: &AtomicBool) -> ResultX<(Vec<u8>, Value)> {
    let plan_id = row["id"]
        .as_str()
        .filter(|id| mount::good_id(id))
        .ok_or("方案编号无效。")?;
    ensure(
        row["template"] != true,
        "请核对旧预设的毛坯尺寸并另存方案。",
    )?;
    let label = row["label"].as_str().ok_or("方案名称缺失。")?;
    let g = model(row)?;
    let c = &row["config"];
    motion::validate(c)?;
    ensure(layers::populated(g, c), "请先添加夹具。")?;
    let blank = &c["blank"];
    ensure(
        blank.is_object() && blank["included"] != false,
        "请先在装配定位中放置毛坯。",
    )?;
    ensure(g != 4, "请在夹具设计器中将旧版单件加入装配并设置开合。")?;
    let viewer = Viewer::default();
    let mut sel = viewer.selected(g, row)?;
    ensure(sel.closed, "存在未闭合的元件，请先复核。")?;
    let pose = Pose::new(g, c, &sel)?;
    seat::check(&viewer, g, c, &sel, &pose)?;
    export::validate_pose(g, &pose, &sel)?;
    let round = blank["round"].as_bool().ok_or("请选择毛坯形状。")?;
    let w = number(&blank["w"], 150.)?;
    let size = [
        w,
        if round { w } else { number(&blank["d"], 190.)? },
        number(&blank["h"], 120.)?,
    ];
    let support = number(&blank["support"], 150.)?;
    ensure(
        support >= 0. && size.iter().all(|n| *n > 0.),
        "请核对毛坯尺寸和支承高度。",
    )?;
    let bottom = pose.stock_position(blank, support)?;
    if pose.deck == Deck::Disc {
        ensure(
            !landing::stock_blocked(&pose, &blank_geometry(blank, &pose)?),
            landing::STOCK,
        )?;
    }
    let measured = contact::resolve(&viewer, g, c, &sel, &pose).ok().flatten();
    let bodies = partition(&viewer, g, c, &sel, &pose, cancel)?;
    let png = thumbnail(g, &pose, &sel)?;
    let set = xrfixture::Setup {
        xm: pose.deck.xm(),
        plan_id,
        label,
        plugin: "wm_fixture_native",
        version: env!("WM100FX_VERSION"),
        thumbnail: &png,
        bodies: &bodies,
        bottom,
        size,
        round,
        v_angle: matches!(g, 7 | 8).then_some(100.),
    };
    let output = xrfixture::encode(&set, cancel)?;
    let digest = store::sha(&output.bytes);
    // The package above must keep its initial meshes. Report the predicted
    // in-simulator geometry separately from the source projection.
    let fitted = fit(&viewer, g, c, &mut sel, &pose);
    if !fitted.is_null() {
        let issue = landing::issue(g, &pose, &sel);
        ensure(issue.is_empty(), issue)?;
        ensure(
            !interference::check(g, &pose, &sel),
            "建坯后的预估爪位与校准球规干涉，请调整工装。",
        )?;
    }
    let mut gaps = Vec::new();
    for (i, d) in output.side_gaps.iter().enumerate() {
        match d {
            None => gaps.push(format!("{} 号爪未覆盖料高", i + 1)),
            Some(mm) if *mm >= 0.02 => gaps.push(format!("{} 号爪间隙约 {:.2} mm", i + 1, mm)),
            Some(mm) if *mm <= -0.02 => {
                gaps.push(format!("{} 号爪投影重叠约 {:.2} mm", i + 1, -mm))
            }
            _ => {}
        }
    }
    let hint = if gaps.is_empty() {
        String::new()
    } else {
        format!(
            "初始侧面投影估算，{}。不能据此判断夹紧或碰撞。",
            gaps.join("，")
        )
    };
    Ok((
        output.bytes,
        json!({"name":output.name,"uid":output.uid,"sha256":digest,
        "jaws":bodies.len()-1,"review":review(row),"triangles":output.triangles,"blank":blank,
        "fit":fitted,"contactSize":measured,"gapHint":hint,"sideGaps":output.side_gaps,"stockBottom":bottom,"baseStockSize":output.config["jawBaseStockSize"],"busy":false,
        "image":format!("data:image/png;base64,{}",STANDARD.encode(&png))}),
    ))
}
