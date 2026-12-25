//! Bind to the unfitted assembly. A face reference survives changes in layer
//! placement, but never a different part, tessellation or incompatible motion.
use super::*;

#[derive(Clone, Copy)]
struct Plane {
    side: usize,
    distance: f64,
}

struct Frame {
    // Outward travel vectors in assembled coordinates, before camera projection.
    axes: Vec<Point>,
    yaw: Vec<f64>,
}

impl Frame {
    fn new(g: usize, c: &Value, sel: &layers::Selection<'_>, pose: &Pose) -> ResultX<Self> {
        ensure(!matches!(g, 7 | 8), "V 口使用原厂角度和直径。")?;
        let axes = axes_for(g, &sel.parts, pose)?;
        motion::validate(c)?;
        for part in sel.parts.iter().filter(|p| !p.joints.is_empty()) {
            slot_map(part, pose, &axes)?;
        }
        // Use exact opposing axes (or 120 degree offsets). This cancels a
        // common translation even if STEP rotations accumulated f32 error.
        let a = axes[0][1].atan2(axes[0][0]);
        let sign = (axes[0][0] * axes[1][1] - axes[0][1] * axes[1][0]).signum();
        let step = if axes.len() == 2 {
            std::f64::consts::PI
        } else {
            sign * std::f64::consts::TAU / 3.
        };
        let mut yaw = Vec::new();
        let mut local = Vec::new();
        for (i, axis) in axes.iter().enumerate() {
            let angle = a + i as f64 * step;
            let (y, x) = angle.sin_cos();
            ensure(
                (axis[0] - x).abs() < 0.0001 && (axis[1] - y).abs() < 0.0001,
                "请核对卡爪分组方向。",
            )?;
            yaw.push(angle.to_degrees().rem_euclid(360.));
            local.push([-y, x, 0.]);
        }
        Ok(Frame { axes: local, yaw })
    }

    fn plane(&self, solid: &Solid, face: usize, pose: &Pose, role: usize) -> Option<Plane> {
        let side = role.checked_sub(1)?;
        let axis = *self.axes.get(side)?;
        let [a, b, c] = solid.faces.get(face)?.map(|i| solid.points[i]);
        let n = apply(pose.r, cross(sub(b, a), sub(c, a)));
        let norm = dot(n, n).sqrt() as f64;
        let project = |v: V| v[0] as f64 * axis[0] + v[1] as f64 * axis[1];
        // The normal must point inward, perpendicular to travel's tangent.
        if norm < 1e-9
            || project(n) >= 0.
            || (n[2] as f64).abs() > 0.001 * norm
            || (n[0] as f64 * axis[1] - n[1] as f64 * axis[0]).abs() > 0.001 * norm
        {
            return None;
        }
        let [x, y, z] = [a, b, c].map(|p| project(apply(pose.r, p)));
        if (x - y).abs().max((x - z).abs()) > 0.002 {
            return None;
        }
        Some(Plane {
            side,
            distance: (x + y + z) / 3.,
        })
    }
    fn size(&self, picks: &[Plane]) -> ResultX<f64> {
        ensure(
            picks.len() == self.axes.len(),
            "请在每个活动爪上各选一个接触面。",
        )?;
        // For two opposed planes the offsets add. For three equally spaced
        // normals the sum of the offsets is three times the inradius.
        let width = 2. * picks.iter().map(|p| p.distance).sum::<f64>() / picks.len() as f64;
        ensure(
            width.is_finite() && width > 0.01,
            "接触面间距过小或交叉，请重新选面。",
        )?;
        Ok((width * 1_000_000.).round() / 1_000_000.)
    }
}

pub(in crate::preview) fn availability(
    g: usize,
    c: &Value,
    sel: &layers::Selection<'_>,
    pose: &Pose,
) -> Value {
    match Frame::new(g, c, sel, pose) {
        Ok(f) => json!({"count":f.axes.len(),"yaw":f.yaw[0]}),
        Err(_) => Value::Null,
    }
}

fn read_picks(
    viewer: &Viewer,
    g: usize,
    c: &Value,
    sel: &layers::Selection<'_>,
    pose: &Pose,
    frame: &Frame,
    refs: &[Value],
) -> ResultX<Vec<Plane>> {
    ensure(
        refs.len() <= frame.axes.len(),
        "卡爪数量已改变，请重选接触面。",
    )?;
    let mut planes = Vec::<Plane>::new();
    let owners = seat::owners(g, sel);
    let sources = viewer.components.borrow();
    for item in refs {
        let slot = owners
            .iter()
            .position(|o| o == &item["owner"])
            .ok_or("接触面所属元件已更换或移除，请重新选面。")?;
        let face = item["face"].as_u64().ok_or("夹持接触面记录无效。")? as usize;
        let solid = seat::solids(g, sel)
            .nth(slot)
            .ok_or("未找到接触面所属元件。")?;
        let axes = axes_for(g, &sel.parts, pose)?;
        let role = roles(&sources, g, c, sel, pose, &axes, slot, solid)?.at(face)?;
        let plane = frame
            .plane(solid, face, pose, role)
            .ok_or("接触面已偏离开合方向或不属于活动爪，请重选。")?;
        ensure(
            !planes.iter().any(|p| p.side == plane.side),
            "每个活动爪只能选一个面，请重选。",
        )?;
        planes.push(plane);
    }
    Ok(planes)
}

pub(in crate::preview) fn resolve(
    viewer: &Viewer,
    g: usize,
    c: &Value,
    sel: &layers::Selection<'_>,
    pose: &Pose,
) -> ResultX<Option<f64>> {
    if c["contacts"].is_null() {
        return Ok(None);
    }
    let refs = c["contacts"]
        .as_array()
        .ok_or("接触面记录无效，请重新选面。")?;
    let frame = Frame::new(g, c, sel, pose)?;
    ensure(
        frame.axes.len() != 3 || c["blank"]["included"] == false || c["blank"]["round"] != false,
        "已选三爪内切圆，请在「装配定位」改用圆坯。",
    )?;
    let planes = read_picks(viewer, g, c, sel, pose, &frame, refs)?;
    frame.size(&planes).map(Some)
}

pub(in crate::preview) struct Selector {
    frame: Frame,
    marks: Vec<Vec<(u8, u32)>>,
    picked: Vec<Plane>,
    hits: Vec<(usize, usize, Plane)>,
    // A single cached overlay for this depth buffer. Mouse motion on one
    // land does not need to re-project the assembly or re-encode a frame.
    mask: std::cell::RefCell<Option<(usize, Plane, String)>>,
    stride: usize,
    aa: usize,
}
impl Selector {
    pub(in crate::preview) fn new(
        viewer: &Viewer,
        g: usize,
        v: &Value,
        sel: &layers::Selection<'_>,
        pose: &Pose,
        cam: &mut Camera,
    ) -> ResultX<Self> {
        let c = &v["config"];
        let frame = Frame::new(g, c, sel, pose)?;
        let refs = v["pickedContacts"]
            .as_array()
            .map(Vec::as_slice)
            .unwrap_or_default();
        ensure(refs.len() < frame.axes.len(), "请重新开始选面。")?;
        let picked = read_picks(viewer, g, c, sel, pose, &frame, refs)?;
        let axes = axes_for(g, &sel.parts, pose)?;
        let sources = viewer.components.borrow();
        let focus = (0..frame.axes.len())
            .find(|j| !picked.iter().any(|p| p.side == *j))
            .unwrap();
        let mut selector = Self {
            frame,
            picked,
            marks: vec![],
            hits: vec![],
            mask: Default::default(),
            stride: cam.w,
            aa: cam.aa,
        };
        let mut lo = [f32::INFINITY; 3];
        let mut hi = [f32::NEG_INFINITY; 3];
        // Center the remaining jaw so zooming can reach narrow lands at its
        // upper edge. Only the camera moves, never the source or fitted pose.
        for (i, s) in seat::solids(g, sel).enumerate() {
            let map = roles(&sources, g, c, sel, pose, &axes, i, s)?;
            let mut marks = Vec::with_capacity(s.faces.len());
            for (j, tri) in s.faces.iter().enumerate() {
                let role = map.at(j)?;
                let mark = selector.classify(i, s, j, pose, role);
                if role == focus + 1 && mark.1 != 0 {
                    for &v in tri {
                        for k in 0..3 {
                            lo[k] = lo[k].min(s.points[v][k]);
                            hi[k] = hi[k].max(s.points[v][k]);
                        }
                    }
                }
                marks.push(mark);
            }
            selector.marks.push(marks);
        }
        if lo[0].is_finite() {
            let mid = std::array::from_fn(|k| (lo[k] + hi[k]) * 0.5);
            let p = cam.project(add(apply(pose.r, mid), pose.t));
            cam.cx += cam.w as f32 * 0.5 - p[0];
            cam.cy += cam.h as f32 * 0.5 - p[1];
        }
        Ok(selector)
    }
    pub(in crate::preview) fn mark(&self, slot: usize, face: usize) -> (usize, u32) {
        let (tone, id) = self.marks[slot][face];
        (tone as usize, id)
    }
    fn classify(
        &mut self,
        slot: usize,
        s: &Solid,
        face: usize,
        pose: &Pose,
        role: usize,
    ) -> (u8, u32) {
        let Some(p) = self.frame.plane(s, face, pose, role) else {
            return (2, 0);
        };
        if let Some(previous) = self.picked.iter().find(|v| v.side == p.side) {
            return (
                if (previous.distance - p.distance).abs() < 0.002 {
                    8
                } else {
                    2
                },
                0,
            );
        }
        self.hits.push((slot, face, p));
        (16, self.hits.len() as u32)
    }
    pub(in crate::preview) fn finish(&mut self) {
        self.marks.clear();
    }
    fn highlight(&self, pixels: &[u32], slot: usize, plane: Plane) -> ResultX<String> {
        let matches = |i: usize, p: Plane| {
            slot == i && p.side == plane.side && (p.distance - plane.distance).abs() < 0.002
        };
        if let Some((i, p, png)) = &*self.mask.borrow() {
            if matches(*i, *p) {
                return Ok(png.clone());
            }
        }
        // Highlight only visible samples of the hovered plane, across triangle
        // boundaries. Preserve narrow tooth edges in the downsampled mask.
        let w = self.stride / self.aa;
        let h = pixels.len() / self.stride / self.aa;
        let mut mask = vec![0u8; w * h];
        for (y, row) in pixels.chunks_exact(self.stride).enumerate() {
            for (x, &id) in row.iter().enumerate() {
                if id == 0 {
                    continue;
                }
                let (i, _, p) = self.hits[id as usize - 1];
                if matches(i, p) {
                    let k = (y / self.aa) * w + x / self.aa;
                    mask[k] = 1;
                    if y / self.aa > 0 {
                        mask[k - w] = 1;
                    }
                    if y / self.aa + 1 < h {
                        mask[k + w] = 1;
                    }
                }
            }
        }
        let mut bytes = Vec::new();
        {
            let mut png = png::Encoder::new(&mut bytes, w as u32, h as u32);
            png.set_color(png::ColorType::Indexed);
            png.set_palette(vec![0, 0, 0, 255, 213, 62]);
            png.set_trns(vec![0, 221]);
            png.set_compression(png::Compression::Fast);
            png.write_header()?.write_image_data(&mask)?;
        }
        let url = format!("data:image/png;base64,{}", STANDARD.encode(bytes));
        *self.mask.borrow_mut() = Some((slot, plane, url.clone()));
        Ok(url)
    }
    pub(in crate::preview) fn hit(
        &self,
        id: usize,
        owners: &[Value],
        view: &Value,
        hover: Option<&[u32]>,
    ) -> ResultX<Value> {
        if id == 0 {
            return Ok(json!({"view":view,"contact":null}));
        }
        let &(slot, face, plane) = self.hits.get(id - 1).ok_or("接触面索引已失效。")?;
        let mut planes = self.picked.clone();
        planes.push(plane);
        let next = (0..self.frame.axes.len()).find(|s| !planes.iter().any(|p| p.side == *s));
        let size = if next.is_none() {
            Some(self.frame.size(&planes)?)
        } else {
            None
        };
        Ok(
            json!({"view":view,"contact":{"owner":owners[slot],"face":face},"side":plane.side,
            "highlight":hover.map(|pixels| self.highlight(pixels,slot,plane)).transpose()?,
            "contactSize":size,"nextYaw":next.map(|i|self.frame.yaw[i])}),
        )
    }
}
