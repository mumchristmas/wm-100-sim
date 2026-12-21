use crate::{platform::*, store::*};
use std::{
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc,
    },
    thread::JoinHandle,
};
use windows_sys::Win32::{
    Foundation::WAIT_OBJECT_0, Security::Cryptography::*, System::Threading::WaitForMultipleObjects,
};
fn guard_session() -> ResultX<(u32, std::path::PathBuf, std::fs::File, u64)> {
    let id = std::process::id();
    exclusive(id)?;
    let path = guard_location()?;
    tree(path.parent().ok_or("未找到插件目录")?)?;
    let _file = open(&path)?;
    ensure(
        hash(&path)? == env!("WM100FX_GUARD_SHA"),
        "插件包内的保护组件与当前版本不符，请重新导入完整的 XREXT。",
    )?;
    let mut buf = [0u8; 8];
    ensure(
        unsafe {
            BCryptGenRandom(
                std::ptr::null_mut(),
                buf.as_mut_ptr(),
                8,
                BCRYPT_USE_SYSTEM_PREFERRED_RNG,
            )
        } >= 0,
        "无法建立保护会话。",
    )?;
    let nonce = u64::from_le_bytes(buf);
    Ok((id, path, _file, nonce))
}

// Restart is initiated only by the action in the pending-restart banner.
// Ask the host to close normally. The wait/launch must outlive our DLL.
fn begin_restart() -> ResultX<Handle> {
    use std::os::windows::{io::IntoRawHandle, process::CommandExt};
    use windows_sys::Win32::{System::Threading::CREATE_NO_WINDOW, UI::WindowsAndMessaging::*};
    let (id, path, _file, nonce) = guard_session()?;
    ensure(
        same(&std::env::current_exe()?, &expected_host()?),
        "仅可从 Hub 内重启。",
    )?;
    let ready = create_event(id, nonce, "restart-ready")?;
    let commit = create_event(id, nonce, "restart-commit")?;
    let window = || -> ResultX<_> {
        #[cfg(feature = "isolated")]
        let hwnd = unsafe {
            FindWindowW(
                wide("Static").as_ptr(),
                wide(format!("WM100FX isolated {id}")).as_ptr(),
            )
        };
        #[cfg(not(feature = "isolated"))]
        let hwnd = unsafe { GetAncestor(GetForegroundWindow(), GA_ROOTOWNER) };
        let mut owner = 0u32;
        ensure(
            !hwnd.is_null()
                && unsafe { GetWindowThreadProcessId(hwnd, &mut owner) } != 0
                && owner == id,
            "请将 Hub 主窗口置于前台后重试。",
        )?;
        #[cfg(not(feature = "isolated"))]
        ensure(
            unsafe { IsWindowVisible(hwnd) } != 0 && unsafe { GetWindowTextLengthW(hwnd) } > 0,
            "请在 Hub 主窗口中重试。",
        )?;
        Ok(hwnd)
    };
    let hwnd = window()?;
    // Use the calling user's token. Never go through the elevated guard launcher here.
    let process = std::process::Command::new(&path)
        .current_dir(path.parent().unwrap())
        .args(["--restart", &id.to_string(), &nonce.to_string()])
        .creation_flags(CREATE_NO_WINDOW)
        .spawn()
        .map_err(|_| "无法启动重启组件，请手动重启 Hub。")?;
    let child = Handle::valid(process.into_raw_handle(), "无法跟踪重启组件。")?;
    let done = unsafe { WaitForMultipleObjects(2, [child.0, ready.0].as_ptr(), 0, 6000) };
    ensure(
        done == WAIT_OBJECT_0 + 1 && child.running(),
        "未能准备重启。请检查当前 Hub 安装或手动重启。",
    )?;
    ensure(
        window()? == hwnd && unsafe { PostMessageW(hwnd, WM_CLOSE, 0, 0) } != 0,
        "未能请求正常退出，请手动重启 Hub。",
    )?;
    commit.signal()?;
    Ok(child)
}
pub struct Watch {
    child: Handle,
    stop: Handle,
    armed: bool,
}
impl Watch {
    fn launch(restore: bool, step: Option<&str>, cancel: &AtomicBool) -> ResultX<Option<Self>> {
        let (id, path, _file, nonce) = guard_session()?;
        let stop = create_event(id, nonce, "stop")?;
        let ready = create_event(id, nonce, "ready")?;
        let cmd = if restore {
            "--restore"
        } else if step.is_some() {
            "--step"
        } else {
            "--h35"
        };
        ensure(!cancel.load(Ordering::Acquire), "插件已停用。")?;
        let child = launch(
            &path,
            &format!(
                "{cmd} {id} {nonce}{}",
                step.map(|k| format!(" {k}")).unwrap_or_default()
            ),
        )?;
        let mut w = Self {
            child,
            stop,
            armed: true,
        };
        if restore {
            ensure(
                w.child.success(30000),
                "未确认原厂还原，请保持仿真关闭并重试。",
            )?;
            w.armed = false;
            return Ok(None);
        }
        let state = unsafe { WaitForMultipleObjects(2, [w.child.0, ready.0].as_ptr(), 0, 30000) };
        ensure(
            state == WAIT_OBJECT_0 + 1 && w.child.running(),
            "保护组件未确认切换。请核对版本和夹具状态，必要时恢复原厂。",
        )?;
        Ok(Some(w))
    }
    pub fn finish(&mut self) -> ResultX<()> {
        if self.armed {
            self.stop.signal()?;
            ensure(
                self.child.success(25000),
                "自动还原未确认，请暂停仿真并在插件中选择恢复原厂。",
            )?;
            self.armed = false
        }
        Ok(())
    }
}
impl Drop for Watch {
    fn drop(&mut self) {
        let _ = self.finish();
    }
}
#[derive(Clone, PartialEq)]
pub enum Task {
    Startup,
    Check,
    H35,
    Step(String),
    Factory,
}
pub struct Status {
    pub phase: &'static str,
    pub message: String,
    pub watch: Option<Watch>,
    pub backup: bool,
    // Set only on successful manual fixture changes, never on the startup remount.
    pub restart_required: bool,
    pub selection: String,
}
impl Status {
    fn blank(phase: &'static str, message: &str) -> Self {
        Self {
            phase,
            message: message.to_owned(),
            watch: None,
            backup: false,
            restart_required: false,
            selection: String::new(),
        }
    }
    fn failed(reason: &str) -> Self {
        Self::blank("error", reason)
    }
}
fn check_host() -> ResultX<Site> {
    let site = Site::new()?;
    ensure(
        same(&std::env::current_exe()?, &expected_host()?),
        "此窗口仅支持预览。请在默认安装的 XrizoHub 1.3.1 水冷版中启用。",
    )?;
    site.binaries()?;
    Ok(site)
}
fn operate(task: Task, prev: Option<Watch>, cancel: &AtomicBool) -> ResultX<Status> {
    // The parent never loads code from the backup folder. No window or elevated
    // action is needed to initialize and verify a user-owned original snapshot.
    let replacing = prev.is_some();
    if let Some(mut w) = prev {
        w.finish()?
    }
    let site = check_host()?;
    let local = user_backup()?;
    let _lock = local.lock()?;
    if task == Task::Factory || (replacing && matches!(task, Task::Step(_))) {
        local.set_choice(false)?;
        if site.protected.record().try_exists()? {
            Watch::launch(true, None, cancel)?;
        }
    }
    site.verify_clean()?;
    local.prepare(&site.deck)?;
    if cancel.load(Ordering::Acquire) {
        return Err("插件已停用。".into());
    }
    let choice = local.preference()?;
    let step = match &task {
        Task::Step(id) => Some(id.as_str()),
        Task::Startup => choice.as_deref().filter(|id| crate::mount::good_id(id)),
        _ => None,
    };
    if let Some(id) = step {
        ensure(crate::mount::good_id(id), "夹具编号失效")?;
        let setup = crate::mount::label(id)?;
        let watch = Watch::launch(false, Some(id), cancel)?;
        ensure(!cancel.load(Ordering::Acquire), "已停用")?;
        crate::mount::check_session(&site, id)?;
        local.set_selection(format!("step:{id}").as_bytes())?;
        return Ok(Status {
            phase: "step",
            restart_required: task != Task::Startup,
            message: if task == Task::Startup {
                format!("已挂载。{setup}。先加载程序，再重新建坯并核对 G54。")
            } else {
                format!("已写入显示和碰撞模型。{setup}。")
            },
            watch,
            selection: id.to_owned(),
            backup: true,
        });
    }
    if task == Task::H35 || (task == Task::Startup && choice.as_deref() == Some("h35")) {
        let result = Watch::launch(false, None, cancel)?;
        ensure(
            !cancel.load(Ordering::Acquire) && inspect(&site.deck)? == 5,
            "挂载后校验失败，停止仿真并恢复原厂。",
        )?;
        local.set_choice(true)?;
        return Ok(Status {
            phase: "h35",
            restart_required: task == Task::H35,
            message: "H35 已挂载。请重新建坯，核对 G54 和碰撞模型。".into(),
            watch: result,
            selection: "h35".into(),
            backup: true,
        });
    }
    let restart_required = task == Task::Factory;
    let (phase, message) = match (task, choice.as_deref()) {
        (Task::Factory, _) => (
            "factory",
            "已恢复并核对 32 个原厂文件，已保存的方案均保留。",
        ),
        (_, None) => (
            "first",
            "已自动备份并核验 32 个原厂文件。当前使用原厂夹具。",
        ),
        (_, Some("h35")) => ("ready", "当前使用原厂夹具。可重试挂载 H35 或选择保留原厂。"),
        _ => ("factory", "原厂夹具正常。32 个文件均与备份一致。"),
    };
    Ok(Status {
        phase,
        restart_required,
        message: message.to_owned(),
        watch: None,
        selection: "factory".into(),
        backup: true,
    })
}
pub struct Session {
    pub active: bool,
    pub status: Status,
    pub restarting: Option<Handle>,
    pub restart_error: String,
    job: Option<JoinHandle<Status>>,
    cancel: Arc<AtomicBool>,
}
impl Session {
    pub fn new() -> Self {
        Self {
            active: false,
            status: Status::blank("starting", "正在连接插件…"),
            job: None,
            restarting: None,
            restart_error: String::new(),
            cancel: Arc::new(AtomicBool::new(false)),
        }
    }
    pub fn request_restart(&mut self, payload: &str) {
        self.refresh();
        if self.restarting.is_some() {
            return;
        }
        let requested: serde_json::Value = serde_json::from_str(payload).unwrap_or_default();
        if !self.active
            || self.job.is_some()
            || !self.status.backup
            || !self.status.restart_required
            || requested["confirmed"] != true
            || requested["active"] != self.status.selection.as_str()
        {
            self.restart_error = "夹具状态已变化，请重新确认。".into();
            return;
        }
        self.restart_error.clear();
        match begin_restart() {
            Ok(child) => self.restarting = Some(child),
            Err(e) => self.restart_error = e.to_string(),
        }
    }
    pub fn start(&mut self, t: Task) {
        self.refresh();
        if self.job.is_some() || !self.active || self.restarting.is_some() {
            return;
        }
        if self.status.watch.is_some() && !matches!(t, Task::Factory | Task::Step(_)) {
            return;
        }
        if matches!(t, Task::H35 | Task::Step(_)) && !self.status.backup {
            return;
        }
        self.restart_error.clear();
        let prior = self.status.watch.take();
        let cancel = Arc::new(AtomicBool::new(false));
        self.cancel = cancel.clone();
        self.status = Status::blank(
            "busy",
            match &t {
                Task::Startup | Task::Check => "正在核对原厂夹具并自动备份…",
                Task::Step(_) => "正在同时更新显示模型与碰撞模型…",
                Task::H35 => "正在核对备份并申请切换 H35…",
                Task::Factory => "正在确认原厂文件…",
            },
        );
        // No host callback, Qt object or pointer to the plug-in crosses this thread boundary.
        match std::thread::Builder::new()
            .name("wm100-fixtures".into())
            .spawn(move || match operate(t, prior, &cancel) {
                Ok(s) => s,
                Err(e) => Status::failed(&e.to_string()),
            }) {
            Ok(h) => self.job = Some(h),
            Err(e) => self.status = Status::failed(&e.to_string()),
        }
    }
    fn reap(&mut self) {
        if let Some(job) = self.job.take() {
            self.status = job
                .join()
                .unwrap_or_else(|_| Status::failed("夹具操作中断，请再次检查。"));
        }
    }
    pub fn refresh(&mut self) {
        if self.restarting.as_ref().is_some_and(|c| !c.running()) {
            self.restarting = None;
            self.restart_error = "Hub 未退出，已取消重启。请保存工作后重试。".into();
        }
        if self.job.as_ref().is_some_and(|h| h.is_finished()) {
            self.reap()
        }
        if self
            .status
            .watch
            .as_ref()
            .is_some_and(|w| !w.child.running())
        {
            self.status = Status::failed("保护会话中断，请暂停仿真并选择恢复原厂。")
        }
    }
    pub fn activate(&mut self) {
        if !self.active {
            self.active = true;
            // The simulator reads its STL during startup, even before the first
            // visit to its tab. Complete an explicitly selected static remount
            // before returning activation to Hub. First-run onboarding stays async.
            let remembered = check_host().is_ok()
                && user_backup()
                    .ok()
                    .and_then(|v| v.preference().ok().flatten())
                    .is_some_and(|id| crate::mount::good_id(&id));
            self.start(Task::Startup);
            if remembered {
                self.reap();
            }
        }
    }
    pub fn end(&mut self) -> ResultX<bool> {
        self.cancel.store(true, Ordering::Release);
        self.reap();
        let was_mounted = self.status.watch.is_some();
        if let Some(mut w) = self.status.watch.take() {
            w.finish()?;
            check_host()?.verify_clean()?;
        }
        self.restarting = None;
        self.restart_error.clear();
        self.active = false;
        self.status = Status::blank("idle", "插件已停用。");
        Ok(was_mounted)
    }
}
impl Drop for Session {
    fn drop(&mut self) {
        let _ = self.end();
    }
}
