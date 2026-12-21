//! Immutable STEP masters. One travel per side is shared by a slide, its jaw and any insert.
use super::*;
pub(super) const KIT: [&str; 8] = [
    "small", "large", "small_v", "big_v", "upper", "case35", "vise", "table",
];
pub(super) fn group(s: &str) -> Option<usize> {
    KIT.iter().position(|k| *k == s).map(|n| n + 5)
}
pub(super) fn spec(g: usize) -> Value {
    let (label, lo, hi, span, level) = match g {
        5 => ("小方钳口", 8., 50., 30., 21.),
        6 => ("大方钳口", 47., 110., 60., 21.),
        7 => ("小圆 V 口", 20.19, 48.84, 30., 21.),
        8 => ("大圆 V 口", 40.41, 93.34, 60., 21.),
        9 => ("大方上台阶", 52.6, 110., 60., 33.),
        10 => ("H35 窄端台阶", 13.6, 49.9, 30., 56.),
        11 => ("虎钳底座", 0., 0., 0., 21.),
        _ => ("裸 C 转盘", 0., 0., 0., 0.),
    };
    json!({"id":KIT[g-5],"title":label,"min":lo,"max":hi,"span":span,"z":level,"round":matches!(g,7|8)})
}
pub(super) fn travel(g: usize, v: &Value) -> ResultX<(f32, f32)> {
    if g >= 11 {
        return Ok((0., 0.));
    }
    let s = spec(g);
    let b = &v["blank"];
    let mut x = s["span"].as_f64().unwrap();
    if !b.is_null() {
        let round = matches!(g, 7 | 8);
        ensure(
            b["round"].as_bool() == Some(round),
            "请选择与钳口相符的毛坯形状。",
        )?;
        x = number(&b["w"], 150.)?;
        let y = number(&b["d"], 190.)?;
        let z = number(&b["h"], 120.)?;
        ensure(x > 0. && y > 0. && z > 0., "请输入正的毛坯尺寸。")?;
        if !round && v["normal"] == "+Z" {
            let (si, co) = number(&v["rotation"], 36000.)?.to_radians().sin_cos();
            x = (x * co.abs() + y * si.abs()).max(0.);
        }
    }
    let (min, max) = (s["min"].as_f64().unwrap(), s["max"].as_f64().unwrap());
    if x < min - 1e-6 || x > max + 1e-6 {
        return Err(format!(
            "{}的{}应为 {min}–{max} mm。",
            s["title"].as_str().unwrap(),
            if matches!(g, 7 | 8) {
                "直径"
            } else {
                "夹持跨度"
            }
        )
        .into());
    }
    let t = match g {
        5 => x / 2. - 4.,
        6 => x / 2. - 23.5,
        9 => x / 2. - 26.3,
        10 => x / 2. - 6.8,
        _ => {
            let (sn, cs) = 40_f64.to_radians().sin_cos();
            let step = (x / 2. - 1.2 * cs - 30. * sn + if g == 7 { 15. } else { 0. }) / cs;
            let (lo, hi) = if g == 7 {
                (1.929, 15.698)
            } else {
                (4.057, 29.999)
            };
            ensure(
                (lo..=hi).contains(&(x * sn / 2.)) && (g != 7 || step >= 6.382),
                "圆坯超出 V 形夹持面",
            )?;
            step
        }
    };
    ensure(t >= -1e-6, "钳口无法闭合到该尺寸")?;
    Ok((x as f32, t.max(0.) as f32))
}
pub(super) fn build(g: usize, v: &Value, explode: bool) -> ResultX<Vec<Solid>> {
    let (_, t) = travel(g, v)?;
    let mut out = vec![];
    if g == 12 {
        out.push(Solid {
            tint: vec![],
            group: g,
            material: 0,
            points: vec![[0., 0., -21.]],
            faces: vec![],
        });
        return Ok(out);
    }
    let mut add = |s: &Solid, sign: f32, dist: f32, jaw: bool| {
        let lift = if explode {
            if jaw {
                49.
            } else {
                17.
            }
        } else {
            0.
        };
        let points = s
            .points
            .iter()
            .map(|p| [sign * p[0], sign * p[1] + dist, p[2] + lift])
            .collect();
        out.push(Solid {
            tint: vec![],
            group: g,
            material: s.material,
            points,
            faces: s.faces.clone(),
        });
    };
    for (i, s) in scene().solids.iter().filter(|s| s.group == 20).enumerate() {
        add(
            s,
            1.,
            match i {
                2 => t,
                3 => -t,
                _ => 0.,
            },
            false,
        )
    }
    let ids: &[usize] = match g {
        5 => &[21],
        6 | 9 => &[22],
        7 => &[23, 24],
        8 => &[23],
        10 => &[25],
        _ => &[],
    };
    for sign in [1., -1.] {
        for id in ids {
            let s = scene()
                .solids
                .iter()
                .find(|s| s.group == *id)
                .ok_or("未找到钳口母件")?;
            add(s, sign, sign * t, true);
        }
    }
    Ok(out)
}
pub(super) fn cards() -> ResultX<Value> {
    static CARDS: OnceLock<Value> = OnceLock::new();
    if let Some(x) = CARDS.get() {
        return Ok(x.clone());
    }
    let mut result = vec![];
    let v = json!({"normal":"+Z","rotation":0,"datum":[0,0,-21],"dx":0,"dy":0,"dz":0,"gauge":true});
    for g in 5..=12 {
        let extra = build(g, &v, false)?;
        let pose = Pose::new(g, &v, &extra)?;
        let mut spec = spec(g);
        let cam = Camera::new(
            &json!({"width":310,"height":186,"pitch":34,"yaw":121,"zoom":1.09}),
            &pose,
            false,
        );
        spec["image"] = json!(draw(g, &pose, &cam, false, &extra, None)?);
        result.push(spec);
    }
    let v = json!({"cards":result});
    let _ = CARDS.set(v.clone());
    Ok(v)
}
