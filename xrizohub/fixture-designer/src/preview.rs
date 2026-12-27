//! STEP-derived viewer. The camera is independent of the table frame and the fixture transform.
use crate::{
    platform,
    store::{self, ensure, ResultX},
};
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::{json, Value};
use std::sync::OnceLock;
#[path = "cones.rs"]
mod cones;
#[path = "deck.rs"]
mod deck;
#[path = "import.rs"]
mod importer;
#[path = "inspect.rs"]
mod inspect;
#[path = "interference.rs"]
mod interference;
#[path = "landing.rs"]
mod landing;
use deck::Deck;
pub use importer::Viewer;
#[path = "export.rs"]
mod export;
#[cfg(feature = "native-preview")]
#[path = "native.rs"]
pub(crate) mod native;

type V = [f32; 3];
// Fit an ephemeral copy only. All exports and the source geometry used for
// calibration keep their original pose, so reloading never applies travel twice.
fn fit_for_display(
    viewer: &Viewer,
    group: usize,
    config: &Value,
    selected: &mut layers::Selection<'_>,
    pose: &Pose,
) -> Value {
    #[cfg(feature = "native-preview")]
    {
        native::fit(viewer, group, config, selected, pose)
    }
    #[cfg(not(feature = "native-preview"))]
    {
        let _ = (viewer, group, config, selected, pose);
        Value::Null
    }
}

fn show_fitted(v: &Value) -> bool {
    v["motionEditor"] != true
        && v["selectSeat"] != true
        && v["selectContact"] != true
        && v["exploded"] != true
}

fn dot(a: V, b: V) -> f32 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn sub(a: V, b: V) -> V {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
fn add(a: V, b: V) -> V {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}
fn apply(m: [V; 3], p: V) -> V {
    m.map(|row| dot(row, p))
}
fn cross(a: V, b: V) -> V {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}

#[path = "catalog.rs"]
pub(crate) mod catalog;
#[path = "layers.rs"]
mod layers;
#[path = "motion.rs"]
mod motion;
#[path = "seat.rs"]
mod seat;
#[path = "stack.rs"]
mod stack;
#[derive(Clone)]
struct Solid {
    tint: Vec<u8>,
    group: usize,
    material: usize,
    points: Vec<V>,
    faces: Vec<[usize; 3]>,
}
struct Scene {
    ball: V,
    solids: Vec<Solid>,
}
fn scene() -> &'static Scene {
    static SCENE: OnceLock<Scene> = OnceLock::new();
    SCENE.get_or_init(|| {
        let mut data =
            include_bytes!(concat!(env!("WM100FX_CAD"), "/assembly.bin")).chunks_exact(4);
        let mut read = || {
            data.next()
                .map(|b| u32::from_le_bytes(b.try_into().unwrap()))
        };
        let ball = std::array::from_fn(|_| f32::from_bits(read().unwrap()));
        let mut solids = Vec::new();
        while let Some(group) = read() {
            let material = read().unwrap() as usize;
            let n = read().unwrap();
            let m = read().unwrap();
            let points = (0..n)
                .map(|_| std::array::from_fn(|_| f32::from_bits(read().unwrap())))
                .collect();
            let faces = (0..m)
                .map(|_| std::array::from_fn(|_| read().unwrap() as usize))
                .collect();
            solids.push(Solid {
                tint: vec![],
                group: group as usize,
                material,
                points,
                faces,
            });
        }
        Scene { ball, solids }
    })
}
const NORMALS: [&str; 6] = ["+Z", "-Z", "+X", "-X", "+Y", "-Y"];
fn matrix(up: &str, deg: f32) -> [V; 3] {
    let x = [1., 0., 0.];
    let y = [0., 1., 0.];
    let z = [0., 0., 1.];
    let nx = [-1., 0., 0.];
    let ny = [0., -1., 0.];
    let nz = [0., 0., -1.];
    let [a, b, d] = match up {
        "-Z" => [x, ny, nz],
        "+X" => [nz, y, x],
        "-X" => [z, y, nx],
        "+Y" => [x, nz, y],
        "-Y" => [x, z, ny],
        _ => [x, y, z],
    };
    let (s, c) = ((deg % 360.) as f64).to_radians().sin_cos();
    let (s, c) = (s as f32, c as f32);
    [
        std::array::from_fn(|i| c * a[i] - s * b[i]),
        std::array::from_fn(|i| s * a[i] + c * b[i]),
        d,
    ]
}

fn number(v: &Value, max: f64) -> ResultX<f64> {
    v.as_f64()
        .filter(|n| n.is_finite() && n.abs() <= max)
        .ok_or_else(|| "定位参数超出范围".into())
}
fn valid(v: &Value) -> ResultX<()> {
    ensure(
        NORMALS.contains(&v["normal"].as_str().unwrap_or("")) && v["gauge"] == true,
        "请使用有效朝向并保持球规固定",
    )?;
    number(&v["rotation"], 36000.)?;
    for key in ["dx", "dy", "dz"] {
        number(&v[key], 100000.)?;
    }
    let datum = v.get("datum").ok_or("缺少定位基准")?;
    if !datum.is_null() {
        let a = datum.as_array().ok_or("缺少定位基准")?;
        ensure(a.len() == 3, "定位基准须有 3 个坐标")?;
        for n in a {
            number(n, 100000.)?;
        }
    }
    Ok(())
}
struct Pose {
    deck: Deck,
    fixed: &'static Scene,
    r: [V; 3],
    t: V,
    lo: V,
    hi: V,
    reference: V,
    offset: V,
}
impl Pose {
    fn new(group: usize, v: &Value, extra: &[Solid]) -> ResultX<Self> {
        valid(v)?;
        let deck = Deck::parse(v)?;
        let fixed = deck.fixed()?;
        let r = matrix(
            v["normal"].as_str().unwrap(),
            v["rotation"].as_f64().unwrap() as f32,
        );
        let offset = ["dx", "dy", "dz"].map(|k| v[k].as_f64().unwrap() as f32);
        let mut lo = [f32::INFINITY; 3];
        let mut hi = [f32::NEG_INFINITY; 3];
        for solid in scene().solids.iter().chain(extra) {
            if solid.group != group {
                continue;
            }
            for &p in &solid.points {
                let q = apply(r, p);
                for i in 0..3 {
                    lo[i] = lo[i].min(q[i]);
                    hi[i] = hi[i].max(q[i]);
                }
            }
        }
        let reference = if let Some(a) = v["datum"].as_array() {
            std::array::from_fn(|i| a[i].as_f64().unwrap() as f32)
        } else {
            let center = [(lo[0] + hi[0]) * 0.5, (lo[1] + hi[1]) * 0.5, lo[2]];
            std::array::from_fn(|i| dot([r[0][i], r[1][i], r[2][i]], center))
        };
        let t = sub(offset, apply(r, reference));
        Ok(Self {
            deck,
            fixed,
            r,
            t,
            lo: add(lo, t),
            hi: add(hi, t),
            reference,
            offset,
        })
    }
}
struct Camera {
    axes: [V; 3],
    scale: f32,
    cx: f32,
    cy: f32,
    w: usize,
    h: usize,
    aa: usize,
    viewport: [usize; 2],
}
impl Camera {
    fn new(v: &Value, pose: &Pose, small: bool) -> Self {
        let get =
            |k: &str, d: f64, min: f64, max: f64| v[k].as_f64().unwrap_or(d).clamp(min, max) as f32;
        let aa = if v["fast"] == true && !small { 1 } else { 2 };
        let (w, h) = if small {
            (116 * aa, 74 * aa)
        } else {
            (
                aa * get("width", 600., 1., 16384.) as usize,
                aa * get("height", 470., 1., 16384.) as usize,
            )
        };
        // Dragging changes the raster only. Coordinates for handles, gauge,
        // XY snapping and the workpiece remain in full viewport pixels.
        let viewport = [w / aa, h / aa];
        // Keep the real viewport aspect and mouse coordinates. Downsample
        // both dimensions together on very large windows.
        let max_pixels = if aa == 1 { 222_000.0 } else { 2_300_000.0 };
        let budget = (max_pixels / (viewport[0] * viewport[1]) as f32)
            .sqrt()
            .min(1.);
        let (w, h) = (
            aa * (viewport[0] as f32 * budget).round().max(1.) as usize,
            aa * (viewport[1] as f32 * budget).round().max(1.) as usize,
        );
        let (el, az, zoom) = if small {
            (26f32, 34f32, 1.)
        } else {
            (
                get("pitch", 32., -85., 90.),
                get("yaw", 34., -3600., 3600.),
                get("zoom", 1., 0.38, 3.5),
            )
        };
        let (s, c) = az.to_radians().sin_cos();
        let (u, l) = el.to_radians().sin_cos();
        let axes = [[c, s, 0.], [-s * u, c * u, l], [s * l, -c * l, u]];
        // Do not rescale the world underneath a height/rotation drag.
        let full = get("holdHeight", (pose.hi[2] - pose.lo[2]) as f64, 0., 100000.) as f32;
        let stock = v["solidStock"]["support"].as_f64().unwrap_or_default()
            + v["solidStock"]["h"].as_f64().unwrap_or_default();
        let full = if v["exploded"] == true {
            (full + 49.).max(stock as f32 + 89.)
        } else if v["designing"] == true || v["solidStock"].is_object() {
            full.max(stock as f32)
        } else {
            full
        };
        let (scale, mid) = if small {
            let mut lo = [f32::INFINITY; 2];
            let mut hi = [f32::NEG_INFINITY; 2];
            for i in 0..8 {
                let p = std::array::from_fn(|k| {
                    if i & (1 << k) == 0 {
                        pose.lo[k]
                    } else {
                        pose.hi[k]
                    }
                });
                let q = apply(axes, p);
                for k in 0..2 {
                    lo[k] = lo[k].min(q[k]);
                    hi[k] = hi[k].max(q[k]);
                }
            }
            let sc = (w as f32 / (hi[0] - lo[0])).min(h as f32 / (hi[1] - lo[1])) * 0.99;
            (sc, (hi[1] + lo[1]) * 0.5)
        } else {
            let top = (full * l + (if v["exploded"] == true { 41. } else { 63. }) * u.abs())
                .max(83. * u.abs() + 15. * l);
            // Frame both XM views around the same physical table. Only the
            // fixture and stock should move when the user changes support.
            let below = if pose.deck.xm() {
                15.5 + deck::RISE
            } else {
                21.
            };
            let bottom = -78. * u.abs() - below * l;
            let sc = (w as f32 / 190.).min(h as f32 / (top - bottom + 22.)) * zoom;
            let shift = if pose.deck == Deck::Disc {
                deck::RISE * l
            } else {
                0.
            };
            (sc, (top + bottom) * 0.5 + shift)
        };
        Self {
            axes,
            scale,
            cx: w as f32 * 0.5,
            cy: h as f32 * 0.5 + scale * mid,
            w,
            h,
            aa,
            viewport,
        }
    }
    fn project(&self, p: V) -> V {
        let q = apply(self.axes, p);
        [
            self.cx + self.scale * q[0],
            self.cy - self.scale * q[1],
            self.scale * q[2],
        ]
    }
    fn coords(&self, p: V) -> [f32; 2] {
        let q = self.project(p);
        [
            q[0] * self.viewport[0] as f32 / self.w as f32,
            q[1] * self.viewport[1] as f32 / self.h as f32,
        ]
    }
}
const COLORS: [V; 17] = [
    [176., 192., 204.],
    [242., 166., 54.],
    [103., 131., 154.],
    [203., 159., 91.],
    [98., 120., 138.],
    [131., 154., 170.],
    [31., 163., 156.],
    [47., 138., 239.],
    [245., 166., 55.],
    [208., 115., 59.],
    [226., 143., 69.],
    [109., 121., 195.],
    [152., 177., 79.],
    [68., 153., 196.],
    [189., 106., 136.],
    [15., 194., 167.],
    [5., 208., 154.],
];
const BG: [u8; 3] = [241, 245, 248];
struct Raster {
    hit: Vec<u32>,
    z: Vec<f32>,
    rgb: Vec<[u8; 3]>,
    w: usize,
    h: usize,
}
impl Raster {
    fn draw(&mut self, a: V, b: V, c: V, material: usize, face: u32) {
        let e = sub(b, a);
        let f = sub(c, a);
        let mut n = cross(e, f);
        // The screen projection inverts Y. Closed solids have outward winding.
        if n[2] >= -1e-6 {
            return;
        }
        let inv = 1. / n[2];
        let x0 = a[0].min(b[0]).min(c[0]).ceil().max(0.) as usize;
        let y0 = a[1].min(b[1]).min(c[1]).ceil().max(0.) as usize;
        let x1 = (a[0].max(b[0]).max(c[0]).floor() + 1.).min(self.w as f32) as usize;
        let y1 = (a[1].max(b[1]).max(c[1]).floor() + 1.).min(self.h as f32) as usize;
        if x1 <= x0 || y1 <= y0 {
            return;
        }
        let len = dot(n, n).sqrt();
        n = n.map(|k| -k / len);
        let key = dot(n, [-0.43, -0.73, 0.53]).max(0.);
        let rim = dot(n, [0.88, -0.46, 0.10]).max(0.);
        let spec = dot(n, [-0.27, -0.48, 0.835]).max(0.).powi(20);
        let factor = 0.48 + 0.62 * key + 0.23 * rim;
        let shine = 43. * spec + 9. * (1. - n[2]).powi(4);
        let factor = if material == 16 {
            factor.max(0.84)
        } else {
            factor
        };
        let color = COLORS[material].map(|k| (k * factor + shine) as u8);
        let du = f[1] * inv;
        let dv = -e[1] * inv;
        for y in y0..y1 {
            let py = y as f32 - a[1];
            let mut u = ((x0 as f32 - a[0]) * f[1] - py * f[0]) * inv;
            let mut v = (py * e[0] - (x0 as f32 - a[0]) * e[1]) * inv;
            let row = y * self.w;
            for x in x0..x1 {
                if u >= -0.000035 && v >= -0.000035 && u + v <= 1.000035 {
                    let depth = a[2] + u * e[2] + v * f[2];
                    if depth > self.z[row + x] {
                        self.z[row + x] = depth;
                        self.rgb[row + x] = color;
                        if !self.hit.is_empty() {
                            self.hit[row + x] = face;
                        }
                    }
                }
                u += du;
                v += dv;
            }
        }
    }
    fn encode(&self, cam: &Camera, small: bool) -> ResultX<String> {
        let aa = cam.aa;
        let w = self.w / aa;
        let h = self.h / aa;
        let mut pixels = Vec::with_capacity(w * h * 3);
        let stride = self.w;
        let wide = aa * 4;
        let near = aa;
        // Skip contact shading and expensive per-pixel filtering while moving.
        if aa == 1 {
            for c in &self.rgb {
                pixels.extend_from_slice(c)
            }
        } else {
            for y in 0..h {
                for x in 0..w {
                    let idx = aa * (y * stride + x);
                    let mut sum = [0u32; 3];
                    for j in 0..aa {
                        for i in 0..aa {
                            let k = idx + j * stride + i;
                            let z = self.z[k];
                            let mut light = 1f32;
                            if z.is_finite() && x > 4 && x + 5 < w && y > 4 && y + 5 < h {
                                // Contact shading and a fine silhouette at discontinuities.
                                for d in [near, near * stride] {
                                    for v in [k - d, k + d] {
                                        let diff = self.z[v] - z;
                                        if diff < -(aa as f32) * 2.8 {
                                            light -= 0.16;
                                        }
                                        if diff > (aa as f32) * 2.8 {
                                            light -= 0.085;
                                        }
                                    }
                                }
                                for d in [wide, wide * stride] {
                                    for v in [k - d, k + d] {
                                        let diff = self.z[v] - z;
                                        if diff > wide as f32 * 0.8 && diff < cam.scale * 55. {
                                            light -= 0.065;
                                        }
                                    }
                                }
                            }
                            let color = self.rgb[k];
                            for c in 0..3 {
                                sum[c] += (color[c] as f32 * light) as u32;
                            }
                        }
                    }
                    for n in sum {
                        pixels.push((n / (aa * aa) as u32) as u8);
                    }
                }
            }
        }
        let mut bytes = vec![];
        {
            let mut png = png::Encoder::new(&mut bytes, w as u32, h as u32);
            png.set_color(png::ColorType::Rgb);
            png.set_depth(png::BitDepth::Eight);
            png.set_compression(png::Compression::Fast);
            png.set_filter(if small {
                png::FilterType::Sub
            } else {
                png::FilterType::Up
            });
            let mut writer = png.write_header()?;
            writer.write_image_data(&pixels)?;
        }
        Ok(format!("data:image/png;base64,{}", STANDARD.encode(bytes)))
    }
}

// Stock is a preview solid only. Hub creates its own stock after loading NC.
// Do not bake this body into the fixture STL or its collision mesh.
fn blank_geometry(b: &Value, pose: &Pose) -> ResultX<Solid> {
    let xy = pose.stock(b)?;
    let x = (xy[0] + pose.deck.residual()[0]) as f32;
    let y = (xy[1] + pose.deck.residual()[1]) as f32;
    let size = |key: &str| -> ResultX<f32> {
        let n = number(&b[key], 500.)?;
        ensure(n > 0., "请输入正的毛坯尺寸")?;
        Ok(n as f32)
    };
    let (w, d, h) = (size("w")?, size("d")?, size("h")?);
    let base = number(&b["support"], 150.)? as f32;
    ensure(base >= 0., "毛坯底面不能低于台面")?;
    let round = b["round"] == true;
    let n = if round { 96 } else { 4 };
    let mut points = Vec::with_capacity(2 * n);
    let mut faces = Vec::with_capacity(4 * n);
    for z in [base, base + h] {
        for i in 0..n {
            let [u, v] = if round {
                let (s, c) = (std::f32::consts::TAU * i as f32 / n as f32).sin_cos();
                [w * c * 0.5, w * s * 0.5]
            } else {
                [[-w, -d], [w, -d], [w, d], [-w, d]][i].map(|k| k * 0.5)
            };
            points.push([-(y + v), x + u, z]);
        }
    }
    for i in 0..n {
        let j = (i + 1) % n;
        faces.extend([[i, j, n + j], [i, n + j, n + i]]);
        if i > 0 && j > 0 {
            faces.extend([[0, j, i], [n, n + i, n + j]]);
        }
    }
    Ok(Solid {
        tint: vec![],
        group: 0,
        material: 7,
        points,
        faces,
    })
}
fn draw(
    group: usize,
    pose: &Pose,
    cam: &Camera,
    small: bool,
    extra: &[Solid],
    blank: Option<&Solid>,
) -> ResultX<String> {
    draw_scene(group, pose, cam, small, extra, blank, None)
}
fn draw_scene(
    group: usize,
    pose: &Pose,
    cam: &Camera,
    small: bool,
    extra: &[Solid],
    blank: Option<&Solid>,
    mut picker: Option<&mut seat::Picker>,
) -> ResultX<String> {
    let size = cam.w * cam.h;
    let mut surface = Raster {
        hit: if picker.is_some() {
            vec![0; size]
        } else {
            vec![]
        },
        w: cam.w,
        h: cam.h,
        z: vec![f32::NEG_INFINITY; size],
        rgb: vec![if small { [255, 255, 255] } else { BG }; size],
    };
    let mut slot = 0;
    for solid in pose.solids().chain(extra).chain(blank) {
        if solid.group != group && (small || solid.group > 1) {
            continue;
        }
        let points: Vec<_> = solid
            .points
            .iter()
            .map(|&p| {
                // Both turntable and gauge remain in the measured, static table frame.
                cam.project(if solid.group == group {
                    add(apply(pose.r, p), pose.t)
                } else {
                    p
                })
            })
            .collect();
        for (i, &[a, b, c]) in solid.faces.iter().enumerate() {
            let color = solid
                .tint
                .get(i)
                .map(|v| *v as usize)
                .unwrap_or(solid.material);
            let (mat, face) = match picker.as_deref_mut() {
                Some(map) if solid.group == group => map.record(slot, solid, i, pose),
                _ => (color, 0),
            };
            surface.draw(points[a], points[b], points[c], mat, face);
        }
        if solid.group == group {
            slot += 1
        }
    }
    if let Some(map) = picker {
        #[cfg(feature = "native-preview")]
        if let Some(contact) = map.contact.as_mut() {
            contact.finish();
            // Make subpixel serration lands legible. Color only around visible
            // samples, within the click tolerance. Never expand geometry or IDs.
            if cam.aa > 1 {
                for y in 2..surface.h.saturating_sub(2) {
                    for x in 2..surface.w.saturating_sub(2) {
                        let i = y * surface.w + x;
                        if surface.hit[i] == 0 {
                            continue;
                        }
                        for d in [1, surface.w] {
                            if surface.hit[i - 2 * d] == 0 && surface.hit[i + 2 * d] == 0 {
                                for k in [i - 2 * d, i - d, i, i + d, i + 2 * d] {
                                    surface.rgb[k] = [5, 220, 154];
                                }
                            }
                        }
                    }
                }
            }
        }
        map.pixels = std::mem::take(&mut surface.hit)
    }
    surface.encode(cam, small)
}
fn model(v: &Value) -> ResultX<usize> {
    match v["model"].as_str() {
        Some("h35") => Ok(2),
        Some("thin") => Ok(3),
        Some("step") => Ok(4),
        Some(key) => stack::group(key).ok_or("请选择夹具".into()),
        None => Err("请选择夹具".into()),
    }
}
impl Viewer {
    fn selected(&self, group: usize, v: &Value) -> ResultX<layers::Selection<'_>> {
        if group >= 5 {
            return layers::build(self, group, &v["config"]);
        }
        ensure(
            layers::items(&v["config"]).is_empty(),
            "该旧版模型需要先转换为装配层。",
        )?;
        if group != 4 {
            return Ok(layers::Selection::simple(&[], true));
        }
        let source = self.current.as_ref().ok_or("请先导入夹具")?;
        ensure(
            v["key"].as_str() == Some(source.key.as_str()),
            "模型已切换，请重新选择",
        )?;
        let mut sol = layers::Selection::simple(std::slice::from_ref(&source.solid), source.closed);
        sol.source_stamp = format!("{}-{}", source.key, source.partition.tag);
        Ok(sol)
    }
    fn act(&mut self, command: &str, v: &Value) -> ResultX<Value> {
        if command == "placement.inspect" {
            return inspect::inspect(self, v);
        }
        if command == "placement.review" {
            return inspect::review(self, v);
        }
        if command == "placement.pick" {
            if v["stockSeat"] == true {
                return seat::pick(self, v);
            }
            return layers::pick(self, v);
        }
        if command == "placement.preview" {
            self.seat_picker.take();
        }
        if command == "placement.preview" && (v["designing"] == true || v["motionEditor"] == true) {
            self.last_view = v.clone()
        }
        if command == "placement.cards" {
            return stack::cards();
        }
        if command == "placement.catalog" {
            let rows = catalog::list()?;
            #[cfg(feature = "native-preview")]
            let rows = native::annotate(rows);
            return Ok(rows);
        }
        #[cfg(not(feature = "native-preview"))]
        if command == "placement.savePlan" {
            return catalog::save(self, v);
        }
        if command == "placement.export" {
            return self.package(v);
        }
        if matches!(
            command,
            "placement.import" | "placement.poll" | "placement.reopen" | "placement.open"
        ) {
            return self.load(command, v);
        }
        let group = model(v)?;
        let selected = if matches!(command, "placement.read" | "placement.save") && group != 4 {
            layers::Selection::simple(&[], true)
        } else {
            self.selected(group, v)?
        };
        let extra = selected.as_ref();

        if command == "placement.faces" {
            let mut views = vec![];
            for up in NORMALS {
                let settings = json!({"normal":up,"rotation":0,"datum":null,"dx":0,"dy":0,"dz":0,"gauge":true});
                let pose = Pose::new(group, &settings, extra)?;
                let cam = Camera::new(v, &pose, true);
                views.push(draw(group, &pose, &cam, true, extra, None)?);
            }
            return Ok(json!({"views":views}));
        }
        if command == "placement.plan" {
            use crate::mount;
            let pose = Pose::new(group, &v["config"], extra)?;
            let cam = Camera::new(
                &json!({"width":424,"height":424,"yaw":90,"pitch":90,"zoom":1.055}),
                &pose,
                false,
            );
            let mut selected = selected;
            fit_for_display(self, group, &v["config"], &mut selected, &pose);
            let img = draw(group, &pose, &cam, false, &selected, None)?;
            return Ok(
                json!({"png":img,"origin":cam.coords([0.;3]),"pivot":cam.coords(pose.offset),
                "scale":cam.scale/cam.aa as f32,"residual":pose.deck.residual(),"wcs":mount::WCS,
                "delta":pose.delta()}),
            );
        }
        if command == "placement.preview" {
            let pose = Pose::new(group, &v["config"], extra)?;
            let contact_pick = cfg!(feature = "native-preview") && v["selectContact"] == true;
            let picking = v["selectSeat"] == true || contact_pick;
            #[cfg(feature = "native-preview")]
            let (contact_options, contact_size, contact_error) = {
                let c = &v["config"];
                let options = native::contact::availability(group, c, &selected, &pose);
                match native::contact::resolve(self, group, c, &selected, &pose) {
                    Ok(size) => (options, size, String::new()),
                    Err(e) => (options, None, e.to_string()),
                }
            };
            #[cfg(not(feature = "native-preview"))]
            let (contact_options, contact_size, contact_error) = (Value::Null, None::<f64>, "");
            let mut request = v.clone();
            let mut seat_error = String::new();
            #[cfg(feature = "native-preview")]
            let base_top = native::base_top(self, group, &v["config"], &selected, &pose).ok();
            #[cfg(not(feature = "native-preview"))]
            let base_top = None::<f64>;
            let seat_height = match seat::resolve(group, &v["config"], &selected, &pose, base_top) {
                Ok(x) => x,
                Err(e) => {
                    seat_error = e.to_string();
                    None
                }
            };
            if picking || !seat_error.is_empty() {
                request["solidStock"] = Value::Null;
            } else if let Some(z) = seat_height {
                if request["solidStock"].is_object() {
                    request["solidStock"]["support"] = json!(z)
                }
            }
            if picking {
                request["exploded"] = json!(false)
            }
            #[allow(unused_mut)]
            let mut cam = Camera::new(&request, &pose, false);
            let blank = request
                .get("solidStock")
                .filter(|s| !s.is_null())
                .map(|s| blank_geometry(s, &pose))
                .transpose()?;
            let mut selected = selected;
            let fit = if show_fitted(&request) && seat_error.is_empty() {
                if let Some(z) = seat_height {
                    if request["config"]["blank"].is_object() {
                        request["config"]["blank"]["support"] = json!(z);
                    }
                }
                fit_for_display(self, group, &request["config"], &mut selected, &pose)
            } else {
                Value::Null
            };
            let extra = selected.as_ref();
            let exploded = request["exploded"] == true;
            let layers;
            let draw_parts = if exploded && group >= 5 {
                layers = selected.lift(group, &v["config"])?;
                layers.as_slice()
            } else {
                extra
            };
            let stock_blocked = blank
                .as_ref()
                .is_some_and(|s| landing::stock_blocked(&pose, s));
            let mut display = blank;
            if exploded {
                if let Some(body) = &mut display {
                    for p in &mut body.points {
                        p[2] += if group >= 5 { 89. } else { 45. }
                    }
                }
            }
            let (span, travel) = if group >= 5 {
                stack::travel(group, &v["config"])?
            } else {
                (0., 0.)
            };
            // Stock width affects the jaw position, including gauge checks.
            let c = &v["config"];
            let fingerprint = json!([
                group,
                v["key"],
                c["mount"],
                pose.t,
                pose.r,
                c["blank"]["round"],
                fit["delta"],
                span,
                c["layers"]
            ]);
            let hit = self
                .gauge_cache
                .borrow()
                .as_ref()
                .filter(|(key, _)| v["fast"] == true && key == &fingerprint)
                .map(|(_, h)| *h);
            let (collision, mut landing_issue) = hit.unwrap_or_else(|| {
                (
                    interference::check(group, &pose, extra),
                    landing::issue(group, &pose, extra),
                )
            });
            self.gauge_cache
                .replace(Some((fingerprint, (collision, landing_issue))));
            if landing_issue.is_empty() && stock_blocked {
                landing_issue = landing::STOCK;
            }
            let mut map = picking.then(|| seat::Picker::new(v, group, &selected, &cam));
            #[cfg(feature = "native-preview")]
            if contact_pick {
                if let Some(picker) = map.as_mut() {
                    picker.contact = Some(native::contact::Selector::new(
                        self, group, v, &selected, &pose, &mut cam,
                    )?);
                }
            }
            let image = draw_scene(
                group,
                &pose,
                &cam,
                false,
                draw_parts,
                display.as_ref(),
                map.as_mut(),
            )?;
            self.seat_picker.replace(map);
            let center = cam.coords([0.; 3]);
            let axes = [[1., 0., 0.], [0., 1., 0.], [0., 0., 1.]].map(|p| {
                let q = cam.coords(p);
                [q[0] - center[0], q[1] - center[1]]
            });
            return Ok(
                json!({"layers":layers::report(&selected.parts,&pose,&cam,exploded),"closed":selected.closed,"png":image,"origin":center,"point":cam.coords(pose.offset),
            "selectContact":contact_pick,"contactOptions":contact_options,"contactSize":contact_size,"contactError":contact_error,
            "fit":fit,"selectSeat":picking,"baseTop":base_top,"seatHeight":seat_height,"seatError":seat_error,"jawDraft":v["motionEditor"]==true,
            "topStock":v["topStock"]==true,"span":span,"travel":travel,"solidStock":display.is_some(),"viewSize":cam.viewport,"raster":[cam.w/cam.aa,cam.h/cam.aa],"fast":cam.aa==1,
            "residual":pose.deck.residual(), "wcs":crate::mount::WCS,
            "delta":pose.delta(),
            "scale":cam.scale*cam.viewport[0] as f32/cam.w as f32,"axes":axes,"gauge":cam.coords(pose.fixed.ball),
            "ball":pose.fixed.ball,"collision":collision,"mountIssue":landing_issue,"datum":pose.reference,"r":pose.r,"t":pose.t,"bounds":[pose.lo,pose.hi]}),
            );
        }
        let dir = platform::local_data()?.join("WM100FX-Placement");
        let name = if group == 2 {
            "WM100FX_H35.json"
        } else {
            "WM100FX_Thin.json"
        };
        let path = if group == 4 {
            dir.join(format!(
                "WM100FX_{}.json",
                self.current.as_ref().unwrap().key
            ))
        } else {
            if group >= 5 {
                dir.join(format!("WM100FX_Stack_{}.json", stack::KIT[group - 5]))
            } else {
                dir.join(name)
            }
        };
        if command == "placement.read" {
            if !dir.try_exists()? {
                return Ok(json!({"saved":null}));
            }
            store::tree(&dir)?;
            if !path.try_exists()? {
                return Ok(json!({"saved":null}));
            }
            ensure(store::open(&path)?.metadata()?.len() < 4096, "定位草稿异常")?;
            let config: Value = serde_json::from_slice(&store::read(&path)?)?;
            valid(&config)?;
            return Ok(json!({"saved":config}));
        }
        ensure(command == "placement.save", "未知操作")?;
        let config = &v["config"];
        valid(config)?;
        if group >= 5 {
            stack::travel(group, config)?;
        }
        if !dir.try_exists()? {
            std::fs::create_dir_all(&dir)?;
        }
        store::tree(&dir)?;
        let data = serde_json::to_vec_pretty(config)?;
        ensure(data.len() < 4096, "定位草稿过大")?;
        let old = if path.try_exists()? {
            Some(store::hash(&path)?)
        } else {
            None
        };
        store::replace_file(
            &path,
            &dir.join(format!("{}.{}.tmp", name, std::process::id())),
            &data,
            &store::sha(&data),
            old.as_deref(),
        )?;
        Ok(json!({"saved":config}))
    }
    pub fn invoke(&mut self, command: &str, payload: &str) -> String {
        let v: Value = if payload.len() <= 131072 {
            serde_json::from_str(payload).unwrap_or(Value::Null)
        } else {
            Value::Null
        };
        let v = if let Some(text) = v.as_str() {
            serde_json::from_str(text).unwrap_or(Value::Null)
        } else {
            v
        };
        let mut reply = self
            .act(command, &v)
            .unwrap_or_else(|e| json!({"error":e.to_string()}));
        reply["topic"] = json!(command);
        reply["model"] = v["model"].clone();
        reply["seq"] = v["seq"].clone();
        reply.to_string()
    }
}
