#![allow(dead_code, unused_imports)]
use crate::store::{ensure, tree, ResultX};
use std::{
    ffi::{OsStr, OsString},
    os::windows::ffi::{OsStrExt, OsStringExt},
    path::{Path, PathBuf},
    ptr::{null, null_mut},
};
use windows_sys::Win32::{
    Foundation::*,
    System::{Diagnostics::ToolHelp::*, Threading::*},
    UI::Shell::*,
};
pub fn wide(s: impl AsRef<OsStr>) -> Vec<u16> {
    s.as_ref().encode_wide().chain([0]).collect()
}
pub fn same(a: &Path, b: &Path) -> bool {
    a.components().count() == b.components().count()
        && a.components()
            .zip(b.components())
            .all(|(x, y)| x.as_os_str().eq_ignore_ascii_case(y.as_os_str()))
}
#[cfg(not(feature = "isolated"))]
fn folder(code: u32) -> ResultX<PathBuf> {
    let mut b = [0u16; 260];
    ensure(
        unsafe { SHGetFolderPathW(null_mut(), code as i32, null_mut(), 0, b.as_mut_ptr()) } == 0,
        "未找到 Windows 标准目录。",
    )?;
    let p = PathBuf::from(OsString::from_wide(b.split(|v| *v == 0).next().unwrap()));
    if code != CSIDL_PERSONAL {
        tree(&p)?;
    }
    Ok(p)
}
#[cfg(feature = "isolated")]
fn sandbox() -> ResultX<PathBuf> {
    let p = PathBuf::from(std::env::var_os("WM100_TEST_HOME").ok_or("test home missing")?);
    ensure(
        p.join("isolated-only.test").is_file(),
        "test marker missing",
    )?;
    tree(&p)?;
    Ok(p)
}

// Only the host image identifies an installation. Never accept a working directory,
// a path from the UI, or a path argument to the elevated companion.
pub fn hub_directory(image: &Path) -> ResultX<PathBuf> {
    let dir = image_directory(image)?;
    tree(&dir)?;
    Ok(dir)
}

// Read-only lookup for individually SHA-pinned resources. Synced SDK files
// may be Windows cloud placeholders. Never use this path for an install.
#[cfg(feature = "native-preview")]
pub fn resource_directory() -> ResultX<PathBuf> {
    image_directory(&std::env::current_exe()?)
}
fn image_directory(image: &Path) -> ResultX<PathBuf> {
    #[cfg(feature = "isolated")]
    let fixture_image = {
        let host = PathBuf::from(std::env::var_os("WM100_TEST_HOST").ok_or("test host missing")?);
        ensure(same(image, &host), "unexpected test host")?;
        let relative = PathBuf::from(std::env::var_os("WM100_TEST_HUB").ok_or("test app missing")?);
        ensure(
            !relative.as_os_str().is_empty()
                && relative
                    .components()
                    .all(|c| matches!(c, std::path::Component::Normal(_))),
            "unsafe test path",
        )?;
        sandbox()?.join(relative).join("XrizoHub.exe")
    };
    #[cfg(feature = "isolated")]
    let image = fixture_image.as_path();
    ensure(
        image.is_absolute()
            && image
                .file_name()
                .is_some_and(|n| n.eq_ignore_ascii_case("XrizoHub.exe")),
        if cfg!(feature = "native-preview") {
            "此窗口仅支持预览。请在Hub 1.3.3 正式版（水冷机型） 中启用。"
        } else {
            "此窗口仅支持预览。请在 XrizoHub 1.3.1 水冷版中启用。"
        },
    )?;
    let dir = image.parent().ok_or("无法确定当前 Hub 所在目录。")?;
    #[cfg(all(feature = "replica", not(feature = "isolated")))]
    ensure(
        dir.starts_with(replica_root()?),
        "副本插件只允许在实验目录运行。",
    )?;
    Ok(dir.to_owned())
}

#[cfg(all(feature = "replica", not(feature = "isolated")))]
fn replica_root() -> ResultX<PathBuf> {
    Ok(folder(CSIDL_LOCAL_APPDATA)?.join("WM100-SimLab/OffCenter"))
}
pub fn local_data() -> ResultX<PathBuf> {
    #[cfg(feature = "isolated")]
    {
        Ok(sandbox()?.join("Local"))
    }
    #[cfg(all(feature = "replica", not(feature = "isolated")))]
    {
        Ok(replica_root()?.join("User"))
    }
    #[cfg(not(any(feature = "replica", feature = "isolated")))]
    {
        folder(CSIDL_LOCAL_APPDATA)
    }
}

// The Hub can load a shadow copy. Find the actual DLL, even when the process
// working directory has changed or a second installation is present.
pub fn module_dir() -> ResultX<PathBuf> {
    use windows_sys::Win32::System::LibraryLoader::*;
    let mut h = null_mut();
    let mut b = vec![0u16; 32768];
    let n = unsafe {
        ensure(
            GetModuleHandleExW(
                GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS
                    | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                module_dir as *const () as *const u16,
                &mut h,
            ) != 0,
            "未找到当前夹具插件模块。",
        )?;
        GetModuleFileNameW(h, b.as_mut_ptr(), b.len() as u32) as usize
    };
    ensure(n > 0 && n < b.len(), "无法读取当前插件路径。")?;
    let dll = PathBuf::from(OsString::from_wide(&b[..n]));
    Ok(dll.parent().ok_or("未找到插件目录。")?.to_owned())
}

pub fn guard_location() -> ResultX<PathBuf> {
    let p = module_dir()?.join("WM100FX-Guard.exe");
    ensure(
        p.is_file(),
        &format!(
            "当前插件目录缺少保护组件，请重新导入完整的 XREXT。位置为 {}",
            p.display()
        ),
    )?;
    Ok(p)
}

// Follow the Windows Documents known folder (including relocated profiles).
// The isolated ABI host has its own Documents, never a path supplied by QML.
fn documents() -> ResultX<PathBuf> {
    #[cfg(feature = "isolated")]
    {
        Ok(sandbox()?.join("Documents"))
    }
    #[cfg(not(feature = "isolated"))]
    {
        folder(CSIDL_PERSONAL)
    }
}

#[cfg(feature = "native-preview")]
pub fn fixture_library() -> ResultX<PathBuf> {
    Ok(documents()?.join("XrizoHub/Data/Fixture"))
}

pub fn extension_roots(hub: &Path) -> Vec<PathBuf> {
    let mut roots = vec![];
    // An in-place DLL lives under <extensions>/<plugin>/bin/win32-x64.
    if let Ok(dir) = module_dir() {
        if dir.ends_with("bin/win32-x64") {
            if let Some(root) = dir.ancestors().nth(3) {
                roots.push(root.to_path_buf());
            }
        }
    }
    // Shadow DLLs have no sibling plugins. Ask Windows for redirected Documents.
    if let Ok(d) = documents() {
        roots.push(d.join("XrizoHub/Extensions"));
    }
    roots.push(hub.join("Extensions"));
    roots.push(hub.join("extension"));
    roots
}
pub struct Handle(pub HANDLE);
unsafe impl Send for Handle {}
impl Drop for Handle {
    fn drop(&mut self) {
        unsafe {
            CloseHandle(self.0);
        }
    }
}
impl Handle {
    pub fn valid(h: HANDLE, why: &str) -> ResultX<Self> {
        ensure(!h.is_null() && h != INVALID_HANDLE_VALUE, why)?;
        Ok(Self(h))
    }
    pub fn wait(&self, ms: u32) -> u32 {
        unsafe { WaitForSingleObject(self.0, ms) }
    }
    pub fn signal(&self) -> ResultX<()> {
        ensure(unsafe { SetEvent(self.0) } != 0, "通知保护进程失败。")
    }
    pub fn running(&self) -> bool {
        self.wait(0) == WAIT_TIMEOUT
    }
    pub fn success(&self, ms: u32) -> bool {
        let mut status = 1;
        self.wait(ms) == WAIT_OBJECT_0
            && unsafe { GetExitCodeProcess(self.0, &mut status) } != 0
            && status == 0
    }
}
fn event(pid: u32, nonce: u64, kind: &str) -> Vec<u16> {
    wide(format!(r"Local\WM100FX-v150-{pid}-{nonce}-{kind}"))
}
pub fn create_event(pid: u32, nonce: u64, name: &str) -> ResultX<Handle> {
    let raw = unsafe { CreateEventW(null(), 1, 0, event(pid, nonce, name).as_ptr()) };
    let exists = unsafe { GetLastError() } == ERROR_ALREADY_EXISTS;
    let h = Handle::valid(raw, "创建插件会话失败。")?;
    ensure(!exists, "该会话已经存在。")?;
    Ok(h)
}
pub fn open_event(pid: u32, nonce: u64, name: &str, permission: u32) -> ResultX<Handle> {
    Handle::valid(
        unsafe { OpenEventW(permission, 0, event(pid, nonce, name).as_ptr()) },
        "插件会话不存在。",
    )
}
pub fn exclusive(pid: u32) -> ResultX<()> {
    #[cfg(feature = "isolated")]
    {
        let _ = pid;
        ensure(std::env::var_os("WM100_TEST_BUSY").is_none(), "test busy")
    }
    #[cfg(not(feature = "isolated"))]
    unsafe {
        let snap = Handle::valid(
            CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0),
            "无法核对 Hub 进程。",
        )?;
        let mut e: PROCESSENTRY32W = std::mem::zeroed();
        e.dwSize = std::mem::size_of_val(&e) as _;
        let mut ok = Process32FirstW(snap.0, &mut e);
        while ok != 0 {
            let name = String::from_utf16_lossy(e.szExeFile.split(|v| *v == 0).next().unwrap());
            if e.th32ProcessID != pid
                && (name.eq_ignore_ascii_case("XrizoHub.exe")
                    || name.eq_ignore_ascii_case("XrizoHubSimulation.exe"))
            {
                return Err("请关闭其他 Hub 或独立仿真窗口，再在本面板重试。".into());
            }
            ok = Process32NextW(snap.0, &mut e);
        }
        ensure(GetLastError() == ERROR_NO_MORE_FILES, "未完成进程核验。")
    }
}
pub fn host_handle(pid: u32) -> ResultX<(Handle, PathBuf)> {
    let mut buf = vec![0u16; 32768];
    let mut n = buf.len() as u32;
    let h = Handle::valid(
        unsafe {
            OpenProcess(
                PROCESS_SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION,
                0,
                pid,
            )
        },
        "宿主已退出。",
    )?;
    ensure(
        unsafe { QueryFullProcessImageNameW(h.0, 0, buf.as_mut_ptr(), &mut n) } != 0
            && h.running()
            && n > 0,
        "无法核对当前 Hub 的进程路径。",
    )?;
    let image = PathBuf::from(OsString::from_wide(&buf[..n as usize]));
    Ok((h, image))
}
pub fn launch(file: &Path, command: &str) -> ResultX<Handle> {
    #[cfg(any(feature = "replica", feature = "isolated"))]
    {
        use std::os::windows::{io::IntoRawHandle, process::CommandExt};
        #[cfg(feature = "isolated")]
        ensure(
            std::env::var_os("WM100_TEST_CANCEL").is_none(),
            "已取消 Windows 授权。",
        )?;
        let child = std::process::Command::new(file)
            .current_dir(file.parent().ok_or("找不到保护程序目录。")?)
            .args(command.split_whitespace())
            .creation_flags(CREATE_NO_WINDOW)
            .spawn()?;
        Handle::valid(child.into_raw_handle(), "test worker")
    }
    #[cfg(not(any(feature = "replica", feature = "isolated")))]
    unsafe {
        use windows_sys::Win32::System::Com::*;
        let init = CoInitializeEx(null(), COINIT_APARTMENTTHREADED as u32);
        let (f, args, folder, verb) = (
            wide(file),
            wide(command),
            wide(file.parent().unwrap()),
            wide("runas"),
        );
        let mut ex: SHELLEXECUTEINFOW = std::mem::zeroed();
        ex.cbSize = std::mem::size_of_val(&ex) as _;
        ex.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC | SEE_MASK_FLAG_NO_UI;
        ex.lpVerb = verb.as_ptr();
        ex.lpFile = f.as_ptr();
        ex.lpDirectory = folder.as_ptr();
        ex.lpParameters = args.as_ptr();
        ex.nShow = 1;
        let ok = ShellExecuteExW(&mut ex);
        let err = GetLastError();
        if init >= 0 {
            CoUninitialize()
        }
        if ok == 0 && err == ERROR_CANCELLED {
            return Err("已取消 Windows 授权。插件仍可使用，未执行本次切换。".into());
        }
        ensure(ok != 0, "无法启动包内的夹具保护组件，请检查 Windows 授权。")?;
        Handle::valid(ex.hProcess, "Windows 未返回保护进程。")
    }
}
