//! Locate the official STEP converter relative to the plugin and running Hub.
//! Never execute in a discovered directory. Only allow pinned bytes into the cache.
use crate::{
    mount::library,
    platform,
    store::{self, ensure, ResultX},
};
use std::{
    fs,
    io::Read,
    path::{Path, PathBuf},
};

const WORKER: &str = "stp_to_stl_worker.exe";
const ZIP_SHA: &str = "a238d65cdbbcd10de3314c93c70f620599d8fe26b40b41036b48a733aa033179";
type Engine = (PathBuf, Vec<fs::File>);

// Hold read locks until the worker exits. Reject unexpected files even when
// reusing a complete, previously verified cache on a moved installation.
fn verified(cache: &Path) -> ResultX<Option<Engine>> {
    store::tree(cache)?;
    let expected = store::engine_files();
    let mut locks = Vec::new();
    for entry in fs::read_dir(cache)? {
        let path = entry?.path();
        let name = path
            .file_name()
            .and_then(|s| s.to_str())
            .unwrap_or_default();
        let hash = expected
            .get(name)
            .and_then(|v| v.as_str())
            .ok_or_else(|| format!("STEP 转换缓存含未知文件，已停止。{}", path.display()))?;
        locks.push(store::open(&path)?);
        ensure(
            store::hash(&path)? == hash,
            &format!("STEP 转换缓存校验失败，已停止。{}", path.display()),
        )?;
    }
    Ok((locks.len() == expected.len()).then(|| (cache.join(WORKER), locks)))
}

fn install(cache: &Path, mut bytes: impl FnMut(&str) -> ResultX<Vec<u8>>) -> ResultX<Engine> {
    for (name, pin) in store::engine_files() {
        let target = cache.join(name);
        if target.try_exists()? {
            continue;
        }
        let data = bytes(name)?;
        let digest = pin.as_str().ok_or("STEP 组件清单无效。")?;
        ensure(
            store::sha(&data) == digest,
            &format!("转换组件版本不匹配或文件已损坏（{name}）。"),
        )?;
        store::replace_file(
            &target,
            &cache.join(format!("extract-{}.tmp", std::process::id())),
            &data,
            digest,
            None,
        )?;
    }
    verified(cache)?.ok_or_else(|| "STEP 转换缓存不完整。".into())
}

fn from_package(path: &Path, cache: &Path) -> ResultX<Engine> {
    #[cfg(feature = "native-preview")]
    let raw = store::pinned_resource(path, ZIP_SHA)?;
    #[cfg(not(feature = "native-preview"))]
    let raw = {
        let data = store::read(path)?;
        ensure(
            store::sha(&data) == ZIP_SHA,
            "官方 STEP 转换包版本不匹配或文件已损坏。",
        )?;
        data
    };
    let mut zip = zip::ZipArchive::new(std::io::Cursor::new(raw))?;
    install(cache, |name| {
        let mut data = Vec::new();
        zip.by_name(&format!("bin/win32-x64/{name}"))?
            .read_to_end(&mut data)?;
        Ok(data)
    })
}

pub(crate) fn engine() -> ResultX<Engine> {
    static PREPARE: std::sync::Mutex<()> = std::sync::Mutex::new(());
    let _guard = PREPARE
        .lock()
        .map_err(|_| "STEP 组件初始化中断，请重启 Hub。")?;
    // STEP conversion only needs the host directory. A backup or a pending
    // recovery must not be opened as a side effect of looking up a converter.
    #[cfg(feature = "native-preview")]
    let hub = platform::resource_directory()?;
    #[cfg(not(feature = "native-preview"))]
    let hub = platform::hub_directory(&std::env::current_exe()?)?;
    let cache = library()?.parent().unwrap().join("Engine-1.0.0-a238d65c");
    fs::create_dir_all(&cache)?;
    if let Some(engine) = verified(&cache)? {
        return Ok(engine);
    }

    let sample = hub.join("extension/sample");
    let mut roots = platform::extension_roots(&hub);
    roots.push(sample.clone());
    let mut bins = Vec::new();
    let mut packages = Vec::new();
    let mut problem = None;
    for root in roots {
        let entries = match fs::read_dir(&root) {
            Ok(entries) => entries,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => continue,
            Err(e) => {
                problem.get_or_insert_with(|| format!("无法读取 {}（{e}）。", root.display()));
                continue;
            }
        };
        for item in entries {
            let entry = match item {
                Ok(entry) => entry,
                Err(e) => {
                    problem.get_or_insert_with(|| format!("无法读取 {}（{e}）。", root.display()));
                    continue;
                }
            };
            let file = entry.file_name().to_string_lossy().to_ascii_lowercase();
            if !file.starts_with("official_step_mesh") {
                continue;
            }
            let p = entry.path();
            if file.ends_with(".xrext") {
                packages.push(p);
            } else if p.is_dir() {
                bins.push(p.join("bin/win32-x64"));
            }
        }
    }

    // A renamed package or versioned directory is only a candidate. Verify all
    // 26 payload files independently of its name, or verify the entire package.
    for bin in bins {
        match install(&cache, |name| store::read(&bin.join(name))) {
            Ok(engine) => return Ok(engine),
            Err(e) => {
                problem.get_or_insert_with(|| format!("{}（{}）", e, bin.display()));
            }
        }
    }
    for path in packages {
        match from_package(&path, &cache) {
            Ok(engine) => return Ok(engine),
            Err(e) => {
                problem.get_or_insert_with(|| format!("{}（{}）", e, path.display()));
            }
        }
    }
    let why = problem.unwrap_or_else(|| {
        format!(
            "未找到官方 STEP 转换组件。已查找插件库及 {}。",
            sample.display()
        )
    });
    Err(format!("{why} 请在 Hub 中安装或修复官方 STEP 转换组件 1.0.0，或改用 STL。").into())
}
