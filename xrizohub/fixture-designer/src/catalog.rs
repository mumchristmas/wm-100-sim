//! Local plans belong to the user, outside the versioned plugin folder.
//! The previous library is only read. Never trust a stored relative path.
use super::*;
use crate::{mount, session::Session};
use std::{
    fs,
    path::{Path, PathBuf},
};
fn json_file(p: &Path) -> ResultX<Value> {
    store::tree(p.parent().ok_or("文件位置异常")?)?;
    ensure(
        store::open(p)?.metadata()?.len() <= 4 * 1024 * 1024,
        "配置过大",
    )?;
    Ok(serde_json::from_slice(&store::read(p)?)?)
}
fn dir() -> ResultX<PathBuf> {
    let p = platform::local_data()?.join("WM100FX-Placement/Plans");
    fs::create_dir_all(&p)?;
    store::tree(&p)?;
    Ok(p)
}
fn replace(path: &Path, bytes: &[u8]) -> ResultX<()> {
    let old = if path.try_exists()? {
        Some(store::hash(path)?)
    } else {
        None
    };
    store::replace_file(
        path,
        &path.with_extension(format!("{}.tmp", std::process::id())),
        bytes,
        &store::sha(bytes),
        old.as_deref(),
    )
}
fn sources() -> ResultX<PathBuf> {
    Ok(platform::local_data()?.join("WM100-FixtureLibrary"))
}
fn clean(s: &str) -> bool {
    !s.is_empty()
        && s.len() < 256
        && !s.contains(['/', '\\', ':', '\0'])
        && s.starts_with("WM100FX_")
}
fn files(p: &Path) -> Vec<PathBuf> {
    if store::tree(p).is_err() {
        return vec![];
    }
    let mut out = fs::read_dir(p)
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.path())
        .filter(|p| p.file_name().and_then(|s| s.to_str()).is_some_and(clean))
        .collect::<Vec<_>>();
    out.sort_by_cached_key(|p| {
        std::cmp::Reverse(fs::symlink_metadata(p).ok().and_then(|m| m.modified().ok()))
    });
    out
}
fn signature(v: &Value) -> String {
    store::sha(
        json!([v["model"], v["key"], v["config"]])
            .to_string()
            .as_bytes(),
    )
}
fn plan(label: &str, model: &str, key: &str, cfg: &Value, origin: &str) -> Value {
    let mut row = json!({"label":label,"model":model,"key":key,"config":cfg,"source":origin});
    let sign = signature(&row);
    row["id"] = json!(sign);
    row["signature"] = row["id"].clone();
    row
}
fn basic() -> Value {
    json!({"normal":"+Z","rotation":0,"datum":[0,0,-21],"dx":0,"dy":0,"dz":0,"gauge":true})
}
fn legacy_kit(key: &str, cfg: &Value, b: &Value) -> Option<Value> {
    let key = if key == "h35" { "case35" } else { key };
    let g = stack::group(key)?;
    if g >= 11 || valid(cfg).is_err() {
        return None;
    }
    let s = stack::spec(g);
    let mut c = cfg.clone();
    let span = s["span"].as_f64()?;
    c["blank"] = json!({"round":s["round"],"w":b["x"].as_f64().unwrap_or(span),"d":b["y"].as_f64().unwrap_or(50.),
        "h":b["z"].as_f64().unwrap_or(35.),"support":s["z"],"mode":"fixture","x":0,"y":0});
    if stack::travel(g, &c).is_err() {
        return None;
    }
    let mut row = plan(s["title"].as_str()?, key, "", &c, "旧库");
    row["template"] = json!(b.is_null());
    Some(row)
}
pub(super) fn legacy_source(id: &str) -> ResultX<PathBuf> {
    ensure(mount::good_id(id), "夹具编号无效")?;
    let base = sources()?;
    let idx = json_file(&base.join("assembly.json"))?;
    for o in idx["fixtures"].as_object().ok_or("旧库配置无效")?.values() {
        if o["sha256"] != id {
            continue;
        }
        let leaf = o["source"]
            .as_str()
            .and_then(|x| x.strip_prefix("sources/"))
            .filter(|s| clean(s))
            .ok_or("旧库文件名无效")?;
        let file = base.join("sources").join(leaf);
        store::tree(file.parent().unwrap())?;
        ensure(store::hash(&file)? == id, "旧库原件已更改")?;
        return Ok(file);
    }
    Err("找不到旧库原件".into())
}
fn previous(rows: &mut Vec<Value>, assets: &mut Vec<Value>) -> ResultX<()> {
    let base = sources()?;
    if !base.try_exists()? {
        return Ok(());
    }
    let index = json_file(&base.join("assembly.json"))?;
    for path in files(&base.join("stacks")) {
        if let Ok(o) = json_file(&path.join("assembly.json")) {
            if o["stock"].is_null() {
                continue;
            }
            let key = o["key"].as_str().unwrap_or("");
            if let Some(mut item) = legacy_kit(key, &basic(), &o["stock"]) {
                item["source"] = json!("旧库装配");
                if !rows.iter().any(|x| x["signature"] == item["signature"]) {
                    rows.push(item)
                }
            }
        }
    }
    for (key, o) in index["fixtures"].as_object().ok_or("旧库索引异常")? {
        let name = o["label"].as_str().unwrap_or(key);
        let Some(rev) = o["revision"]
            .as_str()
            .and_then(|s| s.strip_prefix("models/"))
            .filter(|s| clean(s))
        else {
            continue;
        };
        let Ok(c) = json_file(&base.join("models").join(rev).join("config.json")) else {
            continue;
        };
        let code = key.strip_prefix("WM100FX_").unwrap_or("");
        if code == "vise" || code == "table" {
            continue;
        }
        if let Some(mut item) = legacy_kit(code, &c, &Value::Null) {
            item["label"] = json!(name);
            rows.push(item);
        } else if let Some(id) = o["sha256"].as_str().filter(|k| mount::good_id(k)) {
            assets.push(json!({"key":id,"label":name,"legacy":true,"config":c}));
            if valid(&c).is_ok() {
                let mut item = plan(name, "step", id, &c, "旧库原件");
                item["legacy"] = json!(true);
                rows.push(item)
            }
        }
    }
    Ok(())
}
pub(super) fn list() -> ResultX<Value> {
    let lib = mount::library()?;
    let mut rows = vec![];
    let mut assets = vec![];
    let mut skipped = 0usize;
    for path in files(&dir()?) {
        if path.extension().and_then(|s| s.to_str()) != Some("json") {
            continue;
        }
        if let Ok(v) = json_file(&path) {
            if v["id"].as_str().is_some_and(|id| {
                mount::good_id(id) && path.ends_with(format!("WM100FX_{id}.json"))
            }) && v["signature"] == signature(&v)
                && valid(&v["config"]).is_ok()
                && model(&v).is_ok()
            {
                rows.push(v);
                continue;
            }
        }
        skipped += 1;
    }
    for path in files(&lib) {
        let f = path.file_name().unwrap().to_string_lossy();
        if let Some(id) = f
            .strip_prefix("WM100FX_")
            .and_then(|s| s.strip_suffix(".step"))
            .filter(|k| mount::good_id(k))
        {
            if !assets.iter().any(|a: &Value| a["key"] == id)
                && !lib.join(format!("WM100FX_Meta_{id}.json")).is_file()
            {
                assets.push(json!({"key":id,"label":format!("STEP · {}",&id[..8]),"type":"step"}))
            }
        }
        if !f.ends_with(".json") {
            continue;
        }
        let Ok(o) = json_file(&path) else { continue };
        if let Some(k) = o["key"].as_str().filter(|id| mount::good_id(id)) {
            if !assets.iter().any(|a: &Value| a["key"] == k) {
                assets.push(json!({"key":k,"label":o["label"],"type":o["type"]}))
            }
        }
        // Mounted records from 1.7 / 1.8 are editable even after restoring the OEM kit.
        let Some(id) = o["id"].as_str().filter(|id| mount::good_id(id)) else {
            continue;
        };
        if !lib.join(format!("WM100FX_{id}.wmf")).is_file() || o["planKey"].is_string() {
            continue;
        }
        let mut cfg = o["config"].clone();
        if valid(&cfg).is_err() || model(&o).is_err() {
            continue;
        }
        let model = o["model"].as_str().unwrap();
        let key = o["asset"].as_str().unwrap_or("");
        let label = match model {
            "thin" => "小方钳口",
            "h35" => "H35 示例",
            _ => "导入夹具",
        };
        if cfg["blank"].is_null() {
            cfg["blank"] = json!({"mode":"manual","x":o["delta_g54_mm"][0].as_f64().unwrap_or(0.),"y":o["delta_g54_mm"][1].as_f64().unwrap_or(0.),"support":o["support_mm"],"round":false,"w":if model=="step"{50}else{30},"d":50,"h":35});
        }
        let mut item = plan(label, model, key, &cfg, "历史装配");
        item["assembly"] = json!(id);
        if !rows.iter().any(|r| r["signature"] == item["signature"]) {
            rows.push(item)
        }
    }
    let parent = lib.parent().unwrap();
    for path in files(parent) {
        let stem = path.file_stem().unwrap_or_default().to_string_lossy();
        let Some(id) = stem.strip_prefix("WM100FX_") else {
            continue;
        };
        let (m, k, label) = match id {
            "Thin" => ("thin", "", "小方钳口"),
            "H35" => ("h35", "", "H35 示例"),
            _ if mount::good_id(id) => ("step", id, "导入夹具"),
            _ => continue,
        };
        if let Ok(c) = json_file(&path) {
            if valid(&c).is_err() {
                continue;
            }
            let item = plan(label, m, k, &c, "历史草稿");
            if !rows.iter().any(|r| r["signature"] == item["signature"]) {
                rows.push(item)
            }
        }
    }
    if previous(&mut rows, &mut assets).is_err() {
        skipped += 1
    }
    let data = index()?;
    let mut seen = std::collections::HashSet::new();
    assets.retain_mut(|asset| {
        let Some(k) = asset["key"].as_str().map(str::to_owned) else {
            return false;
        };
        let rec = &data["assets"][&k];
        if rec["removed"] == true || !seen.insert(k.clone()) {
            return false;
        }
        if let Some(name) = rec["label"].as_str() {
            asset["label"] = json!(name)
        }
        if !asset["type"].is_string() {
            asset["type"] = json!("step")
        }
        asset["revision"] = json!(rec["revision"].as_str().unwrap_or("0"));
        asset["uses"] = json!(rows
            .iter()
            .filter(|r| (r["key"] == k
                || layers::items(&r["config"]).iter().any(|x| x["key"] == k))
                && r["source"] == "本机方案")
            .count());
        true
    });
    // The bundled demo has a stable id. Its catalog entry can be removed
    // independently of the jaw model and any saved copies.
    let mut demo = example();
    if let Some(name) = data["demoName"].as_str() {
        demo["label"] = json!(name);
    }
    rows.push(demo);
    rows.retain(|item| {
        item["id"]
            .as_str()
            .is_some_and(|key| data["removedPlans"][key] != true)
    });
    for o in &mut rows {
        o["removable"] = json!(o["template"] != true);
        if o["model"] == "step" && o["label"] == "导入夹具" {
            if let Some(a) = assets.iter().find(|a| a["key"] == o["key"]) {
                o["label"] = a["label"].clone()
            }
        }
    }
    Ok(json!({"plans":rows,"assets":assets,"skipped":skipped}))
}
fn checked_label(v: &Value) -> ResultX<&str> {
    let label = v["label"].as_str().unwrap_or("").trim();
    ensure(
        !label.is_empty() && label.chars().count() <= 64 && !label.chars().any(char::is_control),
        "请输入 1 至 64 个字符的方案名",
    )?;
    Ok(label)
}
pub(super) fn save(viewer: &Viewer, v: &Value) -> ResultX<Value> {
    motion::validate(&v["config"])?;
    let label = checked_label(v)?;
    let g = model(v)?;
    let mut parts = viewer.selected(g, v)?;
    let pose = Pose::new(g, &v["config"], &parts)?;
    seat::check(viewer, g, &v["config"], &parts, &pose)?;
    // Optional inspection references must never block a valid assembly
    // or survive an explicit save against an incompatible part.
    let config = &v["config"];
    #[cfg(feature = "native-preview")]
    let mut cleaned;
    #[cfg(feature = "native-preview")]
    let config = if native::contact::resolve(viewer, g, config, &parts, &pose).is_err() {
        cleaned = config.clone();
        cleaned
            .as_object_mut()
            .ok_or("缺少方案配置。")?
            .remove("contacts");
        &cleaned
    } else {
        config
    };
    let mut o = plan(
        label,
        v["model"].as_str().unwrap(),
        v["key"].as_str().unwrap_or(""),
        config,
        "本机方案",
    );
    let root = dir()?;
    let id = if let Some(id) = v["update"].as_str().filter(|s| mount::good_id(s)) {
        let p = root.join(format!("WM100FX_{id}.json"));
        let prior = json_file(&p)?;
        ensure(
            prior["id"] == id
                && prior["signature"] == v["prior"]
                && (v["priorLabel"].is_null() || prior["label"] == v["priorLabel"]),
            "方案已更新，请先刷新",
        )?;
        id.to_owned()
    } else {
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)?
            .as_nanos();
        store::sha(format!("{label}-{now}").as_bytes())
    };
    let b = &v["config"]["blank"];
    if b.is_object() && b["included"] != false && layers::populated(g, &v["config"]) {
        let xy = mount::stock(Some(b), pose.offset)?;
        if cfg!(feature = "native-preview") {
            // Hub moves the stock only. A placement offset is not a work offset.
            o["stockOffsetXY"] = json!(xy);
        } else {
            o["g54"] = json!([mount::WCS[0] + xy[0], mount::WCS[1] + xy[1]]);
        }
    }
    let card = inspect::describe(viewer, g, config, &mut parts, &pose)?;
    for (k, value) in card.as_object().unwrap() {
        o[k] = value.clone();
    }
    o["id"] = json!(id);
    replace(
        &root.join(format!("WM100FX_{id}.json")),
        &serde_json::to_vec(&o)?,
    )?;
    Ok(json!({"saved":o}))
}
pub(super) fn saved(v: &Value) -> ResultX<Value> {
    let plans = list()?;
    let row = plans["plans"]
        .as_array()
        .unwrap()
        .iter()
        .find(|p| p["id"] == v["id"] && p["signature"] == v["signature"])
        .ok_or("方案已变更，请先刷新")?;
    Ok(row.clone())
}
#[cfg(not(feature = "native-preview"))]
impl Viewer {
    pub fn switch_plan(&self, payload: &str, session: &Session) -> ResultX<String> {
        let v: Value = serde_json::from_str(payload)?;
        ensure(v["confirmed"] == true, "请确认隔离机床")?;
        let row = &saved(&v)?;
        let g = model(row)?;
        let cfg = &row["config"];
        let b = &cfg["blank"];
        ensure(
            layers::populated(g, cfg) && b.is_object() && b["included"] != false,
            "请先在装配定位中设置毛坯。",
        )?;
        let mut tmp = Viewer::default();
        if g == 4 {
            tmp.current = Some(importer::cached(row["key"].as_str().ok_or("缺少模型")?)?)
        }
        let args = json!({"model":row["model"],"key":row["key"],"config":cfg,"stock":b,"support":b["support"],"confirmed":true,"planKey":row["id"],"planSignature":row["signature"]});
        tmp.prepare(&args.to_string(), session)
    }
}
#[cfg(not(feature = "native-preview"))]
pub(crate) fn active(id: &str) -> Option<(Value, Value)> {
    if !mount::good_id(id) {
        return None;
    }
    let v = json_file(&mount::library().ok()?.join(format!("WM100FX_{id}.json"))).ok()?;
    Some((v["planKey"].clone(), v["planSignature"].clone()))
}

// Persistent names and membership are independent of content hashes. In particular,
// removing a component from the library cannot break an existing assembly.
fn index_path() -> ResultX<PathBuf> {
    Ok(dir()?
        .parent()
        .ok_or("找不到夹具库")?
        .join("WM100FX_Catalog.json"))
}
fn index() -> ResultX<Value> {
    let p = index_path()?;
    if !p.try_exists()? {
        return Ok(json!({"assets":{},"removedPlans":{}}));
    }
    let data = json_file(&p)?;
    ensure(
        data["assets"].is_object() && data["removedPlans"].is_object(),
        "元件库索引异常，已保留原文件。",
    )?;
    Ok(data)
}
fn store_index(data: &Value) -> ResultX<()> {
    let bytes = serde_json::to_vec(data)?;
    ensure(bytes.len() <= 4 * 1024 * 1024, "元件库索引过大。")?;
    replace(&index_path()?, &bytes)
}
pub(super) fn removed(k: &str) -> ResultX<bool> {
    Ok(index()?["assets"][k]["removed"] == true)
}
pub(super) fn display_name(key: &str, default: &str, importing: bool) -> ResultX<String> {
    let mut catalog = index()?;
    let rec = &catalog["assets"][key];
    let name = rec["label"].as_str().unwrap_or(default).to_owned();
    // Explicit reimport is the only action that adds back a removed component.
    if importing && rec["removed"] == true {
        catalog["assets"][key] = json!({"label":default,"revision":nonce()?});
        store_index(&catalog)?;
        return Ok(default.into());
    }
    Ok(name)
}
fn nonce() -> ResultX<String> {
    Ok(std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)?
        .as_nanos()
        .to_string())
}
fn example() -> Value {
    let mut config = basic();
    config["blank"] = json!({"included":true,"round":false,"w":30,"d":50,"h":20,"support":56,"mode":"fixture","x":0,"y":0});
    let mut item = plan("H35 窄端台阶", "case35", "", &config, "内置示例");
    item["id"] = json!(store::sha(b"WM100FX_Example_H35"));
    item["demo"] = json!(true);
    let xy = mount::fixture_delta(0., 0.);
    if cfg!(feature = "native-preview") {
        item["stockOffsetXY"] = json!(xy);
    } else {
        item["g54"] = json!([mount::WCS[0] + xy[0], mount::WCS[1] + xy[1]]);
    }
    item
}
pub(super) fn selected_record(v: &Value) -> ResultX<Value> {
    let row = saved(v)?;
    ensure(
        row["label"] == v["priorLabel"],
        "方案已更名，请刷新后重试。",
    )?;
    ensure(row["removable"] == true, "原厂预设不能修改。")?;
    Ok(row)
}

#[cfg(feature = "native-preview")]
pub(super) fn rename_plan(v: &Value) -> ResultX<Value> {
    let mut row = selected_record(v)?;
    let label = checked_label(v)?;
    if row["demo"] == true {
        let mut data = index()?;
        data["demoName"] = json!(label);
        store_index(&data)?;
    } else {
        ensure(row["source"] == "本机方案", "历史装配请另存为本机方案。")?;
        let key = row["id"].as_str().ok_or("方案编号缺失")?;
        ensure(mount::good_id(key), "方案编号无效")?;
        let path = dir()?.join(format!("WM100FX_{key}.json"));
        let mut file = json_file(&path)?;
        ensure(
            file["id"] == key
                && file["signature"] == row["signature"]
                && file["label"] == row["label"]
                && signature(&file) == row["signature"],
            "方案已更新，请刷新。",
        )?;
        file["label"] = json!(label);
        replace(&path, &serde_json::to_vec(&file)?)?;
    }
    row["label"] = json!(label);
    Ok(row)
}

pub(super) fn discard(row: &Value) -> ResultX<Value> {
    let key = row["id"]
        .as_str()
        .filter(|id| mount::good_id(id))
        .ok_or("方案编号无效")?;
    if row["source"] == "本机方案" {
        let root = dir()?;
        let p = root.join(format!("WM100FX_{key}.json"));
        let file = json_file(&p)?;
        ensure(
            file["id"] == key
                && file["signature"] == row["signature"]
                && file["label"] == row["label"],
            "方案已更新，请先刷新。",
        )?;
        let bin = root.parent().unwrap().join("Trash");
        fs::create_dir_all(&bin)?;
        store::tree(&bin)?;
        let target = bin.join(format!("WM100FX_{}_{}.json", key, nonce()?));
        ensure(!target.try_exists()?, "无法归档旧版配置")?;
        fs::rename(&p, &target)?;
    } else {
        let mut data = index()?;
        data["removedPlans"][key] = json!(true);
        store_index(&data)?;
    }
    Ok(json!({"removed":true,"id":key}))
}

fn manage(session: &Session, cmd: &str, v: &Value) -> ResultX<Value> {
    ensure(session.active, "插件未启用")?;
    let key = v["id"]
        .as_str()
        .filter(|s| mount::good_id(s))
        .ok_or("无效的记录编号")?;
    #[cfg(not(feature = "native-preview"))]
    if cmd == "placement.deletePlan" {
        ensure(v["confirmed"] == true, "请确认删除方案")?;
        let row = selected_record(v)?;
        ensure(session.status.backup, "请等待夹具检查完成。")?;
        let active_id = &session.status.selection;
        if session.status.watch.is_some() {
            ensure(
                row["assembly"] != active_id.as_str()
                    && !active(active_id).is_some_and(|(id, _)| id == key),
                "此方案正在使用，请先切换到其他方案。",
            )?;
        }
        return discard(&row);
    }
    let state = list()?;
    let mut data = index()?;
    let asset = state["assets"]
        .as_array()
        .unwrap()
        .iter()
        .find(|a| a["key"] == key)
        .ok_or("元件已删除，请重新选择。")?;
    ensure(
        asset["revision"] == v["revision"] && asset["label"] == v["priorLabel"],
        "元件已更改，请刷新元件库。",
    )?;
    match cmd {
        "placement.renameAsset" => {
            let name = v["label"].as_str().unwrap_or("").trim();
            ensure(
                !name.is_empty()
                    && name.chars().count() <= 64
                    && !name.chars().any(char::is_control),
                "请填写不超过 64 个字符的名称。",
            )?;
            data["assets"][key] = json!({"label":name,"revision":nonce()?});
            store_index(&data)?;
            Ok(json!({"id":key,"label":name}))
        }
        "placement.deleteAsset" => {
            ensure(v["confirmed"] == true, "请确认删除元件记录")?;
            data["assets"][key] = json!({"removed":true,"revision":nonce()?});
            store_index(&data)?;
            Ok(json!({"id":key,"removed":true}))
        }
        _ => Err("未知的库操作".into()),
    }
}
pub(crate) fn manage_reply(session: &Session, cmd: &str, payload: &str) -> String {
    let v = serde_json::from_str::<Value>(payload).unwrap_or(Value::Null);
    let mut out = manage(session, cmd, &v).unwrap_or_else(|e| json!({"error":e.to_string()}));
    out["topic"] = json!(cmd);
    out.to_string()
}
