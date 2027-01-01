# PCB 选版与制造文件

[硬件说明](../README.md) · [原理图规范](../SCHEMATIC_RULES.md) · [PCB 工程设计与评审规范](../PCB_RULES.md) · [外壳选版](../enclosure/) · [板级脚位](../../apps/rider_core_temp/docs/BOARD_PINOUT.md)

按板底丝印辨认版本。**同一块板的 Gerber、钢网、SMT BOM 和 CPL 必须来自同版目录。** 板号和固件配置名分别演进。

| PCB | 用途与区别 | 固件 |
| --- | --- | --- |
| [v0.0.6](v0.0.6/) | 最新首件设计。R6 在底面，ANT1 标记端朝右，顶面 13 件、底面 12 件。射频、充电和装壳待实测。 | `v004` |
| [v0.0.5](v0.0.5/) | 现有样板。有 R6 和 J2 同网焊盘重叠记录，重新打样先看 v0.0.6。 | `v004` |
| [v0.0.4](v0.0.4/) | 片内充电版。先核实 L2、C13 和 R11，排除早期无 L2 的版本。 | 实装 DC/DC 版本用 `v004` |
| [v0.0.3 与 SL](../README.md#v003-紧凑充电版) | 旧版紧凑结构和外置充电方案，见[差异记录](archive/)。 | 禁用 `v004` |
| [v0.0.2](v0.0.2/) | 早期样板和物料选型，仅供追溯。 | 禁用 `v004` |

## v0.0.6 文件怎么用

[![v0.0.6 双面贴装位号](v0.0.6/Rider-v0.0.6-Assembly.png)](v0.0.6/README.md)

- 看电路和位号时，打开[原理图预览](v0.0.6/Rider-v0.0.6-Schematic.png)及[双面预览](v0.0.6/Rider-v0.0.6-Preview.png)。可编辑工程按 [EDA 协作规则](../README.md#eda-协作)维护。
- 制板交付 [Gerber](v0.0.6/Rider-v0.0.6-Gerber.zip) 与[叠层要求](v0.0.6/Rider-v0.0.6-impedance.txt)。首件另用[钢网包](v0.0.6/Rider-v0.0.6-Stencil.zip)，C6 和 C7 不印锡。
- 贴片使用 [SMT BOM](v0.0.6/Rider-v0.0.6-SMT-BOM.csv) 和 [CPL](v0.0.6/Rider-v0.0.6-CPL.csv)。采购参考[整机 BOM](v0.0.6/Rider-v0.0.6-BOM.csv)。[机械坐标](v0.0.6/Rider-v0.0.6-Mechanical-XY.csv)另有原点，不能导入贴片机代替 CPL。
- 备料、上电和射频对照前逐条阅读[首件交接与待验证项](v0.0.6/README.md#定版前验收)。设计记录中的 DRC 结果只对应当次在线工程。
