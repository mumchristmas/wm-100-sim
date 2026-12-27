//! XM mounts use actual upward STL facets. Contact requires positive common
//! area. For a disc mount we also check the vertical clearance above the
//! integral rails, lead screw and ribs, including the *interior* of wide faces.
use super::*;
const EPS: f32 = 0.001;
pub(super) const CLEARANCE: &str =
    "工装侵入固定硬轨或丝杆区域，请改用硬轨面或为圆盘面支腿留出避让空间。";
pub(super) const STOCK: &str = "毛坯侵入固定硬轨或丝杆区域，请重新选择毛坯底面。";
pub(super) const UNSEATED: &str = "底座未接触选定的安装面，请移到绿色区域。";

struct Bounds {
    lo: V,
    hi: V,
}
impl Bounds {
    fn of(p: &[V]) -> Self {
        let mut lo = [f32::INFINITY; 3];
        let mut hi = [f32::NEG_INFINITY; 3];
        for v in p {
            for i in 0..3 {
                lo[i] = lo[i].min(v[i]);
                hi[i] = hi[i].max(v[i]);
            }
        }
        Self { lo, hi }
    }
    fn above(&self, q: &Self, contact: bool) -> bool {
        (0..2).all(|k| self.lo[k] < q.hi[k] && q.lo[k] < self.hi[k])
            && (contact || self.hi[2] > q.lo[2] + EPS)
    }
}
struct Face {
    p: [V; 3],
    n: V,
    b: Bounds,
}
impl Face {
    // Clip the test triangle to this CCW facet in XY. Z of the candidate
    // follows its own surface. The height difference is affine, hence its
    // extrema must occur at the clipped polygon's vertices.
    fn overlaps(&self, q: [V; 3], contact: bool) -> bool {
        let mut poly = [[0.; 3]; 8];
        poly[..3].copy_from_slice(&q);
        let mut len = 3;
        for i in 0..3 {
            let a = self.p[i];
            let e = sub(self.p[(i + 1) % 3], a);
            let side = |v: V| e[0] * (v[1] - a[1]) - e[1] * (v[0] - a[0]);
            let input = poly;
            let mut m = 0;
            let mut prev = input[len - 1];
            let mut d = side(prev);
            for &cur in &input[..len] {
                let f = side(cur);
                if (d < 0.) != (f < 0.) {
                    let t = d / (d - f);
                    poly[m] = std::array::from_fn(|k| prev[k] + (cur[k] - prev[k]) * t);
                    m += 1;
                }
                if f >= 0. {
                    poly[m] = cur;
                    m += 1;
                }
                prev = cur;
                d = f;
            }
            if m < 3 {
                return false;
            }
            len = m;
        }
        if !(2..len)
            .any(|k| cross(sub(poly[k - 1], poly[0]), sub(poly[k], poly[0]))[2].abs() > 1e-6_f32)
        {
            return false;
        }
        contact
            || poly[..len]
                .iter()
                .any(|&v| dot(self.n, sub(self.p[0], v)) > EPS * self.n[2])
    }
}
struct Tree {
    b: Bounds,
    children: Option<Box<[Tree; 2]>>,
    faces: Vec<Face>,
}
impl Tree {
    fn new(mut faces: Vec<Face>) -> Self {
        let mut b = Bounds::of(&[]);
        for f in &faces {
            for k in 0..3 {
                b.lo[k] = b.lo[k].min(f.b.lo[k]);
                b.hi[k] = b.hi[k].max(f.b.hi[k]);
            }
        }
        let children = if faces.len() > 12 {
            let k = usize::from(b.hi[1] - b.lo[1] > b.hi[0] - b.lo[0]);
            let mid = faces.len() / 2;
            let sum = |f: &Face| f.b.lo[k] + f.b.hi[k];
            faces.select_nth_unstable_by(mid, |a, b| sum(a).total_cmp(&sum(b)));
            let right = faces.split_off(mid);
            Some(Box::new([
                Self::new(std::mem::take(&mut faces)),
                Self::new(right),
            ]))
        } else {
            None
        };
        Self { b, children, faces }
    }
    fn test(&self, p: [V; 3], b: &Bounds, contact: bool) -> bool {
        if !self.b.above(b, contact) {
            return false;
        }
        if let Some(children) = &self.children {
            return children.iter().any(|t| t.test(p, b, contact));
        }
        self.faces
            .iter()
            .any(|f| f.b.above(b, contact) && f.overlaps(p, contact))
    }
}
fn index(pose: &Pose, contact: bool) -> &'static Tree {
    // Each datum has its own support triangles. Only the disc frame can
    // have built-in equipment above Z=0 (the gauge is checked separately).
    static INDEX: [OnceLock<Tree>; 3] = [const { OnceLock::new() }; 3];
    INDEX[if contact { pose.deck as usize } else { 0 }].get_or_init(|| {
        let s = &pose.fixed.solids[0];
        Tree::new(
            s.faces
                .iter()
                .filter_map(|t| {
                    let p = t.map(|i| s.points[i]);
                    let n = cross(sub(p[1], p[0]), sub(p[2], p[0]));
                    if n[2] <= 1e-8 {
                        return None;
                    }
                    let b = Bounds::of(&p);
                    if if contact {
                        b.lo[2] < -EPS || b.hi[2] > EPS
                    } else {
                        b.hi[2] <= EPS
                    } {
                        return None;
                    }
                    Some(Face { p, n, b })
                })
                .collect(),
        )
    })
}
pub(super) fn touches(pose: &Pose, p: [V; 3]) -> bool {
    p.iter().all(|v| v[2].abs() <= EPS) && index(pose, true).test(p, &Bounds::of(&p), true)
}
fn blocked(pose: &Pose, p: [V; 3]) -> bool {
    pose.deck == Deck::Disc
        && p.iter().any(|v| v[2] < deck::RISE - EPS)
        && index(pose, false).test(p, &Bounds::of(&p), false)
}
pub(super) fn stock_blocked(pose: &Pose, s: &Solid) -> bool {
    pose.deck == Deck::Disc
        && s.faces
            .iter()
            .any(|t| blocked(pose, t.map(|i| s.points[i])))
}
pub(super) fn issue(group: usize, pose: &Pose, extra: &[Solid]) -> &'static str {
    if !pose.deck.xm() {
        return "";
    }
    let mut populated = false;
    let mut seated = false;
    for s in scene()
        .solids
        .iter()
        .chain(extra)
        .filter(|s| s.group == group && !s.faces.is_empty())
    {
        populated = true;
        let pts: Vec<_> = s
            .points
            .iter()
            .map(|&p| add(apply(pose.r, p), pose.t))
            .collect();
        for t in &s.faces {
            let p = t.map(|i| pts[i]);
            if blocked(pose, p) {
                return CLEARANCE;
            }
            if !seated && touches(pose, p) {
                if pose.deck == Deck::Rails && pose.lo[2] >= -EPS {
                    return "";
                }
                seated = true;
            }
        }
    }
    if !populated || seated || pose.lo[2].abs() > EPS {
        ""
    } else if pose.deck == Deck::Rails {
        "底座未接触硬轨面。请移到绿色区域，支腿跨过硬轨时可改用圆盘面。"
    } else {
        UNSEATED
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn clipped_support_and_crossing() {
        let p = [[0., 0., 0.], [2., 0., 0.], [0., 2., 0.]];
        let f = Face {
            p,
            n: [0., 0., 4.],
            b: Bounds::of(&p),
        };
        for (z, want) in [(0., false), (-0.0005, false), (-0.02, true), (4., false)] {
            let broad = [[-9., -8., z], [14., -8., z], [-9., 20., z]];
            assert!(f.overlaps(broad, true));
            assert_eq!(f.overlaps(broad, false), want);
        }
        assert!(!f.overlaps([[1., 1., 0.], [1., 2., 0.], [2., 1., 0.]], true));
        assert!(f.overlaps([[0., 0., 1.], [1., 0., -1.], [0., 1., 4.]], false));
    }
}
