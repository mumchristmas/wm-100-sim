//! Recover independent closed components before doing any movement. The conversion
//! worker can weld touching vertices. Never move vertices shared with a stationary part.
use super::*;
use std::collections::HashMap;
#[derive(Default)]
pub(super) struct Partition {
    pub body: Vec<usize>,
    pub ranges: Vec<std::ops::Range<usize>>,
    pub prompt: Value,
    pub tag: String,
}
fn root(set: &mut [usize], mut i: usize) -> usize {
    while set[i] != i {
        set[i] = set[set[i]];
        i = set[i]
    }
    i
}
fn edges([a, b, c]: [usize; 3]) -> [(usize, usize); 3] {
    [(a, b), (b, c), (c, a)]
}
fn block(reason: &str, count: usize) -> Partition {
    Partition {
        prompt: json!({"count":count,"reason":reason}),
        ..Partition::default()
    }
}
fn mul(v: V, k: f32) -> V {
    v.map(|x| x * k)
}
pub(super) fn partition(s: &mut Solid, closed: bool, raw: &[u8]) -> Partition {
    let n = s.faces.len();
    if !closed || n < 4 {
        return block("网格未闭合，保留整体定位。", 0);
    }
    if n > 650000 {
        return block("模型较大，请按活动件拆分导入。", 0);
    }
    let mut uf: Vec<usize> = (0..n).collect();
    let mut adjacent = HashMap::<(usize, usize), (usize, usize)>::with_capacity(n * 3 / 2);
    let mut shared = false;
    for (id, &f) in s.faces.iter().enumerate() {
        for (a, b) in edges(f) {
            let pair = adjacent.entry((a.min(b), a.max(b))).or_insert((id, n));
            if pair.0 != id {
                if pair.1 == n {
                    pair.1 = id
                } else {
                    pair.1 = n + 1;
                    shared = true
                }
            }
        }
    }
    for (_, (i, j)) in adjacent {
        if j < n {
            let x = root(&mut uf, i);
            let y = root(&mut uf, j);
            uf[x] = y
        }
    }
    let mut owner: Vec<usize> = (0..n).map(|i| root(&mut uf, i)).collect();
    // At an exact face contact the worker can emit a duplicate, isolated plane on
    // each of two shells. Keep each patch inside its own contiguous solid run.
    if shared {
        let mut extent = HashMap::new();
        for (i, &x) in owner.iter().enumerate() {
            extent.entry(x).or_insert((i, i)).1 = i
        }
        for (x, (a, b)) in extent {
            if a > 0
                && b + 1 < n
                && owner[a - 1] == owner[b + 1]
                && owner[a..=b].iter().all(|&k| k == x)
            {
                let outer = owner[a - 1];
                owner[a..=b].fill(outer)
            }
        }
    }
    let mut numbers = HashMap::new();
    for x in &mut owner {
        let next = numbers.len();
        *x = *numbers.entry(*x).or_insert(next)
    }
    let count = numbers.len();
    if count == 1 {
        return block("只有一个连续实体，无法单独移动卡爪。可换用分体 STEP。", 1);
    }
    if count > 128 {
        return block("实体过多，请分层导入需要开合的部分。", count);
    }
    let mut per = vec![vec![]; count];
    for (i, &a) in owner.iter().enumerate() {
        per[a].push(i)
    }
    let mut points = Vec::<V>::with_capacity(s.points.len());
    let mut faces = s.faces.clone();
    let mut ranges = vec![];
    let mut boxes = vec![];
    for ids in per {
        let mut start = [f32::INFINITY; 3];
        let mut end = [f32::NEG_INFINITY; 3];
        let at = points.len();
        let mut map = HashMap::new();
        let mut balance = HashMap::new();
        for i in ids {
            let f = s.faces[i];
            if shared {
                for (a, b) in edges(f) {
                    *balance.entry((a.min(b), a.max(b))).or_insert(0i32) +=
                        if a < b { 1 } else { -1 };
                }
            }
            faces[i] = f.map(|p| {
                *map.entry(p).or_insert_with(|| {
                    let v = s.points[p];
                    for k in 0..3 {
                        start[k] = start[k].min(v[k]);
                        end[k] = end[k].max(v[k])
                    }
                    points.push(v);
                    points.len() - 1
                })
            });
        }
        if balance.values().any(|&k| k != 0) || points.len() - at < 4 {
            return block("相接区域无法完整分离，请换用分体 STEP。", count);
        }
        ranges.push(at..points.len());
        boxes.push((start, end))
    }
    let tag = store::sha(raw)[..24].to_owned();
    let prompt = suggest(&boxes, &tag);
    s.points = points;
    s.faces = faces;
    Partition {
        body: owner,
        ranges,
        prompt,
        tag,
    }
}
fn suggest(boxes: &[(V, V)], tag: &str) -> Value {
    let n = boxes.len();
    let sizes: Vec<_> = boxes.iter().map(|&(a, b)| sub(b, a)).collect();
    let ctr: Vec<_> = boxes.iter().map(|&(a, b)| mul(add(a, b), 0.5)).collect();
    let near = |x: f32, y: f32| (x - y).abs() < 0.04;
    let matched = |i: usize, x: f32, y: f32, z: f32| {
        near(sizes[i][0], x) && near(sizes[i][1], y) && near(sizes[i][2], z)
    };
    let mut groups = vec![-1; n];
    let mut kind = "custom";
    let mut span = 0.;
    let mut axis = 90.;
    let mut radial = false;
    let mut hint = "请在图中指定两侧的活动件，标定导入时的开度。";
    if n == 3 && matched(0, 90., 90., 54.7294) && near(sizes[2][0], 88.9934) {
        return json!({"count":n,"reason":"卡爪与盘体是同一实体。可更换分体卡盘，保留转接座和零点销。"});
    }
    if n == 4
        && matched(3, 90., 90., 39.5294)
        && matched(0, 34.9, 11.3, 29.1)
        && near(sizes[1][2], 29.1)
        && near(sizes[2][2], 29.1)
        && ctr[1][1] > ctr[2][1]
    {
        groups = vec![0, 1, 2, -1];
        radial = true;
        axis = 180.;
        span = 0.2;
        kind = "chuck";
        hint = "按爪尖内切圆计量。原图相邻卡爪有重叠，需先调开。";
    } else if n == 7
        && matched(0, 100., 155., 38.5)
        && matched(2, 100., 46., 36.2224)
        && matched(3, 100., 46., 36.2224)
        && ctr[2][1] < ctr[3][1]
    {
        groups[2] = 0;
        groups[3] = 1;
        span = 0.0063;
        kind = "slide";
        hint = "已识别左右滑块。其余 5 个实体保持原位。";
    } else if n == 6
        && matched(0, 100., 46., 27.)
        && matched(5, 100., 46., 27.)
        && ctr[0][1] < ctr[5][1]
        && (1..5).all(|i| near(sizes[i][2], 20.2))
    {
        for i in 0..n {
            groups[i] = if ctr[i][1] < 0. { 0 } else { 1 }
        }
        kind = "insert";
        hint = "每侧含一块硬爪和两颗螺钉。";
    } else {
        // Only a suggestion. A mirrored pair is not evidence of a self-centering screw.
        let mut best = 0.;
        for a in 0..n {
            for b in a + 1..n {
                if (0..3).any(|k| (sizes[a][k] - sizes[b][k]).abs() > 0.08 * sizes[a][k] + 0.02) {
                    continue;
                }
                for k in 0..3 {
                    let (l, r) = if ctr[a][k] < ctr[b][k] {
                        (a, b)
                    } else {
                        (b, a)
                    };
                    let gap = boxes[r].0[k] - boxes[l].1[k];
                    if gap < -0.01
                        || (0..3).any(|j| {
                            j != k && (ctr[l][j] - ctr[r][j]).abs() > 0.06 * sizes[l][j] + 0.02
                        })
                    {
                        continue;
                    }
                    let score = sizes[l].iter().product::<f32>();
                    if score > best {
                        best = score;
                        groups.fill(-1);
                        groups[l] = 0;
                        groups[r] = 1;
                        span = gap.max(0.);
                        axis = if k == 1 { 90. } else { 0. };
                        kind = if k == 2 { "pairZ" } else { "pair" };
                        hint = "按对称外形推测，需核对活动件、方向和原图净距。";
                    }
                }
            }
        }
    }
    let layout = if radial {
        "radial"
    } else if kind == "pairZ" {
        "z"
    } else {
        "linear"
    };
    let span = (span as f64 * 1_000_000.).round() / 1_000_000.;
    json!({"count":n,"kind":kind,"hint":hint,"sizes":sizes,
        "preset":{"tag":tag,"groups":groups,"layout":layout,"angle":axis,"span":span,"moves":if radial{vec![0.;3]}else{vec![0.;2]},"mode":"sync"}})
}
pub(super) struct Motion {
    pub guide: Vec<V>,
    pub points: Vec<(V, V)>,
    pub meta: Value,
    pub tint: Vec<u8>,
}
pub(super) fn transform(
    part: &Partition,
    entry: &Value,
    mesh: &mut [V],
    r: [V; 3],
    t: V,
) -> ResultX<Motion> {
    let value = &entry["motion"];
    let mut result = Motion {
        guide: vec![],
        meta: part.prompt.clone(),
        points: vec![],
        tint: vec![],
    };
    if value.is_null() {
        return Ok(result);
    }
    ensure(
        part.prompt["preset"].is_object() && value["tag"] == part.tag,
        "网格已变更，请重新设置开合。",
    )?;
    let layout = value["layout"].as_str().unwrap_or("");
    let radial = layout == "radial";
    ensure(matches!(layout, "radial" | "linear" | "z"), "开合方向无效")?;
    let mode = value["mode"].as_str().unwrap_or("");
    ensure(
        matches!(mode, "sync" | "free" | "fixA" | "fixB")
            && (!radial || matches!(mode, "sync" | "free")),
        "开合方式无效",
    )?;
    let angle = number(&value["angle"], 36000.)? as f32;
    let span = number(&value["span"], 2400.)?;
    let groups = value["groups"].as_array().ok_or("请分配卡爪")?;
    let moves = value["moves"].as_array().ok_or("缺少卡爪位置")?;
    let n = if radial { 3 } else { 2 };
    ensure(
        groups.len() == part.ranges.len() && moves.len() == n && span >= 0.,
        "活动件数量或标定值无效",
    )?;
    let travel = moves
        .iter()
        .map(|x| number(x, 1200.).map(|d| d as f32))
        .collect::<ResultX<Vec<_>>>()?;
    if mode == "sync" {
        ensure(
            travel.iter().all(|d| (d - travel[0]).abs() < 0.0001),
            "同步开合的位移不一致",
        )?
    }
    let axes: Vec<_> = (0..n)
        .map(|i| {
            let deg = if radial {
                angle - i as f32 * 120.
            } else {
                angle + if i == 0 { 180. } else { 0. }
            };
            let (y, x) = deg.to_radians().sin_cos();
            apply(
                r,
                if layout == "z" {
                    [0., 0., if i == 0 { -1. } else { 1. }]
                } else {
                    [x, y, 0.]
                },
            )
        })
        .collect();
    let mut bounds = [([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]); 3];
    let mut tones = vec![0u8; groups.len()];
    let mut deltas = vec![];
    for (i, g) in groups.iter().enumerate() {
        let id = g.as_i64().ok_or("活动件分组错误")?;
        ensure((-1..n as i64).contains(&id), "活动组超出范围")?;
        let j = id.max(0) as usize;
        let d = if id < 0 {
            [0.; 3]
        } else {
            mul(axes[j], travel[j])
        };
        deltas.push(d);
        if id < 0 {
            continue;
        }
        let locked = (mode == "fixA" && j == 0) || (mode == "fixB" && j == 1);
        tones[i] = if locked { 2 } else { [6, 10, 11][j] as u8 };
        for p in &mut mesh[part.ranges[i].clone()] {
            *p = add(*p, d);
            for k in 0..3 {
                bounds[j].0[k] = bounds[j].0[k].min(p[k]);
                bounds[j].1[k] = bounds[j].1[k].max(p[k]);
            }
        }
    }
    for j in 0..n {
        if bounds[j].0[0].is_finite() {
            let mid = mul(add(bounds[j].0, bounds[j].1), 0.5);
            result.points.push((add(mid, t), axes[j]))
        } else {
            result.points.push(([0.; 3], [0.; 3]))
        }
    }
    // Draw only measured spans. Arbitrary assignments and independent radial
    // jaws have no implied contact diameter. The guide is never part of an STL.
    if value["groups"] == part.prompt["preset"]["groups"]
        && value["layout"] == part.prompt["preset"]["layout"]
        && (angle - part.prompt["preset"]["angle"].as_f64().unwrap_or_default() as f32).abs()
            < 0.0001
        && (span - part.prompt["preset"]["span"].as_f64().unwrap_or_default()).abs() < 0.0001
    {
        if radial && mode == "sync" && part.prompt["kind"] == "chuck" {
            let radius = span as f32 * 0.5 + travel[0];
            let x = apply(r, [1., 0., 0.]);
            let y = apply(r, [0., 1., 0.]);
            let z = apply(r, [0., 0., 1.]);
            let mut lo = [f32::INFINITY; 3];
            let mut hi = [f32::NEG_INFINITY; 3];
            for &p in &mesh[part.ranges[3].clone()] {
                let local = [dot(p, x), dot(p, y), dot(p, z)];
                for k in 0..3 {
                    lo[k] = lo[k].min(local[k]);
                    hi[k] = hi[k].max(local[k])
                }
            }
            let mut c = mul(add(lo, hi), 0.5);
            c[2] = hi[2] + 13.;
            let mid = add(apply(r, c), t);
            for i in 0..=72 {
                let (sn, cs) = (i as f32 * std::f32::consts::TAU / 72.).sin_cos();
                result
                    .guide
                    .push(add(mid, add(mul(x, radius * cs), mul(y, radius * sn))))
            }
        } else if !radial && (part.prompt["kind"] == "slide" || part.prompt["kind"] == "insert") {
            let z = if part.prompt["kind"] == "slide" {
                11.
            } else {
                34.
            };
            let mid = add(apply(r, [0., 0., z]), t);
            for i in 0..2 {
                result
                    .guide
                    .push(add(mid, mul(axes[i], span as f32 / 2. + travel[i])))
            }
        }
    }
    result.tint = part.body.iter().map(|&j| tones[j]).collect();
    result.meta["shifts"] = json!(deltas);
    Ok(result)
}
pub(super) fn validate(c: &Value) -> ResultX<()> {
    for p in layers::items(c) {
        let m = &p["motion"];
        if m.is_null() {
            continue;
        }
        let n = if m["layout"] == "radial" { 3 } else { 2 };
        let g = m["groups"].as_array().ok_or("未定义活动件")?;
        ensure(
            (0..n).all(|i| g.iter().any(|x| *x == i)),
            "请给每一侧指定实体，或取消开合设置。",
        )?;
        let span = number(&m["span"], 2400.)?;
        let vals = m["moves"].as_array().ok_or("未定义位置")?;
        ensure(vals.len() == n, "卡爪位置数不符")?;
        let mut dist = vec![];
        for v in vals {
            dist.push(number(v, 1200.)?)
        }
        ensure(
            if n == 2 {
                span + dist[0] + dist[1] >= -1e-5
            } else {
                dist.iter().all(|d| span / 2. + d >= -1e-5)
            },
            "当前开度为负，请检查夹持面。",
        )?;
    }
    Ok(())
}
