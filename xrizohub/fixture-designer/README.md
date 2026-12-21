# WM-100 夹具定位 1.11.0 · XrizoHub 插件

在 XrizoHub 中选择钳口、导入 STEP 或 STL 夹具、调整装配和毛坯位置，并预览仿真 G54。插件与 Fusion 机床仿真套件独立发布。

> [!WARNING]
> 这是未签名的离线仿真测试版。仅支持 Windows x64 默认安装目录中、原厂文件校验通过的 XrizoHub 1.3.1 水冷版。测试前断开机床网络和 USB。切勿用预览结果直接加工或向机床下发程序。

> [!IMPORTANT]
> **H35 台阶钳口尚未经过实物验证。** 该设计仅作为插件和离线仿真的辅助数据，不能作为制造或实际装夹的依据。

## 下载与安装

[fixture-v1.11.0 预发布版](https://github.com/mumchristmas/wm-100-sim/releases/tag/fixture-v1.11.0) · [下载 .xrext](https://github.com/mumchristmas/wm-100-sim/releases/download/fixture-v1.11.0/wm_fixture_designer-win32-x64-1.11.0.xrext)。安装只需插件文件。

| 文件 | 用途 |
| --- | --- |
| `wm_fixture_designer-win32-x64-1.11.0.xrext` | 单文件插件，直接导入，无需解压 |
| `wm100-fixture-1.11.0-source.zip` | 插件源码、构建工具、测试和所需的共享 STEP |
| `SHA256SUMS.txt` | 两个下载文件的 SHA-256，可用 PowerShell 的 `Get-FileHash` 核对 |

1. 退出仿真。升级前先切回原厂夹具，确认恢复成功。
2. 在 XrizoHub 的「插件管理 → 添加插件」里选取 `.xrext`，启用「WM-100 夹具定位」。首次启用时插件核对原厂文件，并在 `%LOCALAPPDATA%\WM100-HubBackups` 中保存备份。
3. 在「夹具方案 → 我的方案」中新建设计。选中官方虎钳底座可更换钳口，也可将 STEP、STP 或 STL 拖入视图。在「装配定位」中核对支承面、球规、毛坯与 G54，保存方案。
4. 点击「切换」并确认后，插件会写入仿真显示、碰撞模型和配置。Windows 可能要求管理员授权。保存其他工作后，点击「立即重启 Hub」或完全退出后重开。先加载仿真程序，再按方案尺寸重新建坯，复核 G54 和干涉。

停用或正常退出时插件会尝试还原原厂文件，再次启用时会重挂上次选择。要取消自动重挂，请主动选择「恢复原厂」并重启 Hub。卸载插件或更新 Hub 前也请先恢复原厂。遇到校验失败或恢复状态不明确时，请停止仿真并保留备份。

## 从源码构建

在 Windows x64 上准备 Python 3.12、Rust 1.88 和 Cargo。已验证 `x86_64-pc-windows-gnu` 工具链。保留源码包中 `cad/` 和 `xrizohub/` 的相对位置。在解压后的项目根目录运行以下 PowerShell 命令。

```powershell
python -m venv "$env:TEMP\wm100-build"
$python = "$env:TEMP\wm100-build\Scripts\python.exe"
Set-Location xrizohub/fixture-designer
& $python -m pip install -r requirements.txt
& $python -B build.py
```

构建脚本从 [转盘](../../cad/WM-100-Rotary-Table.step)、[虎钳底座](../../cad/WM-100-Vise-Base.step) 和 [5 个右侧零件](../../cad/jaws/) 生成装配、预览网格与导出模板。中间文件写进 `target/` 或 `CARGO_TARGET_DIR`。脚本先编译保护程序，再把它的 SHA-256 写入配套 DLL。不要混用不同构建的这两个文件。

默认构建自动检查安装包、CAD 输入、保护程序配对、插件接口和 8 个预设的预览，无需安装 Hub。若本机有符合要求的原厂 Hub，可用 `& $python -B build.py --test-hub` 在临时副本中另测备份、挂载、异常恢复和停用。测试版 DLL 和本机原厂文件不会打包。

## 源码与授权

本项目尚未为原创 Rust 插件、保护程序、QML / JavaScript 界面、构建工具和随附的 STEP 模型指定开放许可。Fusion 后处理器原创部分的 MIT 许可仅适用于该后处理器。

随附的 [xrizo-plugin-abi](vendor/xrizo-plugin-abi/) 绑定采用 [MIT 许可](vendor/xrizo-plugin-abi/LICENSE)。其他依赖沿用各自许可。STEP 导入调用本机 XrizoHub 的转换组件，安装包不包含 XrizoHub。
