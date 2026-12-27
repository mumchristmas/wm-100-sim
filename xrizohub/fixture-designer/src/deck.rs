//! A shared fixture has an interchangeable support frame. Hub owns the fixed equipment.
//! Local Z=0 is the chosen mounting surface, including when picking a seat,
//! calculating the stock position or exporting a configuration.
use super::*;
use crate::mount;

#[derive(Clone, Copy, PartialEq, Eq)]
pub(super) enum Deck {
    Wm,
    Disc,
    Rails,
}

const DISC: [f64; 3] = [-79.9238, -89.9414, -202.34175];
pub(super) const RISE: f32 = 15.;
impl Deck {
    pub fn parse(c: &Value) -> ResultX<Self> {
        let deck = match c.get("mount") {
            None => Self::Wm,
            Some(v) if v == "xm-disc" => Self::Disc,
            Some(v) if v == "xm-rails" => Self::Rails,
            _ => return Err("无法识别方案的机型或安装面。".into()),
        };
        if deck != Self::Wm {
            #[cfg(feature = "native-preview")]
            let ready = store::air_ready();
            #[cfg(not(feature = "native-preview"))]
            let ready = false;
            ensure(
                ready,
                "此方案需要 Hub 1.3.4 正式版和完整的 XM-100 机型资源。",
            )?;
        }
        Ok(deck)
    }
    pub fn xm(self) -> bool {
        self != Self::Wm
    }
    pub fn origin(self) -> [f64; 3] {
        match self {
            Self::Wm => [-79.5, -90.5, -197.09],
            Self::Disc => DISC,
            Self::Rails => [DISC[0], DISC[1], DISC[2] + f64::from(RISE)],
        }
    }
    pub fn sim(self, [x, y, z]: V) -> V {
        add([y, -x, z], self.origin().map(|n| n as f32))
    }
    pub fn residual(self) -> [f64; 2] {
        if !self.xm() {
            return mount::RESIDUAL;
        }
        // AirCooling/Config3D.ini, not the origin of the WM disk.
        [
            mount::WCS[0] - (-67.78008770) - 79.4314 - DISC[0],
            mount::WCS[1] - (-108.74055069) - 90.4035 - DISC[1],
        ]
    }
    pub fn fixed(self) -> ResultX<&'static Scene> {
        if !self.xm() {
            return Ok(scene());
        }
        #[cfg(feature = "native-preview")]
        {
            static TABLES: [OnceLock<Scene>; 2] = [const { OnceLock::new() }; 2];
            let slot = &TABLES[usize::from(self == Self::Rails)];
            if let Some(s) = slot.get() {
                return Ok(s);
            }
            let local = |p| {
                let [x, y, z] = sub(p, self.origin().map(|n| n as f32));
                [-y, x, z]
            };
            let mut solids = Vec::new();
            for (group, name) in [
                "CNCSim_fixture/base.stl",
                "CNCSim_fixture/calibration_sphere.stl",
            ]
            .iter()
            .enumerate()
            {
                let bytes = store::air_resource(name)?;
                let n = mount::stl_count(&bytes)?;
                let mut index = std::collections::HashMap::with_capacity(n);
                let mut points = Vec::with_capacity(n / 2);
                let mut faces = Vec::with_capacity(n);
                let mut tint = Vec::with_capacity(n);
                for face in bytes[84..].chunks_exact(50) {
                    let indices = std::array::from_fn(|i| {
                        let p: V = std::array::from_fn(|j| {
                            let k = 12 + 12 * i + 4 * j;
                            f32::from_le_bytes(face[k..k + 4].try_into().unwrap())
                        });
                        *index.entry(p.map(f32::to_bits)).or_insert_with(|| {
                            points.push(local(p));
                            points.len() - 1
                        })
                    });
                    // Highlight only real, upward-facing material in the active plane.
                    let [a, b, c] = indices.map(|i| points[i]);
                    let selected = group == 0
                        && [a, b, c].iter().all(|p| p[2].abs() < 0.001)
                        && cross(sub(b, a), sub(c, a))[2] > 0.;
                    tint.push(if selected { 6 } else { group as u8 });
                    faces.push(indices);
                }
                solids.push(Solid {
                    tint,
                    group,
                    material: group,
                    points,
                    faces,
                });
            }
            let ball = local([-62.5, -145.2672, -186.4]);
            let _ = slot.set(Scene { ball, solids });
            Ok(slot.get().unwrap())
        }
        #[cfg(not(feature = "native-preview"))]
        Err("请使用「夹具设计器」打开 XM-100 方案。".into())
    }
}
impl Pose {
    pub fn solids(&self) -> impl Iterator<Item = &Solid> {
        self.fixed
            .solids
            .iter()
            .take(2)
            .chain(scene().solids.iter().skip(2))
    }
    pub fn delta(&self) -> [f64; 2] {
        mount::delta_in(self.offset[0], self.offset[1], self.deck.residual())
    }
    pub fn stock(&self, b: &Value) -> ResultX<[f64; 2]> {
        mount::stock_in(Some(b), self.offset, self.deck.residual(), self.deck.xm())
    }
    #[cfg(feature = "native-preview")]
    pub fn stock_position(&self, b: &Value, support: f64) -> ResultX<[f64; 3]> {
        let [x, y, z] = self.deck.origin();
        let xy = self.stock(b)?;
        let r = self.deck.residual();
        Ok([x + xy[0] + r[0], y + xy[1] + r[1], z + support])
    }
}
