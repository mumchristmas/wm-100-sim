# WM-100 仿真套件

面向 xHorse WM-100 的机床仿真套件。项目旨在让开源与闭源 CAD/CAM 平台共用同一套机床几何、装配基准和运动学数据，减少移植时重复建模与标定的工作。

当前版本提供 STEP 模型、JSON 装配与运动学数据、CSV 刀库轨迹。Autodesk Fusion 是首个完成适配的平台，支持毫米制三轴和 A/C 分度加工（3+2）。其他平台可基于通用数据开发机床仿真与后处理适配。

[**V06.2.1-1216 · 下载完整套件**](https://github.com/mumchristmas/wm-100-sim/releases/download/V06.2.1-1216/WM-100-V06.2.1-1216.zip) · [单独下载 CPS](https://github.com/mumchristmas/wm-100-sim/releases/download/V06.2.1-1216/XM100-V06-AC-INDEX.cps) · 机床配置 V06-ATC R1 · [安装与对位](docs/install.md) · [验证范围](docs/validation.md) · [文件清单](kit.json)

> [!WARNING]
> **请更新后处理器并重新生成 NC。** V06-1215、V06.1-1216 的常规 NC 缺少自动换刀后的对刀指令。V06.2-1216 已恢复自动对刀，但手动「测量刀具」仍可能只在仿真中出现。V06.2.1-1216 统一了自动与手动对刀。已导入 V06.1-1216 机床的用户只需[替换 CPS 并复核输出](docs/install.md#更新后处理器)。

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
- **NC 输出**　每次自动调用 `Tn M06` 后，下一行输出 `M654 Tn`。独立对刀与仿真按同一刀号和顺序安排。深孔钻削采用固定啄深且无停留时保留 G83，启用递减啄深或孔底停留时展开循环。
- **外部仿真包**　可随 NC 导出所选首道工序开始前的余料、可用的零件和夹具网格，以及刀具、工序和坐标系清单。默认关闭。

### 后处理接口与依赖

Fusion 内置的 Autodesk CAM 后处理引擎执行 JavaScript CPS，无需第三方插件。CPS 通过工序回调生成 NC，通过 Simulation 接口驱动刀库辅助轴。外部仿真程序可读取 STL 网格和 `wm100.simulation/1` 作业清单，按工序关联刀具与起始余料。

[机床与属性](docs/post-processor.md#机床与属性) · [CPS 回调](docs/post-processor.md#cps-回调) · [刀库运动](docs/post-processor.md#刀库运动) · [外部仿真包格式](docs/post-processor.md#外部仿真包)

## 后处理器许可

`XM100-V06-AC-INDEX.cps` 基于 Autodesk 后处理器修改。本项目为 WM-100 编写的新增代码和原创修改采用 [MIT 许可证](fusion/post/LICENSE)。

Autodesk 原始代码保留其版权声明（© 2012–2025 Autodesk, Inc.），适用 [Autodesk 后处理器库](https://cam.autodesk.com/hsmposts)所列的许可条款。完整 CPS 的再分发须符合相应条款。
