//! Mesh-only preview warning, independent of the simulator's collision engine.
use super::*;

struct Tri {
    p: [V; 3],
    lo: V,
    hi: V,
}
impl Tri {
    fn new(p: [V; 3]) -> Self {
        Self {
            p,
            lo: std::array::from_fn(|i| p[0][i].min(p[1][i]).min(p[2][i])),
            hi: std::array::from_fn(|i| p[0][i].max(p[1][i]).max(p[2][i])),
        }
    }
    fn overlaps(&self, lo: V, hi: V) -> bool {
        (0..3).all(|k| self.lo[k] <= hi[k] && self.hi[k] >= lo[k])
    }
    // Möller–Trumbore, open segment to avoid coplanar contacts.
    fn hits(&self, start: V, end: V) -> bool {
        let d = sub(end, start);
        let u = sub(self.p[1], self.p[0]);
        let v = sub(self.p[2], self.p[0]);
        let p = cross(d, v);
        let a = dot(u, p);
        if a.abs() < 1e-7 {
            return false;
        }
        let t = sub(start, self.p[0]);
        let b = dot(t, p) / a;
        if !(0.0..=1.0).contains(&b) {
            return false;
        }
        let q = cross(t, u);
        let c = dot(d, q) / a;
        if c < 0. || b + c > 1. {
            return false;
        }
        let s = dot(v, q) / a;
        s > 1e-6 && s < 1. - 1e-6
    }
    fn cuts(&self, other: &Self) -> bool {
        (0..3).any(|i| self.hits(other.p[i], other.p[(i + 1) % 3]))
    }
}
struct Gauge {
    tris: Vec<Tri>,
    lo: V,
    hi: V,
}
pub(super) fn check(group: usize, pose: &Pose, extra: &[Solid]) -> bool {
    static G: [OnceLock<Gauge>; 3] = [const { OnceLock::new() }; 3];
    let g = G[pose.deck as usize].get_or_init(|| {
        let s = &pose.fixed.solids[1];
        let mut lo = [f32::INFINITY; 3];
        let mut hi = [f32::NEG_INFINITY; 3];
        for p in &s.points {
            for i in 0..3 {
                lo[i] = lo[i].min(p[i]);
                hi[i] = hi[i].max(p[i]);
            }
        }
        Gauge {
            lo,
            hi,
            tris: s
                .faces
                .iter()
                .map(|t| Tri::new(t.map(|k| s.points[k])))
                .collect(),
        }
    });
    if !pose.deck.xm() && (0..3).any(|k| pose.hi[k] < g.lo[k] || pose.lo[k] > g.hi[k]) {
        return false;
    }
    for s in scene().solids.iter().chain(extra) {
        if s.group != group {
            continue;
        }
        let points: Vec<_> = s
            .points
            .iter()
            .map(|&p| add(apply(pose.r, p), pose.t))
            .collect();
        let mut inside = 0;
        for t in &s.faces {
            let f = Tri::new(t.map(|k| points[k]));
            if f.hits(
                pose.fixed.ball,
                add(pose.fixed.ball, [515.15, 36.71, 42.17]),
            ) {
                inside += 1;
            }
            if !f.overlaps(g.lo, g.hi) {
                continue;
            }
            for other in &g.tris {
                if other.overlaps(f.lo, f.hi) && (other.cuts(&f) || f.cuts(other)) {
                    return true;
                }
            }
        }
        if inside % 2 == 1 {
            return true;
        }
    }
    false
}
