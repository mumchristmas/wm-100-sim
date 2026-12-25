//! Check the active Hub build without mounting, restoring or changing a simulator.
//! Only explicit plan operations may write a tracked user-library package.
use crate::store;
use serde_json::{json, Value};
use std::thread::JoinHandle;

pub struct Session {
    pub active: bool,
    phase: &'static str,
    message: String,
    job: Option<JoinHandle<Result<(), String>>>,
}

impl Session {
    pub fn new() -> Self {
        Self {
            active: false,
            phase: "idle",
            message: String::new(),
            job: None,
        }
    }
    pub fn activate(&mut self) {
        self.active = true;
        self.check();
    }
    pub fn check(&mut self) {
        if !self.active || self.job.is_some() {
            return;
        }
        self.phase = "busy";
        self.message = "正在核对 Hub 组件和水冷机型资源…".into();
        match std::thread::Builder::new()
            .name("wm-native-check".into())
            .spawn(|| store::check_native().map_err(|e| e.to_string()))
        {
            Ok(job) => self.job = Some(job),
            Err(e) => {
                self.phase = "error";
                self.message = e.to_string();
            }
        }
    }
    pub fn refresh(&mut self) {
        if self.job.as_ref().is_some_and(|j| j.is_finished()) {
            match self
                .job
                .take()
                .unwrap()
                .join()
                .unwrap_or_else(|_| Err("校验中断，请重试。".into()))
            {
                Ok(()) => {
                    self.phase = "native";
                    self.message =
                        "保存后自动同步到 Hub 夹具库。在「机床仿真 → 切换夹具」中选择使用。".into();
                }
                Err(e) => {
                    self.phase = "error";
                    self.message = e;
                }
            }
        }
    }
    pub fn ready(&self) -> bool {
        self.active && self.phase == "native"
    }
    pub fn status(&self) -> Value {
        json!({
            "topic":"wm100.fixture","version":env!("WM100FX_VERSION"),
            "native":true,"release133":store::release_133(),"nativeReady":self.ready(),"phase":self.phase,"message":self.message,
            "backup":false,"mounted":false,"active":"","restartRequired":false,"restarting":false
        })
    }
    pub fn end(&mut self) {
        if let Some(job) = self.job.take() {
            let _ = job.join();
        }
        self.active = false;
        self.phase = "idle";
        self.message = "插件已停用。".into();
    }
}
impl Drop for Session {
    fn drop(&mut self) {
        self.end();
    }
}
