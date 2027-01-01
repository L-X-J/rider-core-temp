# 项目架构真相源

## Codex 强制声明

Codex 在任何代码生成前必须读取 AGENT.md 并严格遵守其中的架构约束。

## 系统分层结构

OpenCoreBodyTemp 包含基于杰理 AC63 SDK 的固件、Flutter 配套 App OCBT、分版 PCB 和外壳。固件产品名和蓝牙广播名为 `OCBT-T1`，App 扫描 `OCBT-` 前缀和完整旧广播名 `ICXL-RTemp`，固件模块和硬件工程沿用 Rider 命名。固件仍由 Makefile 编排，板级 Makefile 选择芯片、宏定义、头文件和源文件。

- **Interface / Application**：`apps/rider_core_temp`，负责应用入口、协议业务、用户配置和产品级诊断。
- **Component / Common**：`apps/common`，负责跨应用复用的设备、升级、音频和第三方协议组件。
- **Platform / CPU**：`cpu/<chip>`，负责芯片相关外设、音频、启动和链接脚本输入。
- **Library / SDK**：`include_lib`，提供 SDK、驱动和协议栈的公开头文件及预编译库接口。
- **Infrastructure / Tools**：根 `Makefile`、板级 `Makefile` 和 `tools`，负责构建、预处理、链接和下载。
- **固件打包**　`firmware-release.yml` 支持自动及手动运行 OCBT-T1 的测试与离线构建，内部沿用 `RIDER_PROFILE=v004`。`scripts/build-firmware.sh` 和 `scripts/firmware.mk` 复用板级 Makefile，不执行 USB 下载目标。详见[构建说明](docs/build.md#固件)。
- **IDE Integration**：根 `CMakeLists.txt` 和 `CMakePresets.json` 只建立 CLion 的代码模型，并调用现有 Makefile；不得承载固件业务逻辑。
- **移动端**　`mobile/` 负责 BLE Central、调试帧解码、记录导出和 OTA 适配，通过协议与设备交互。
- **Android 签名**　`scripts/build-android.sh` 负责构建和测试，`scripts/sign-android.sh` 负责独立签名。Flutter、Gradle 和常规 CI 不接触发布密钥。详见[签名说明](docs/android-signing.md)。
- **iOS 签名**　[GitHub Actions](.github/workflows/ios-release.yml) 只在本仓库 `master` 的 App 版本和 Flutter 或 iOS 构建输入同次变化时创建指向推送提交的 `ios-testflight-` 标签。[云端准备脚本](mobile/ios/ci_scripts/ci_post_clone.sh) 校验标签与提交并按锁文件安装依赖。Xcode Cloud 负责归档、签名和上传 TestFlight。GitHub 不持有 Apple 签名材料。
- **硬件**　`hardware/pcb/<板版>/` 存同一次交付的制造文件，`hardware/enclosure/` 存外壳源文件、打印包和结构参考。
- **构建与文档**　`scripts/` 和 `.github/workflows/` 复用板级 Makefile 和 Flutter 命令，`docs/` 收录构建说明、协议研究和算法记录。

## 发版入口

同一次推送中 App 或固件的构建输入和对应版本同时变化时，独立触发该产品的打包任务。Android 与固件发版分别使用 `master` 上的 [Android release APK](.github/workflows/android-release.yml) 和 [Firmware release](.github/workflows/firmware-release.yml)。[在线更新](mobile/lib/updates/)统一从 GitHub Releases 获取，App 与固件按各自的版本和目标设备独立选版。发布时沿用同一次成功运行中验过的文件，排除调试包和未签名中间产物。本仓库的 `master` 推送在 Android 签名或固件打包成功后，通过[共用发布工作流](.github/workflows/publish-release.yml)校验产物，自动创建指向该次提交的标签并发布正式版。手动补打只生成构建产物。选版和清单契约见[发版说明](docs/releases.md)。

## 模块职责边界

- 应用层只负责应用编排、事件处理、协议行为和产品配置。
- 公共组件层只承载多个应用确实共享的稳定能力，不反向依赖具体应用实现。
- CPU 层只负责芯片和板级硬件适配，不放置应用协议逻辑。
- SDK 头文件层只提供接口和平台能力，不复制应用配置。
- Makefile 和 IDE 配置只负责参数、依赖、构建与索引，不实现运行时业务。
- 工具脚本按参数解析、核心逻辑、输入输出职责拆分，禁止将脚本扩展成业务容器。

## 禁止跨层规则

- 禁止在应用入口中直接实现芯片寄存器或工具链构建逻辑。
- 禁止公共组件反向包含具体产品目录中的实现文件。
- 禁止用全局 `utils` 目录承载业务规则、硬件适配或跨域状态。
- 禁止 CMake 复制固件链接流程；固件编译的唯一入口仍是 Makefile。
- 禁止同一目标同时混入不同芯片、板级目录或不同应用的配置宏。
- 禁止循环依赖、上帝文件和为减少代码行数而进行的错误抽象。

## 架构演进规则

1. 新增应用能力先放入对应应用模块；只有存在至少两个稳定使用点时，才提取到 `apps/common`。
2. 新增芯片能力放入对应 `cpu/<chip>` 和板级目录，并同步板级 Makefile 的宏、头文件及源文件列表。
3. 新增 CLion 索引配置时，只扩展 CMake 的 IDE 目标或 Preset，不改变 Makefile 的固件语义。
4. 涉及目录、分层或依赖变化时，必须同步本文件、根 README 和相关模块说明。
5. 每次扩展都应确认依赖方向为应用 → 公共组件 → CPU/SDK，禁止反向依赖。

Rider CoreTemp 的产品协议、温度算法、PB7 传感器适配和 AC632N 板载诊断必须留在 `apps/rider_core_temp`；不得把产品 UUID、温度状态、M601 时序或 J12 LED/按键逻辑移入 `apps/common` 或 `cpu/bd19`。其中 `modules/temp` 按采集、滤波/佩戴状态和估算职责拆分，`modules/bt/core_temp_gatt.c` 负责 GATT 生命周期/通知编排，`modules/bt/rider_temp_codec.c` 只承载可主机验证的纯字节编码，`modules/diag` 只能读取 BLE、温度和板级充电状态接口并驱动板级配置声明的 GPIO，不得复制协议解析或温度换算。调试工具只消费公开 UUID 和帧格式；不能在配套 App 中复制固件算法或写入未经确认的业务状态。

AC632N 开发板的 J12 是独立的 LED/按键接口，默认跳线映射由 `apps/rider_core_temp/board/bd19/board_ac632n_rider_cfg.h` 声明；PB7 永远归 M601 1-Wire，PA0 永远归 UART0 TX。修改 J12 映射时必须同步模块 README，并确认低功耗 GPIO 清理不会释放诊断端口。

Rider 的两条 Peripheral 链路共享静态 GATT profile，各自管理订阅、发送与控制点应答。`modules/temp/rider_heart_rate.c` 管理心率来源、接收时间和所属连接，Core V2 估算器在皮温采样时读取新鲜心率，按有效分钟更新。任何公开核心估值均须通过可信佩戴、有效心率和模型就绪检查。

Rider CoreTemp 的电源手势由 `apps/rider_core_temp/modules/power/rider_power_key.c` 管理。穿戴板使用 PA1 低有效电源键和 `wk_param.port[1]` 下降沿唤醒，电源提示优先使用 PA7 红灯。片内充电板由板级驱动统一处理充电事件，诊断、按键和 GATT 通过 `rider_board_charge_state()` 读取同一状态。插线后 10 秒内短按五次可请求 USB 烧录。应用确认与 BLE OTA 互斥并停止运行后，由板级适配调用杰理 ROM 下载入口。插线时 PA7、PA8 显示充电状态，电源提示期间 PA8 熄灭。未插线时 PA7 显示 BLE 状态，PA8 独立显示温度。旧 DevKit 的 PB3/PB5 映射仅用于旧板。板级引脚以 `board_ac632n_rider_cfg.h` 为准，PB7 的 M601 1-Wire 和 PA0 的 UART0 TX 保持独占。

Rider 的可选逐连接诊断由 `modules/bt/rider_link_trace.c` 管理。GATT 回调提供另一连接的实际订阅、读取、提交结果与指示完成事件。诊断按键确认与历史导出互斥，只在 RAM 内短时保留。Mac 工具 `tools/rider_link_trace.swift` 仅消费私有诊断协议，不写心率或更改测量门控。

Rider 循环日志由 `modules/log` 管理采样、位编码和扇区恢复，`board/bd19/rider_log_flash.c` 负责 SDK 分区校验和 Flash IO。只记录与 BLE 相同发布条件下的核心估值。`modules/bt/rider_history.c` 负责按键确认、快照和分页。Flutter 的 `ble/history_reader.dart` 校验和还原数据，`export/csv_exporter.dart` 负责文件和分享，实时曲线与设备历史分别导出。

Rider 配套 App 的 [`lib/ota`](mobile/lib/ota/) 将固件来源和升级会话分开。`LocalFirmwareSource` 负责应用内选择，`FirmwareFiles` 与 `FirmwareImport` 负责系统打开文件。`OnlineFirmwareSource` 只接收 GitHub Release 核验过的 UFW。三条路径均通过 `FirmwarePackage` 和 `FirmwarePolicy` 校验，文件导入只进入核对页，用户确认后才能升级。研发阶段所有 App 包均允许未登记或缺少 `2131` 的设备参与升级，普通镜像只读板型登记。若 `2131` 明确报告旧板、登记模式、分区异常或未知状态则停止升级。对外按型号命名和校验固件，OCBT-T1 兼容旧 v004 包及广播 `ICXL-RTemp`、型号为 `CoreTemp-Rider` 的旧设备。跨 0.5.0 分区必须有线迁移。`BleController` 复核连接、型号、版本、可用的兼容状态和电量，暂停采集并释放连接，再由 Android 和 iOS 的 `RiderOta` 接入杰理 SDK。日常连接只发现 AE00，确认升级后才订阅 AE02。iOS 通过 SDK 代理接收进度，原生层按原设备标识匹配引导程序。传输前失败可恢复原连接，重试需要再次确认。中断恢复仅允许原设备使用上次确认并缓存的同一包，须再次确认、匹配升级广播并核实单备份强制升级状态。升级与日志导出互斥，SDK 报告完成后再从原设备读取 `2A26` 核对版本。移动端样式以 [DESIGN.md](DESIGN.md) 和 [统一 Token](mobile/lib/theme/app_theme.dart) 为准。

Rider 产品固件版本的唯一真相源是 `apps/rider_core_temp/include/rider_core_temp.h` 中的 `RIDER_CORE_TEMP_FIRMWARE_VERSION`，格式必须为 SemVer。任何包含 Rider 固件源码、板级配置或固件构建配置的推送，必须在推送前递增该版本（至少递增 patch，或按变更语义提升 minor/major），且不得复用已经烧录过的版本号；启动串口日志和 BLE Device Information `0x2A26` 必须直接引用该宏，不得复制独立版本常量。版本变化必须同步 Rider 模块说明、调试说明和算法记录。

Rider CoreTemp 的原理图、PCB 和面板只在嘉立创 EDA 专业版中 Kay Team 的 Rider CoreTemp 全在线工程维护。Codex 修改前须按[硬件协作规则](hardware/README.md#eda-协作)核对工程和目标文档。

Rider CoreTemp 产品 PCB 的蓝牙天线（ANT1）必须使用顺络 SLDA31-2R450G-S2TF（立创料号 C6807751）。后续原理图、PCB、BOM 和采购清单均以该料号为准。现有样板为 `PCB v0.0.5`，布局改版 `PCB v0.0.6` 待实测。两版均用 OCBT-T1 固件，板级配置为 `v004`。该板从片内充电版 `PCB v0.0.4` 派生，J2 等封装有变化。各版制造文件和装配要求见 [Rider CoreTemp 硬件说明](hardware/README.md)。

## 代码复用与注释

- 优先使用局部 helper，其次使用同一业务域内的复用；跨模块抽象必须有多个稳定使用点。
- 宁可保留少量语义清晰的重复，也不要用万能 helper 隐藏业务边界。
- 复杂分支、状态、缓存、重试、魔法值和临时兼容方案必须解释设计意图与边界。
- 注释解释为什么、风险和约束，不复述代码。
