#![windows_subsystem = "windows"]
#![allow(dead_code)]
// The restart mode runs as the caller. Protected writes are handled separately.
// Neither mode accepts a path or a command line for an external program.
mod mount;
mod platform;
mod store;
use platform::*;
use std::fs;
use store::*;
use windows_sys::Win32::{Foundation::*, System::Threading::*};

fn elevated() -> bool {
    if cfg!(feature = "replica") {
        return true;
    }
    #[cfg(feature = "isolated")]
    {
        std::env::var_os("WM100_TEST_NOADMIN").is_none()
    }
    #[cfg(not(feature = "isolated"))]
    unsafe {
        use windows_sys::Win32::Security::*;
        let mut h = std::ptr::null_mut();
        if OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut h) == 0 {
            return false;
        }
        let token = Handle(h);
        let mut info: TOKEN_ELEVATION = std::mem::zeroed();
        let mut n = 0;
        GetTokenInformation(
            token.0,
            TokenElevation,
            (&mut info as *mut TOKEN_ELEVATION).cast(),
            std::mem::size_of_val(&info) as _,
            &mut n,
        ) != 0
            && info.TokenIsElevated != 0
    }
}
fn model(key: &str, original: Vec<u8>) -> ResultX<Vec<u8>> {
    let mut result = original;
    match key {
        "config/Config3D.ini" => {
            let old = b"ClampAxisZ = -176.100000";
            let start = result
                .windows(old.len())
                .position(|x| x == old)
                .ok_or("未找到夹持基准")?;
            result[start..start + old.len()].copy_from_slice(b"ClampAxisZ = -141.091568")
        }
        "CNCSim_fixture/cube_small_l.stl" | "collision_model/cube_small_l.stl" => {
            result =
                include_bytes!(concat!(env!("WM100FX_CAD"), "/h35-l.stl")).to_vec()
        }
        "CNCSim_fixture/cube_small_r.stl" | "collision_model/cube_small_r.stl" => {
            result =
                include_bytes!(concat!(env!("WM100FX_CAD"), "/h35-r.stl")).to_vec()
        }
        _ => return Err("未收录的模型".into()),
    }
    Ok(result)
}
fn update(site: &Site, activate: Option<(&Handle, &Handle)>) -> ResultX<()> {
    let v = &site.protected;
    for (_i, (key, pin)) in changes().iter().enumerate() {
        let target = site.deck.join(key);
        let orig = factory_hash(key);
        let new = pin.as_str().unwrap();
        let (want, prior) = if activate.is_some() {
            (new, orig)
        } else {
            (orig, new)
        };
        let found = hash(&target)?;
        if found == want {
            continue;
        }
        ensure(found == prior, "检测到外部变化")?;
        let original = read(&v.original().join(key))?;
        ensure(sha(&original) == orig, "备份校验失败")?;
        let bytes = if let Some((host, stop)) = activate {
            ensure(host.running() && stop.running(), "已停止")?;
            model(key, original)?
        } else {
            original
        };
        ensure(sha(&bytes) == want, "内容校验失败")?;
        replace_file(
            &target,
            &v.path.join("switch.tmp"),
            &bytes,
            want,
            Some(prior),
        )?;
        #[cfg(feature = "isolated")]
        if activate.is_some() {
            if _i == 1 && std::env::var_os("WM100_TEST_FAIL").is_some() {
                return Err("injected".into());
            }
            if _i == 2 && std::env::var_os("WM100_TEST_CRASH").is_some() {
                std::process::exit(97)
            }
        }
    }
    Ok(())
}
fn static_update(
    site: &Site,
    pins: &serde_json::Value,
    input: Option<(&mount::Set, &Handle, &Handle)>,
) -> ResultX<()> {
    let vault = &site.protected;
    inspect_specific(&site.deck, pins)?;
    for (index, (key, entry)) in pins.as_object().unwrap().iter().enumerate() {
        let file = site.deck.join(key);
        let orig = factory_hash(key);
        let custom = entry.as_str().ok_or("无效记录")?;
        let (want, old) = if input.is_some() {
            (custom, orig)
        } else {
            (orig, custom)
        };
        let found = hash(&file)?;
        if found == want {
            continue;
        }
        ensure(found == old, "夹具文件已被外部修改")?;
        let bytes = if let Some((data, host, stop)) = input {
            ensure(host.running() && stop.running(), "操作已取消")?;
            data[key].clone()
        } else {
            read(&vault.original().join(key))?
        };
        ensure(sha(&bytes) == want, "恢复文件不匹配")?;
        replace_file(
            &file,
            &vault.path.join("switch.tmp"),
            &bytes,
            want,
            Some(old),
        )?;
        if cfg!(feature = "isolated")
            && index == 3
            && input.is_some()
            && std::env::var_os("WM100_TEST_FAIL").is_some()
        {
            return Err("test".into());
        }
    }
    Ok(())
}
fn restore(site: &Site) -> ResultX<()> {
    let v = &site.protected;
    site.binaries()?;
    v.verify()?;
    if v.record().try_exists()? {
        let log = read(&v.record())?;
        if log == stamp() {
            inspect(&site.deck)?;
            update(site, None)?;
        } else {
            static_update(site, &mount::parse(&log)?, None)?;
        }
        ensure(inspect(&site.deck)? == 0, "还原后校验失败")?;
        fs::remove_file(v.record())?;
    } else {
        ensure(inspect(&site.deck)? == 0, "缺少会话记录")?
    }
    Ok(())
}
// The same-version companion waits for the exact process handle, so a
// cancelled WM_CLOSE cannot start a second Hub or terminate an unsaved session.
fn restart(pid: u32, nonce: u64) -> ResultX<()> {
    use std::{thread, time::Duration};
    let (parent, exe) = host_handle(pid)?;
    let ready = open_event(pid, nonce, "restart-ready", EVENT_MODIFY_STATE)?;
    let commit = open_event(pid, nonce, "restart-commit", PROCESS_SYNCHRONIZE)?;
    exclusive(pid)?;
    let site = Site::from_image(&exe)?;
    site.binaries()?;
    #[cfg(feature = "isolated")]
    ensure(
        site.hub.join("restart_probe.py").is_file(),
        "No isolated restart probe",
    )?;
    ready.signal()?;
    ensure(commit.wait(8000) == WAIT_OBJECT_0, "未确认重启")?;
    let limit = if cfg!(feature = "isolated") {
        3200
    } else {
        30000
    };
    ensure(parent.success(limit), "宿主未正常退出，取消重启")?;
    // The protection worker can finish just after its parent. Wait for its
    // journal to disappear and verify all OEM hashes before starting Hub.
    let relaunch = || -> ResultX<()> {
        for _ in 0..150 {
            if !site.protected.record().try_exists()? {
                break;
            }
            thread::sleep(Duration::from_millis(100));
        }
        let _pinned = open(&exe)?;
        site.verify_clean()?;
        exclusive(0)?;
        let mut cmd = std::process::Command::new(&exe);
        cmd.current_dir(&site.hub);
        #[cfg(feature = "isolated")]
        {
            use std::os::windows::process::CommandExt;
            cmd.args(["-I", "-B", "-X", "utf8"])
                .arg(site.hub.join("restart_probe.py"))
                .creation_flags(CREATE_NO_WINDOW);
        }
        let _ = cmd.spawn()?;
        Ok(())
    };
    let result = relaunch();
    #[cfg(not(feature = "isolated"))]
    if result.is_err() {
        use windows_sys::Win32::UI::WindowsAndMessaging::*;
        unsafe {
            MessageBoxW(std::ptr::null_mut(),wide("Hub 已退出，但未能自动重新打开。请检查其他 Hub 窗口和夹具还原状态，再手动打开 Hub。").as_ptr(),wide("WM-100 · 重启未完成").as_ptr(),MB_OK|MB_ICONWARNING);
        }
    }
    result
}
fn execute() -> ResultX<()> {
    let argv: Vec<_> = std::env::args().collect();
    if argv.len() == 4 && argv[1] == "--restart" {
        return restart(argv[2].parse()?, argv[3].parse()?);
    }
    ensure(
        ((argv.len() == 4 && matches!(argv[1].as_str(), "--h35" | "--restore"))
            || (argv.len() == 5 && argv[1] == "--step" && mount::good_id(&argv[4])))
            && elevated(),
        "需要由插件发起",
    )?;
    let pid: u32 = argv[2].parse()?;
    let nonce: u64 = argv[3].parse()?;
    let (host, image) = host_handle(pid)?;
    let site = Site::from_image(&image)?;
    let stop = open_event(pid, nonce, "stop", PROCESS_SYNCHRONIZE)?;
    let ready = open_event(pid, nonce, "ready", EVENT_MODIFY_STATE)?;
    exclusive(pid)?;
    site.binaries()?;
    let v = &site.protected;
    let _lock = v.lock()?;
    if v.record().try_exists()? {
        restore(&site)?
    }
    site.verify_clean()?;
    if argv[1] == "--restore" {
        return Ok(());
    }
    // Independent privileged recovery copy for the lifetime of a write session.
    // Never read authorisation data or restore bytes from a user's writable directory.
    v.prepare(&site.deck)?;
    exclusive(pid)?;
    ensure(stop.running() && host.running(), "已取消准备")?;
    let mut log = stamp().to_vec();
    let custom = if argv[1] == "--step" {
        let set = mount::materialize(&argv[4], &v.original())?;
        let pins = mount::fingerprint(&set);
        log = mount::journal(&argv[4], &pins);
        Some((set, pins))
    } else {
        None
    };
    replace_file(
        &v.record(),
        &v.path.join("active.tmp"),
        &log,
        &sha(&log),
        None,
    )?;
    let body = std::panic::catch_unwind(|| -> ResultX<()> {
        if let Some((ref set, ref pins)) = custom {
            static_update(&site, pins, Some((set, &host, &stop)))?;
            mount::check_session(&site, &argv[4])?;
        } else {
            update(&site, Some((&host, &stop)))?;
            ensure(inspect(&site.deck)? == 5, "挂载失败")?;
        }
        ready.signal()?;
        let wait = unsafe { WaitForMultipleObjects(2, [host.0, stop.0].as_ptr(), 0, INFINITE) };
        ensure(
            wait == WAIT_OBJECT_0 || wait == WAIT_OBJECT_0 + 1,
            "会话中断",
        )
    });
    restore(&site)?;
    body.map_err(|_| "保护事务中断")?
}
fn main() {
    if let Err(_e) = execute() {
        #[cfg(feature = "isolated")]
        eprintln!("{_e}");
        std::process::exit(2)
    }
}
