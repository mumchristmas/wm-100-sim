//! Reusable local STEP/STL components. The table plane is z=0 in the editor.
//! The old vise masters use z=-21. Convert once at the assembly boundary.
use super::*;
use std::{borrow::Cow, collections::HashMap, ops::Deref};
pub(super) const MAX: usize = 64;
pub(super) fn items(c: &Value) -> &[Value] {
    c["layers"].as_array().map(Vec::as_slice).unwrap_or(&[])
}
pub(super) fn populated(g: usize, c: &Value) -> bool {
    g < 11 || !items(c).is_empty()
}
#[derive(Clone)]
pub(super) struct Part {
    pub asset: String,
    pub stamp: String,
    pub guide: Vec<V>,
    pub joints: Vec<(V, V)>,
    pub motion: Value,
    pub id: String,
    pub center: V,
    pub lo: V,
    pub hi: V,
    pub parent_angle: f32,
    pub yaw: f32,
    pub t: V,
    pub r: [V; 3],
    pub closed: bool,
    pub source: String,
    pub depth: usize,
}
pub(super) struct Selection<'a> {
    pub source_stamp: String,
    pub mesh: Cow<'a, [Solid]>,
    pub parts: Vec<Part>,
    pub closed: bool,
}
impl<'a> Deref for Selection<'a> {
    type Target = [Solid];
    fn deref(&self) -> &Self::Target {
        self.mesh.as_ref()
    }
}
impl AsRef<[Solid]> for Selection<'_> {
    fn as_ref(&self) -> &[Solid] {
        self
    }
}
impl<'a> Selection<'a> {
    pub fn simple(mesh: &'a [Solid], closed: bool) -> Self {
        Self {
            mesh: Cow::Borrowed(mesh),
            source_stamp: String::new(),
            parts: vec![],
            closed,
        }
    }
    pub fn lift(&self, g: usize, c: &Value) -> ResultX<Vec<Solid>> {
        let mut base = stack::build(g, c, true)?;
        if g == 12 && !self.parts.is_empty() {
            base.clear()
        }
        for (s, p) in self.mesh[self.mesh.len() - self.parts.len()..]
            .iter()
            .zip(&self.parts)
        {
            let mut out = s.clone();
            for xyz in &mut out.points {
                xyz[2] += p.lift()
            }
            base.push(out)
        }
        Ok(base)
    }
}
impl Part {
    fn lift(&self) -> f32 {
        self.depth as f32 * 21.
    }
    fn dimensions(&self) -> V {
        sub(self.hi, self.lo)
    }
    fn display(&self, pose: &Pose, cam: &Camera, split: bool) -> Value {
        let at = |q| cam.coords(add(apply(pose.r, q), pose.t));
        let mut pivot = self.center;
        if split {
            pivot[2] += self.lift()
        }
        let point = at(pivot);
        let local = matrix("+Z", self.parent_angle);
        let axes = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]].map(|v| {
            let p = at(add(pivot, apply(local, v)));
            [p[0] - point[0], p[1] - point[1]]
        });
        let handles: Vec<_> = self
            .joints
            .iter()
            .map(|&(mut a, v)| {
                if split {
                    a[2] += self.lift()
                }
                let p = at(a);
                let q = at(add(a, v));
                json!({"at":p,"dir":[q[0]-p[0],q[1]-p[1]]})
            })
            .collect();
        let guide: Vec<_> = self.guide.iter().map(|&q| at(q)).collect();
        // The third row projects any local opening axis onto the table normal.
        let table_normal = compose(pose.r, self.r)[2];
        json!({"id":self.id,"motion":self.motion,"handles":handles,"guide":guide,"pivot":point,"axes":axes,"yaw":self.yaw,"closed":self.closed,
               "tableNormal":table_normal,"size":self.dimensions(),"center":[self.center[0],self.center[1],self.center[2]+21.],
               "bottom":self.lo[2]+21.,"top":self.hi[2]+21.,"source":self.source})
    }
    fn export(&self, pose: &Pose) -> Value {
        let shifts: Vec<_> = self.motion["shifts"]
            .as_array()
            .into_iter()
            .flatten()
            .map(|a| {
                apply(
                    pose.r,
                    std::array::from_fn(|i| a[i].as_f64().unwrap_or(0.) as f32),
                )
            })
            .collect();
        json!({"id":self.id,"R":compose(pose.r,self.r),"translation":add(apply(pose.r,self.t),pose.t),"bodyOffsets":shifts,"source":self.source})
    }
}
pub(super) fn report(parts: &[Part], pose: &Pose, cam: &Camera, split: bool) -> Vec<Value> {
    parts.iter().map(|p| p.display(pose, cam, split)).collect()
}
pub(super) fn placements(parts: &[Part], pose: &Pose) -> Vec<Value> {
    parts.iter().map(|p| p.export(pose)).collect()
}
fn compose(a: [V; 3], b: [V; 3]) -> [V; 3] {
    std::array::from_fn(|i| {
        std::array::from_fn(|j| a[i][0] * b[0][j] + a[i][1] * b[1][j] + a[i][2] * b[2][j])
    })
}
fn bounds(v: &[V]) -> (V, V) {
    let mut lo = [f32::INFINITY; 3];
    let mut hi = [f32::NEG_INFINITY; 3];
    for p in v {
        for i in 0..3 {
            lo[i] = lo[i].min(p[i]);
            hi[i] = hi[i].max(p[i]);
        }
    }
    (lo, hi)
}
fn midpoint(a: V, b: V) -> V {
    std::array::from_fn(|i| 0.5 * (a[i] + b[i]))
}
fn rot(rx: f32, ry: f32, rz: f32, up: &str) -> [V; 3] {
    let (s, c) = rx.to_radians().sin_cos();
    let x = [[1., 0., 0.], [0., c, -s], [0., s, c]];
    let (s, c) = ry.to_radians().sin_cos();
    let y = [[c, 0., s], [0., 1., 0.], [-s, 0., c]];
    compose(matrix("+Z", rz), compose(y, compose(x, matrix(up, 0.))))
}
pub(super) fn build<'a>(viewer: &'a Viewer, g: usize, c: &Value) -> ResultX<Selection<'a>> {
    let mut base = stack::build(g, c, false)?;
    let list = items(c);
    ensure(
        c["layers"].is_null() || c["layers"].is_array(),
        "装配层格式错误",
    )?;
    ensure(list.len() <= MAX, "一套方案最多容纳 64 个导入件。")?;
    let mut parts = Vec::with_capacity(list.len());
    let mut supports: HashMap<String, (V, f32, usize)> = HashMap::new();
    supports.insert("table".into(), ([0., 0., -21.], 0., 0));
    if g == 12 {
        if !list.is_empty() {
            base.clear()
        }
    } else {
        let top = base
            .iter()
            .flat_map(|s| &s.points)
            .map(|p| p[2])
            .fold(f32::NEG_INFINITY, f32::max);
        supports.insert(
            "vise".into(),
            ([0., 0., top], 0., if g == 11 { 1 } else { 3 }),
        );
    }
    let mut cache = viewer.components.borrow_mut();
    cache.retain(|k, _| list.iter().any(|p| p["key"] == k.as_str()));
    let mut count: usize = base.iter().map(|s| s.faces.len()).sum();
    for (i, entry) in list.iter().enumerate() {
        let id = entry["id"]
            .as_str()
            .filter(|s| {
                !s.is_empty()
                    && s.len() < 48
                    && s.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_')
            })
            .ok_or("装配层编号无效")?;
        ensure(!supports.contains_key(id), "装配层编号重复")?;
        let key = entry["key"]
            .as_str()
            .filter(|s| crate::mount::good_id(s))
            .ok_or("元件编号无效")?;
        let parent = entry["on"].as_str().ok_or("请选择支承层")?;
        let &(target, parent_angle, level) = supports
            .get(parent)
            .ok_or("支承层不存在或构成循环，请重新选择。")?;
        if !cache.contains_key(key) {
            cache.insert(key.to_owned(), importer::cached(key)?);
        }
        let model = &cache[key];
        count += model.solid.faces.len();
        ensure(count <= 1_240_000, "组合网格过大，请简化模型。")?;
        let val = |name: &str, max: f64| number(&entry[name], max).map(|x| x as f32);
        let offset = [val("x", 1200.)?, val("y", 1200.)?, val("z", 1200.)?];
        let yaw = parent_angle + val("rz", 36000.)?;
        let up = entry["normal"].as_str().unwrap_or("+Z");
        ensure(NORMALS.contains(&up), "元件朝向无效")?;
        let r = rot(val("rx", 36000.)?, val("ry", 36000.)?, yaw, up);
        let mut points: Vec<_> = model.solid.points.iter().map(|p| apply(r, *p)).collect();
        let (min, max) = bounds(&points);
        let mut refpoint = midpoint(min, max);
        refpoint[2] = min[2];
        if entry["origin"] == true {
            refpoint = [0.; 3]
        }
        let t = sub(
            add(target, apply(matrix("+Z", parent_angle), offset)),
            refpoint,
        );
        // Mounting, origin and child support use the immutable reference shape.
        let movement = motion::transform(&model.partition, entry, &mut points, r, t)?;
        for p in &mut points {
            *p = add(*p, t)
        }
        let (lo, hi) = (add(min, t), add(max, t));
        let center = midpoint(lo, hi);
        supports.insert(id.into(), ([center[0], center[1], hi[2]], yaw, level + 1));
        parts.push(Part {
            asset: key.to_string(),
            stamp: model.partition.tag.clone(),
            guide: movement.guide,
            joints: movement.points,
            motion: movement.meta,
            id: id.into(),
            center,
            lo,
            hi,
            parent_angle,
            yaw,
            t,
            r,
            closed: model.closed,
            source: model.name.clone(),
            depth: level + 1,
        });
        base.push(Solid {
            tint: movement.tint,
            group: g,
            material: [6, 10, 11, 12, 13, 14][i % 6],
            points,
            faces: model.solid.faces.clone(),
        });
    }
    Ok(Selection {
        mesh: Cow::Owned(base),
        source_stamp: String::new(),
        closed: parts.iter().all(|p| p.closed),
        parts,
    })
}

// Orthographic hit test with the same camera, winding and depth as the raster.
// For a stack drag, ignore the moving subtree so its support can be picked.
pub(super) fn pick(viewer: &Viewer, v: &Value) -> ResultX<Value> {
    let snap = &viewer.last_view;
    ensure(
        snap["seq"] == v["view"] && snap["model"] == v["model"],
        "视图正在刷新，请重试。",
    )?;
    let g = model(snap)?;
    let c = &snap["config"];
    let mut sel = viewer.selected(g, snap)?;
    let pose = Pose::new(g, c, &sel)?;
    if show_fitted(snap) && seat::check(viewer, g, c, &sel, &pose).is_ok() {
        fit_for_display(viewer, g, c, &mut sel, &pose);
    }
    let cam = Camera::new(snap, &pose, false);
    let x = number(&v["x"], 4.)? as f32 * cam.w as f32;
    let y = number(&v["y"], 4.)? as f32 * cam.h as f32;
    let split = snap["exploded"] == true;
    let lifted;
    let solids = if split {
        lifted = sel.lift(g, c)?;
        lifted.as_slice()
    } else {
        sel.as_ref()
    };
    let count = solids.len() - sel.parts.len();
    let mut hidden = std::collections::HashSet::new();
    if let Some(id) = v["exclude"].as_str() {
        hidden.insert(id);
        for o in items(c) {
            if hidden.contains(o["on"].as_str().unwrap_or("")) {
                hidden.insert(o["id"].as_str().unwrap_or(""));
            }
        }
    }
    let mut depth = f32::NEG_INFINITY;
    let mut winner = "";
    let mut triangle = 0;
    let mut mount = None;
    for (s, id) in pose
        .fixed
        .solids
        .iter()
        .take(2)
        .map(|s| (s, "table"))
        .chain(solids.iter().enumerate().map(|(i, s)| {
            (
                s,
                if i < count {
                    "vise"
                } else {
                    sel.parts[i - count].id.as_str()
                },
            )
        }))
    {
        if hidden.contains(id) {
            continue;
        }
        let q: Vec<_> = s
            .points
            .iter()
            .map(|&p| {
                cam.project(if s.group == g {
                    add(apply(pose.r, p), pose.t)
                } else {
                    p
                })
            })
            .collect();
        for (index, tri) in s.faces.iter().enumerate() {
            let [a, b, c] = tri.map(|i| q[i]);
            let e = sub(b, a);
            let f = sub(c, a);
            let d = e[0] * f[1] - e[1] * f[0];
            if d >= -1e-6 {
                continue;
            }
            let u = ((x - a[0]) * f[1] - (y - a[1]) * f[0]) / d;
            let w = ((y - a[1]) * e[0] - (x - a[0]) * e[1]) / d;
            if u >= -0.000035 && w >= -0.000035 && u + w <= 1.000035 {
                let z = a[2] + u * e[2] + w * f[2];
                if z > depth {
                    depth = z;
                    winner = id;
                    triangle = index;
                    mount = if pose.deck.xm() && s.group == 0 && id == "table" {
                        let p = tri.map(|j| s.points[j]);
                        let z = if pose.deck == Deck::Rails {
                            deck::RISE
                        } else {
                            0.
                        };
                        if cross(sub(p[1], p[0]), sub(p[2], p[0]))[2] <= 0. {
                            None
                        } else if p.iter().all(|v| (v[2] + z).abs() < 0.001) {
                            Some("xm-disc")
                        } else if p.iter().all(|v| (v[2] + z - deck::RISE).abs() < 0.001) {
                            Some("xm-rails")
                        } else {
                            None
                        }
                    } else {
                        None
                    };
                }
            }
        }
    }
    let cache = viewer.components.borrow();
    let mut body = None;
    let mut normal = None;
    let mut point = None;
    if let Some(asset) = items(c)
        .iter()
        .find(|p| p["id"] == winner)
        .and_then(|p| p["key"].as_str())
        .and_then(|key| cache.get(key))
    {
        body = asset.partition.body.get(triangle).copied();
        if let Some(face) = asset.solid.faces.get(triangle) {
            let [a, b, c] = face.map(|j| asset.solid.points[j]);
            let n = cross(sub(b, a), sub(c, a));
            let len = dot(n, n).sqrt();
            if len > 1e-9 {
                normal = Some(n.map(|x| x / len));
                point = Some(a)
            }
        }
    }
    Ok(
        json!({"hit":winner,"mount":mount,"body":body,"normal":normal,"pointOnFace":point,"view":v["view"],"exclude":v["exclude"]}),
    )
}
