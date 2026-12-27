//! Read-only plan views. A saved plan can be checked, enlarged and rotated
//! without replacing the part, selection or undo history open in the designer.
use super::*;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};

fn output(
    viewer: &Viewer,
    g: usize,
    cfg: &Value,
    parts: &mut layers::Selection<'_>,
    pose: &Pose,
    view: &Value,
    card: bool,
) -> ResultX<Value> {
    seat::check(viewer, g, cfg, parts, pose)?;
    #[cfg(feature = "native-preview")]
    let contact_size = native::contact::resolve(viewer, g, cfg, parts, pose)
        .ok()
        .flatten();
    #[cfg(not(feature = "native-preview"))]
    let contact_size = None::<f64>;
    let fit = fit_for_display(viewer, g, cfg, parts, pose);
    #[cfg(feature = "native-preview")]
    let revision = if store::release_133() { 4 } else { 5 };
    #[cfg(not(feature = "native-preview"))]
    let revision = 2;
    let stock = &cfg["blank"];
    let populated = layers::populated(g, cfg);
    let included = populated && stock.is_object() && stock["included"] != false;
    let blank = if included && view["showBlank"] != false {
        Some(blank_geometry(stock, pose)?)
    } else {
        None
    };
    let image = if card {
        json!({"width":560,"height":344,"pitch":32,"yaw":121})
    } else {
        view.clone()
    };
    let mut cam = Camera::new(&image, pose, false);
    // Fit the actual projected silhouette, including tall stacks and the stock.
    let mut lo = [f32::INFINITY; 2];
    let mut hi = [f32::NEG_INFINITY; 2];
    for solid in pose.solids().chain(parts.iter()).chain(blank.iter()) {
        if solid.group > 1 && solid.group != g {
            continue;
        }
        for &p in &solid.points {
            let q = apply(
                cam.axes,
                if solid.group == g {
                    add(apply(pose.r, p), pose.t)
                } else {
                    p
                },
            );
            for i in 0..2 {
                lo[i] = lo[i].min(q[i]);
                hi[i] = hi[i].max(q[i]);
            }
        }
    }
    let zoom = image["zoom"].as_f64().unwrap_or(1.).clamp(0.4, 6.) as f32;
    let pan = |k: &str| image[k].as_f64().unwrap_or(0.).clamp(-3., 3.) as f32;
    cam.scale = (cam.w as f32 / (hi[0] - lo[0]).max(1.))
        .min(cam.h as f32 / (hi[1] - lo[1]).max(1.))
        * 0.92
        * zoom;
    cam.cx = cam.w as f32 * (0.5 + pan("panX")) - cam.scale * (hi[0] + lo[0]) * 0.5;
    cam.cy = cam.h as f32 * (0.5 + pan("panY")) + cam.scale * (hi[1] + lo[1]) * 0.5;
    let png = draw(g, pose, &cam, false, parts, blank.as_ref())?;
    if !card {
        return Ok(json!({"png":png,"fit":fit,"contactSize":contact_size}));
    }
    let landing_issue = landing::issue(g, pose, parts);
    let (reason, detail) = if !populated {
        ("待装配", "请先添加工装元件".into())
    } else if !parts.closed {
        let names = parts
            .parts
            .iter()
            .filter(|p| !p.closed)
            .map(|p| p.source.as_str())
            .collect::<Vec<_>>();
        (
            "网格未闭合",
            if names.is_empty() {
                "请检查导入的实体是否封闭".into()
            } else {
                names.join("、")
            },
        )
    } else if !landing_issue.is_empty() {
        ("安装面待调整", landing_issue.into())
    } else if blank
        .as_ref()
        .is_some_and(|s| landing::stock_blocked(pose, s))
    {
        ("毛坯干涉", landing::STOCK.into())
    } else if !included {
        ("缺少毛坯", "请先在装配定位中添加毛坯".into())
    } else if pose.lo[2].abs() > 0.001 {
        (
            "未贴合台面",
            format!("底面 Z {:+.3} mm，请在定位中落到台面", pose.lo[2]),
        )
    } else if interference::check(g, pose, parts) {
        ("球规干涉", "请移动与校准球规相交的工装".into())
    } else {
        ("", "".into())
    };
    Ok(
        json!({"thumb":png,"fit":fit,"contactSize":contact_size,"cardRevision":revision,"needsEdit":!reason.is_empty(),"reason":reason,"issue":detail}),
    )
}

pub(super) fn describe(
    viewer: &Viewer,
    g: usize,
    cfg: &Value,
    parts: &mut layers::Selection<'_>,
    pose: &Pose,
) -> ResultX<Value> {
    output(viewer, g, cfg, parts, pose, &Value::Null, true)
}
fn evaluate(v: &Value, cancel: &AtomicBool) -> ResultX<Value> {
    let mut viewer = Viewer::default();
    let g = model(v)?;
    let cfg = &v["config"];
    let mut keys = layers::items(cfg)
        .iter()
        .filter_map(|it| it["key"].as_str())
        .collect::<Vec<_>>();
    if g == 4 {
        keys.push(v["key"].as_str().ok_or("找不到元件")?);
    }
    ensure(keys.len() <= layers::MAX, "装配层数超限")?;
    keys.sort_unstable();
    keys.dedup();
    for key in keys {
        ensure(!cancel.load(Ordering::Acquire), "已取消")?;
        let m = importer::review_asset(key, cancel)?;
        if g == 4 {
            viewer.current = Some(m);
        } else {
            viewer.components.borrow_mut().insert(key.to_owned(), m);
        }
    }
    let mut parts = viewer.selected(g, v)?;
    let pose = Pose::new(g, cfg, &parts)?;
    describe(&viewer, g, cfg, &mut parts, &pose)
}
pub(super) fn review(viewer: &mut Viewer, v: &Value) -> ResultX<Value> {
    if v["poll"] != true {
        ensure(viewer.review_job.is_none(), "有方案仍在检查")?;
        let data = v.clone();
        viewer.review_cancel = Arc::new(AtomicBool::new(false));
        let cancel = viewer.review_cancel.clone();
        viewer.review_job = Some(
            std::thread::Builder::new()
                .name("wm-plan".into())
                .spawn(move || evaluate(&data, &cancel).map_err(|e| e.to_string()))?,
        );
    }
    let job = viewer.review_job.as_ref().ok_or("请重新检查方案")?;
    if !job.is_finished() {
        return Ok(json!({"busy":true}));
    }
    let info = viewer
        .review_job
        .take()
        .unwrap()
        .join()
        .map_err(|_| "复核中断")??;
    // A previously open component may now have a verified alternate tessellation.
    viewer.components.borrow_mut().retain(|_, item| item.closed);
    viewer.gauge_cache.replace(None);
    viewer.inspector = None;
    Ok(json!({"busy":false,"review":info}))
}
pub(super) fn inspect(viewer: &mut Viewer, v: &Value) -> ResultX<Value> {
    if v["release"] == true {
        viewer.inspector = None;
        return Ok(json!({"released":true}));
    }
    let tmp = viewer.inspector.get_or_insert_with(Box::default);
    let g = model(v)?;
    if g == 4 && tmp.current.as_ref().is_none_or(|m| m.key != v["key"]) {
        tmp.current = Some(importer::cached(v["key"].as_str().ok_or("找不到元件")?)?);
    }
    let mut parts = tmp.selected(g, v)?;
    let pose = Pose::new(g, &v["config"], &parts)?;
    output(tmp, g, &v["config"], &mut parts, &pose, v, false)
}
