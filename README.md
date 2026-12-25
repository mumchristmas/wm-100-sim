# WM-100 仿真套件

本项目为 xHorse WM-100 提供机床模型、装配基准和运动学数据，供开源与闭源 CAD/CAM 平台复用。Fusion 机床仿真套件与 XrizoHub 夹具定位插件独立发布。

| 用途 | 文件与说明 |
| --- | --- |
| 通用建模与仿真 | [STEP 与装配映射](cad/) · [运动学数据](data/) · [坐标约定](docs/coordinates.md) |
| Autodesk Fusion · 毫米制三轴与 A/C 分度（3+2） | [V6.2.2-1221 套件 ZIP](https://github.com/mumchristmas/wm-100-sim/releases/download/V6.2.2-1221/WM-100-V6.2.2-1221.zip) · [开发版 CPS V06.3.1-1223](fusion/post/XM100-V06-AC-INDEX.cps) · [安装与对位](docs/install.md) |
| XrizoHub 1.3.3 · 水冷版 | [原生夹具 1.13.0](https://github.com/mumchristmas/wm-100-sim/releases/tag/fixture-native-v1.13.0) · [安装与夹具库同步](xrizohub/fixture-designer/NATIVE-PREVIEW.md) |
| XrizoHub 1.3.1 · 水冷版 | [夹具定位 1.12.1](https://github.com/mumchristmas/wm-100-sim/releases/tag/fixture-v1.12.1) · [安装与恢复](xrizohub/fixture-designer/README.md#构建产物与安装) |

> [!WARNING]
> **从旧版升级时请核对后处理器。** V06-1215、V06.1-1216 的常规 NC 缺少自动换刀后的对刀指令。V06.2-1216 恢复了自动对刀，但手动测量仍可能只在仿真中出现。V6.2.2-1221 发布包沿用 V06.2.1-1216 的 CPS。开发版 V06.3.1-1223 支持设置仿真开始时的装刀状态，并[修正 G04 和 G82 的停留单位](docs/validation.md)。使用更早版本时，请[更新 CPS 并重新生成 NC](docs/install.md#更新后处理器)。

## CAD 与独立仿真

**V6.2.2-1221** 修正了整机 STEP、独立转台 STEP 与机床 F3D 中的[校准球规位置](docs/coordinates.md#固定校准球规)。从 V06.2.1-1216 发布包升级时，请[重新导入机床](docs/install.md#校准球规模型更新)。已有的工件坐标系和后处理器保持不变。

| 用途 | 文件与基准 |
| --- | --- |
| 机床装配 | [整机 STEP](cad/WM-100-Machine-ATC.step) 采用刀库收拢零位。[装配映射](cad/assembly.json)将实例路径关联到运动部件。 |
| 夹具设计 | [独立转台](cad/WM-100-Rotary-Table.step)以台面中心为原点。[虎钳底座](cad/WM-100-Vise-Base.step)可按[对位图](docs/install.md#虎钳底座对位)定位。 |
| 可换钳口 | [右侧 STEP](cad/jaws/) 包含大方、小方、大 V 主体、小 V 镶块和 H35 台阶钳口。小圆夹持用大 V 主体配镶块。 |
| 运动计算 | 按[坐标与运动学](docs/coordinates.md)读取[轴线、限位与偏置](data/kinematics.json)和[刀库轨迹](data/magazine.csv)，用[参考姿态](data/reference-poses.json)核对计算结果。 |

钳口以虎钳闭合位置为基准。复制右件，绕底座原点的 Z 轴旋转 180° 得到左件，再沿 ±Y 对称移动。小 V 镶块在全闭位置会相互干涉。钳口 STEP 在仓库中单独提供，未收入 Fusion 套件。

> [!IMPORTANT]
> **H35 台阶钳口尚未经过实物验证。** 该设计仅作为插件和离线仿真的辅助数据，不能作为制造或实际装夹的依据。

## XrizoHub 夹具插件

两个插件均为 Windows x64 离线技术演示，共用 Rust 和 QML 源码。按水冷版 Hub 版本选择安装包。STEP 导入依赖 Hub 的转换组件。

### Hub 1.3.3 · 原生夹具

[下载 1.13.0 XREXT](https://github.com/mumchristmas/wm-100-sim/releases/download/fixture-native-v1.13.0/wm_fixture_native-win32-x64-1.13.0.xrext) · [使用说明与参数映射](xrizohub/fixture-designer/NATIVE-PREVIEW.md) · [碰撞验证](docs/validation.md#原生夹具离线碰撞验证)

保存可用方案后，插件会将其同步到本机 Hub 夹具库。改名和删除也会同步。可点选毛坯底面、预估平口双爪开度，或单独导出配置 ZIP。切换夹具无需重启 Hub，但需重新加载仿真程序并建坯。毛坯偏移不会带动仿真 G54 的 X、Y 坐标。

### Hub 1.3.1 · 夹具定位

[下载 1.12.1 XREXT](https://github.com/mumchristmas/wm-100-sim/releases/download/fixture-v1.12.1/wm_fixture_designer-win32-x64-1.12.1.xrext) · [安装与恢复](xrizohub/fixture-designer/README.md#构建产物与安装)

此版本通过备份和替换本机仿真资源载入方案。切换或恢复后需重启 Hub，升级或卸载前请先恢复原厂文件。

> [!WARNING]
> 使用前断开机床网络和 USB。仿真未报警不能证明刀路安全或工件已夹紧，请勿据此进行实际加工。

## Autodesk Fusion 适配

开发版 V6.3.1-1223 · 机床配置 V06-ATC R1 · [套件文件清单](kit.json) · [验证范围](docs/validation.md)

[机床 F3D](fusion/machine/WM-100-FusionSim-ATC-V6.2.2-1221.f3d) 由 Fusion 机床库导出，包含可编辑的机床模型、运动轴和碰撞设置。

| 用途 | 操作 |
| --- | --- |
| 查看或修改机床结构 | 在 Fusion 中直接打开这份 F3D。 |
| 运行机床仿真 | 在制造工作区的机床库导入同一份 F3D，在本地后处理器库导入[配套 CPS](fusion/post/XM100-V06-AC-INDEX.cps)。 |
| 使用原厂虎钳 | 将[虎钳底座 F3D](fusion/fixtures/WM-100-Vise-Base.f3d) 插入装配，按[底面对位图](docs/install.md#虎钳底座对位)定位。 |

### 仿真与后处理

- **换刀与对刀**　异刀切换时，主轴先到旧刀位，刀库展开后还刀、取刀、收拢，再对刀。首刀动作按[起始装刀状态](docs/install.md#核对刀库联动)回放。刀库辅助轴仅用于仿真。运动中的干涉检查覆盖全部七组刀库部件与夹具，以及下盖、透明翻盖与毛坯。
- **NC 输出**　每次自动调用 `Tn M06` 后，下一行输出 `M654 Tn`。独立对刀与仿真按同一刀号和顺序安排。深孔钻削采用固定啄深且无停留时保留 G83，启用递减啄深或孔底停留时展开循环。
- **外部仿真包**　可随 NC 导出所选首道工序开始前的余料、可用的零件和夹具网格，以及刀具、工序和坐标系清单。默认关闭。

### 后处理接口与依赖

Fusion 内置的 Autodesk CAM 后处理引擎执行 JavaScript CPS，无需第三方插件。CPS 通过工序回调生成 NC，通过 Simulation 接口驱动刀库辅助轴。外部仿真程序可读取 STL 网格和 `wm100.simulation/1` 作业清单，按工序关联刀具与起始余料。

[机床与属性](docs/post-processor.md#机床与属性) · [CPS 回调](docs/post-processor.md#cps-回调) · [刀库运动](docs/post-processor.md#刀库运动) · [外部仿真包格式](docs/post-processor.md#外部仿真包)

## 授权范围

本仓库按组件说明许可范围。

| 组件 | 授权说明 |
| --- | --- |
| 机床、转台、虎钳及钳口模型，装配与运动学数据、文档 | 本项目尚未为这些内容指定开放许可。 |
| XrizoHub 插件 | 原创代码、界面和构建工具尚未指定开源许可。随附的 [xrizo-plugin-abi](xrizohub/fixture-designer/vendor/xrizo-plugin-abi/LICENSE) 采用 MIT，其他依赖沿用各自许可。 |
| Fusion 后处理器 | MIT 仅适用于下述原创贡献。 |

### 后处理器许可

`XM100-V06-AC-INDEX.cps` 基于 Autodesk 后处理器修改。本项目为 WM-100 编写的新增代码和原创修改采用 [MIT 许可证](fusion/post/LICENSE)。

Autodesk 原始代码保留其版权声明（© 2012–2025 Autodesk, Inc.），适用 [Autodesk 后处理器库](https://cam.autodesk.com/hsmposts)所列的许可条款。完整 CPS 的再分发须符合相应条款。
