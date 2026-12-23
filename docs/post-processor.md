# WM-100 后处理接口

[XM100-V06-AC-INDEX.cps](../fusion/post/XM100-V06-AC-INDEX.cps) 由 Fusion 内置的 Autodesk CAM 后处理引擎执行。Fusion 提供机床定义、工序、刀具和刀路事件。外部程序可读取 CPS 导出的作业包，独立仿真所需的机床几何与运动学见[坐标说明](coordinates.md)。

## 调用入口

| Fusion 入口 | 触发条件 | 输出 |
| --- | --- | --- |
| NC 程序 → 后处理 | 使用配套 CPS | UTF-8 编码的毫米制 `.nc` 文件 |
| 使用机床进行仿真 | `getSimulationStreamPath()` 返回非空路径 | 向 Fusion 提交机床运动。通过回放检查后，加入换刀和对刀动作 |
| NC 程序 → 后处理，启用“导出外部仿真包” | 同一设置、同一工件偏置，具备有效起始毛坯 | 在 NC 文件旁另建目录，写入 STL 和 `manifest.json` |

机床仿真期间不导出作业包。刀库辅助轴运动仅提交给仿真引擎，不写入常规 NC。

### 机床与属性

按[安装说明](install.md)绑定本地后处理器 `user://XM100-V06-AC-INDEX.cps`。开发版 CPS V06.3.1-1223 使用 V6.2.2-1221 球规修正版机床。机床沿用内部型号 `WM-100-FusionSim-ATC-V06-1215`。该型号在仿真启动时检查机床说明中的 `ATC R1` 标记。

| 后处理器属性 | 类型与默认值 | 作用 |
| --- | --- | --- |
| `wm100InitialSpindle` | 机床枚举，`unknown` | [开始装刀状态](install.md#核对刀库联动)。`first` 表示当前程序首刀，`empty` 表示空主轴，`T1` 至 `T6` 指定已装刀号。仅影响机床仿真 |
| `safePositionMethod` | 枚举，`G28` | 按相同选项生成两端退刀动作。G53 工序间只退机床 Z+8，结束时用机床坐标回 XY 零位。间隙高度依赖工序退刀。G28 要求 XY 参考点与机床零位重合 |
| `wm100ExportSimulationPackage` | 布尔值，`false` | 启用外部仿真包导出 |
| `wm100ProbeReferenceGaugeMm` | 数值，`60.739476` mm | 录制对刀回放时基准刀具总成从主轴量规线到刀尖的长度。仅用于回放计算，须为正值 |

## CPS 回调

| 阶段 | 接口与行为 |
| --- | --- |
| 初始化 | `onOpen()` 通过 [MachineConfiguration](https://cam.autodesk.com/posts/reference/classMachineConfiguration.html) 核对 A/C 转台布局。非毫米制、未启用标准 G68.2 倾斜工作平面或存在同时多轴切削时停止输出。 |
| 工序与运动 | `onSection()` 读取当前工序、刀具和工作平面。`onRapid()`、`onLinear()`、`onCircular()` 分别处理快移、直线和圆弧。 |
| 钻孔 | `onCyclePoint(x, y, z)` 处理孔位。适用固定循环时，等啄深且无停留的深孔使用 G83。递减啄深或孔底停留触发 [expandCyclePoint()](https://cam.autodesk.com/posts/reference/classPostProcessor.html)，逐孔展开。 |
| 停留 | Fusion 传入秒数。独立停留及展开后的深孔停留使用 `G04 X`（秒）。钻孔和沉孔有停留时使用 `G82 P`（整数毫秒），无停留时使用 G81。例如 1.5 秒对应 `G04 X1.5` 或 `G82 … P1500`。G84 沿用旧版输出，未实测。 |
| 自动换刀 | 常规 NC 中，`onCommand(COMMAND_LOAD_TOOL)` 连续输出 `Tn M06` 和 `M654 Tn`。首刀和同刀强制换刀同样处理。仅预选刀号、同刀连续加工或应用 `G43 H` 都不会额外触发测量。 |
| 手动 NC | `onPassThrough(text)` 保留括号注释中的逗号，仅透传注释及独立的 M00、M01、M07、M08、M09、M251、M252。手写换刀、运动、刀补和未建模指令均报错。手动 M654 须独立成段，指定刀号时须与计划刀号一致。 |
| 结束 | `onClose()` 完成程序收尾。启用导出时，`registerTerminationHandler()` 注册的处理函数核对最终 NC 与各网格，最后写入清单。 |

### 对刀与回放

`writeWM100MeasuredTool()` 统一处理每次测量。常规 NC 写入 `M654 Tn`，机床仿真在同一位置展开对应刀号的对刀动作。控制器的内部测量轨迹与 Fusion 回放可能有差异。当前没有跳过对刀的选项。

- 首刀前的第一条「测量刀具」或合法手写 `M654` 与首刀自动测量合并。其余明确请求按次数保留。所有测量均安排在装刀后。
- 工序间或末道工序后的「测量刀具」和手写 `M654` 按当前刀号独立测量。CPS 在测量前关闭冷却、停止主轴、取消补偿与工作平面并执行退刀。独立测量不支持仅退到间隙高度。
- 手写测量的注释保留，行号由 CPS 管理，刀号补全为当前计划刀号。刀号冲突、手写换刀和无法确定在用刀具的独立测量会报错。旧版 Action「模拟对刀」保留兼容性，不安排额外测量。当前不支持「断刀检查」，两条路径均报错。

### 刀库运动

CPS 对内置关键帧插值，通过 [Simulation](https://cam.autodesk.com/posts/reference/classSimulation.html) 的 `setTargetByName()` 设置各轴目标，再调用 `moveToTargetInMachineCoords()` 同步提交。U、V 使用毫米，V 相对 U。MagLid、MagB、MagC、MagA、MagD 使用弧度。[刀库轨迹 CSV](../data/magazine.csv) 供独立实现使用，其中角度以度记录，`step` 表示运动进度。

异刀切换先在 Z+8.9 到达旧刀位，展开刀库，归还旧刀，再在新刀位取刀。取刀后回到 Z+8.9 才收回刀库。空主轴直接到新刀位展开。相同刀号的强制换刀只重复测量。回放中的内部动作在 `REPLAY BEGIN` 和 `REPLAY END` 之间，外部共用程序段按序核对。缺少刀柄或量规数据、回放超出行程、手动装刀或可选工序等情况会触发 `V06-PROBE`，中止机床仿真。普通 NC 不依赖仿真量规参数。详见[验证范围](validation.md)。

## 外部仿真包

同一 NC 重复导出时，目录名依次追加 `-2`、`-3` 等后缀。以下为目录示例。

```text
part.nc
part.nc.wm100-<CRC32>/
├── manifest.json
├── stock.stl
├── part.stl       （可选）
└── fixture.stl    （可选）
```

只读取存在完整 `manifest.json` 的目录。清单采用 UTF-8 JSON，`schema` 为 `wm100.simulation/1`。所有网格均为二进制 STL，单位为毫米，使用 Fusion 设置的工件坐标系（WCS）。

| 清单字段 | 读取规则 |
| --- | --- |
| `nc.file`、`nc.bytes`、`nc.crc32` | 在包的上一级目录定位 NC，核对字节数及八位小写十六进制 CRC32。相同 NC 可能对应不同余料，还需核对起始工序。 |
| `stock_mm`、`stock_mesh` | 前者为原始毛坯外框尺寸。后者引用所选首道工序开始前的实际网格，包含 `initial_bounds_mm` 和当前 `bounds_mm`。单独输出中间工序时，应加载该网格还原余料。 |
| `part_mesh`、`fixture_mesh` | 可用时提供文件名、字节数、CRC32、三角面数与包围盒。缺失时为 `null`。夹具网格为合并几何。 |
| `operations[]`、`tools[]` | 按出码顺序读取工序，以从零开始的 `tool_index` 关联刀具总成。同一刀号可能对应不同刀杆、刀柄或伸出量。 |
| `setup`、`work_offset`、`issues[]` | 标识设置、工件偏置号和需核对的项目。将网格叠加到机架坐标系前，还需取得实际装夹变换。 |

跨设置、跨工件偏置、几何来源变化或缺少有效毛坯时，CPS 发出警告并跳过作业包导出。CPS 使用 [Mesh.loadMesh()](https://cam.autodesk.com/posts/reference/classMesh.html) 检查三角面数和包围盒。接入方可用各网格的 `bytes` 和 `crc32` 核对文件。
