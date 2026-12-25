//! We own a specific file, not a prefix, label or even a copy of our own ZIP.
//! No enumeration of the shared directory. Derive each leaf from a validated
//! private receipt and confirm the NTFS identity and SHA-256 before retiring it.
use super::*;
use sha2::{Digest, Sha256};
use std::{
    fs::{self, File, OpenOptions},
    io::{self, Seek, Write},
    mem::{size_of, zeroed},
    os::windows::{
        fs::{MetadataExt, OpenOptionsExt},
        io::AsRawHandle,
    },
    path::{Path, PathBuf},
};
use windows_sys::Win32::Storage::FileSystem::*;

const FORMAT: &str = "wm_fixture_native/library/1";
const CONFLICT: &str = "Hub 中的文件已被替换或修改，已保留。请另存方案，或移走冲突文件后重试。";
const DAMAGED: &str = "同步记录异常，未接管或删除任何夹具。";

fn private() -> ResultX<PathBuf> {
    Ok(platform::local_data()?.join("WM100FX-Placement/HubSync"))
}
fn mkdir(root: &Path) -> ResultX<()> {
    let parent = root
        .ancestors()
        .find(|p| p.exists())
        .ok_or("找不到上级目录。")?;
    store::tree(parent)?;
    store::create(root)?;
    store::tree(root)
}
pub(super) fn lock() -> ResultX<File> {
    let path = private()?;
    mkdir(&path)?;
    store::Vault { path }.lock()
}
fn plan_id(row: &Value) -> ResultX<&str> {
    row["id"]
        .as_str()
        .filter(|id| mount::good_id(id))
        .ok_or_else(|| DAMAGED.into())
}
fn file_name(id: &str, label: &str, uid: &str) -> ResultX<String> {
    let code = uid.replace('-', "");
    ensure(
        code.len() == 32
            && code.bytes().all(|b| b.is_ascii_hexdigit())
            && !label.is_empty()
            && label.chars().count() <= 64,
        DAMAGED,
    )?;
    let short: String = label
        .chars()
        .filter(|c| c.is_alphanumeric() || matches!(c, '_' | '-'))
        .take(24)
        .collect();
    Ok(format!(
        "WM100FX_{}_{}_{}.xrfixture",
        short,
        &id[..12],
        &code[..12]
    ))
}

struct Entry {
    id: String,
    library: PathBuf,
    receipt: PathBuf,
}
impl Entry {
    fn for_row(row: &Value) -> ResultX<Self> {
        let id = plan_id(row)?;
        Ok(Self {
            id: id.into(),
            library: platform::fixture_library()?,
            receipt: private()?.join(format!("{id}.json")),
        })
    }
    fn read(&self) -> ResultX<Value> {
        if !self.receipt.try_exists()? {
            return Ok(Value::Null);
        }
        store::tree(self.receipt.parent().unwrap())?;
        ensure(
            store::open(&self.receipt)?.metadata()?.len() < 32768,
            DAMAGED,
        )?;
        let state: Value =
            serde_json::from_slice(&store::read(&self.receipt)?).map_err(|_| DAMAGED)?;
        ensure(
            state["format"] == FORMAT
                && state["id"] == self.id
                && state.get("current").is_some()
                && state.get("pending").is_some(),
            DAMAGED,
        )?;
        for r in [&state["current"], &state["pending"]] {
            if r.is_null() {
                continue;
            }
            self.path(r)?;
        }
        Ok(state)
    }
    fn path(&self, r: &Value) -> ResultX<PathBuf> {
        let leaf = file_name(
            &self.id,
            r["label"].as_str().ok_or(DAMAGED)?,
            r["uid"].as_str().ok_or(DAMAGED)?,
        )?;
        ensure(
            r["file"] == leaf
                && r["id"] == self.id
                && r["name"].is_string()
                && r["key"].is_string()
                && ["sha256", "signature"]
                    .iter()
                    .all(|k| r[*k].as_str().is_some_and(mount::good_id)),
            DAMAGED,
        )?;
        Ok(self.library.join(leaf))
    }
    fn write(&self, current: &Value, pending: &Value) -> ResultX<()> {
        let bytes = serde_json::to_vec(&json!({"format":FORMAT,"id":self.id,
            "current":current,"pending":pending}))?;
        let old = if self.receipt.try_exists()? {
            Some(store::hash(&self.receipt)?)
        } else {
            None
        };
        store::replace_file(
            &self.receipt,
            &self.receipt.with_extension("tmp"),
            &bytes,
            &store::sha(&bytes),
            old.as_deref(),
        )
    }
    // If interrupted between publication and retirement, finish just this pair.
    // A user copy or replacement at either path is never eligible for removal.
    fn settle(&self) -> ResultX<Value> {
        let mut state = self.read()?;
        let pending = &state["pending"];
        if pending.is_null() {
            return Ok(state["current"].take());
        }
        let dest = self.path(pending)?;
        let current = &state["current"];
        ensure(
            current.is_null() || current["file"] != pending["file"],
            DAMAGED,
        )?;
        match lookup(&dest, pending, true)? {
            Match::Owned(_new) => {
                if !current.is_null() {
                    if let Match::Owned(old) = lookup(&self.path(current)?, current, true)? {
                        disposition(&old, true)?;
                    }
                }
                self.write(pending, &Value::Null)?;
                Ok(state["pending"].take())
            }
            _ => {
                if let Match::Owned(stage) = lookup(&part_path(&dest, pending)?, pending, true)? {
                    disposition(&stage, true)?;
                }
                self.write(current, &Value::Null)?;
                Ok(state["current"].take())
            }
        }
    }
}

fn key(f: &File) -> ResultX<String> {
    store::regular(f)?;
    // Creation time is not an identity. Recreating the same basename can
    // inherit an earlier file's creation time between staging and publication.
    let mut info: FILE_ID_INFO = unsafe { zeroed() };
    let ok = unsafe {
        GetFileInformationByHandleEx(
            f.as_raw_handle(),
            FileIdInfo,
            (&mut info as *mut FILE_ID_INFO).cast(),
            size_of::<FILE_ID_INFO>() as u32,
        )
    };
    let id = u128::from_le_bytes(info.FileId.Identifier);
    ensure(ok != 0 && id != 0, "当前磁盘不能确认文件身份，已暂停同步。")?;
    Ok(format!("{:016x}-{:032x}", info.VolumeSerialNumber, id))
}
fn hash_file(f: &mut File) -> ResultX<String> {
    f.rewind()?;
    ensure(f.metadata()?.len() <= 268435456, "夹具包大小异常。")?;
    let mut h = Sha256::new();
    io::copy(f, &mut h)?;
    Ok(format!("{:x}", h.finalize()))
}

fn part_path(dest: &Path, r: &Value) -> ResultX<PathBuf> {
    let nonce = r["stage"].as_u64().ok_or(DAMAGED)?;
    Ok(dest.with_extension(format!("{nonce:x}.part")))
}
fn change_time(f: &File) -> Option<i64> {
    let mut info: FILE_BASIC_INFO = unsafe { zeroed() };
    let ok = unsafe {
        GetFileInformationByHandleEx(
            f.as_raw_handle(),
            FileBasicInfo,
            (&mut info as *mut FILE_BASIC_INFO).cast(),
            size_of::<FILE_BASIC_INFO>() as u32,
        )
    };
    (ok != 0 && info.ChangeTime != 0).then_some(info.ChangeTime)
}
enum Match {
    Missing,
    Foreign,
    Owned(File),
}
fn lookup(path: &Path, r: &Value, mutating: bool) -> ResultX<Match> {
    if !path.parent().ok_or(DAMAGED)?.try_exists()? {
        return Ok(Match::Missing);
    }
    store::tree(path.parent().unwrap())?;
    let meta = match fs::symlink_metadata(path) {
        Ok(m) => m,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(Match::Missing),
        Err(e) => return Err(e.into()),
    };
    if !meta.is_file()
        || meta.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT != 0
        || r["size"] != meta.len()
    {
        return Ok(Match::Foreign);
    }
    let mut f = OpenOptions::new()
        .access_mode(FILE_GENERIC_READ | if mutating { DELETE } else { 0 })
        .share_mode(FILE_SHARE_READ)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(path)
        .map_err(|e| format!("无法核对 Hub 中的夹具，请关闭占用窗口后重试（{e}）。"))?;
    if store::regular(&f).is_err() || r["key"] != key(&f)? {
        return Ok(Match::Foreign);
    }
    // A cheap status refresh uses the file system change time (including
    // metadata changes). Every mutation rechecks the same locked handle.
    let changed = change_time(&f).is_none_or(|t| r["changeTime"] != t);
    if (mutating || changed) && r["sha256"] != hash_file(&mut f)? {
        return Ok(Match::Foreign);
    }
    if mutating
        && !xrfixture::matches_manifest(
            &f,
            r["uid"].as_str().ok_or(DAMAGED)?,
            r["name"].as_str().ok_or(DAMAGED)?,
        )
    {
        return Ok(Match::Foreign);
    }
    Ok(Match::Owned(f))
}
fn disposition(f: &File, delete: bool) -> ResultX<()> {
    let flag = FILE_DISPOSITION_INFO {
        DeleteFile: u8::from(delete),
    };
    if unsafe {
        SetFileInformationByHandle(
            f.as_raw_handle(),
            FileDispositionInfo,
            (&flag as *const FILE_DISPOSITION_INFO).cast(),
            size_of::<FILE_DISPOSITION_INFO>() as u32,
        )
    } == 0
    {
        return Err(io::Error::last_os_error().into());
    }
    Ok(())
}

// Atomic same-directory rename of this exact handle, never replace a path.
// Qt only sees a complete .xrfixture, even if it scans between two writes.
fn publish_file(f: &File, target: &Path) -> ResultX<()> {
    let name = store::move_path(target)?;
    let len = (name.len() - 1) * 2;
    let bytes = size_of::<FILE_RENAME_INFO>() + len;
    let mut words = vec![0usize; bytes.div_ceil(size_of::<usize>())];
    let ptr = words.as_mut_ptr().cast::<FILE_RENAME_INFO>();
    // Aligned, zero-initialized, with tail room for the UTF-16 name. The
    // ReplaceIfExists/Flags union stays zero and RootDirectory stays NULL.
    let ok = unsafe {
        (*ptr).FileNameLength = len as u32;
        std::ptr::copy_nonoverlapping(
            name.as_ptr(),
            std::ptr::addr_of_mut!((*ptr).FileName).cast::<u16>(),
            name.len(),
        );
        SetFileInformationByHandle(f.as_raw_handle(), FileRenameInfo, ptr.cast(), bytes as u32)
    };
    if ok == 0 {
        return Err(format!(
            "写入 Hub 夹具库失败，未覆盖其他文件（{}）。",
            io::Error::last_os_error()
        )
        .into());
    }
    Ok(())
}
struct Stage {
    file: File,
    keep: bool,
}
impl Drop for Stage {
    fn drop(&mut self) {
        if !self.keep {
            let _ = disposition(&self.file, true);
        }
    }
}

pub(super) fn install(row: &Value, bytes: &[u8], report: &mut Value) -> ResultX<()> {
    let e = Entry::for_row(row)?;
    let old = e.settle()?;
    let name = file_name(
        &e.id,
        row["label"].as_str().ok_or(DAMAGED)?,
        report["uid"].as_str().ok_or(DAMAGED)?,
    )?;
    mkdir(&e.library)?;
    let path = e.library.join(&name);
    report["file"] = json!(name);
    report["path"] = json!(path);
    report["synced"] = json!(true);
    let retiring = if old.is_null() {
        None
    } else {
        match lookup(&e.path(&old)?, &old, true)? {
            Match::Foreign => return Err(CONFLICT.into()),
            Match::Missing => None,
            Match::Owned(f) if old["file"] == name => {
                ensure(
                    old["sha256"] == report["sha256"],
                    "夹具包编号冲突，保留原文件。",
                )?;
                if old["signature"] != row["signature"]
                    || old["jaws"] != report["jaws"]
                    || old["gapHint"] != report["gapHint"]
                {
                    let mut same = old.clone();
                    same["signature"] = row["signature"].clone();
                    same["jaws"] = report["jaws"].clone();
                    same["gapHint"] = report["gapHint"].clone();
                    e.write(&same, &Value::Null)?;
                }
                drop(f);
                return Ok(());
            }
            Match::Owned(f) => Some(f),
        }
    };
    ensure(
        !path.try_exists()?,
        "Hub 中有未登记的同名文件，未覆盖。请另存或移走同名文件后重试。",
    )?;
    // A crash before the pending receipt is durable can at worst leave a
    // hidden-from-Hub .part. Its name is never reused or swept by prefix.
    let nonce = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)?
        .as_nanos() as u64;
    let file = OpenOptions::new()
        .write(true)
        .create_new(true)
        .access_mode(FILE_GENERIC_READ | FILE_GENERIC_WRITE | DELETE)
        .share_mode(0)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT)
        .open(part_path(&path, &json!({"stage":nonce}))?)
        .map_err(|err| format!("无法在 Hub 夹具库中暂存文件（{err}）。"))?;
    let mut stage = Stage { file, keep: false };
    let f = &mut stage.file;
    f.write_all(bytes)?;
    f.sync_all()?;
    ensure(
        hash_file(f)? == report["sha256"],
        "夹具包写入校验失败，保留原文件。",
    )?;
    let mut record = json!({"id":e.id,"signature":row["signature"],"label":row["label"],
        "file":name,"uid":report["uid"],"name":report["name"],"sha256":report["sha256"],
        "size":bytes.len(),"key":key(f)?,"stage":nonce,
        "jaws":report["jaws"],"gapHint":report["gapHint"]});
    let current = if retiring.is_some() {
        &old
    } else {
        &Value::Null
    };
    e.write(current, &record)?;
    publish_file(f, &path)?;
    if let Some(previous) = retiring {
        disposition(&previous, true)?;
    }
    // A pending receipt is sufficient to finish the commit after a power loss.
    stage.keep = true;
    drop(stage);
    if let Ok(committed) = store::open(&path) {
        if key(&committed).is_ok_and(|k| record["key"] == k) {
            record["changeTime"] = json!(change_time(&committed));
        }
    }
    e.write(&record, &Value::Null)?;
    Ok(())
}

pub(super) fn remove(row: &Value) -> ResultX<Value> {
    let e = Entry::for_row(row)?;
    let old = e.settle()?;
    let mut kept = false;
    let file = if old.is_null() {
        None
    } else {
        match lookup(&e.path(&old)?, &old, true)? {
            Match::Owned(f) => {
                disposition(&f, true)?;
                Some(f)
            }
            Match::Missing => None,
            Match::Foreign => {
                kept = true;
                None
            }
        }
    };
    let mut out = match catalog::discard(row) {
        Ok(v) => v,
        Err(err) => {
            if let Some(f) = &file {
                disposition(f, false)?;
            }
            return Err(err);
        }
    };
    out["withdrawn"] = json!(file.is_some());
    drop(file);
    if kept {
        out["message"] = json!("方案已删除。Hub 中的文件已被外部修改，已为你保留。");
    }
    if !old.is_null() && fs::remove_file(&e.receipt).is_err() {
        out["message"] = json!("方案已删除。同步记录未清理，请检查本机方案目录。");
    }
    Ok(out)
}

fn inspect(row: &Value) -> ResultX<Value> {
    let e = Entry::for_row(row)?;
    let data = e.read()?;
    if !data["pending"].is_null() {
        return Ok(json!({"status":"pending"}));
    }
    let r = &data["current"];
    if r.is_null() {
        return Ok(json!({"status":"local"}));
    }
    let status = match lookup(&e.path(r)?, r, false)? {
        Match::Missing => "missing",
        Match::Foreign => "conflict",
        Match::Owned(_) if row["label"] == r["label"] && row["signature"] == r["signature"] => {
            "synced"
        }
        Match::Owned(_) => "older",
    };
    // Only report the group count for the exact package we wrote. An older
    // receipt has no count and will acquire it on the next successful sync.
    let jaws = r["jaws"]
        .as_u64()
        .filter(|n| status == "synced" && matches!(*n, 2 | 3));
    Ok(json!({"status":status,"name":r["name"],"jaws":jaws,"gapHint":r["gapHint"]}))
}
pub(super) fn status(row: &Value) -> Value {
    let mut hub =
        inspect(row).unwrap_or_else(|e| json!({"status":"unavailable","message":e.to_string()}));
    hub["review"] = json!(review(row));
    hub
}
pub(crate) fn annotate(mut list: Value) -> Value {
    if let Some(rows) = list["plans"].as_array_mut() {
        for row in rows {
            row["hub"] = status(row);
        }
    }
    list
}
