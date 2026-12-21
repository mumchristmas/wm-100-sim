#[allow(dead_code)]
mod mount;
mod platform;
mod preview;
mod session;
mod store;
mod step_engine;
use session::{Session, Task};
use xrizo_plugin_abi::*;

struct Fixture {
    host: HostContext,
    session: Session,
    viewer: preview::Viewer,
}
impl Fixture {
    fn reply(&mut self) {
        self.session.refresh();
        let s = &self.session.status;
        let (key, sign) = preview::catalog::active(&s.selection).unwrap_or_default();
        self.host.post_message_to_ui(
            serde_json::json!({
                "topic":"wm100.fixture","version":env!("CARGO_PKG_VERSION"),
                "restartRequired":s.restart_required,
                "restarting":self.session.restarting.is_some(),"restartError":self.session.restart_error,
                "active":s.selection,"planKey":key,"planSignature":sign,"phase":s.phase,"message":s.message,"backup":s.backup,"mounted":s.watch.is_some()
            })
            .to_string(),
        );
    }
}
impl XrizoPlugin for Fixture {
    const INFO:AbiPluginInfo=AbiPluginInfo{
        id:if cfg!(feature="replica"){c_str_ptr!("wm_xy_lab")}else{c_str_ptr!("wm_fixture_designer")},name:if cfg!(feature="replica"){c_str_ptr!("WM-100 偏心副本测试")}else{c_str_ptr!("WM-100 夹具定位 · 技术演示")},
        version:c_str_ptr!(env!("CARGO_PKG_VERSION")),author:c_str_ptr!("WM-100 Fixture Designer"),
        description:c_str_ptr!("技术演示，仅限 XrizoHub 1.3.1 水冷版离线仿真。夹具碰撞检测仍需实测验证。即使仿真未报警，也可能发生碰撞。请勿据此进行实际加工。支持 STEP / STL 导入、卡爪开合、夹持基准面和仿真 G54 预览。"),
        r#type:c_str_ptr!("workbench"),entry_qml:c_str_ptr!("assets/main.qml"),
        category:c_str_ptr!("仿真"),tooltip:c_str_ptr!("技术演示 · 夹具碰撞检测仍需实测验证"),..AbiPluginInfo::empty()
    };
    fn create(host: HostContext) -> Self {
        Self {
            host,
            session: Session::new(),
            viewer: preview::Viewer::default(),
        }
    }
    fn activate(&mut self) -> i32 {
        if !self.session.active {
            self.host
                .log(LogLevel::Info, concat!("WM100FX ", env!("CARGO_PKG_VERSION"), " Rust panel ready"));
            self.session.activate();
        }
        XRIZO_OK
    }
    fn deactivate(&mut self) -> i32 {
        self.viewer.stop();
        let restarting = self.session.restarting.is_some();
        match self.session.end() {
            Ok(was) => {
                if was && !restarting {
                    self.host.show_message(
                        "WM-100 · 已恢复原厂",
                        "已恢复并校验原厂夹具，重启 Hub 后生效。请重新建坯。",
                    )
                }
                XRIZO_OK
            }
            Err(e) => {
                self.host.log(LogLevel::Error, e.to_string());
                self.host.show_message("WM-100 · 请暂停仿真", e.to_string());
                XRIZO_ERR_GENERIC
            }
        }
    }
    fn invoke(&mut self, command: &str, payload: &str) -> i32 {
        match command {
            "placement.deletePlan" | "placement.renameAsset" | "placement.deleteAsset" => {
                self.session.refresh();
                self.host.post_message_to_ui(preview::catalog::manage_reply(
                    &self.session,
                    command,
                    payload,
                ));
                return XRIZO_OK;
            }
            "placement.apply" | "placement.switch" => {
                self.session.refresh();
                let pending = if command == "placement.switch" {
                    self.viewer.switch_plan(payload, &self.session)
                } else {
                    self.viewer.prepare(payload, &self.session)
                };
                match pending {
                    Ok(id) => {
                        self.session.start(Task::Step(id));
                        self.reply();
                    }
                    Err(e) => self.host.post_message_to_ui(
                        serde_json::json!({"topic":command,"error":e.to_string()}).to_string(),
                    ),
                }
                return XRIZO_OK;
            }
            "placement.pick" | "placement.import" | "placement.poll" | "placement.reopen"
            | "placement.review" | "placement.inspect" | "placement.preview"
            | "placement.savePlan" | "placement.cards" | "placement.catalog" | "placement.open"
            | "placement.export" | "placement.plan" | "placement.faces" | "placement.read"
            | "placement.save" => {
                self.host
                    .post_message_to_ui(self.viewer.invoke(command, payload));
                return XRIZO_OK;
            }
            "fixture.defaults" => {
                self.host.post_message_to_ui(r#"{"normal":"+Z","rotation":0,"datum":null,"dx":0,"dy":0,"dz":0,"gauge":true}"#);
                return XRIZO_OK;
            }
            "fixture.status" => (),
            "fixture.restart" => self.session.request_restart(payload),
            "fixture.check" => self.session.start(Task::Check),
            "fixture.factory" => self.session.start(Task::Factory),
            "fixture.h35" => self.session.start(Task::H35),
            _ => return XRIZO_ERR_NOT_SUPPORTED,
        }
        self.reply();
        XRIZO_OK
    }
}
xrizo_plugin_export!(Fixture);
