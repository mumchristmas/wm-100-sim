//! Only the two fixture mesh sets, simulation G54 XY and stock height may change.
//! The protected process never accepts a destination, script, INI or library path.
use crate::{platform::*, store::*};
use serde_json::{json, Value};
use std::{collections::BTreeMap, path::PathBuf};
pub type Set = BTreeMap<String, Vec<u8>>;
const DIRS: [&str; 2] = ["CNCSim_fixture", "collision_model"];
const FILES: [&str; 10] = [
    "base",
    "calibration_sphere",
    "cube_big_l",
    "cube_big_r",
    "cube_small_l",
    "cube_small_r",
    "cylinder_big_l",
    "cylinder_big_r",
    "cylinder_small_l",
    "cylinder_small_r",
];
pub fn library() -> ResultX<PathBuf> {
    let p = local_data()?.join("WM100FX-Placement/Library");
    std::fs::create_dir_all(&p)?;
    tree(&p)?;
    Ok(p)
}
pub fn good_id(id: &str) -> bool {
    id.len() == 64 && id.bytes().all(|x| x.is_ascii_hexdigit())
}
pub fn keep(name: &str, b: &[u8]) -> ResultX<()> {
    let root = library()?;
    let file = root.join(name);
    if file.try_exists()? {
        ensure(
            hash(&file)? == sha(b),
            "夹具库已有同名文件，校验不一致，已停止。",
        )
    } else {
        replace_file(
            &file,
            &root.join(format!("stage-{}.tmp", std::process::id())),
            b,
            &sha(b),
            None,
        )
    }
}
// All constants are tied to the verified 1.3.1 WaterCooling Config3D.ini.
// The host uses the C pivot for X and the A pivot for Y at A=C=0.
pub const WCS: [f64; 2] = [-67.848, -108.329];
pub const RESIDUAL: [f64; 2] = [
    WCS[0] - (-67.852169) + (-79.4314) + 79.5,
    WCS[1] - (-108.081160) + (-90.4035) + 90.5,
];
pub fn fixture_delta(dx: f32, dy: f32) -> [f64; 2] {
    delta_in(dx, dy, RESIDUAL)
}
pub fn delta_in(dx: f32, dy: f32, r: [f64; 2]) -> [f64; 2] {
    // Local table motion maps to (+dy, -dx) in the simulation frame.
    [dy as f64 - r[0], -(dx as f64) - r[1]].map(|mm| (mm * 1000.).round() / 1000.)
}
fn bounds(mm: [f64; 2]) -> ResultX<()> {
    bounds_in(mm, RESIDUAL, false)
}
fn bounds_in(mm: [f64; 2], r: [f64; 2], xm: bool) -> ResultX<()> {
    let [x, y] = mm;
    let radius = if xm { 75.5 } else { 78. };
    let min_y = if xm { -194. } else { -191. };
    ensure(
        (x + r[0]).hypot(y + r[1]) <= radius
            && (-147.0..=9.).contains(&(WCS[0] + x))
            && (min_y..=9.).contains(&(WCS[1] + y)),
        "毛坯中心超出台面或仿真坐标范围。",
    )
}
pub fn stock(v: Option<&Value>, offset: [f32; 3]) -> ResultX<[f64; 2]> {
    stock_in(v, offset, RESIDUAL, false)
}
pub fn stock_in(v: Option<&Value>, offset: [f32; 3], r: [f64; 2], xm: bool) -> ResultX<[f64; 2]> {
    let Some(s) = v else {
        return Ok([0.; 2]);
    }; // 1.7 input
    let xy = match s["mode"].as_str() {
        Some("center") => [0.; 2],
        Some("fixture") => delta_in(offset[0], offset[1], r),
        Some("manual") => {
            let mm = |k: &str| {
                s[k].as_f64()
                    .filter(|a| {
                        a.is_finite()
                            && a.abs() <= 80.
                            && (a * 1000. - (a * 1000.).round()).abs() < 0.000001
                    })
                    .ok_or("请输入有效的毛坯偏移量，最多三位小数。")
            };
            [mm("x")?, mm("y")?]
        }
        _ => return Err("请选择毛坯位置".into()),
    };
    bounds_in(xy, r, xm)?;
    Ok(xy)
}
pub fn bundle(base: &[u8], gauge: &[u8], height: f32, xy: [f64; 2]) -> ResultX<String> {
    bounds(xy)?;
    let mut b = b"WM100FX2".to_vec();
    b.extend(height.to_le_bytes());
    b.extend((base.len() as u32).to_le_bytes());
    for mm in xy {
        b.extend(((mm * 1000.).round() as i32).to_le_bytes());
    }
    b.extend(base);
    b.extend(gauge);
    let id = sha(&b);
    keep(&format!("WM100FX_{id}.wmf"), &b)?;
    Ok(id)
}
pub fn stl_count(b: &[u8]) -> ResultX<usize> {
    ensure(b.len() >= 84, "STL 文件不完整")?;
    let n = u32::from_le_bytes(b[80..84].try_into()?) as usize;
    ensure(
        n > 0 && n <= 1_250_000 && b.len() == 84 + 50 * n,
        "网格为空、过大或不完整",
    )?;
    Ok(n)
}
fn validate(b: &[u8]) -> ResultX<()> {
    stl_count(b)?;
    for t in b[84..].chunks_exact(50) {
        for f in t[..48].chunks_exact(4) {
            let v = f32::from_le_bytes(f.try_into()?);
            ensure(v.is_finite() && v.abs() <= 1500., "模型超出仿真范围")?;
        }
    }
    Ok(())
}
fn path(dir: &str, stem: &str) -> String {
    format!("{dir}/{stem}.stl")
}
fn jaw_slot() -> Vec<u8> {
    // Hub 1.3.1 rejects facet-free STL. A closed 1 mm solid stays inside the
    // table for both moving slots. Verified by B-rep for ±68 mm of travel.
    let mut b = vec![0; 84];
    b[..7].copy_from_slice(b"WM100FX");
    b[80..].copy_from_slice(&12u32.to_le_bytes());
    let center = [-79.5f32, -95.5, -208.09]; // disk frame (5,0,-11)
    for axis in 0..3 {
        for sign in [-1f32, 1.] {
            let u = (axis + 1) % 3;
            let v = (axis + 2) % 3;
            let mut normal = [0f32; 3];
            normal[axis] = sign;
            for vert in [0, 1, 2, 0, 2, 3].chunks_exact(3) {
                for value in normal {
                    b.extend(value.to_le_bytes());
                }
                for i in vert {
                    let mut p = center;
                    p[axis] += sign * 0.5;
                    p[u] += [-0.5, 0.5, 0.5, -0.5][*i];
                    p[v] += sign * [-0.5, -0.5, 0.5, 0.5][*i];
                    for value in p {
                        b.extend(value.to_le_bytes());
                    }
                }
                b.extend([0, 0]);
            }
        }
    }
    b
}
fn assembly(id: &str) -> ResultX<(Vec<u8>, usize, f32, [f64; 2])> {
    ensure(good_id(id), "夹具编号无效")?;
    let b = read(&library()?.join(format!("WM100FX_{id}.wmf")))?;
    ensure(
        sha(&b) == id && b.len() > 24 && (&b[..8] == b"WM100FX1" || &b[..8] == b"WM100FX2"),
        "装配包已变动，未应用",
    )?;
    let height = f32::from_le_bytes(b[8..12].try_into()?);
    ensure(
        (0.0..=150.0).contains(&height),
        "毛坯底面高度应为 0 至 150 mm",
    )?;
    let (offset, xy) = if &b[..8] == b"WM100FX1" {
        (16, [0.; 2])
    } else {
        (
            24,
            [
                i32::from_le_bytes(b[16..20].try_into()?) as f64 / 1000.,
                i32::from_le_bytes(b[20..24].try_into()?) as f64 / 1000.,
            ],
        )
    };
    bounds(xy)?;
    Ok((b, offset, height, xy))
}
pub fn label(id: &str) -> ResultX<String> {
    let (_, _, z, [x, y]) = assembly(id)?;
    Ok(format!(
        "毛坯与仿真 G54 偏移 X {x:+.3}，Y {y:+.3} mm，承托 {z:.3} mm"
    ))
}
// Pre-seating bundles are content addressed. Correct only the known built-in
// mesh at read time so old IDs, G54, the user's parts and backups stay valid.
fn mounted_gauge(input: &[u8]) -> Vec<u8> {
    let mut data = input.to_vec();
    if sha(input) == "ff931b3f2c65c125fb3cbca63e96c8afef8dbd5c6a162ad1b9bb3a7dd923d584" {
        // Table (-0.200, 0, -0.934) maps to simulator (0, +0.200, -0.934).
        for triangle in data[84..].chunks_exact_mut(50) {
            for vertex in triangle[12..48].chunks_exact_mut(12) {
                for (axis, delta) in [(4, 0.200_f64), (8, -0.934_f64)] {
                    let component = &mut vertex[axis..axis + 4];
                    let old = f32::from_le_bytes(component[..].try_into().unwrap());
                    component.copy_from_slice(&((old as f64 + delta) as f32).to_le_bytes());
                }
            }
        }
    }
    data
}

pub fn materialize(id: &str, orig: &std::path::Path) -> ResultX<Set> {
    let (b, offset, height, xy) = assembly(id)?;
    let end = offset + u32::from_le_bytes(b[12..16].try_into()?) as usize;
    ensure(end < b.len(), "装配包长度无效")?;
    let base = &b[offset..end];
    let gauge = &b[end..];
    validate(base)?;
    validate(gauge)?;
    let gauge = mounted_gauge(gauge);
    let mut out = Set::new();
    for dir in DIRS {
        for stem in FILES {
            let data = match stem {
                "base" => base.to_vec(),
                "calibration_sphere" => gauge.to_vec(),
                _ => jaw_slot(),
            };
            out.insert(path(dir, stem), data);
        }
    }
    if (height - 20.99).abs() > 0.00001 || xy != [0.; 2] {
        let key = "config/Config3D.ini";
        let mut cfg = read(&orig.join(key))?;
        ensure(sha(&cfg) == factory_hash(key), "基准备份不符")?;
        // Always derive absolute values from the factory snapshot. No delta accumulation.
        let mut edit = |before: &str, after: String| -> ResultX<()> {
            let mut found = cfg
                .windows(before.len())
                .enumerate()
                .filter(|(_, slice)| *slice == before.as_bytes());
            let i = found.next().ok_or("出厂装夹参数缺失")?.0;
            ensure(found.next().is_none(), "装夹参数重复")?;
            cfg.splice(i..i + before.len(), after.bytes());
            Ok(())
        };
        if (height - 20.99).abs() > 0.00001 {
            edit(
                "ClampAxisZ = -176.100000",
                format!(
                    "ClampAxisZ = {:.6}",
                    (height as f64 * 1000.).round() / 1000. - 197.09
                ),
            )?;
        }
        for (index, axis) in ["X", "Y"].iter().enumerate() {
            if xy[index] != 0. {
                let name = format!("G54StockMidPoint{axis}");
                edit(
                    &format!("{name} = {:.8}", WCS[index]),
                    format!("{name} = {:.8}", WCS[index] + xy[index]),
                )?;
            }
        }
        out.insert(key.into(), cfg);
    }
    Ok(out)
}
pub fn fingerprint(files: &Set) -> Value {
    Value::Object(
        files
            .iter()
            .map(|(k, b)| (k.clone(), json!(sha(b))))
            .collect(),
    )
}
pub fn journal(id: &str, pins: &Value) -> Vec<u8> {
    serde_json::to_vec(&json!({"format":"WM100FX_STEP_V1","id":id,"files":pins})).unwrap()
}
pub fn parse(raw: &[u8]) -> ResultX<Value> {
    let m: Value = serde_json::from_slice(raw)?;
    ensure(
        m["format"] == "WM100FX_STEP_V1" && good_id(m["id"].as_str().unwrap_or("")),
        "记录无法验证",
    )?;
    let map = m["files"].as_object().ok_or("缺少记录")?;
    let mut allowed: Vec<_> = DIRS
        .iter()
        .flat_map(|d| FILES.iter().map(move |f| path(d, f)))
        .collect();
    for k in &allowed {
        ensure(map.contains_key(k), "记录不完整")?;
    }
    allowed.push("config/Config3D.ini".into());
    ensure(
        map.iter()
            .all(|(k, s)| allowed.contains(k) && good_id(s.as_str().unwrap_or(""))),
        "记录含有范围外文件",
    )?;
    Ok(m["files"].clone())
}
pub fn check_session(site: &Site, id: &str) -> ResultX<()> {
    let bytes = read(&site.protected.record())?;
    let pins = parse(&bytes)?;
    ensure(
        journal(id, &pins) == bytes
            && inspect_specific(&site.deck, &pins)? == pins.as_object().unwrap().len(),
        "装配核对失败",
    )?;
    Ok(())
}
