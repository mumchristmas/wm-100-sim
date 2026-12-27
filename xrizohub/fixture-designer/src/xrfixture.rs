//! File exchange only. Independent of Hub handles, Win32, UI state and CAD sources.
//! Geometry arrives already positioned in the selected machine model frame (millimetres).
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::io::{Cursor, Read, Seek, Write};
use std::sync::atomic::{AtomicBool, Ordering};
use zip::{write::FileOptions, CompressionMethod, ZipWriter};

type R<T> = Result<T, Box<dyn std::error::Error + Send + Sync>>;
pub type Point = [f64; 3];

pub struct Body {
    pub stl: Vec<u8>,
    pub axis: Option<Point>,
}
pub struct Setup<'a> {
    pub xm: bool,
    pub plan_id: &'a str,
    pub label: &'a str,
    pub plugin: &'a str,
    pub version: &'a str,
    pub thumbnail: &'a [u8],
    pub bodies: &'a [Body], // base, jaw 1, jaw 2, [jaw 3]
    pub bottom: Point,
    pub size: Point,
    pub round: bool,
    pub v_angle: Option<f64>,
}
pub struct Archive {
    pub bytes: Vec<u8>,
    pub uid: String,
    pub name: String,
    pub triangles: usize,
    pub config: Value,
    pub side_gaps: Vec<Option<f64>>,
}
fn sha(bytes: &[u8]) -> String {
    format!("{:x}", Sha256::digest(bytes))
}
fn xml(s: &str) -> String {
    s.replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&apos;")
}

// The plugin's private receipt, Windows file identity and digest are checked
// separately. The package itself must also declare our producer and revision.
pub(crate) fn matches_manifest(stream: impl Read + Seek, uid: &str, name: &str) -> bool {
    let Ok(mut zip) = zip::ZipArchive::new(stream) else {
        return false;
    };
    let Ok(entry) = zip.by_index(0) else {
        return false;
    };
    if entry.name() != "fixture.xml" || entry.size() > 32768 {
        return false;
    }
    let mut text = String::new();
    entry.take(32769).read_to_string(&mut text).is_ok() && text.len() <= 32768 &&
        text.lines().nth(1).is_some_and(|line|[0,1].into_iter().any(|machine|line.starts_with(&format!(
            "<fixture formatVersion=\"1\" schemaVersion=\"2\" fixtureUid=\"{uid}\" displayName=\"{}\" machineType=\"{machine}\" pluginId=\"wm_fixture_native\" ",
            xml(name)))))
}
fn uid(hash: &str) -> String {
    // Deterministic UUIDv8. No user paths, timestamps or random installation id.
    let mut bytes = hash.as_bytes()[..32].to_vec();
    bytes[12] = b'8';
    bytes[16] = b"89ab"[((bytes[16] as char).to_digit(16).unwrap() & 3) as usize];
    let s = std::str::from_utf8(&bytes).unwrap();
    format!(
        "{}-{}-{}-{}-{}",
        &s[..8],
        &s[8..12],
        &s[12..16],
        &s[16..20],
        &s[20..]
    )
}
fn mm(v: f64) -> f64 {
    (v * 1_000_000.).round() / 1_000_000.
}
fn unit_axis(a: Point) -> Point {
    // CAD rotations arrive as f32. Remove sub-micron residue on nominal principal axes.
    let norm = a[0].hypot(a[1]);
    let snap = |x: f64| if x.abs() < 1e-6 { 0. } else { x };
    [snap(a[0] / norm), snap(a[1] / norm), 0.]
}
fn check_running(cancel: &AtomicBool) -> R<()> {
    if cancel.load(Ordering::Acquire) {
        return Err("已取消导出。".into());
    }
    Ok(())
}
fn header(stl: &[u8]) -> R<(usize, Point)> {
    if stl.len() < 84 {
        return Err("夹具网格缺失。".into());
    }
    let n = u32::from_le_bytes(stl[80..84].try_into()?) as usize;
    if n == 0 || n > 1_250_000 || stl.len() != 84 + n * 50 {
        return Err("网格为空或数据不完整。".into());
    }
    let (mut lo, mut hi) = ([f64::INFINITY; 3], [f64::NEG_INFINITY; 3]);
    for tri in stl[84..].chunks_exact(50) {
        for (i, bytes) in tri[..48].chunks_exact(4).enumerate() {
            let f = f32::from_le_bytes(bytes.try_into()?) as f64;
            if !f.is_finite() || f.abs() > 1500. {
                return Err("夹具坐标异常。".into());
            }
            if i >= 3 {
                lo[i % 3] = lo[i % 3].min(f);
                hi[i % 3] = hi[i % 3].max(f);
            }
        }
    }
    if (0..3).any(|k| hi[k] <= lo[k]) {
        return Err("夹具部件缺少体积。".into());
    }
    Ok((n, [(lo[0] + hi[0]) * 0.5, (lo[1] + hi[1]) * 0.5, hi[2]]))
}
// A one-sided geometric test, not a contact or collision solver. Clip each
// triangle to the stock's side band before projecting it. A low step under
// the stock must not conceal an air gap at the gripping height. A negative
// projection can also be a groove or an insert, never issue a pass/fail for it.
fn side_gap(body: &Body, axis: Point, setup: &Setup<'_>) -> Option<f64> {
    let [x, y, z] = setup.bottom;
    let [w, d, h] = setup.size;
    let edge = if setup.round {
        w / 2.
    } else {
        (w * axis[0].abs() + d * axis[1].abs()) / 2.
    };
    let eps = 0.01_f64.min(h * 0.1);
    let (lo, hi) = (z + eps, z + h - eps);
    let mut best = f64::INFINITY;
    for tri in body.stl[84..].chunks_exact(50) {
        let mut points = [(0., 0.); 3];
        for (j, v) in tri[12..48].chunks_exact(12).enumerate() {
            let f = |i: usize| f32::from_le_bytes(v[i..i + 4].try_into().unwrap()) as f64;
            let a = (f(0) - x) * axis[0] + (f(4) - y) * axis[1];
            let height = f(8);
            points[j] = (a, height);
            if (lo..=hi).contains(&height) {
                best = best.min(a);
            }
        }
        for i in 0..3 {
            let (a, z0) = points[i];
            let (b, z1) = points[(i + 1) % 3];
            for plane in [lo, hi] {
                if (z0 < plane && plane < z1) || (z1 < plane && plane < z0) {
                    best = best.min(a + (b - a) * (plane - z0) / (z1 - z0));
                }
            }
        }
    }
    best.is_finite().then(|| mm(best - edge))
}
fn add_file(
    zip: &mut ZipWriter<Cursor<Vec<u8>>>,
    name: &str,
    bytes: &[u8],
    cancel: &AtomicBool,
) -> R<()> {
    zip.start_file(
        name,
        FileOptions::default()
            .compression_method(CompressionMethod::Deflated)
            .compression_level(Some(3)),
    )?;
    for chunk in bytes.chunks(256 * 1024) {
        check_running(cancel)?;
        zip.write_all(chunk)?;
    }
    Ok(())
}
pub fn encode(s: &Setup<'_>, cancel: &AtomicBool) -> R<Archive> {
    check_running(cancel)?;
    if !(3..=4).contains(&s.bodies.len()) || s.bodies[0].axis.is_some() {
        return Err("原生包需要一个固定底座和两爪或三爪。".into());
    }
    let label = s.label.trim();
    if label.is_empty()
        || label.chars().count() > 64
        || label
            .chars()
            .any(|c| c.is_control() || c == '\u{fffe}' || c == '\u{ffff}')
    {
        return Err("请使用 1 至 64 个字符的方案名称。".into());
    }
    if s.size.iter().any(|v| !v.is_finite() || *v <= 0.)
        || s.bottom.iter().any(|v| !v.is_finite() || v.abs() > 600.)
    {
        return Err("毛坯尺寸或位置无效。".into());
    }
    let png = s.thumbnail;
    if png.len() < 24 || !png.starts_with(b"\x89PNG\r\n\x1a\n") || &png[12..16] != b"IHDR" {
        return Err("无法生成夹具缩略图。".into());
    }
    let width = u32::from_be_bytes(png[16..20].try_into()?);
    let height = u32::from_be_bytes(png[20..24].try_into()?);
    let mut models = String::new();
    let mut layers = Vec::new();
    let mut jaws = Vec::new();
    let mut side_gaps = Vec::new();
    let mut collision_jaws = Vec::new();
    let mut files = Vec::new();
    let mut triangles = 0;
    let mut center = [0.; 3];
    let mut jaw_top = f64::NEG_INFINITY;
    for (i, b) in s.bodies.iter().enumerate() {
        check_running(cancel)?;
        let (n, anchor) = header(&b.stl)?;
        triangles += n;
        if triangles > 1_250_000 {
            return Err("装配网格过大，请先简化元件。".into());
        }
        if i == 0 {
            center = anchor;
        }
        let offset: Point = std::array::from_fn(|k| mm(anchor[k] - center[k]));
        let role = if i == 0 {
            "base".to_string()
        } else {
            format!("jaw_{i}")
        };
        let hash = sha(&b.stl);
        let mut layer = json!({
            "id":role,"role":if i==0 {"static".to_string()} else {format!("jaw{i}")},
            "name":format!("{role}.stl"),"asset":hash,"sourceExt":"stl",
            "parentId":if i==0 {"table"} else {"base"},"visible":true,
            "preserveOrigin":false,"translation":offset,"rotation":[0,0,0],
            "previewOffset":offset, "previewRotation":[1,0,0, 0,1,0, 0,0,1]
        });
        if i > 0 {
            let a = b.axis.ok_or("卡爪方向缺失。")?;
            let len = a[0].hypot(a[1]);
            if !len.is_finite()
                || !a[2].is_finite()
                || (len - 1.).abs() > 0.0001
                || a[2].abs() > 0.0001
            {
                return Err("该版本原生包仅支持平行于台面的开合方向。".into());
            }
            jaw_top = jaw_top.max(anchor[2]);
            side_gaps.push(side_gap(b, unit_axis(a), s));
            layer["previewAxis"] = json!(unit_axis(a).map(mm));
            layer["previewGap"] = json!(0);
            jaws.push(format!("{role}.stl"));
            collision_jaws.push(format!("{role}_collision.stl"));
        }
        layers.push(layer);
        // Keep both explicit. Never silently simplify the collision envelope or add the stock.
        for (kind, suffix) in [("visual", ""), ("collision", "_collision")] {
            let file = format!("models/{role}{suffix}.stl");
            models.push_str(&format!(
                "    <model role=\"{role}\" kind=\"{kind}\" path=\"{file}\" triangles=\"{n}\" sha256=\"{hash}\"/>\n"));
            files.push((file, &b.stl));
        }
    }
    let a = unit_axis(s.bodies[1].axis.ok_or("卡爪方向缺失。")?);
    let angle = mm(a[1].atan2(a[0]).to_degrees().rem_euclid(360.)) % 360.;
    let refpos: Point = std::array::from_fn(|k| mm(s.bottom[k] - center[k]));
    let [x, y, z] = s.bottom.map(mm);
    let span = if s.round {
        s.size[0]
    } else {
        s.size[0] * a[0].abs() + s.size[1] * a[1].abs()
    };
    // Hub resolves baseTop-relative coordinates first, absolute coordinates
    // second, then uses the signed distance from the highest moving mesh.
    let clamp_offset = mm(s.bottom[2] - jaw_top);
    // Face picks belong to the local inspection only, even on older plans.
    if !span.is_finite() || span <= 0. {
        return Err("参考毛坯跨度无效。".into());
    }
    let machine = u8::from(s.xm);
    let model = if s.xm { "XM-100" } else { "WM-100" };
    let config = json!({
        "version":1,"schemaVersion":2,"machineType":machine,
        "fixtureType":if jaws.len()==3 {1} else {0},
        "stockShape":i32::from(s.round),"stockConstraint":i32::from(s.round),
        "previewDatum":"baseTop","center":[0,0,0],"translation":[0,0,0],
        "clampZOffset":clamp_offset,"keepCalibrationSphere":true,
        "stockPlacementAuto":false,"stockCenterX":x,"stockCenterY":y,
        "stockBottomZ":z,"stockHeight":s.size[2],"stockRefCenterX":refpos[0],
        "stockRefCenterY":refpos[1],"stockRefBottomZ":refpos[2],
        "jawAxisAngleDeg":angle,"jawBaseStockSize":mm(span),
        "jawClampForm":i32::from(s.v_angle.is_some()),"jawVAngleDeg":s.v_angle.unwrap_or_default(),
        "jawFollowGain":s.v_angle.map(|a| 1. / (a.to_radians()*0.5).sin()).unwrap_or(1.),
        "collisionSimplifyVersion":5,"collisionBaseSimplifyLevel":0,"collisionJawSimplifyLevel":0,
        "baseFile":"base.stl","railFiles":[],"jawFiles":jaws,
        "collisionBaseFile":"base_collision.stl","collisionRailFiles":[],
        "collisionJawFiles":collision_jaws,"layers":layers
    });
    let preview_hash = sha(png);
    let identity = sha(serde_json::to_string(&json!([
        s.plan_id,
        label,
        s.size,
        s.plugin,
        s.version,
        config,
        preview_hash
    ]))?
    .as_bytes());
    let uid = uid(&identity);
    // Different revisions must be distinguishable even in a name-keyed host library.
    let name = format!(
        "{}{} · {}",
        if s.xm { "XM-100 · " } else { "" },
        label,
        &identity[..8]
    );
    let mut config = config;
    config["name"] = json!(name);
    let cfg = serde_json::to_vec_pretty(&config)?;
    let xml = format!(
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n\
        <fixture formatVersion=\"1\" schemaVersion=\"2\" fixtureUid=\"{uid}\" displayName=\"{}\" machineType=\"{machine}\" pluginId=\"{}\" pluginVersion=\"{}\" description=\"{model} · 离线仿真\">\n  \
        <config path=\"config/fixture.json\" sha256=\"{}\" mime=\"application/json\"/>\n  \
        <preview path=\"preview.png\" sha256=\"{preview_hash}\" mime=\"image/png\" width=\"{width}\" height=\"{height}\"/>\n  \
        <models>\n{models}  </models>\n</fixture>\n",
        xml(&name), xml(s.plugin), xml(s.version), sha(&cfg)
    );
    let mut zip = ZipWriter::new(Cursor::new(Vec::new()));
    add_file(&mut zip, "fixture.xml", xml.as_bytes(), cancel)?;
    add_file(&mut zip, "preview.png", png, cancel)?;
    add_file(&mut zip, "config/fixture.json", &cfg, cancel)?;
    for (path, data) in files {
        add_file(&mut zip, &path, data, cancel)?;
    }
    let bytes = zip.finish()?.into_inner();
    if bytes.len() > 256 * 1024 * 1024 {
        return Err("夹具包超过 Hub 的大小限制。".into());
    }
    Ok(Archive {
        bytes,
        uid,
        name,
        triangles,
        config,
        side_gaps,
    })
}
