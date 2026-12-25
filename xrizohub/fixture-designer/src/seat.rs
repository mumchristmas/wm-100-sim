//! A stock seat is a face on a fixture instance. Resolve Z after the full layer,
//! jaw and table transforms. No XY motion, work offset or stock height is inferred.
use super::*;

pub(super) fn solids<'a>(
    g: usize,
    parts: &'a layers::Selection<'_>,
) -> impl Iterator<Item = &'a Solid> {
    scene()
        .solids
        .iter()
        .chain(parts.iter())
        .filter(move |s| s.group == g)
}

// Instance IDs survive reordering. Mesh stamps prevent a new tessellation
// from silently reusing an unrelated triangle. Built-ins have immutable slots.
pub(super) fn owners(g: usize, parts: &layers::Selection<'_>) -> Vec<Value> {
    let builtin = solids(g, parts).count() - parts.parts.len();
    let mut list = Vec::with_capacity(builtin + parts.parts.len());
    if builtin > 0 {
        static CAD: OnceLock<String> = OnceLock::new();
        let stamp = CAD.get_or_init(|| {
            crate::store::sha(include_bytes!(concat!(
                env!("WM100FX_CAD"),
                "/assembly.bin"
            )))
        });
        for i in 0..builtin {
            list.push(json!({"kit":g,"slot":i,"mesh":if g==4{parts.source_stamp.as_str()}else{stamp.as_str()}}));
        }
    }
    for part in &parts.parts {
        list.push(json!({"layer":part.id,"key":part.asset,"mesh":part.stamp}));
    }
    list
}

fn height(s: &Solid, face: usize, pose: &Pose) -> Option<f64> {
    let [a, b, c] = s.faces.get(face)?.map(|i| s.points[i]);
    let n = apply(pose.r, cross(sub(b, a), sub(c, a)));
    // Around 0.006 degrees of numerical tolerance. The simulator accepts
    // a Z coordinate only and cannot seat level stock on a sloping face.
    if n[2] <= 1e-10 || n[0] * n[0] + n[1] * n[1] > 1e-8 * n[2] * n[2] {
        return None;
    }
    let z = [a, b, c].map(|p| dot(pose.r[2], p) as f64 + pose.t[2] as f64);
    if (z[1] - z[0]).abs().max((z[2] - z[0]).abs()) > 0.001 {
        return None;
    }
    let mm = ((z[0] + z[1] + z[2]) / 3. * 1000.).round() / 1000.;
    (0.0..=150.).contains(&mm).then_some(mm.max(0.))
}
pub(super) fn resolve(
    g: usize,
    c: &Value,
    parts: &layers::Selection<'_>,
    pose: &Pose,
    base_top: Option<f64>,
) -> ResultX<Option<f64>> {
    let seat = &c["seat"];
    let offset = &c["blank"]["stockRefBottomZ"];
    if cfg!(feature = "native-preview") && !offset.is_null() {
        ensure(seat.is_null(), "请仅保留点选面或手动底座偏移。")?;
        let top = base_top.ok_or("固定底座不可用，请重新分组或解除底面绑定。")?;
        let z = ((top + number(offset, 1500.)?) * 1e6).round() / 1e6;
        ensure(
            (0.0..=150.).contains(&z),
            "底面超出台面上方 0 至 150 mm，请调整底座偏移。",
        )?;
        return Ok(Some(z));
    }
    if seat.is_null() {
        return Ok(None);
    }
    let index = owners(g, parts)
        .iter()
        .position(|x| x == &seat["owner"])
        .ok_or("夹持基准面所属元件已更换或移除，请重新选面。")?;
    let s = solids(g, parts)
        .nth(index)
        .ok_or("未找到夹持元件，请重新选面。")?;
    let face = seat["face"]
        .as_u64()
        .ok_or("夹持基准面记录无效，请重新选面。")? as usize;
    let z = height(s, face, pose).ok_or("基准面已倾斜、翻转或超出高度范围，请重新选面。")?;
    Ok(Some(z))
}

pub(super) fn check(
    _viewer: &Viewer,
    g: usize,
    c: &Value,
    parts: &layers::Selection<'_>,
    pose: &Pose,
) -> ResultX<()> {
    #[cfg(feature = "native-preview")]
    let base = if c["blank"]["stockRefBottomZ"].is_null() {
        None
    } else {
        Some(native::base_top(_viewer, g, c, parts, pose)?)
    };
    #[cfg(not(feature = "native-preview"))]
    let base = None;
    if let Some(z) = resolve(g, c, parts, pose, base)? {
        ensure(
            (number(&c["blank"]["support"], 150.)? - z).abs() < 0.00001,
            "基准面高度已改变，请重新预览后保存。",
        )?;
    }
    Ok(())
}

struct Face {
    solid: usize,
    face: usize,
    z: f64,
}
pub(super) struct Picker {
    model: Value,
    seq: Value,
    width: usize,
    height: usize,
    owners: Vec<Value>,
    faces: Vec<Face>,
    #[cfg(feature = "native-preview")]
    pub contact: Option<native::contact::Selector>,
    pub pixels: Vec<u32>,
}
impl Picker {
    pub fn new(v: &Value, g: usize, sel: &layers::Selection<'_>, cam: &Camera) -> Self {
        Picker {
            model: v["model"].clone(),
            seq: v["seq"].clone(),
            width: cam.w,
            height: cam.h,
            owners: owners(g, sel),
            faces: vec![],
            #[cfg(feature = "native-preview")]
            contact: None,
            pixels: vec![],
        }
    }
    pub fn record(&mut self, slot: usize, s: &Solid, face: usize, p: &Pose) -> (usize, u32) {
        #[cfg(feature = "native-preview")]
        if let Some(selector) = &mut self.contact {
            return selector.mark(slot, face);
        }
        if let Some(z) = height(s, face, p) {
            self.faces.push(Face {
                solid: slot,
                face,
                z,
            });
            (15, self.faces.len() as u32)
        } else {
            (2, 0)
        }
    }
    pub fn hit(&self, v: &Value) -> ResultX<Value> {
        ensure(
            self.model == v["model"] && self.seq == v["view"],
            "视图已更新，请重新选面。",
        )?;
        let pixel = |axis: &str, n: usize| -> ResultX<usize> {
            let t = number(&v[axis], 1.)?;
            ensure((0.0..1.0).contains(&t), "请点选图中的基准面。")?;
            Ok((t * n as f64).floor() as usize)
        };
        let x = pixel("x", self.width)?;
        let y = pixel("y", self.height)?;
        let id = *self
            .pixels
            .get(y * self.width + x)
            .ok_or("待视图刷新后再试。")? as usize;
        #[cfg(feature = "native-preview")]
        if let Some(selector) = &self.contact {
            // A narrow tooth land may cover just one antialiasing sample.
            // Prefer an exact hit. The fallback searches only visible pixels.
            let mut nearest = id;
            if nearest == 0 {
                let mut best = 37;
                for j in y.saturating_sub(6)..=(y + 6).min(self.height - 1) {
                    for i in x.saturating_sub(6)..=(x + 6).min(self.width - 1) {
                        let distance = i.abs_diff(x).pow(2) + j.abs_diff(y).pow(2);
                        let hit = self.pixels[j * self.width + i];
                        if distance < best && hit != 0 {
                            best = distance;
                            nearest = hit as usize;
                        }
                    }
                }
            }
            return selector.hit(
                nearest,
                &self.owners,
                &self.seq,
                (v["highlight"] == true).then_some(self.pixels.as_slice()),
            );
        }
        if id == 0 {
            return Ok(json!({"view":self.seq,"seat":null}));
        }
        let f = self.faces.get(id - 1).ok_or("基准面索引失效。")?;
        let owner = self.owners.get(f.solid).ok_or("未找到基准面元件。")?;
        Ok(json!({"view":self.seq,"seat":{"owner":owner,"face":f.face},"height":f.z}))
    }
}
pub(super) fn pick(viewer: &Viewer, v: &Value) -> ResultX<Value> {
    viewer
        .seat_picker
        .borrow()
        .as_ref()
        .ok_or("请先进入选面模式。")?
        .hit(v)
}
