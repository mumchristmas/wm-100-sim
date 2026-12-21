//! Uses the local, pinned STEP worker supplied with Hub. No CAD code runs elevated.
use super::*;
use crate::mount::*;
use std::{
    collections::HashMap,
    fs,
    io::Read,
    os::windows::process::CommandExt,
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    thread,
    time::{Duration, Instant},
};
pub(super) struct Import {
    pub(super) solid: Solid,
    pub(super) key: String,
    pub(super) name: String,
    pub(super) closed: bool,
}
impl Import {
    fn info(&self) -> Value {
        json!({"key":self.key,"label":self.name,"count":self.solid.faces.len(),"closed":self.closed})
    }
}
#[derive(Default)]
pub struct Viewer {
    pub(super) components: std::cell::RefCell<HashMap<String, Import>>,
    pub(super) last_view: Value,
    adding_asset: bool,
    pub(super) gauge_cache: std::cell::RefCell<Option<(Value, bool)>>,
    pub(super) current: Option<Import>,
    job: Option<thread::JoinHandle<ResultX<Import>>>,
    cancel: Arc<AtomicBool>,
    pub(super) review_job: Option<thread::JoinHandle<Result<Value, String>>>,
    pub(super) review_cancel: Arc<AtomicBool>,
    pub(super) inspector: Option<Box<Viewer>>,
}
impl Drop for Viewer {
    fn drop(&mut self) {
        self.stop()
    }
}
const SOURCE: &str = "extension/sample/official_step_mesh-win32-x64-1.0.0.xrext";
const ZIP_SHA: &str = "a238d65cdbbcd10de3314c93c70f620599d8fe26b40b41036b48a733aa033179";
const WORKER: &str = "stp_to_stl_worker.exe";
fn engine() -> ResultX<(PathBuf, Vec<fs::File>)> {
    let src = store::Site::new()?.hub.join(SOURCE);
    let raw =
        store::read(&src).map_err(|_| "缺少 Hub 自带的格式转换组件，请核对 1.3.1 安装目录。")?;
    ensure(
        store::sha(&raw) == ZIP_SHA,
        "本机格式转换组件与已验证版本不符。",
    )?;
    let mut zip = zip::ZipArchive::new(std::io::Cursor::new(raw))?;
    let cache = library()?.parent().unwrap().join("Engine-1.0.0-a238d65c");
    fs::create_dir_all(&cache)?;
    store::tree(&cache)?;
    let mut locks = vec![];
    let mut names = vec![];
    for i in 0..zip.len() {
        let mut entry = zip.by_index(i)?;
        let Some(name) = entry
            .name()
            .strip_prefix("bin/win32-x64/")
            .map(str::to_owned)
        else {
            continue;
        };
        if name.contains(['\\', '/']) || !(name == WORKER || name.ends_with(".dll")) {
            continue;
        }
        let path = cache.join(&name);
        let mut data = Vec::new();
        entry.read_to_end(&mut data)?;
        let digest = store::sha(&data);
        if !path.try_exists()? {
            store::replace_file(
                &path,
                &cache.join(format!("extract-{}.tmp", std::process::id())),
                &data,
                &digest,
                None,
            )?;
        }
        locks.push(store::open(&path)?);
        ensure(store::hash(&path)? == digest, "格式转换组件校验失败。")?;
        names.push(name);
    }
    for f in fs::read_dir(&cache)? {
        ensure(
            names.iter().any(|n| {
                f.as_ref()
                    .is_ok_and(|e| e.file_name().to_str() == Some(n.as_str()))
            }),
            "格式转换目录中有未知文件。",
        )?;
    }
    Ok((cache.join(WORKER), locks))
}
fn path_from(v: &Value) -> ResultX<PathBuf> {
    let raw = v["path"].as_str().ok_or("请选择 STEP 文件")?;
    let s = if let Some(url) = raw.strip_prefix("file:///") {
        percent_encoding::percent_decode_str(url)
            .decode_utf8()?
            .into_owned()
    } else {
        raw.to_owned()
    };
    let p = PathBuf::from(s);
    ensure(
        p.is_absolute()
            && p.extension().is_some_and(|ext| {
                ext.eq_ignore_ascii_case("step")
                    || ext.eq_ignore_ascii_case("stp")
                    || ext.eq_ignore_ascii_case("stl")
            }),
        "请选择 STEP、STP 或 STL 文件",
    )?;
    Ok(p)
}
fn decode(b: &[u8], key: String, name: String) -> ResultX<Import> {
    let n = stl_count(b)?;
    let mut points = Vec::with_capacity(n);
    let mut faces = Vec::with_capacity(n);
    let mut index = HashMap::<[i64; 3], usize>::new();
    let mut edges = HashMap::<(usize, usize), i32>::new();
    for t in b[84..].chunks_exact(50) {
        let mut tri = [0usize; 3];
        for i in 0..3 {
            let v: V = std::array::from_fn(|j| {
                let k = 12 + 12 * i + 4 * j;
                f32::from_le_bytes(t[k..k + 4].try_into().unwrap())
            });
            ensure(
                v.iter().all(|x| x.is_finite() && x.abs() <= 1e6),
                "STEP 坐标超出预览范围",
            )?;
            let key = v.map(|x| ((x as f64) * 100_000.).round() as i64);
            tri[i] = *index.entry(key).or_insert_with(|| {
                points.push(v);
                points.len() - 1
            });
        }
        let [a, c, d] = tri.map(|i| points[i]);
        let n = cross(sub(c, a), sub(d, a));
        if dot(n, n) <= 1e-18 {
            continue;
        }
        for (i, j) in [(tri[0], tri[1]), (tri[1], tri[2]), (tri[2], tri[0])] {
            *edges.entry((i.min(j), i.max(j))).or_default() += if i < j { 1 } else { -1 };
        }
        faces.push(tri);
    }
    ensure(!faces.is_empty(), "没有可显示的三角面")?;
    let closed = edges.values().all(|v| *v == 0);
    Ok(Import {
        key,
        name,
        closed,
        solid: Solid {
            group: 4,
            material: 6,
            points,
            faces,
        },
    })
}
fn last() -> ResultX<Option<Import>> {
    let dir = library()?;
    let file = dir.join("WM100FX_Last.json");
    if !file.try_exists()? {
        return Ok(None);
    }
    let v: Value = serde_json::from_slice(&store::read(&file)?)?;
    let id = v["key"]
        .as_str()
        .filter(|s| good_id(s))
        .ok_or("缓存编号错误")?;
    if catalog::removed(id)? {
        return Ok(None);
    }
    Ok(Some(cached(id)?))
}
pub(super) fn original(id: &str) -> ResultX<(&'static str, Vec<u8>)> {
    ensure(good_id(id), "模型编号错误")?;
    let dir = library()?;
    let step = dir.join(format!("WM100FX_{id}.step"));
    let (ext, path) = if step.try_exists()? {
        ("step", step)
    } else {
        ("stl", dir.join(format!("WM100FX_{id}_source.stl")))
    };
    let raw = store::read(&path)?;
    ensure(store::sha(&raw) == id, "原件已更改，请重新导入。")?;
    Ok((ext, raw))
}
pub(super) fn cached(id: &str) -> ResultX<Import> {
    let (ext, _) = original(id)?;
    let dir = library()?;
    let b = store::read(&dir.join(format!("WM100FX_{id}.stl")))?;
    for f in [
        format!("WM100FX_Meta_{id}.json"),
        "WM100FX_Last.json".into(),
    ] {
        let p = dir.join(f);
        if !p.try_exists()? {
            continue;
        }
        let v: Value = serde_json::from_slice(&store::read(&p)?)?;
        if v["key"] != id {
            continue;
        }
        ensure(v["mesh"] == store::sha(&b), "网格缓存已更改，请重新导入。")?;
        if ext == "step" {
            let label = catalog::display_name(id, v["label"].as_str().unwrap_or(ext), false)?;
            if let Some(m) = repaired(id, &b, &label)? {
                return Ok(m);
            }
        }
        return decode(
            &b,
            id.into(),
            catalog::display_name(id, v["label"].as_str().unwrap_or(ext), false)?,
        );
    }
    // Before 1.9 only Last.json stored a mesh digest. Rebuild from the verified STEP.
    Err("请在设计器中重新载入旧版原件。".into())
}
fn stl_binary(raw: &[u8]) -> ResultX<Vec<u8>> {
    if stl_count(raw).is_ok() {
        return Ok(raw.to_vec());
    }
    let mut buf = vec![0; 84];
    let mut count = 0u32;
    let mut idx = 0;
    for l in std::str::from_utf8(raw)
        .map_err(|_| "STL 数据无效")?
        .lines()
    {
        let mut parts = l.split_whitespace();
        match parts.next() {
            Some("facet") => {
                ensure(idx == 0, "STL 面数据不完整")?;
                idx = 1;
                buf.extend([0u8; 12]);
            }
            Some("vertex") => {
                ensure((1..=3).contains(&idx), "STL 顶点数量不符")?;
                for _ in 0..3 {
                    buf.extend(
                        parts
                            .next()
                            .ok_or("STL 顶点不完整")?
                            .parse::<f32>()?
                            .to_le_bytes(),
                    )
                }
                idx += 1
            }
            Some("endfacet") => {
                ensure(idx == 4, "STL 三角面不完整")?;
                idx = 0;
                buf.extend([0u8; 2]);
                count += 1;
            }
            _ => (),
        }
    }
    ensure(idx == 0, "STL 文件不完整")?;
    buf[80..84].copy_from_slice(&count.to_le_bytes());
    stl_count(&buf)?;
    Ok(buf)
}
struct Temp(PathBuf);
impl Drop for Temp {
    fn drop(&mut self) {
        let _ = fs::remove_file(&self.0);
    }
}
fn convert(path: &Path, abort: &AtomicBool) -> ResultX<Import> {
    let meta = fs::metadata(path)?;
    ensure(
        meta.is_file() && meta.len() > 32 && meta.len() <= 160 * 1024 * 1024,
        "请选择不超过 160 MB 的有效模型",
    )?;
    let src = fs::read(path)?;
    let id = store::sha(&src);
    let name = path.file_name().unwrap().to_string_lossy().to_string();
    if path
        .extension()
        .is_some_and(|s| s.eq_ignore_ascii_case("stl"))
    {
        let b = stl_binary(&src)?;
        let imported = decode(&b, id.clone(), name)?;
        keep(&format!("WM100FX_{id}_source.stl"), &src)?;
        return register(imported, &b, "stl");
    }
    let (worker, _locks) = engine()?;
    let dir = library()?;
    let input = format!("WM100FX_{id}.step");
    keep(&input, &src)?;
    let source = dir.join(input);
    let _opened = store::open(&source)?;

    let b = tessellate(&worker, &source, &dir, abort)?;
    let imported = decode(&b, id.clone(), name)?;
    let base = register(imported, &b, "step")?;
    if base.closed {
        return Ok(base);
    }
    if let Ok(Some(rebuilt)) = retry_mesh(&base, &src, &b, &worker, abort) {
        return Ok(rebuilt);
    }
    ensure(!abort.load(Ordering::Acquire), "STEP 转换已取消")?;
    Ok(base)
}

// A derived cache never replaces an original asset, the original STL or its pins.
fn extra_name(key: &str, raw: &[u8]) -> String {
    let revision = store::sha(format!("cone-1-{key}-{}", store::sha(raw)).as_bytes());
    format!("WM100FX_{revision}.seam")
}
fn repaired(key: &str, raw: &[u8], label: &str) -> ResultX<Option<Import>> {
    let path = library()?.join(extra_name(key, raw));
    if !path.try_exists()? {
        return Ok(None);
    }
    let data = store::read(&path)?;
    ensure(
        data.len() > 64 && store::sha(&data[64..]).as_bytes() == &data[..64],
        "修复网格的校验未通过，请重新导入原件。",
    )?;
    let m = decode(&data[64..], key.into(), label.into())?;
    ensure(m.closed, "已修复的网格不闭合。")?;
    Ok(Some(m))
}

fn retry_mesh(
    base: &Import,
    src: &[u8],
    original_mesh: &[u8],
    worker: &Path,
    abort: &AtomicBool,
) -> ResultX<Option<Import>> {
    if let Some(hit) = repaired(&base.key, original_mesh, &base.name)? {
        return Ok(Some(hit));
    }
    let Some(data) = cones::alternate(src) else {
        return Ok(None);
    };
    ensure(!abort.load(Ordering::Acquire), "已取消")?;
    let dir = library()?;
    let stamp = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)?
        .as_nanos();
    let input = dir.join(format!("WM100FX_seam_{}_{stamp}.step", std::process::id()));
    fs::File::create_new(&input)?;
    let source = Temp(input);
    fs::write(&source.0, data)?;
    let _lock = store::open(&source.0)?;
    let output = tessellate(worker, &source.0, &dir, abort)?;
    let out = decode(&output, base.key.clone(), base.name.clone())?;
    if !out.closed {
        return Ok(None);
    }
    // Same Cartesian envelope to within two chord tolerances.
    let envelope = |mesh: &Solid| {
        let mut limits = [[f32::INFINITY; 3], [f32::NEG_INFINITY; 3]];
        for p in &mesh.points {
            for i in 0..3 {
                limits[0][i] = limits[0][i].min(p[i]);
                limits[1][i] = limits[1][i].max(p[i]);
            }
        }
        limits
    };
    let lhs = envelope(&base.solid);
    let rhs = envelope(&out.solid);
    if (0..2).any(|m| (0..3).any(|k| (lhs[m][k] - rhs[m][k]).abs() > 0.061)) {
        return Ok(None);
    }
    let mut cache = store::sha(&output).into_bytes();
    cache.extend_from_slice(&output);
    keep(&extra_name(&base.key, original_mesh), &cache)?;
    Ok(Some(out))
}

pub(super) fn review_asset(key: &str, abort: &AtomicBool) -> ResultX<Import> {
    let m = cached(key)?;
    if !m.closed {
        let (kind, src) = original(key)?;
        if kind == "step" {
            let (worker, _locks) = engine()?;
            let b = store::read(&library()?.join(format!("WM100FX_{key}.stl")))?;
            if let Some(valid) = retry_mesh(&m, &src, &b, &worker, abort)? {
                return Ok(valid);
            }
        }
    }
    Ok(m)
}

fn tessellate(worker: &Path, source: &Path, dir: &Path, abort: &AtomicBool) -> ResultX<Vec<u8>> {
    let pid = std::process::id();
    let now = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)?
        .as_nanos();
    let temp = Temp(dir.join(format!("WM100FX_{pid}_{now}.tmp")));
    let result = Temp(temp.0.with_extension("stl"));
    fs::File::create_new(&temp.0)?;
    let mut child = Command::new(&worker)
        .current_dir(worker.parent().unwrap())
        .arg("--input")
        .arg(&source)
        .arg("--output")
        .arg(&result.0)
        .arg("--temp")
        .arg(&temp.0)
        .args(["--deflection", "0.03", "--angle", "0.18"])
        .creation_flags(0x08000000)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()?;
    let start = Instant::now();
    let ok = loop {
        if let Some(status) = child.try_wait()? {
            break status.success();
        }
        if abort.load(Ordering::Acquire) || start.elapsed() > Duration::from_secs(150) {
            let _ = child.kill();
            let _ = child.wait();
            return Err("STEP 转换已取消或超时".into());
        }
        thread::sleep(Duration::from_millis(40));
    };
    ensure(ok, "无法解析该 STEP，请检查文件内容及实体。")?;
    store::read(&result.0)
}
fn register(imported: Import, b: &[u8], ext: &str) -> ResultX<Import> {
    let dir = library()?;
    let id = &imported.key;
    keep(&format!("WM100FX_{id}.stl"), b)?;
    let record =
        json!({"key":id,"label":imported.name,"mesh":store::sha(b),"type":ext}).to_string();
    let meta = format!("WM100FX_Meta_{id}.json");
    if !dir.join(&meta).try_exists()? {
        keep(&meta, record.as_bytes())?
    }
    let file = dir.join("WM100FX_Last.json");
    let old = if file.try_exists()? {
        Some(store::hash(&file)?)
    } else {
        None
    };
    store::replace_file(
        &file,
        &dir.join("WM100FX_Last.tmp"),
        record.as_bytes(),
        &store::sha(record.as_bytes()),
        old.as_deref(),
    )?;
    Ok(imported)
}
impl Viewer {
    pub fn stop(&mut self) {
        self.review_cancel.store(true, Ordering::Release);
        if let Some(job) = self.review_job.take() {
            let _ = job.join();
        }
        self.inspector = None;
        self.cancel.store(true, Ordering::Release);
        if let Some(job) = self.job.take() {
            let _ = job.join();
        }
    }
    pub(super) fn load(&mut self, cmd: &str, v: &Value) -> ResultX<Value> {
        if cmd == "placement.open" || cmd == "placement.import" {
            ensure(self.job.is_none(), "已有文件正在转换")?;
            let path = if cmd == "placement.import" {
                path_from(v)?
            } else {
                let id = v["key"].as_str().ok_or("请选择本机原件")?;
                if v["legacy"] == true {
                    catalog::legacy_source(id)?
                } else {
                    ensure(good_id(id), "文件编号无效")?;
                    let dir = library()?;
                    if !dir.join(format!("WM100FX_Meta_{id}.json")).try_exists()?
                        && cached(id).is_err()
                    {
                        original(id)?;
                        dir.join(format!("WM100FX_{id}.step"))
                    } else {
                        let source = cached(id)?;
                        if !source.closed && dir.join(format!("WM100FX_{id}.step")).is_file() {
                            // A part from an older library may be opened before its plan.
                            self.adding_asset = false;
                            self.cancel = Arc::new(AtomicBool::new(false));
                            let abort = self.cancel.clone();
                            let key = id.to_owned();
                            self.job = Some(
                                thread::Builder::new()
                                    .name("wm-check-asset".into())
                                    .spawn(move || review_asset(&key, &abort))?,
                            );
                            return Ok(json!({"busy":true}));
                        }
                        self.current = Some(source);
                        return Ok(
                            json!({"busy":false,"file":self.current.as_ref().map(|m|m.info())}),
                        );
                    }
                }
            };
            self.adding_asset = cmd == "placement.import";
            self.cancel = Arc::new(AtomicBool::new(false));
            let cancel = self.cancel.clone();
            self.job = Some(
                thread::Builder::new()
                    .name("wm-step".into())
                    .spawn(move || convert(&path, &cancel))?,
            );
        } else if cmd == "placement.reopen" && self.current.is_none() && self.job.is_none() {
            self.current = last()?;
        }
        if self.job.as_ref().is_some_and(|h| h.is_finished()) {
            let mut model = self.job.take().unwrap().join().map_err(|_| "解析中断")??;
            model.name = catalog::display_name(&model.key, &model.name, self.adding_asset)?;
            self.components.borrow_mut().remove(&model.key);
            self.gauge_cache.replace(None);
            self.current = Some(model);
        }
        Ok(json!({"busy":self.job.is_some(),"file":self.current.as_ref().map(|m|m.info())}))
    }
}
