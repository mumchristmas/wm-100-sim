#![allow(dead_code)]
use crate::platform::*;
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File, OpenOptions},
    io::{Read, Write},
    os::windows::{
        fs::{MetadataExt, OpenOptionsExt},
        io::AsRawHandle,
    },
    path::{Path, PathBuf},
    sync::OnceLock,
};
use windows_sys::Win32::Storage::FileSystem::*;
pub type ResultX<T> = std::result::Result<T, Box<dyn std::error::Error + Send + Sync>>;
const STAMP: &[u8] = b"WM100FX 1.3.1 WaterCooling 32 399e33d9c585110791dee2b6\n";
const SET: &str = "WaterCooling-1.3.1-399e33d9c585";
const FOLDERS: [&str; 4] = ["CNCSim_fixture", "collision_model", "config", "fixture"];
fn pins() -> &'static Value {
    static PIN: OnceLock<Value> = OnceLock::new();
    PIN.get_or_init(|| {
        serde_json::from_str(include_str!("../pins.json")).expect("pinned inventory")
    })
}
/// Read a known resource relative to the running host. In the native
/// build the caller can read a cloud-backed SDK, but only *pinned bytes* leave
/// this function. Never use this lookup for the guard or writable directories.
#[cfg(feature = "native-preview")]
fn resource_bytes(path: &Path) -> ResultX<Vec<u8>> {
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    let file = File::open(path).map_err(|e| format!("无法读取 Hub 组件 {name}（{e}）"))?;
    let meta = file.metadata()?;
    ensure(
        meta.is_file() && meta.len() <= 268435456,
        "Hub 组件大小异常。",
    )?;
    let mut buf = Vec::new();
    file.take(268435457).read_to_end(&mut buf)?;
    Ok(buf)
}

#[cfg(feature = "native-preview")]
pub fn pinned_resource(path: &Path, expected: &str) -> ResultX<Vec<u8>> {
    let name = path.file_name().unwrap_or_default().to_string_lossy();
    let buf = resource_bytes(path)?;
    ensure(
        sha(&buf) == expected,
        &format!("组件 {name} 与已验证的 Hub 不符，已暂停同步。"),
    )?;
    Ok(buf)
}

// Cache only the display profile. Every publication revalidates the inventory.
// Select ONE inventory from the executable. Never accept a mix of SDK and GA.
#[cfg(feature = "native-preview")]
static PROFILE: std::sync::atomic::AtomicU8 = std::sync::atomic::AtomicU8::new(0);
#[cfg(feature = "native-preview")]
const WM_ONLY_134: u8 = 3; // Release build with an incomplete AirCooling resource set
#[cfg(feature = "native-preview")]
const WM_ONLY_133: u8 = 1;
#[cfg(feature = "native-preview")]
const WM_XM_134: u8 = 2;
#[cfg(feature = "native-preview")]
pub fn air_missing() -> bool {
    PROFILE.load(std::sync::atomic::Ordering::Acquire) == WM_ONLY_134
}
#[cfg(feature = "native-preview")]
pub fn release_133() -> bool {
    PROFILE.load(std::sync::atomic::Ordering::Acquire) != 0
}
#[cfg(feature = "native-preview")]
pub fn air_ready() -> bool {
    PROFILE.load(std::sync::atomic::Ordering::Acquire) == WM_XM_134
}
#[cfg(feature = "native-preview")]
pub fn air_resource(name: &str) -> ResultX<Vec<u8>> {
    let path = resource_directory()?.join("resource/MachineModel/AirCooling");
    let expected = pins()["native_134"]["air"][name]
        .as_str()
        .ok_or("缺少 XM-100 资源清单")?;
    pinned_resource(&path.join(name), expected)
}
#[cfg(feature = "native-preview")]
pub fn check_native() -> ResultX<()> {
    let hub = resource_directory()?;
    let deck = hub.join("resource/MachineModel/WaterCooling");
    let dev = &pins()["native_preview"];
    let release = &pins()["native_release"]["binaries"];
    let exe = "XrizoHub.exe";
    let fingerprint = sha(&resource_bytes(&hub.join(exe))?);
    let current = &pins()["native_134"];
    let (binaries, mut profile) = if current["binaries"][exe].as_str() == Some(&fingerprint) {
        (&current["binaries"], WM_XM_134)
    } else if release[exe].as_str() == Some(&fingerprint) {
        (release, WM_ONLY_133)
    } else {
        (&dev["binaries"], 0)
    };
    for (root, set) in [
        (&hub, binaries),
        (&deck, &pins()["standard"]["files"]),
        (&deck, &dev["separate_parts"]),
    ] {
        for (k, h) in set.as_object().ok_or("缺少 Hub 资源清单")? {
            let expected = h.as_str().ok_or("缺少文件摘要")?;
            if k == exe && root == &hub {
                ensure(
                    fingerprint == expected,
                    "Hub 主程序与已验证版本不符，已暂停同步。",
                )?;
            } else {
                pinned_resource(&root.join(k), expected)?;
            }
        }
    }
    // An unavailable XM asset must not disable WM designs. Never use the WM
    // table as a substitute when an existing XM plan is reopened.
    if profile == WM_XM_134
        && !current["air"].as_object().is_some_and(|files| {
            files.len() == 5 && files.keys().all(|name| air_resource(name).is_ok())
        })
    {
        profile = WM_ONLY_134;
    }
    PROFILE.store(profile, std::sync::atomic::Ordering::Release);
    Ok(())
}
pub fn ensure(ok: bool, reason: &str) -> ResultX<()> {
    if ok {
        Ok(())
    } else {
        Err(reason.to_owned().into())
    }
}
pub fn sha(v: &[u8]) -> String {
    format!("{:x}", Sha256::digest(v))
}
fn plain_dir(p: &Path) -> ResultX<()> {
    let a = fs::symlink_metadata(p)?.file_attributes();
    ensure(
        (a & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) == FILE_ATTRIBUTE_DIRECTORY,
        "目录缺失或存在重定向，已暂停。",
    )
}
pub fn tree(p: &Path) -> ResultX<()> {
    ensure(
        p.is_absolute()
            && !p
                .components()
                .any(|x| matches!(x, std::path::Component::ParentDir)),
        "路径异常",
    )?;
    for dir in p.ancestors() {
        plain_dir(dir)?
    }
    Ok(())
}
pub(crate) fn create(p: &Path) -> ResultX<()> {
    if !p.try_exists()? {
        if let Some(parent) = p.parent() {
            create(parent)?
        }
        match fs::create_dir(p) {
            Err(e) if e.kind() == std::io::ErrorKind::AlreadyExists => (),
            r => r?,
        }
    }
    plain_dir(p)
}
pub(crate) fn regular(file: &File) -> ResultX<()> {
    let mut i: BY_HANDLE_FILE_INFORMATION = unsafe { std::mem::zeroed() };
    ensure(
        unsafe { GetFileInformationByHandle(file.as_raw_handle(), &mut i) } != 0
            && i.nNumberOfLinks == 1
            && i.dwFileAttributes
                & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_DEVICE | FILE_ATTRIBUTE_REPARSE_POINT)
                == 0,
        "资源需要是独立的普通文件，已停止写入。",
    )
}
pub fn open(p: &Path) -> ResultX<File> {
    let f = OpenOptions::new()
        .read(true)
        .share_mode(FILE_SHARE_READ)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(p)
        .map_err(|e| {
            format!(
                "未能读取 {}（{}）",
                p.file_name().unwrap_or_default().to_string_lossy(),
                e
            )
        })?;
    regular(&f)?;
    Ok(f)
}
pub fn read(p: &Path) -> ResultX<Vec<u8>> {
    let mut f = open(p)?;
    ensure(f.metadata()?.len() <= 268435456, "资源大小异常")?;
    let mut b = Vec::new();
    f.read_to_end(&mut b)?;
    Ok(b)
}
pub fn hash(p: &Path) -> ResultX<String> {
    Ok(sha(&read(p)?))
}
// MoveFileExW does not add the verbatim path prefix that Rust's fs APIs use
// beyond MAX_PATH. Resolve the already checked parent, never the destination
// (it may not exist and must not redirect the rename through a link).
pub(crate) fn move_path(p: &Path) -> ResultX<Vec<u16>> {
    let ordinary = wide(p);
    if ordinary.len() <= 260 {
        return Ok(ordinary);
    }
    let parent = p.parent().ok_or("未找到文件目录")?;
    let name = p.file_name().ok_or("文件名无效")?;
    Ok(wide(fs::canonicalize(parent)?.join(name)))
}
fn install(
    target: &Path,
    stage: &Path,
    data: &[u8],
    expected: &str,
    prior: Option<&str>,
) -> ResultX<()> {
    tree(stage.parent().unwrap())?;
    tree(target.parent().unwrap())?;
    if stage.try_exists()? {
        drop(open(stage)?);
        fs::remove_file(stage)?
    }
    let mut f = OpenOptions::new()
        .create_new(true)
        .write(true)
        .share_mode(0)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(stage)?;
    f.write_all(data)?;
    f.sync_all()?;
    drop(f);
    ensure(hash(stage)? == expected, "写入校验失败")?;
    let valid = match prior {
        Some(old) => hash(target)? == old,
        None => !target.try_exists()?,
    };
    ensure(valid, "安装时文件发生变化，已暂停。")?;
    let flags = MOVEFILE_WRITE_THROUGH
        | if prior.is_some() {
            MOVEFILE_REPLACE_EXISTING
        } else {
            0
        };
    let src = move_path(stage)?;
    let dst = move_path(target)?;
    if unsafe { MoveFileExW(src.as_ptr(), dst.as_ptr(), flags) } == 0 {
        return Err(std::io::Error::last_os_error().into());
    }
    ensure(hash(target)? == expected, "文件更新后校验失败")
}
pub fn inspect(base: &Path) -> ResultX<usize> {
    inspect_specific(base, &pins()["test"])
}
pub fn inspect_specific(base: &Path, allowed: &Value) -> ResultX<usize> {
    tree(base)?;
    let files = pins()["standard"]["files"].as_object().unwrap();
    let mut count = 0;
    for folder in FOLDERS {
        let sub = base.join(folder);
        plain_dir(&sub)?;
        for item in fs::read_dir(sub)? {
            let k = format!("{}/{}", folder, item?.file_name().to_string_lossy());
            ensure(
                files.contains_key(&k),
                &format!("检测到未识别文件 {k}，未覆盖。"),
            )?;
        }
    }
    for (k, v) in files {
        let actual = hash(&base.join(k))?;
        if v.as_str() != Some(&actual) {
            ensure(
                allowed[k].as_str() == Some(&actual),
                &format!("文件 {k} 与本版原厂记录不一致，未覆盖。"),
            )?;
            count += 1
        }
    }
    Ok(count)
}
pub struct Vault {
    pub path: PathBuf,
}
impl Vault {
    pub fn original(&self) -> PathBuf {
        self.path.join("Original")
    }
    pub fn record(&self) -> PathBuf {
        self.path.join("active.txt")
    }
    pub fn seal(&self) -> PathBuf {
        self.path.join("verified.txt")
    }
    pub fn lock(&self) -> ResultX<File> {
        create(&self.path)?;
        tree(&self.path)?;
        let f = OpenOptions::new()
            .read(true)
            .write(true)
            .create(true)
            .truncate(false)
            .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
            .share_mode(0)
            .open(self.path.join("operation.lock"))
            .map_err(|e| format!("夹具库不可用或正在切换（{e}）"))?;
        regular(&f)?;
        Ok(f)
    }
    pub fn verify(&self) -> ResultX<()> {
        tree(&self.path)?;
        ensure(
            self.seal().try_exists()?
                && read(&self.seal())? == STAMP
                && inspect(&self.original())? == 0,
            "备份完整性校验失败。已有文件已保留。",
        )
    }
    pub fn prepare(&self, source: &Path) -> ResultX<()> {
        if self.seal().try_exists()? {
            return self.verify();
        }
        ensure(
            !self.record().try_exists()? && inspect(source)? == 0,
            "仅能从校验通过的原厂文件建立备份。",
        )?;
        let folder = self.original();
        create(&folder)?;
        for d in FOLDERS {
            create(&folder.join(d))?
        }
        for (k, h) in pins()["standard"]["files"].as_object().unwrap() {
            let file = folder.join(k);
            let fingerprint = h.as_str().unwrap();
            if !file.try_exists()? {
                install(
                    &file,
                    &self.path.join("backup.tmp"),
                    &read(&source.join(k))?,
                    fingerprint,
                    None,
                )?;
            }
            ensure(hash(&file)? == fingerprint, "已有备份内容不同，未覆盖。")?;
        }
        ensure(
            inspect(&folder)? == 0 && inspect(source)? == 0,
            "备份与原厂记录不一致。",
        )?;
        install(
            &self.seal(),
            &self.path.join("seal.tmp"),
            STAMP,
            &sha(STAMP),
            None,
        )?;
        self.verify()
    }
    pub fn preference(&self) -> ResultX<Option<String>> {
        let f = self.path.join("choice-v2.txt");
        if !f.try_exists()? {
            return Ok(None);
        }
        match read(&f)?.as_slice() {
            b"factory\n" => Ok(Some("factory".into())),
            b"h35\n" => Ok(Some("h35".into())),
            b if b.starts_with(b"step:")
                && crate::mount::good_id(std::str::from_utf8(&b[5..])?) =>
            {
                Ok(Some(std::str::from_utf8(&b[5..])?.into()))
            }
            _ => Err("夹具偏好损坏，请选择恢复原厂。".into()),
        }
    }
    pub fn set_choice(&self, h35: bool) -> ResultX<()> {
        let value: &[u8] = if h35 { b"h35\n" } else { b"factory\n" };
        self.set_selection(value)
    }
    pub fn set_selection(&self, value: &[u8]) -> ResultX<()> {
        let file = self.path.join("choice-v2.txt");
        let old = if file.try_exists()? {
            Some(hash(&file)?)
        } else {
            None
        };
        if old.as_deref() != Some(&sha(value)) {
            install(
                &file,
                &self.path.join("choice.tmp"),
                value,
                &sha(value),
                old.as_deref(),
            )?
        }
        Ok(())
    }
}
pub struct Site {
    pub hub: PathBuf,
    pub deck: PathBuf,
    pub protected: Vault,
}
impl Site {
    pub fn new() -> ResultX<Self> {
        Self::from_image(&std::env::current_exe()?)
    }
    pub fn from_image(image: &Path) -> ResultX<Self> {
        let hub = hub_directory(image)?;
        let deck = hub.join("resource/MachineModel/WaterCooling");
        // Keep recovery on the same volume as the targets for atomic moves.
        let mut protected = Vault {
            path: hub.join("WM100FX").join(SET),
        };
        // Earlier releases placed the vault two levels above this specific
        // layout. Only reuse an existing vault there; never create one there.
        if !protected.path.try_exists()? {
            if let Some(base) = hub.ancestors().nth(2) {
                if same(&hub, &base.join("Xhorse/XrizoHub")) {
                    let legacy = Vault {
                        path: base.join("WM100FX").join(SET),
                    };
                    if legacy.seal().try_exists()? || legacy.record().try_exists()? {
                        legacy.verify()?;
                        protected = legacy;
                    }
                }
            }
        }
        Ok(Self {
            hub,
            deck,
            protected,
        })
    }
    pub fn binaries(&self) -> ResultX<()> {
        tree(&self.deck)?;
        for (k, h) in pins()["standard"]["binaries"].as_object().unwrap() {
            ensure(
                Some(hash(&self.hub.join(k))?.as_str()) == h.as_str(),
                "当前 Hub 与支持的 1.3.1 水冷版不一致。已保留原厂文件。",
            )?
        }
        Ok(())
    }
    pub fn verify_clean(&self) -> ResultX<()> {
        self.binaries()?;
        if self.protected.path.try_exists()? {
            tree(&self.protected.path)?;
            if self.protected.seal().try_exists()? {
                self.protected.verify()?
            }
        }
        ensure(
            !self.protected.record().try_exists()? && inspect(&self.deck)? == 0,
            "检测到上次会话未完成。请先在此处恢复原厂。",
        )
    }
}
pub fn user_backup() -> ResultX<Vault> {
    Ok(Vault {
        path: local_data()?
            .join("WM100-HubBackups/WaterCooling/1.3.1")
            .join(format!("WM100FX_{SET}")),
    })
}
pub fn stamp() -> &'static [u8] {
    STAMP
}
pub fn replace_file(
    p: &Path,
    stage: &Path,
    want: &[u8],
    expected: &str,
    old: Option<&str>,
) -> ResultX<()> {
    install(p, stage, want, expected, old)
}
pub fn engine_files() -> &'static serde_json::Map<String, Value> {
    pins()["step_engine"].as_object().unwrap()
}
pub fn changes() -> &'static serde_json::Map<String, Value> {
    pins()["test"].as_object().unwrap()
}
pub fn factory_hash(k: &str) -> &'static str {
    pins()["standard"]["files"][k].as_str().unwrap()
}

// Exercise the same image-to-installation mapping used by release binaries,
// without impersonating a host or starting a Hub process.
#[cfg(all(test, not(any(feature = "isolated", feature = "replica"))))]
#[test]
fn resolve_moved_host() {
    let root = std::env::temp_dir().join(format!("夹具 目录验证-{}", std::process::id()));
    fs::create_dir(&root).unwrap();
    let result = std::panic::catch_unwind(|| {
        let site = Site::from_image(&root.join("XrizoHub.exe")).unwrap();
        assert_eq!(site.hub, root);
        assert_eq!(site.deck, root.join("resource/MachineModel/WaterCooling"));
        assert_eq!(site.protected.path, root.join("WM100FX").join(SET));
        assert!(Site::from_image(&root.join("another.exe")).is_err());
        assert!(Site::from_image(Path::new("XrizoHub.exe")).is_err());
        assert!(site.binaries().is_err());
        let (process, image) = host_handle(std::process::id()).unwrap();
        assert!(process.running());
        assert!(same(&image, &std::env::current_exe().unwrap()));
        assert!(same(&module_dir().unwrap(), image.parent().unwrap()));
    });
    fs::remove_dir(&root).unwrap();
    if let Err(panic) = result {
        std::panic::resume_unwind(panic);
    }
}
