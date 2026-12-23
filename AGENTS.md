# WM-100 · V6.3.1-1223 · ATC R1

从 [kit.json](kit.json) 读取配套文件及 SHA-256。路径相对仓库根目录。按轴名匹配运动部件，Fusion 的 Y、Z 内部 ID 与显示名交叉。

- 发布版本见 `kit.json`。保留 CPS 识别的内部型号 `WM-100-FusionSim-ATC-V06-1215`、`ATC R1` 标记、CPS 文件名和工作台附着方向。机床 F3D 内含定义，虎钳 F3D 是普通设计。
- 依照[坐标说明](docs/coordinates.md)和[装配映射](cad/assembly.json)计算姿态。区分工作台安装系与机架系，保留 STEP 根组件几何。
- 修改运动学后核对[参考姿态](data/reference-poses.json)。CPS 每条自动换刀 M06 后必须紧跟同刀号 M654。使用同一组工序分别生成常规 NC 和机床仿真，在源码仓库运行 `python3 tests/check_tool_events.py job.nc job.SIM-ONLY.txt`。用 `python3 tests/check_atc.py job.nc job.SIM-ONLY.txt job.sim` 核对共用程序段、机床首刀属性、取还刀和七轴轨迹。任何对刀策略都要同时覆盖两条路径。验证范围见[验证记录](docs/validation.md)。
