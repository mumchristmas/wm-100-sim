use super::*;
use crate::{mount, session::Session};

fn header() -> Vec<u8> {
    let mut data = vec![0; 84];
    data[..7].copy_from_slice(b"WM100FX");
    data
}
fn sim([x, y, z]: V) -> V {
    [y - 79.5, -x - 90.5, z - 197.09]
}
fn append(data: &mut Vec<u8>, solid: &Solid, transform: Option<&Pose>) -> ResultX<()> {
    append_mapped(data, solid, transform, false)
}
fn append_mapped(
    data: &mut Vec<u8>,
    solid: &Solid,
    transform: Option<&Pose>,
    local: bool,
) -> ResultX<()> {
    let points: Vec<V> = solid
        .points
        .iter()
        .map(|&p| {
            let q = if let Some(t) = transform {
                add(apply(t.r, p), t.t)
            } else {
                p
            };
            if local {
                q
            } else {
                sim(q)
            }
        })
        .collect();
    for &f in &solid.faces {
        let [a, b, c] = f.map(|id| points[id]);
        let n = cross(sub(b, a), sub(c, a));
        let length = dot(n, n).sqrt();
        if !length.is_finite() || length < 1e-10 {
            continue;
        }
        for v in [n.map(|k| k / length), a, b, c] {
            for x in v {
                data.extend(x.to_le_bytes())
            }
        }
        data.extend([0, 0]);
    }
    let size = (data.len() - 84) / 50;
    data[80..84].copy_from_slice(&(size as u32).to_le_bytes());
    mount::stl_count(data)?;
    Ok(())
}
impl Viewer {
    pub fn prepare(&self, payload: &str, session: &Session) -> ResultX<String> {
        ensure(
            session.active && session.status.backup,
            "请先完成原厂夹具备份",
        )?;
        ensure(payload.len() < 131072, "定位参数过长")?;
        let v: Value = serde_json::from_str(payload)?;
        motion::validate(&v["config"])?;
        ensure(v["confirmed"] == true, "请确认隔离机床后应用到仿真")?;
        let group = model(&v)?;
        ensure(layers::populated(group, &v["config"]), "请先添加夹具。")?;
        if group >= 5 {
            ensure(
                v["config"]["blank"].is_object() && v["config"]["blank"]["included"] != false,
                "请先装入毛坯。",
            )?;
            ensure(
                v["config"]["blank"]["support"] == v["support"]
                    && v["config"]["blank"]["mode"] == v["stock"]["mode"],
                "请重新确认当前装配。",
            )?;
        }
        let selected = self.selected(group, &v)?;
        let extra = selected.as_ref();
        ensure(selected.closed, "组合中存在开放网格，请更换为封闭实体。")?;
        let pose = Pose::new(group, &v["config"], extra)?;
        seat::check(group, &v["config"], &selected, &pose)?;
        let xy = mount::stock(v.get("stock"), pose.offset)?;
        ensure(
            pose.lo[2].abs() <= 0.001,
            "底面未对齐转盘，请先使用「落到台面」。",
        )?;
        ensure(
            (0..3).all(|i| pose.lo[i].abs() < 600. && pose.hi[i].abs() < 600.),
            "模型尺寸或偏移过大",
        )?;
        ensure(
            !interference::check(group, &pose, extra),
            "夹具与固定球规相交，已取消应用。",
        )?;
        let mut base = header();
        let mut gauge = header();
        append(&mut base, &scene().solids[0], None)?;
        append(&mut gauge, &scene().solids[1], None)?;
        let n = base.len();
        let mut on_table = false;
        for s in scene()
            .solids
            .iter()
            .chain(extra)
            .filter(|s| s.group == group)
        {
            on_table |= s.points.iter().any(|&p| {
                let [x, y, z] = add(apply(pose.r, p), pose.t);
                z.abs() <= 0.001 && x * x + y * y <= 78. * 78.
            });
            append(&mut base, s, Some(&pose))?;
        }
        // A broad flat face may cover the table without any of its vertices lying on the disk.
        if !on_table {
            for t in base[n..].chunks_exact(50) {
                let pts: [[f32; 2]; 3] = std::array::from_fn(|i| {
                    let k = 12 + 12 * i;
                    [
                        f32::from_le_bytes(t[k..k + 4].try_into().unwrap()) + 79.5,
                        f32::from_le_bytes(t[k + 4..k + 8].try_into().unwrap()) + 90.5,
                    ]
                });
                if !(0..3).all(|i| {
                    let k = 20 + 12 * i;
                    (f32::from_le_bytes(t[k..k + 4].try_into().unwrap()) + 197.09).abs() <= 0.0011
                }) {
                    continue;
                }
                let mut pos = true;
                let mut neg = true;
                for i in 0..3 {
                    let [x, y] = pts[i];
                    let [u, v] = pts[(i + 1) % 3];
                    let cross = x * v - y * u;
                    pos &= cross >= 0.;
                    neg &= cross <= 0.;
                    let (dx, dy) = (u - x, v - y);
                    let r = (-(x * dx + y * dy) / (dx * dx + dy * dy).max(1e-12)).clamp(0., 1.);
                    if (x + r * dx).powi(2) + (y + r * dy).powi(2) <= 78. * 78. {
                        on_table = true;
                    }
                }
                if pos || neg {
                    on_table = true;
                }
                if on_table {
                    break;
                }
            }
        }
        ensure(
            base.len() > n && on_table,
            "夹具底部在转盘外，请先水平归中。",
        )?;
        let height = number(&v["support"], 150.)? as f32;
        ensure(height >= 0., "请核对毛坯底面距转盘的高度。")?;
        let id = mount::bundle(&base, &gauge, height, xy)?;
        let dir = mount::library()?;
        let info = json!({"planKey":v["planKey"],"planSignature":v["planSignature"],"asset":v["key"],"model":v["model"],"config":v["config"],"support_mm":height,
            "stock":v["stock"],"delta_g54_mm":xy,"sim_g54_xy_mm":[mount::WCS[0]+xy[0],mount::WCS[1]+xy[1]],
            "sim_transform":"[y-79.5,-x-90.5,z-197.09]","R":pose.r,"translation":pose.t,"id":id});
        let file = dir.join(format!("WM100FX_{id}.json"));
        let old = if file.try_exists()? {
            Some(store::hash(&file)?)
        } else {
            None
        };
        let data = serde_json::to_vec_pretty(&info)?;
        store::replace_file(
            &file,
            &dir.join("assembly.tmp"),
            &data,
            &store::sha(&data),
            old.as_deref(),
        )?;
        Ok(id)
    }
}

// Export in the table frame. Never export exploded display offsets.
impl Viewer {
    pub(super) fn package(&self, v: &Value) -> ResultX<Value> {
        motion::validate(&v["config"])?;
        use std::io::{Cursor, Write};
        let g = model(v)?;
        let parts = self.selected(g, v)?;
        let pose = Pose::new(g, &v["config"], &parts)?;
        seat::check(g, &v["config"], &parts, &pose)?;
        let mut combined = header();
        let mut zip = zip::ZipWriter::new(Cursor::new(Vec::new()));
        let mut put = |name: &str, bytes: &[u8]| -> ResultX<()> {
            zip.start_file(
                format!("WM100FX_{name}"),
                zip::write::FileOptions::default()
                    .compression_method(zip::CompressionMethod::Deflated),
            )?;
            zip.write_all(bytes)?;
            Ok(())
        };
        let mut n = 0;
        for s in scene()
            .solids
            .iter()
            .chain(parts.iter())
            .filter(|s| s.group == 0 || s.group == 1 || s.group == g)
        {
            if s.faces.is_empty() {
                continue;
            }
            let mut buf = header();
            let tr = if s.group == g { Some(&pose) } else { None };
            append_mapped(&mut buf, s, tr, true)?;
            combined.extend_from_slice(&buf[84..]);
            let name = match n {
                0 => "C_Table".to_owned(),
                1 => "Gauge".to_owned(),
                _ => format!("part_{:02}", n - 1),
            };
            put(&format!("{name}.stl"), &buf)?;
            n += 1;
        }
        let count = ((combined.len() - 84) / 50) as u32;
        combined[80..84].copy_from_slice(&count.to_le_bytes());
        put("assembly.stl", &combined)?;
        let b = &v["config"]["blank"];
        if b.is_object() && b["included"] != false && layers::populated(g, &v["config"]) {
            let mut buf = header();
            append_mapped(&mut buf, &blank_geometry(b, &pose)?, None, true)?;
            put("stock.stl", &buf)?;
        }
        let mut exported = std::collections::HashSet::new();
        for layer in layers::items(&v["config"]) {
            let key = layer["key"].as_str().ok_or("元件编号缺失")?;
            if exported.insert(key) {
                let (ext, raw) = importer::original(key)?;
                put(&format!("{key}.{ext}"), &raw)?;
            }
        }
        let record = json!({"layers":layers::placements(&parts.parts,&pose),"units":"mm","frame":"C table","model":v["model"],"key":v["key"],"config":v["config"],"rotation":pose.r,"translation":pose.t});
        put("assembly.json", &serde_json::to_vec_pretty(&record)?)?;
        macro_rules! source {
            ($name:literal) => {
                put(
                    concat!($name, ".step"),
                    include_bytes!(concat!(env!("WM100FX_CAD"), "/WM100FX_", $name, ".step")),
                )?
            };
        }
        source!("C_Table");
        source!("Gauge");
        if (5..=11).contains(&g) {
            source!("vise");
            let step = fixture_step(g, &v["config"], &pose)?;
            put("fixture.step", step.as_bytes())?;
        }
        match g {
            2 => source!("H35_Vise_30"),
            3 => source!("Thin_Vise_30"),
            4 => {
                let (ext, raw) = importer::original(v["key"].as_str().ok_or("文件编号错误")?)?;
                put(&format!("source.{ext}"), &raw)?
            }
            5 => source!("flat_small"),
            6 | 9 => source!("flat_large"),
            7 => {
                source!("round");
                source!("insert")
            }
            8 => source!("round"),
            10 => source!("h35"),
            _ => (),
        }
        let buf = zip.finish()?.into_inner();
        let dir = platform::local_data()?.join("WM100FX-Placement/Exports");
        std::fs::create_dir_all(&dir)?;
        store::tree(&dir)?;
        let digest = store::sha(&buf);
        let path = dir.join(format!("WM100FX_{}.zip", &digest[..16]));
        if path.try_exists()? {
            ensure(store::hash(&path)? == digest, "导出文件冲突")?
        } else {
            store::replace_file(
                &path,
                &dir.join(format!("export-{}.tmp", std::process::id())),
                &buf,
                &digest,
                None,
            )?
        }
        Ok(json!({"path":path}))
    }
}

// OCCT writes the assembly graph at build time. Only occurrence placements
// change. All analytic surfaces and each part's handedness are retained.
fn fixture_step(g: usize, c: &Value, p: &Pose) -> ResultX<String> {
    macro_rules! master {
        ($name:literal) => {
            include_str!(concat!(env!("WM100FX_CAD"), "/WM100FX_", $name, ".tpl"))
        };
    }
    let text = match g {
        5 => master!("small"),
        6 | 9 => master!("large"),
        7 => master!("small_v"),
        8 => master!("big_v"),
        10 => master!("h35"),
        11 => master!("vise"),
        _ => return Err("未知组合".into()),
    };
    let (_, t) = stack::travel(g, c)?;
    let triplet = |a: V| format!("({:.9},{:.9},{:.9})", a[0], a[1], a[2]);
    let tr = |y: f32| triplet(add(apply(p.r, [0., y, 0.]), p.t));
    let result = text
        .replace("@B@", &tr(0.))
        .replace("@R@", &tr(t))
        .replace("@L@", &tr(-t))
        .replace("@X@", &triplet(apply(p.r, [1., 0., 0.])))
        .replace("@Z@", &triplet(apply(p.r, [0., 0., 1.])));
    Ok(result)
}
