# WM-100 仿真套件

面向 xHorse WM-100 的机床仿真套件。项目旨在让开源与闭源 CAD/CAM 平台共用同一套机床几何、装配基准和运动学数据，减少移植时重复建模与标定的工作。

当前版本提供 STEP 模型、JSON 装配与运动学数据、CSV 刀库轨迹。Autodesk Fusion 是首个完成适配的平台，支持毫米制三轴和 A/C 分度加工（3+2）。其他平台可基于通用数据开发机床仿真与后处理适配。

[**V06.1-1216 · 下载完整套件**](https://github.com/mumchristmas/wm-100-sim/releases/download/V06.1-1216/WM-100-V06.1-1216.zip) · 机床配置 V06-ATC R1 · [安装与对位](docs/install.md) · [验证范围](docs/validation.md) · [文件清单](kit.json)

**从 V06-1215 升级**　此版修复导入后换刀时刀库保持收拢的显示问题。只需[重新导入机床 F3D 并在设置中重选机床](docs/install.md#从-v06-1215-升级)，原有配套 CPS 可继续使用。

## CAD 与独立仿真

| 用途 | 文件与基准 |
| --- | --- |
| 机床装配 | [整机 STEP](cad/WM-100-Machine-ATC.step) 采用刀库收拢零位。[装配映射](cad/assembly.json)将实例路径关联到运动部件。 |
| 夹具设计 | [独立转台](cad/WM-100-Rotary-Table.step)以台面中心为原点。[虎钳底座](cad/WM-100-Vise-Base.step)可按[对位图](docs/install.md#虎钳底座对位)定位。 |
| 运动计算 | 按[坐标与运动学](docs/coordinates.md)读取[轴线、限位与偏置](data/kinematics.json)和[刀库轨迹](data/magazine.csv)，用[参考姿态](data/reference-poses.json)核对计算结果。 |

## Autodesk Fusion 适配

[机床 F3D](fusion/machine/WM-100-FusionSim-ATC-V06.1-1216.f3d) 由 Fusion 机床库导出，包含可编辑的机床模型、运动轴和碰撞设置。

| 用途 | 操作 |
| --- | --- |
| 查看或修改机床结构 | 在 Fusion 中直接打开这份 F3D。 |
| 运行机床仿真 | 在制造工作区的机床库导入同一份 F3D，在本地后处理器库导入[配套 CPS](fusion/post/XM100-V06-AC-INDEX.cps)。 |
| 使用原厂虎钳 | 将[虎钳底座 F3D](fusion/fixtures/WM-100-Vise-Base.f3d) 插入装配，按[底面对位图](docs/install.md#虎钳底座对位)定位。 |

### 仿真与后处理

- **换刀与对刀**　Fusion 回放刀库展开、还刀、取刀、收拢和对刀。刀库辅助轴仅用于仿真。运动中的干涉检查覆盖全部七组刀库部件与夹具，以及下盖、透明翻盖与毛坯。
- **NC 输出**　后处理器校验手动换刀和对刀指令。深孔钻削采用固定啄深且无停留时保留 G83，启用递减啄深或孔底停留时展开循环。
- **外部仿真包**　可随 NC 导出所选首道工序开始前的余料、可用的零件和夹具网格，以及刀具、工序和坐标系清单。默认关闭。

### 接口与依赖

Fusion 内置的 Autodesk CAM 后处理引擎执行 JavaScript CPS，无需第三方插件。刀库联动依赖 ATC R1 机床定义中的辅助轴及实体绑定。

| Autodesk CAM 接口 | 用途 |
| --- | --- |
| [PostProcessor](https://cam.autodesk.com/posts/reference/classPostProcessor.html) | 处理工序回调和 NC 输出，通过 `expandCyclePoint()` 展开钻孔循环。 |
| [MachineConfiguration](https://cam.autodesk.com/posts/reference/classMachineConfiguration.html) | 读取机床布局、轴配置和行程，计算 A/C 分度姿态。 |
| [Simulation](https://cam.autodesk.com/posts/reference/classSimulation.html) | 按轴名设置目标位置，向 Fusion 提交同步运动。 |
| [Mesh](https://cam.autodesk.com/posts/reference/classMesh.html) | 读取并校验外部仿真包所用的工件坐标系网格。 |

## 后处理器许可

`XM100-V06-AC-INDEX.cps` 基于 Autodesk 后处理器修改。本项目为 WM-100 编写的新增代码和原创修改采用 [MIT 许可证](fusion/post/LICENSE)。

Autodesk 原始代码保留其版权声明（© 2012–2025 Autodesk, Inc.），适用 [Autodesk 后处理器库](https://cam.autodesk.com/hsmposts)所列的许可条款。完整 CPS 的再分发须符合相应条款。
