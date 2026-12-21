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
    tree(&p)?;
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
pub fn program_files() -> ResultX<PathBuf> {
    #[cfg(feature = "isolated")]
    {
        Ok(sandbox()?.join("MockPF"))
    }
    #[cfg(not(feature = "isolated"))]
    {
        if cfg!(feature = "replica") {
            Ok(folder(CSIDL_LOCAL_APPDATA)?.join("WM100-SimLab/OffCenter"))
        } else {
            folder(CSIDL_PROGRAM_FILESX86)
        }
    }
}
pub fn local_data() -> ResultX<PathBuf> {
    #[cfg(feature = "isolated")]
    {
        Ok(sandbox()?.join("Local"))
    }
    #[cfg(not(feature = "isolated"))]
    {
        if cfg!(feature = "replica") {
            Ok(program_files()?.join("User"))
        } else {
            folder(CSIDL_LOCAL_APPDATA)
        }
    }
}
pub fn expected_host() -> ResultX<PathBuf> {
    #[cfg(feature = "isolated")]
    {
        Ok(PathBuf::from(
            std::env::var_os("WM100_TEST_HOST").ok_or("test host missing")?,
        ))
    }
    #[cfg(not(feature = "isolated"))]
    {
        Ok(program_files()?.join("Xhorse/XrizoHub/XrizoHub.exe"))
    }
}
pub fn docs_guard() -> ResultX<PathBuf> {
    #[cfg(not(feature = "isolated"))]
    let root = folder(CSIDL_PERSONAL)?;
    #[cfg(feature = "isolated")]
    let root = sandbox()?.join("Documents");
    Ok(root.join(concat!(
        "XrizoHub/Extensions/wm_fixture_designer-",
        env!("CARGO_PKG_VERSION"),
        "/bin/win32-x64/WM100FX-Guard.exe"
    )))
}
pub fn guard_location() -> ResultX<PathBuf> {
    #[cfg(feature = "isolated")]
    {
        return docs_guard();
    }
    #[cfg(not(feature = "isolated"))]
    unsafe {
        use windows_sys::Win32::System::LibraryLoader::*;
        let mut h = null_mut();
        let mut b = [0u16; 2048];
        if GetModuleHandleExW(
            GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
            guard_location as *const () as *const u16,
            &mut h,
        ) != 0
        {
            let n = GetModuleFileNameW(h, b.as_mut_ptr(), b.len() as u32) as usize;
            if n > 0 && n < b.len() {
                let p =
                    PathBuf::from(OsString::from_wide(&b[..n])).with_file_name("WM100FX-Guard.exe");
                if p.try_exists()? {
                    return Ok(p);
                }
            }
        }
        docs_guard()
    }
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
pub fn host_handle(pid: u32) -> ResultX<Handle> {
    let mut buf = [0u16; 2048];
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
            && same(
                Path::new(&OsString::from_wide(&buf[..n as usize])),
                &expected_host()?,
            ),
        "仅允许指定宿主。",
    )?;
    Ok(h)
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
