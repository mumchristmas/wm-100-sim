//! # xrizo-plugin-abi
//!
//! XrizoHub 自定义插件 C ABI 的 Rust 镜像与安全包装（当前 v3——机床桥）。
//!
//! - 结构体定义与 `CamPluginSdk/include/xrizo_plugin_abi.h` **逐字段一字不差**，
//!   `tests` 里有 `size_of` 断言防止两边悄然漂移（追加字段必须双侧同步 +
//!   提升版本号）；
//! - [`HostContext`] 把宿主回调表包成 panic 安全、指针安全的方法；
//! - [`xrizo_plugin_export!`] 宏生成全部 8 个 `#[no_mangle]` 纯 C 导出符号
//!   （v2 新增 `xrizo_plugin_on_ui_message`）。
//!
//! v2 变更（保持 v1 插件二进制兼容：能力表 120B 布局不动，reserved[0..3] 转正）：
//! - 宿主能力表新增四槽：`host_free_string`（内存铁律）/ `host_post_message_to_ui`
//!   （JSON 总线上行）/ `host_register_viewport_slot` / `host_send_viewport_command`
//!   （3D 视口占位管道）；
//! - UI/消息类宿主回调升级为"任意线程可调"（宿主自动投递主线程——后台线程
//!   发起通信从此合法；过渡期插件侧周期任务仍推荐 QML Timer 模式）；
//! - trait 新增 [`XrizoPlugin::on_ui_message`]（默认静默接收，存量插件源码零改动）。
//!
//! v3 变更（2026-12-15 机床桥；120B 布局再零移动，reserved[4] 转正）：
//! - 宿主能力表新增 [`AbiHostFunctions::host_call_machine`]（偏移 88）：
//!   机床命令网关——请求与响应均为 UTF-8 JSON，宿主中转，机床 SDK 不越界；
//! - 应答串由宿主分配，经 [`HostContext::free_host_string`] 释放（v2 预留的
//!   内存铁律出口迎来首个用户）；无权限/桥不可用等一律以 JSON 错误体应答；
//! - 无新增插件导出符号；老宿主（无此槽）上 `call_machine` 返回 `None`。

#![allow(clippy::missing_safety_doc)]

use std::ffi::{c_char, c_void, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};

/// 与 C 侧 `XRIZO_PLUGIN_ABI_VERSION` 一致（v3；宿主接受 {1, 2, 3}）
pub const XRIZO_PLUGIN_ABI_VERSION: u32 = 3;

/// 与 C 侧 `XRIZO_ABI_HOST_FUNCTIONS_MIN_SIZE` 一致（v1 已知字段前缀大小）
pub const XRIZO_ABI_HOST_FUNCTIONS_MIN_SIZE: usize = 24;

/// 与 C 侧 `XRIZO_ABI_PLUGIN_INFO_MIN_SIZE` 一致
pub const XRIZO_ABI_PLUGIN_INFO_MIN_SIZE: usize = 96;

pub const XRIZO_OK: i32 = 0;
pub const XRIZO_ERR_INVALID_ARG: i32 = -1;
pub const XRIZO_ERR_NOT_SUPPORTED: i32 = -2;
pub const XRIZO_ERR_GENERIC: i32 = -3;
pub const XRIZO_ERR_HOST_REJECT: i32 = -4;
/// 宿主收到的"插件内部 panic 已被 SDK 捕获"状态码
pub const XRIZO_ERR_PLUGIN_PANIC: i32 = -100;

pub const XRIZO_LOG_INFO: i32 = 0;
pub const XRIZO_LOG_WARNING: i32 = 1;
pub const XRIZO_LOG_ERROR: i32 = 2;

/// 宿主能力表（C: `struct XrizoAbiHostFunctions`，sizeof 恒 120B）
/// v2 将 v1 reserved 前四槽转正；v3 将 reserved[4]（偏移 88）转正为机床网关。
/// 旧插件按前缀/自身结构视图无视新一代槽位。
#[repr(C)]
pub struct AbiHostFunctions {
    pub struct_size: u32,
    pub abi_version: u32,
    pub log: Option<unsafe extern "C" fn(user: *mut c_void, level: i32, msg: *const c_char)>,
    pub show_message:
        Option<unsafe extern "C" fn(user: *mut c_void, title: *const c_char, text: *const c_char)>,
    pub host_free_string: Option<unsafe extern "C" fn(user: *mut c_void, str_: *const c_char)>,
    pub host_post_message_to_ui:
        Option<unsafe extern "C" fn(user: *mut c_void, json: *const c_char)>,
    pub host_register_viewport_slot:
        Option<unsafe extern "C" fn(user: *mut c_void, viewport_id: i32)>,
    pub host_send_viewport_command:
        Option<unsafe extern "C" fn(user: *mut c_void, viewport_id: i32, json: *const c_char)>,
    /// 预留扩容槽（偏移 56..88），本代未用不得触碰
    pub reserved: [*mut c_void; 4],
    /// [v3] 机床命令网关（偏移 88，原 reserved[4]）：请求 JSON →
    /// 宿主分配的应答 JSON 串。`None` = 宿主无此槽（老宿主语义降级）。
    pub host_call_machine:
        Option<unsafe extern "C" fn(user: *mut c_void, request_json: *const c_char) -> *mut c_char>,
    /// 预留扩容槽（偏移 96..120），本代未用不得触碰
    pub reserved_v3: [*mut c_void; 3],
}

/// 插件自描述（C: `struct XrizoAbiPluginInfo`）
/// 指针字段必须指向进程生命周期存储（static / &'static str / include_bytes!）
#[repr(C)]
#[derive(Clone, Copy)]
pub struct AbiPluginInfo {
    pub struct_size: u32,
    pub abi_version: u32,
    pub id: *const c_char,
    pub name: *const c_char,
    pub version: *const c_char,
    pub author: *const c_char,
    pub description: *const c_char,
    pub r#type: *const c_char,
    pub entry_qml: *const c_char,
    pub icon_png: *const c_char,
    pub icon_png_size: usize,
    pub category: *const c_char,
    pub tooltip: *const c_char,
    pub reserved: [*mut c_void; 8],
}

impl AbiPluginInfo {
    pub const fn empty() -> Self {
        Self {
            struct_size: 0,
            abi_version: XRIZO_PLUGIN_ABI_VERSION,
            id: std::ptr::null(),
            name: std::ptr::null(),
            version: std::ptr::null(),
            author: std::ptr::null(),
            description: std::ptr::null(),
            r#type: std::ptr::null(),
            entry_qml: std::ptr::null(),
            icon_png: std::ptr::null(),
            icon_png_size: 0,
            category: std::ptr::null(),
            tooltip: std::ptr::null(),
            reserved: [std::ptr::null_mut(); 8],
        }
    }
}

/// 日志级别强类型
#[derive(Debug, Clone, Copy)]
pub enum LogLevel {
    Info,
    Warning,
    Error,
}

impl LogLevel {
    fn as_level(self) -> i32 {
        match self {
            Self::Info => XRIZO_LOG_INFO,
            Self::Warning => XRIZO_LOG_WARNING,
            Self::Error => XRIZO_LOG_ERROR,
        }
    }
}

/// 宿主上下文：宿主回调表的安全包装。
///
/// C 侧契约：能力表为进程生命周期静态对象，故此处 `&'static` 是成立的。
#[derive(Clone, Copy)]
pub struct HostContext {
    functions: &'static AbiHostFunctions,
    user: *mut c_void,
}

impl HostContext {
    /// # Safety
    /// `functions` 必须由宿主以进程生命周期静态对象形式提供，
    /// 且其 struct_size / abi_version 已由调用方（导出宏 create）校验通过。
    pub unsafe fn from_raw(functions: *const AbiHostFunctions, user: *mut c_void) -> Self {
        Self {
            functions: &*functions,
            user,
        }
    }

    /// 写宿主调试日志（线程安全；UTF-8 自动转换，可含中文）
    pub fn log(&self, level: LogLevel, msg: impl AsRef<str>) {
        let Some(log) = self.functions.log else {
            return;
        };
        if let Ok(text) = CString::new(msg.as_ref()) {
            unsafe { log(self.user, level.as_level(), text.as_ptr()) };
        }
    }

    /// 弹出宿主消息框（自动关闭；v2：任意线程可调，宿主自动投递主线程）
    pub fn show_message(&self, title: impl AsRef<str>, text: impl AsRef<str>) {
        let Some(show_message) = self.functions.show_message else {
            return;
        };
        if let (Ok(title), Ok(text)) = (CString::new(title.as_ref()), CString::new(text.as_ref())) {
            unsafe { show_message(self.user, title.as_ptr(), text.as_ptr()) };
        }
    }

    /// [v2] 内存铁律出口：释放"宿主分配并返回给插件"的动态字符串。
    /// v3 机床网关应答串是首个用户（宿主 malloc / 插件经此归还）——
    /// [`Self::call_machine`] 内部已自动配对，业务代码通常无需直调；
    /// 旧宿主该槽为 NULL 时 no-op。
    pub fn free_host_string(&self, s: *const c_char) {
        let Some(free_fn) = self.functions.host_free_string else {
            return;
        };
        unsafe { free_fn(self.user, s) };
    }

    /// [v2] JSON 总线上行：插件 → 宿主 → 本插件 QML 视图（messageReceived）。
    /// 任意线程可调（宿主自动投递主线程）；无 QML 视图时无害 no-op + 日志。
    pub fn post_message_to_ui(&self, json: impl AsRef<str>) {
        let Some(post) = self.functions.host_post_message_to_ui else {
            return;
        };
        if let Ok(text) = CString::new(json.as_ref()) {
            unsafe { post(self.user, text.as_ptr()) };
        }
    }

    /// [v2] 3D 视口占位：登记本插件使用的视口槽位（幂等；宿主侧登记+日志）
    pub fn register_viewport_slot(&self, viewport_id: i32) {
        let Some(register) = self.functions.host_register_viewport_slot else {
            return;
        };
        unsafe { register(self.user, viewport_id) };
    }

    /// [v2] 3D 视口占位：向视口发送 JSON 命令（宿主转发至 QML HostViewport
    /// 组件；自研渲染窗口就绪后由宿主接管转发实现，插件接口不变）
    pub fn send_viewport_command(&self, viewport_id: i32, json: impl AsRef<str>) {
        let Some(send) = self.functions.host_send_viewport_command else {
            return;
        };
        if let Ok(text) = CString::new(json.as_ref()) {
            unsafe { send(self.user, viewport_id, text.as_ptr()) };
        }
    }

    /// [v3] 机床命令网关：请求经宿主中转（机床 SDK 不越界），返回应答 JSON。
    ///
    /// - `Some(resp)` = 网关已应答（错误也是 JSON 体，看其中的 code/msg）；
    /// - `None` = 宿主未提供本槽（v2 及更老宿主）——调用方应降级处理
    ///   （请求含内嵌 NUL 时同样返回 `None`：JSON 正常不会出现此情形）；
    /// - 应答串为宿主分配，本方法复制后即经 [`HostContext::free_host_string`]
    ///   归还原指针——调用方拿到的 `String` 无需任何回收动作。
    pub fn call_machine(&self, request: impl AsRef<str>) -> Option<String> {
        let Some(call) = self.functions.host_call_machine else {
            return None;
        };
        let Ok(text) = CString::new(request.as_ref()) else {
            return None;
        };
        let resp = unsafe { call(self.user, text.as_ptr()) };
        if resp.is_null() {
            return None;
        }
        let owned = unsafe { CStr::from_ptr(resp) }
            .to_string_lossy()
            .into_owned();
        self.free_host_string(resp);
        Some(owned)
    }
}

/// 插件业务逻辑 trait：由示例/第三方插件实现
pub trait XrizoPlugin {
    /// 插件自描述（伴随类型；用 [`info!`] 宏生成 const 便捷）
    const INFO: AbiPluginInfo;

    /// 创建实例（对应 xrizo_plugin_create）
    fn create(host: HostContext) -> Self
    where
        Self: Sized;

    /// 激活（幂等）
    fn activate(&mut self) -> i32 {
        XRIZO_OK
    }

    /// 停用（句柄保持有效）
    fn deactivate(&mut self) -> i32 {
        XRIZO_OK
    }

    /// 命令调用（"贡献点"通道）
    fn invoke(&mut self, command: &str, payload_json: &str) -> i32;

    /// [v2] JSON 总线下行：QML（xrizoBridge.sendToPlugin）→ 本插件。
    /// 默认实现 XRIZO_OK（静默接收）——存量插件源码零改动。
    fn on_ui_message(&mut self, _json: &str) -> i32 {
        XRIZO_OK
    }
}

/// `&'static str` → `*const c_char` 的 const 辅助（仅接受带 NUL 终止的字面量）
#[macro_export]
macro_rules! c_str_ptr {
    ($s:expr) => {{
        // $s 必须是 &'static str 字面量：编译期拼接 NUL 保证 C 侧终止符
        const FULL: &str = concat!($s, "\0");
        FULL.as_ptr() as *const std::ffi::c_char
    }};
}

/// 生成 8 个纯 C 导出符号（v2：+ on_ui_message），把 [`XrizoPlugin`] 实现桥接给宿主。
///
/// 用法：在 cdylib crate 根部写 `xrizo_plugin_export!(PerfPlugin);`
///
/// 句柄模型：`Box<$plugin>` 是瘦指针（具体类型），可安全往返 `void*`；
/// 刻意不使用 `Box<dyn Trait>`（胖指针 cast 成 void* 会丢失 vtable → UB）。
#[macro_export]
macro_rules! xrizo_plugin_export {
    ($plugin:ty) => {
        #[no_mangle]
        pub unsafe extern "C" fn xrizo_plugin_abi_version() -> u32 {
            $crate::XRIZO_PLUGIN_ABI_VERSION
        }

        #[no_mangle]
        pub unsafe extern "C" fn xrizo_plugin_create(
            host: *const $crate::AbiHostFunctions,
            user: *mut std::ffi::c_void,
            plugin_out: *mut *mut std::ffi::c_void,
        ) -> i32 {
            $crate::guard_unwind(|| {
                if host.is_null() || plugin_out.is_null() {
                    return $crate::XRIZO_ERR_INVALID_ARG;
                }
                // 宿主能力表最小契约校验：struct_size 覆盖已知字段前缀 + 版本一致
                //（宿主按本插件版本回填 abi_version；未知更高版本拒之——防冒进）。
                let host_table = unsafe { &*host };
                if (host_table.struct_size as usize) < $crate::XRIZO_ABI_HOST_FUNCTIONS_MIN_SIZE
                    || host_table.abi_version != $crate::XRIZO_PLUGIN_ABI_VERSION
                {
                    return $crate::XRIZO_ERR_HOST_REJECT;
                }
                let host_ctx = $crate::HostContext::from_raw(host, user);
                let boxed: Box<$plugin> = Box::new(<$plugin>::create(host_ctx));
                *plugin_out = Box::into_raw(boxed).cast::<std::ffi::c_void>();
                $crate::XRIZO_OK
            })
        }

        #[no_mangle]
        pub unsafe extern "C" fn xrizo_plugin_get_info(
            _plugin: *mut std::ffi::c_void,
            out_info: *mut $crate::AbiPluginInfo,
        ) -> i32 {
            $crate::guard_unwind(|| {
                if out_info.is_null() {
                    return $crate::XRIZO_ERR_INVALID_ARG;
                }
                let mut info = <$plugin as $crate::XrizoPlugin>::INFO;
                info.struct_size = std::mem::size_of::<$crate::AbiPluginInfo>() as u32;
                info.abi_version = $crate::XRIZO_PLUGIN_ABI_VERSION;
                *out_info = info;
                $crate::XRIZO_OK
            })
        }

        #[no_mangle]
        pub unsafe extern "C" fn xrizo_plugin_activate(plugin: *mut std::ffi::c_void) -> i32 {
            $crate::guard_unwind(|| $crate::with_plugin_mut::<$plugin>(plugin, |p| p.activate()))
        }

        #[no_mangle]
        pub unsafe extern "C" fn xrizo_plugin_deactivate(plugin: *mut std::ffi::c_void) -> i32 {
            $crate::guard_unwind(|| $crate::with_plugin_mut::<$plugin>(plugin, |p| p.deactivate()))
        }

        #[no_mangle]
        pub unsafe extern "C" fn xrizo_plugin_invoke(
            plugin: *mut std::ffi::c_void,
            command_id: *const std::ffi::c_char,
            payload_json: *const std::ffi::c_char,
        ) -> i32 {
            $crate::guard_unwind(|| {
                if command_id.is_null() {
                    return $crate::XRIZO_ERR_INVALID_ARG;
                }
                let command = std::ffi::CStr::from_ptr(command_id).to_string_lossy();
                let payload = if payload_json.is_null() {
                    String::new()
                } else {
                    std::ffi::CStr::from_ptr(payload_json)
                        .to_string_lossy()
                        .into_owned()
                };
                $crate::with_plugin_mut::<$plugin>(plugin, |p| {
                    p.invoke(command.as_ref(), payload.as_str())
                })
            })
        }

        #[no_mangle]
        pub unsafe extern "C" fn xrizo_plugin_on_ui_message(
            plugin: *mut std::ffi::c_void,
            json: *const std::ffi::c_char,
        ) -> i32 {
            $crate::guard_unwind(|| {
                if json.is_null() {
                    return $crate::XRIZO_ERR_INVALID_ARG;
                }
                let text = std::ffi::CStr::from_ptr(json).to_string_lossy();
                // 注意：Cow<str> 的 .as_str() 是 unstable（str_as_str）——
                // 用 AsRef<str> 通路（同 v1 invoke 的写法精神）
                $crate::with_plugin_mut::<$plugin>(plugin, |p| p.on_ui_message(text.as_ref()))
            })
        }

        #[no_mangle]
        pub unsafe extern "C" fn xrizo_plugin_destroy(plugin: *mut std::ffi::c_void) -> i32 {
            if plugin.is_null() {
                return $crate::XRIZO_ERR_INVALID_ARG;
            }
            // Drop 阶段的 panic 同样不允许逃出 extern "C"（与其余入口防线一致）
            $crate::guard_unwind(|| {
                unsafe { drop(Box::from_raw(plugin.cast::<$plugin>())) };
                $crate::XRIZO_OK
            })
        }
    };
}

/// 句柄 → `&mut T`（具体类型瘦指针，创建/销毁由宏两端对称完成）
///
/// # Safety
/// plugin 必须是 `xrizo_plugin_create` 返回的、尚未 destroy 的同类型句柄
pub unsafe fn with_plugin_mut<T: XrizoPlugin>(
    plugin: *mut std::ffi::c_void,
    f: impl FnOnce(&mut T) -> i32,
) -> i32 {
    if plugin.is_null() {
        return XRIZO_ERR_INVALID_ARG;
    }
    let p = plugin.cast::<T>();
    f(&mut *p)
}

/// 统一 panic 防线：任何闭包 panic 均转为 XRIZO_ERR_PLUGIN_PANIC 返回
pub fn guard_unwind(body: impl FnOnce() -> i32) -> i32 {
    match catch_unwind(AssertUnwindSafe(body)) {
        Ok(status) => status,
        Err(_) => XRIZO_ERR_PLUGIN_PANIC,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 与 C 头文件逐字段一致的最小验证（x64 MSVC）：
    /// v3 布局不变量——四新槽(4*8) + reserved[4](32) + host_call_machine(8)
    /// + reserved_v3[3](24) == v1 reserved[12](96)，总宽保持 120B，
    /// 既有字段偏移零移动（v1/v2 二进制兼容的地基）。
    #[test]
    fn abi_layout_matches_c_header() {
        assert_eq!(
            std::mem::size_of::<AbiHostFunctions>(),
            120,
            "struct XrizoAbiHostFunctions"
        );
        assert_eq!(
            std::mem::size_of::<AbiPluginInfo>(),
            160,
            "struct XrizoAbiPluginInfo"
        );
        /* 新槽偏移复核：show_message 之后紧跟四新槽，首槽在 24 字节处 */
        let probe = AbiHostFunctions {
            struct_size: 120,
            abi_version: 3,
            log: None,
            show_message: None,
            host_free_string: None,
            host_post_message_to_ui: None,
            host_register_viewport_slot: None,
            host_send_viewport_command: None,
            reserved: [std::ptr::null_mut(); 4],
            host_call_machine: None,
            reserved_v3: [std::ptr::null_mut(); 3],
        };
        let base = &probe as *const _ as usize;
        assert_eq!(&probe.host_free_string as *const _ as usize - base, 24);
        assert_eq!(
            &probe.host_post_message_to_ui as *const _ as usize - base,
            32
        );
        assert_eq!(
            &probe.host_register_viewport_slot as *const _ as usize - base,
            40
        );
        assert_eq!(
            &probe.host_send_viewport_command as *const _ as usize - base,
            48
        );
        assert_eq!(
            &probe.reserved as *const _ as usize - base,
            56,
            "v2 保留尾槽起点"
        );
        assert_eq!(
            &probe.host_call_machine as *const _ as usize - base,
            88,
            "v3 机床网关槽（原 reserved[4]）"
        );
        assert_eq!(
            &probe.reserved_v3 as *const _ as usize - base,
            96,
            "v3 保留尾槽起点"
        );
    }

    #[test]
    fn exports_constants() {
        assert_eq!(XRIZO_PLUGIN_ABI_VERSION, 3);
        assert_eq!(XRIZO_ERR_PLUGIN_PANIC, -100);
    }

    /// 存量 trait 兼容：on_ui_message 默认实现取 XRIZO_OK（源码零改动验证）
    #[test]
    fn default_on_ui_message_is_ok() {
        struct Dummy;
        impl XrizoPlugin for Dummy {
            const INFO: AbiPluginInfo = AbiPluginInfo::empty();
            fn create(_host: HostContext) -> Self {
                Dummy
            }
            fn invoke(&mut self, _: &str, _: &str) -> i32 {
                XRIZO_OK
            }
        }
        let mut d = Dummy;
        assert_eq!(d.on_ui_message("{\"any\":1}"), XRIZO_OK);
    }

    /// [v3] call_machine 包装闭环：应答复制 + 配对归还原指针（内存铁律首用户）
    #[test]
    fn call_machine_wraps_and_frees() {
        use std::sync::atomic::{AtomicUsize, Ordering};

        static FREED: AtomicUsize = AtomicUsize::new(0);

        unsafe extern "C" fn fake_call(_u: *mut c_void, req: *const c_char) -> *mut c_char {
            // 复读机宿主：请求原样作为应答（足够验证"复制+配对释放"闭环）
            let text = unsafe { CStr::from_ptr(req) }
                .to_string_lossy()
                .into_owned();
            CString::new(text).expect("echo json").into_raw()
        }
        unsafe extern "C" fn fake_free(_u: *mut c_void, s: *const c_char) {
            if !s.is_null() {
                drop(unsafe { CString::from_raw(s as *mut c_char) });
            }
            FREED.fetch_add(1, Ordering::SeqCst);
        }

        /// 静态表包装：AbiHostFunctions 含裸指针（宿主侧 &'static 契约），
        /// 静态化需要形式上的 Sync——两块表仅用于本测试、无并发写，断言安全成立。
        struct SyncHostTable(AbiHostFunctions);
        unsafe impl Sync for SyncHostTable {}

        static TABLE_V3: SyncHostTable = SyncHostTable(AbiHostFunctions {
            struct_size: 120,
            abi_version: 3,
            log: None,
            show_message: None,
            host_free_string: Some(fake_free),
            host_post_message_to_ui: None,
            host_register_viewport_slot: None,
            host_send_viewport_command: None,
            reserved: [std::ptr::null_mut(); 4],
            host_call_machine: Some(fake_call),
            reserved_v3: [std::ptr::null_mut(); 3],
        });
        static TABLE_OLD: SyncHostTable = SyncHostTable(AbiHostFunctions {
            struct_size: 120,
            abi_version: 2,
            log: None,
            show_message: None,
            host_free_string: Some(fake_free),
            host_post_message_to_ui: None,
            host_register_viewport_slot: None,
            host_send_viewport_command: None,
            reserved: [std::ptr::null_mut(); 4],
            host_call_machine: None,
            reserved_v3: [std::ptr::null_mut(); 3],
        });

        // 新宿主：应答复制正确，且宿主分配的原指针恰好被归还一次
        let ctx = unsafe { HostContext::from_raw(&TABLE_V3.0, std::ptr::null_mut()) };
        let resp = ctx.call_machine("{\"op\":\"echo\"}").expect("must answer");
        assert_eq!(resp, "{\"op\":\"echo\"}");
        assert_eq!(
            FREED.load(Ordering::SeqCst),
            1,
            "应答指针必须经 free_host_string 归还"
        );

        // 老宿主（槽位 NULL）：降级语义 None，不 panic、无归还
        let old = unsafe { HostContext::from_raw(&TABLE_OLD.0, std::ptr::null_mut()) };
        assert!(old.call_machine("{\"op\":\"echo\"}").is_none());
        assert_eq!(FREED.load(Ordering::SeqCst), 1);
    }
}
