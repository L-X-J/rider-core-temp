# OpenCoreBodyTemp 固件

[项目首页](../../README.md) · [Linux 构建与离线打包](../../docs/build.md) · [板级脚位](docs/BOARD_PINOUT.md) · [BLE 协议](docs/BLE_PROTOCOL.md) · [串口调试](DEBUG.md) · [算法记录](../../docs/algorithm.md)

OCBT-T1 使用内部板级配置 `v004`，普通固件按 `OCBT-T1-<版本>` 命名。在 [Firmware release](https://github.com/L-X-J/OpenCoreBodyTemp/actions/workflows/firmware-release.yml) 的成功运行中下载 `OCBT-T1-firmware`。本地构建时在 Linux x86_64 安装[工具链与依赖](../../docs/build.md#固件)，从仓库根目录运行 `./scripts/build-firmware.sh`，在 `dist/firmware/` 取 ELF、FW、UFW 和 SHA-256 清单。先核对板型。SDK 默认目标仍用于旧 LDO 板。

## 模块职责

`apps/rider_core_temp` 是 AC632N（bd19）上的独立 BLE 外设应用。它只负责 OpenCoreBodyTemp 产品的应用编排、CORE 兼容 GATT 协议、M601 温度传感器适配和产品级板卡配置；产品协议不得放入 `apps/common` 或 `cpu/bd19`。

固件名、广播名、GAP 设备名和 DIS 型号统一为 `OCBT-T1`，只启用 BLE 外设角色：经典蓝牙、SPP、BLE Client、运行态 USB、音频和演示按键逻辑均关闭。旧板固件关闭片内充电，v0.0.4 固件启用 AC6321A4 片内充电。为兼容标准体温码表和 DURA/COROS，主广播同时包含 Flags、Core 128-bit Service UUID 和 Health Thermometer `0x1809`；主动扫描响应包含 `0x1809`、完整设备名和有效时的 Manufacturer Data。码表作为 BLE Central 会在扫描后自动连接、发现其支持的 GATT UUID，并按标准流程读取/打开 CCCD；固件不要求用户手工操作。CORE-aware 码表可从 `0x2101` 一次取得 Skin 与 Core，标准-only 码表可从 `0x1809/0x2A1C` 取得 Core。连接阶段必须按 GATT UUID 发现服务，不依赖广播名称或服务序号。CORE 的公开 GATT 特征安全权限为 None；Security Manager 只被动响应 Central 发起的无输入/无输出 Just Works，不主动发起配对、不要求 PIN 或人工确认。

[DURA 心率接入、协议映射与真机验收](docs/BLE_PROTOCOL.md#dura-心率接入)。在既有 VERTIX 2S → DURA 心率链路上，DURA 经控制点写入 Rider。手机可同时连接并订阅原调试特征。

## 目录结构

```text
apps/rider_core_temp/
  app_main.c                         应用入口和系统事件转发
  version.c                          版本段兼容入口
  include/                           产品类型、配置和 GATT 句柄
  modules/bt/                        BLE 生命周期、GATT profile、温度字节编码和短时链路诊断
  modules/diag/                      AC632N 板载 LED/按键诊断
  modules/power/                     电源键与指示灯状态机
  modules/log/                       5 秒采样、定长编码和 Flash 循环存储
  modules/main/                      温度采样调度与应用编排
  modules/system/                    产品身份和用户配置钩子
  modules/temp/                      PB7/M601 采集、滤波、外部心率管理和核心温度估算
  board/bd19/                        AC632N 板级配置和启动适配
  config/                            SDK 库配置入口
  docs/BLE_PROTOCOL.md               App/Central BLE 协议交接
  docs/BOARD_PINOUT.md               新旧板脚位对照与验证
```

## 穿戴板打样

现有样板为 v0.0.5。v0.0.6 是待实测的布局和射频改版，沿用 v0.0.5 的 BOM、主控引脚、DC/DC、片内充电、USB 烧录和下文的 `v004` 固件。v0.0.3-SL 使用外置充电芯片。制造文件须按板号成套选用。

| 用途 | 文件 |
|---|---|
| v0.0.6 制板与贴片 | [新版制造文件与首件验收](../../hardware/pcb/v0.0.6/README.md)。ANT1 顶面 180°，R6 改到底面，必须使用同版 CPL。 |
| v0.0.5 制板与贴片 | [国产器件版打样文件与验收要求](../../hardware/README.md#v005-国产器件版)。J2 用首韩 C53282234，首件先不焊 BT1。 |
| v0.0.4 制板与贴片 | [硬件说明及制造文件](../../hardware/README.md#v004-片内充电与-usb-烧录)。R11 随板贴装，首件先不焊 BT1。 |
| v0.0.3 外壳打样 | [外壳打印包](../../hardware/enclosure/v0.0.3/Rider-v0.0.3-print.zip) · [装配图集（PDF）](../../hardware/enclosure/v0.0.3/Rider-CoreTemp-v0.0.3-装配图集.pdf) · [M601 铜片贴肤装配说明](../../hardware/README.md#v003-紧凑充电版) |
| 旧版打样与采购记录 | [v0.0.2 硬件资料](../../hardware/README.md#v002-打样与装配记录) |

## v0.0.4 固件

0.4.0 沿用 0.3.1-rc.1 的 `v004` 板型。根据杰理 [BD19 发射功率表](../../include_lib/btctrler/btcontroller_modules.h#L193-L211)，`bt_max_pwr_set()` 的第四个参数控制 BLE。片内充电板的 `RIDER_BLE_POWER_LEVEL` 从 6 档调到最高 10 档（SDK 参考值从 −0.79 到 +8.04 dBm）。旧 LDO 板保留 6 档。实际辐射功率、连接距离和峰值电流需在整机上验证。

只需链接 ELF 时，在装有 `/opt/jieli` 工具链的 OrbStack 环境选择所需配置。两条命令各自在 `apps/rider_core_temp/board/bd19/build/<配置名>/` 下生成 `rider-<配置名>.elf`，不会执行下载脚本、打包 OTA 或覆盖默认固件。

```sh
orb -m jieli make -C apps/rider_core_temp/board/bd19 -j8 RIDER_PROFILE=v004 all
orb -m jieli make -C apps/rider_core_temp/board/bd19 -j8 RIDER_PROFILE=v004-bench all
```

新版 `v004` 和 `v004-bench` 仅用于已装 L2、C13 的 DC/DC 版。两者启用 `PWR_DCDC15` 和 BTAVDD 外接电容配置。插线或 VBAT ≤ 2.4 V 时先以 LDO 启动，USB 插拔由 BD19 充电驱动切换模式。运行中每秒调用 SDK 低压检查，低于 2.4 V 回退至 LDO。2.73 V 仍为电量显示的空电阈值。旧板默认构建保持 LDO。

普通 `v004` 固件默认启用片内充电。`v004-bench` 保留供既有台架流程使用，两者的充电配置相同。固件请求低压 20 mA 档、恒流 30 mA、恒压 4.130 V 档、5 mA 截止。30 mA 的 1/10 为 3 mA，芯片相邻两档为 2 mA 和 5 mA，v0.0.4 选择较早结束充电的 5 mA。SDK 的低压档不能保证芯片自主预充也限于 20 mA。实际电池上限、R11 装配与放行条件见[硬件说明](../../hardware/README.md)。

v0.0.4 固件检测到有效 USB 输入后检查芯片出厂 VBAT 校准码。4.130 V 档比 4.2 V 校准参考低两档，码值 0、1 不足以降两档，0xF 表示缺少校准，以上情况均记录原因并禁止充电。2 是可通过此检查的最低码值。通过校准码检查后仍需实测电池端电压。充满后关闭并保持到检测到拔线，输入无法维持或进入软关机时也关闭。验证冷启动已插线、运行中插拔、充满持续插线和软关机后重新插线，以电流表和电池端电压测量判定。当前未做这些实物验证。

## 新板脚位（产品已定）

完整新旧对照、冲突处理与烧录验证见 [`docs/BOARD_PINOUT.md`](docs/BOARD_PINOUT.md)。摘要：

| 功能 | 新板脚位 | 说明 |
|---|---|---|
| 温感 M601/GTM601 | **PB7** | 与旧板相同，1-Wire 独占 |
| SW1 / KEY1（唯一电源键） | **PA1** | 承接旧 PB3；`wk_param.port[1]` 同步 |
| 红灯 / 电源指示 | **PA7** | 诊断红灯与电源灯同脚，继续电源仲裁 |
| 温度灯 / 充满指示 | **PA8** | v0.0.5、v0.0.6 为蓝色，部分样机为绿色 |
| 调试 UART0 TX | **PA0** | 芯片夹调试输出，115200 8N1 |
| USB DP/DN | 不改 | 应用运行时关闭 USB，进入烧录模式后由芯片 ROM 接管 |

旧 DevKit J12 跳线说明见下文「AC632N 开发板初步诊断」，仅作历史参考；量产以本表与 `board_ac632n_rider_cfg.h` 为准。

## 数据流

```text
PB7(IO_PORTB_07)
  -> m601_1wire.c: reset / CONVERT T / READ SCRATCHPAD
  -> rider_temp_filter.c: 中值/EWMA、斜率、接触资格和可信皮温
  -> rider_core_estimator.c: Sensor / Trusted Skin / Experimental Core 三条时间线
       -> 可信贴肤 + DURA 新鲜心率 -> 分钟心率观测 -> Core V2 递推估算
  -> core_temp_gatt.c + rider_temp_codec.c: CORE/HTS 帧、广播和通知
  -> BLE Central

J12（跳线接到 MCU GPIO）
  -> rider_board_diag.c: 按键去抖、BLE/温度状态采样
  -> LED 状态显示 + UART0 串口诊断

KEY1=PA1（低电平有效，内部上拉；旧板为 PB3）
  -> board_ac632n_rider.c: GPIO 电平、wk_param.port[1] 唤醒结果
  -> rider_power_key.c: 开机确认、运行按键、软关机前置清理
  -> PA7 红灯（高电平点亮）: 电源提示/按键反馈，结束后交还充电或 BLE 指示

片内充电事件 -> board_ac632n_rider.c -> rider_board_charge_state()
  -> rider_board_diag.c: PA7/PA8 充电提示
  -> core_temp_gatt.c -> rider_temp_codec.c: 0x2111 偏移 36 高四位
```

应用启动后先清空传感器/估算器状态，再初始化 BLE common 和静态 GATT profile，避免重启时用上一会话快照构造广播；随后维持温度调度。M601 每个采样周期先发 `0xCC 0x44`，等待 15 ms，再发 `0xCC 0xBE` 读取 9 字节 scratchpad。一次转换或读取失败只发布无效快照，不阻塞 BLE 任务。

M601 软件 1-Wire 以“单字节”为中断临界区：一个字节的 8 个时隙连续完成，字节边界恢复中断供 BLE 调度。这样避免 200 ms 调试通知或其他 BLE 中断固定相位插入字节内部并造成周期性 CRC，同时避免一次关闭中断覆盖完整 9 字节读帧。CRC 失败后的 scratchpad 重读仍保留。

## 旧 AC632N 开发板 J12 跳线参考

开发板资料为 `doc/datasheet/AC632N/AC632N开发板/AC632_DevKitBoard V2.0原理图.pdf`；完整板卡和 J12 位置见 [AC632_DevKitBoard V2.0 板卡说明](../../doc/datasheet/AC632N/AC632N开发板/AC632_DevKitBoard_V2.0_板卡说明.md)。原理图中的 J12 是 LED/按键接口，不是已经连接到 AC632N 的固定 GPIO；仅在使用旧 DevKit GPIO 映射的固件时按下表插跳线。下面以 MCU 排针 J1 为例，J3 上具有相同名称的 GPIO 也可以使用。

| J12 脚位 | 信号 | 默认 MCU 映射 | J1 示例脚位 |
|---:|---|---|---:|
| 1 | ADKEY | 不使用 | 不接 |
| 2 | IOKey2 | PB1 | 9 |
| 3 | IOKey1 | PB0 | 8 |
| 4 | LED1（红） | PB6 | 14 |
| 5 | LED2（绿） | PB5 | 13 |
| 6 | LED3（蓝） | PB4 | 12 |

按键为低电平有效，固件开启内部上拉；LED 由 GPIO 高电平点亮。默认映射刻意避开 PB7（M601 1-Wire）和 PA0（UART0 TX），不要把 J12 任一信号接到 PB7，也不要占用 PA0。若跳线改接其他 GPIO，只修改 `board/bd19/board_ac632n_rider_cfg.h` 中的 `RIDER_BOARD_DIAG_*_PORT` 宏，并重新烧录。

PB3/PB5 是旧 DevKit 映射的电源接口。若需要变更电源 GPIO，必须同时修改 `RIDER_BOARD_POWER_KEY_*`、`RIDER_BOARD_POWER_LED_PORT` 和 `wk_param.port[1]` 的板级契约，并重新核对低功耗 GPIO 保护。不要用 J12 诊断宏单独覆盖电源映射。

如果实物没有装配 J12 但能找到 LED2 信号焊盘，使用旧 DevKit 映射时，`PB6 -> LED2` 会让物理绿灯显示逻辑 LED1 的 BLE 状态，`PB5 -> LED2` 会让它显示逻辑 LED2 的 M601 状态。LED2 的 `510R` 限流电阻必须保留；不要把 PB7 或 PA0 接到 LED。具体替代接法和单灯配置见 [AC632_DevKitBoard V2.0 板卡说明](../../doc/datasheet/AC632N/AC632N开发板/AC632_DevKitBoard_V2.0_板卡说明.md)。

## 两盏状态灯与电源键

穿戴板的红灯接 PA7，第二盏灯接 PA8。插线时采用 [Shokz 红蓝灯](https://shokz.com/blogs/news/how-to-read-the-led-indicator-on-your-sportz-titanium-headphones)和 [Garmin 红绿灯](https://www8.garmin.com/manuals/webhelp/pro70/EN-US/GUID-A2E02D40-8B5F-4746-A63B-7BB764F0A180.html)常用的单灯常亮提示。灯色由实装器件决定。

| 片内充电板插线状态 | PA7 红灯 | PA8 第二盏灯 |
|---|---|---|
| 充电中 | 常亮 | 灭 |
| 充满后仍插线 | 灭 | 常亮 |
| 输入异常、校准不通过或充电未能保持使能 | 亮 200 ms、灭 200 ms | 灭 |

电源键提示优先。插线时两灯暂停显示 BLE、温度和传感器故障，采样及 BLE 上报继续。拔线后恢复下表。外置充电旧板始终使用下表。

| 状态 | 表现 |
|---|---|
| BLE 正在广播并等待第一条连接 | 红灯亮 500 ms、灭 500 ms |
| 从零连接变为至少一条连接 | 红灯快闪三下后熄灭。已有一条连接时，第二台设备加入不重播 |
| 接触有效，正在等待心率或预热 | 温度灯沿用亮 500 ms、灭 500 ms 的诊断节奏 |
| 皮温有效且核心估算进入 `READY` | 温度灯快闪三下后熄灭。失效后重新就绪才会再闪 |
| 温度传感器故障 | 未检测到 M601 时亮 200 ms、灭 200 ms。CRC 错误时亮 500 ms、灭 500 ms。超量程或未佩戴时每秒短闪两下 |

三闪提示先留出 100 ms 暗相，再以亮 100 ms、灭 100 ms 为一拍。两盏灯独立显示。两灯都熄灭可以表示已连接、估算正常且提示结束，详见[脚位与验证](docs/BOARD_PINOUT.md)。

KEY1（PA1）低电平有效。用按键唤醒时持续按住 2 秒才确认开机，红灯随后亮约 2 秒。运行中短按仅在按住时点亮红灯。长按约 2 秒进入原关机三闪，随后软关机。电源键占用 PA7 期间，插线时 PA8 熄灭，未插线时 PA8 继续显示温度状态。

### USB 线刷

从 OCBT-T1 0.6.3 起，片内充电板（`v004`）可通过电源键进入杰理 USB 烧录模式。用支持数据传输的 Type-C 线连接电脑，在设备检测到插线后的 **10 秒内连续短按并松开 KEY1 五次**。第 5 次松开时切换到烧录模式，等电脑识别下载设备后再操作烧录工具。普通插线仍可充电，应用不会自动作为 USB 设备出现。

**退出等待（0.6.4 起）**　确认烧录工具尚未开始擦写，拔下 Type-C 线并保持断开。电池供电正常时，设计上 USB 输入持续消失约 2 秒后设备会复位，重新启动并广播蓝牙。插线等待没有倒计时。**正在擦写或校验时请勿拔线。** 已经停在 0.6.3 下载模式的设备，可用当前 USB 连接先刷入新版，再验证拔线退出。

- 开机红灯亮起期间也能计数。插线前已经按住的键不计入，长按开关机的操作不变。
- 同一次插线只有一个窗口。充满不会重新计时。超时、拔线或输入失效后，重新拔插再试。蓝牙 OTA 占用升级通道时不切换。
- 只能检测输入供电，无法区分电脑、充电器和纯充电线。只在连接电脑时使用此手势。旧固件或无法启动应用的设备仍需原有升级或恢复方式。见[实板验证](DEBUG.md#usb-线刷验证)。

## BLE 服务和句柄

profile 使用 `include/core_temp_profile.h` 中的静态 ATT 数据，所有多字节数值按小端传输。

| 服务/特征 | UUID | 属性 | Value handle | CCCD handle |
|---|---|---|---:|---:|
| Core Body Temperature Service | `00002100-5B1E-4347-B07C-97B514DAE121` | service | - | - |
| Core Body Temperature | `00002101-5B1E-4347-B07C-97B514DAE121` | Read, Notify | `0x000E` | `0x000F` |
| CoreTemp Control Point | `00002102-5B1E-4347-B07C-97B514DAE121` | Write, Indicate | `0x0011` | `0x0012` |
| Health Thermometer / Temperature Measurement | `0x1809` / `0x2A1C` | Indicate（`02 00`） | `0x0015` | `0x0016` |
| Health Thermometer / Temperature Type | `0x1809` / `0x2A1D` | Read | `0x0018` | - |
| Battery / Battery Level | `0x180F` / `0x2A19` | Read, Notify | `0x001B` | `0x001C` |
| Device Information / Manufacturer Name | `0x180A` / `0x2A29` | Read | `0x001F` | - |
| Device Information / Model Number | `0x180A` / `0x2A24` | Read | `0x0021` | - |
| Device Information / Firmware Revision | `0x180A` / `0x2A26` | Read | `0x0023` | - |
| [升级兼容性](docs/BLE_PROTOCOL.md#升级兼容性) | `2130` / `2131`（完整私有 UUID） | Read | `0x0033` | - |
| [可选链路诊断](docs/BLE_PROTOCOL.md#逐连接诊断) | `2140` / `2141`（完整私有 UUID） | Read, Write | `0x0036` | - |
| Rider Debug Snapshot Service | `00002110-5B1E-4347-B07C-97B514DAE121` | service | - | - |
| Rider Debug Snapshot | `00002111-5B1E-4347-B07C-97B514DAE121` | Read, Notify | `0x0026` | `0x0027` |

### 调试快照帧（0x2111）

订阅 `0x0027` 后，发送定时器每 200 ms 向该连接的 `0x0026` 发送固定 41 字节帧。退订或断开即停止向该连接发送，最后一条链路断开时停止定时器。200 ms 是最新快照的发送节拍，不会把 M601 的 1 秒采样任务改成 5 Hz，因此同一秒内可能出现相同 `sequence`。小端字段和偏移如下：

| 偏移 | 长度 | 字段 |
|---:|---:|---|
| 0 | 1 | protocol_version，当前为 `2` |
| 1 | 1 | flags：Sensor/Contact/Skin/CoreCandidate/PublishedCore/HR/Verified/Stale 位 |
| 2 | 4 | sequence，uint32 LE |
| 6 | 2 | sensor_temperature_centi，int16 LE |
| 8 | 2 | contact_temperature_centi，int16 LE |
| 10 | 2 | skin_temperature_centi，int16 LE |
| 12 | 2 | core_estimate_centi，int16 LE |
| 14 | 2 | published_core_centi，int16 LE |
| 16 | 2 | slope_centi_per_min，int16 LE |
| 18 | 2 | skin_baseline_centi，int16 LE |
| 20 | 2 | skin_delta_1m_centi，int16 LE |
| 22 | 2 | skin_delta_5m_centi，int16 LE |
| 24 | 2 | heart_rate_delta_1m，int16 LE |
| 26 | 2 | core_history_seconds，uint16 LE |
| 28 | 2 | contact_samples，uint16 LE |
| 30 | 1 | typical_samples |
| 31 | 1 | heart_rate |
| 32..35 | 4 | quality、driver_status、temperature_state、core_state |
| 36 | 1 | [充电状态](docs/BLE_PROTOCOL.md#充电状态) 占高四位，M601 总线标志占最低两位 |
| 37..40 | 4 | m601_fail_phase、m601_fail_streak、model_version、heart_rate_used |

温度字段当前值无效时统一为 `0x7FFF`；`core_estimate_centi` 保留算法候选，`published_core_centi` 由板级 `RIDER_CORE_TEMP_PUBLISH_MODE` 决定，便于记录实验值而不污染兼容 CORE 特征。服务 UUID 不放进现有 31 字节广播，Central 应按设备名连接后按 UUID 发现服务。

## Flutter 配套 / 调试 App

配套 App 工程位于 [`mobile`](../../mobile/)。扫描广播名以 `OCBT-` 开头的设备以及旧名 `ICXL-RTemp` 的设备，连上后先抬 MTU 再订阅 `0x2111`，展示传感器和电量状态、三条温度曲线（原始 / 滤波皮温 / 核心）并支持 CSV 导出。协议细节以 [`docs/BLE_PROTOCOL.md`](docs/BLE_PROTOCOL.md) 为准。App 只解码协议字段，不重新实现温度滤波或 Core 算法。

### 设备循环日志

固件 0.6.6 每 5 秒写 LOG2，未连接手机也会记录。除皮温、已发布核心估值、心率、电量、充电和按键外，分开保存 M601 未滤波值、驱动状态、接触温度、佩戴判定、新鲜度、预热进度、心率参与和区间错误。关机有待记按键时补一条。无效温度留空。[App 1.6.2+11](../../mobile/README.md#设备日志导出) 可导出 LOG1、LOG2 和混合快照。旧 App 不能读取新版协议。升级前先导出重要历史，避免环形覆盖。

AC6321A4 使用 512 KiB Flash。单备份打包配置将 VM 下限设为 72 KiB，保留 RCSP 升级所需的至少 68 KiB。独立 `RLOG` 为 64 KiB，当前打包范围为 `[0x6e000, 0x7e000)`。固件必须先从 SDK 取得同名分区并核对地址、长度和容量，检查失败时禁用日志。旧布局的 EXIF 和 BTIF 地址会变化，首次迁移要验证有线恢复、设备身份和升级兼容性，不能凭分区空间检查认定 OTA 已可用。

16 个 4 KiB 扇区各有 16 字节头、23 字节提交位图、184 个槽，每槽 20 字节数据加 2 字节 CRC。连续采样每扇区扣一个锚点，按扇区轮转保留约 3 小时 49 分至 4 小时 04 分。重启、断电、补记按键和额外分段会缩短时长。旧 LOG1 扇区保留至正常轮转，升级不批量擦除。记录宽度、混合分页、CRC 及回退限制见[日志协议](docs/BLE_PROTOCOL.md#设备循环日志)。

### OTA 边界

当前板级 `board_ac632n_rider_global_build_cfg.h` 将 `CONFIG_APP_OTA_ENABLE` 设为 `1`，双备份仍为 `0`。Rider profile 编译 RCSP `AE00/AE01/AE02` 服务，通过 `RCSP_BTMATE_EN`、`RCSP_UPDATE_EN` 打开 BLE OTA 命令路径。单备份模式的 `EXIF` 区域由后处理配置生成。

[配套 App](../../mobile/README.md#在线更新) 支持在线下载、选择本地 `.ufw` 和从系统打开文件。新特征 `2131` 仅报告板型登记及分区状态，设备实际版本仍只读 `2A26`。普通固件只能读取板型登记。研发阶段 App 1.6.3 起允许未登记或缺少 `2131` 的设备升级。App 1.6.4 起按 `2A24` 型号匹配固件，兼容历史 v004 文件名。App 1.6.5 起允许广播 `ICXL-RTemp` 且型号为 `CoreTemp-Rider` 的兼容设备升级到 OCBT-T1。升级确认前复核型号、版本、可用的兼容状态和电量，确认后才向杰理 SDK 移交连接。传输完成后重连原设备并读取 `2A26`，与目标版本完全一致才算成功。

实机仍需验证认证、文件信息、分块 ACK、校验和重启。此前 [0.3.1-rc.1 升级 0.4.0 的实测](../../docs/build.md#ota-实机记录) 在 `0xE1` 查询文件偏移时超时。[0.5.0 的分区布局](../../docs/build.md#flash-分区) 有变化，从更早版本跨越此边界必须有线迁移。

## 0.6.6 骑行核心温度估算

产品版本由 `include/rider_core_temp.h` 的 `RIDER_CORE_TEMP_FIRMWARE_VERSION` 定义。当前 Firmware Revision 为 `0.6.6`，诊断帧中的 `model_version` 为 `2`。保留 Core V2 的冷启动和心率门槛、原分区与调试帧长度。偏移 33 记录独立的采集状态，佩戴状态见偏移 34。

0.6.6 保留 0.6.5 的控制点重试及独立温度通知调度。普通构建的 2101 仍为 4–7 字节。[本地 DURA 实验构建](../../docs/build.md#dura-实验构建) 对两条连接的 2101 Read 和 Notify 同时启用 b1，在可选皮温后、质量前加 `00 00`，长度为 6–9 字节。零值只作布局试验，其他接收端有误作有效数据的风险。无真实 HSI 就不发送，失效皮温仍撤回。DURA 2 SOLAR 的显示、撤回、再次就绪和 FIT 需分别验收。

两种构建的[无串口链路诊断](DEBUG.md#无串口链路诊断)均使用 2141 v2，按键授权后可核对最多 10 字节的完整载荷。默认不采集，设 `RIDER_LINK_TRACE_ENABLE=0` 可在编译时移除。句柄、2111、HTS、LOG2 和历史读取协议保持不变。

| 阶段 | 实际输出 |
|---|---|
| 无新鲜心率 | M601 继续采集。贴肤可信时可查看 Skin，Core 为 `0x7FFF` |
| 首次收到 DURA 心率 | 进入骑行估算流程。须同时有可信皮温和足够的连续心率观测，才发布 Core |
| 冷启动 | 以 37.1 °C、初始方差 0.01 °C² 建立模型。这是初值，不能当作测量。每个完整分钟用按持续时间加权的平均 BPM 更新一次，累计 10 个有效分钟后才发布 |
| 已就绪 | 两次模型更新之间可报告最近一次仍有效的估算。CORE 通知约 1 Hz，HTS 约每 10 秒上报 |
| 心率失效 | 立即撤销 Core 输出，继续采皮温。若此前已就绪、缺口不超过 60 秒且贴肤持续可信，保留模型状态，恢复后必须取得一个新的完整分钟才可重新发布；长中断或重新佩戴需冷启动 |

V2 依据 [Buller 等 2013 年的逐分钟心率模型](https://pubmed.ncbi.nlm.nih.gov/23780514/)，采用扩展卡尔曼滤波。未知基线时的初始化参考[同团队 2015 年的研究](https://pubmed.ncbi.nlm.nih.gov/25967760/)。M601 皮温用于确认佩戴并作为独立测量输出。10 分钟预热是 Rider 的工程门槛。接收到心率是本产品约定的骑行触发条件，休息时持续转发的心率也可能触发。当前 `EXPERIMENTAL` 候选尚未用本板、本佩戴位置及骑行者的参考核心温度验证，不能据此保证个人误差或诊断热病。0.2.0 的 V1 皮温模型、旧 Q8 系数及其验证标志只用于历史比较，不能认证 V2。

`2101` 依 flags 发送有效的皮温、心率等字段，核心无效时发送 `FF 7F`。HTS 的订阅方若已收到有效核心温度，失效时收到一次 IEEE 11073 NaN（成功发送后暂停）。HTS 改为 Indicate，静态类型由 `2A1D` 提供。核心温度及广播不使用皮温替代。BLE Quality & State 的 `0x10/0x20` 反映心率的接收状态；记录用 `core_data_quality` 只在该次有效估算已采用心率时加 16。协议示例、断连操作和检查项见[心率接入说明](docs/BLE_PROTOCOL.md#dura-心率接入)。

Battery Level 使用 AC632N 的 `AD_CH_VBAT` 估算。默认旧板沿用 3.30–4.20 V 曲线。v0.0.4 在读数低于 2.73 V 时报告 0%，从 2.73 V 到 4.13 V 之间报告 1–99%，达到 4.13 V 报告 100%。4.13 V 对应片内充电电压档的标称值。电池端实测上限仍为 4.20 V。固件未启用自动低压关机，BLE 电量不能用来代替电池保护。

## PB7 电气和所有权要求

PB7 (`IO_PORTB_07`) 由 M601 1-Wire 总线独占：

- 传感器 DQ 接 PB7。引脚释放时切为输入并关闭内部上下拉，由外部电阻拉至 VDDIO。穿戴板实装 R3（4.7 kΩ），接线见[硬件装配说明](../../hardware/README.md)。
- 总线采用开漏式时序，低电平由芯片驱动，释放阶段切换为输入。
- 板级配置已关闭 ADKEY、IOKEY、触摸键、握手和其他可能占用 PB7 的功能。
- 禁止在新模块、板级回调或调试代码中再次把 PB7 配置为触摸、握手、按键、LED 或普通输出。
- 1-Wire 的微秒时序依赖当前关闭低功耗切换；真实硬件上仍需验证上拉电阻、线长、噪声和采样窗口。

## M601 CRC 和温度换算边界

随项目提供的 `doc/ICXL-CoreTemp-Ride/temp_sample` 示例只说明 scratchpad 的 CRC 字段，没有给出多项式。当前驱动采用 Dallas/Maxim CRC-8（多项式反射值 `0x8C`）作为明确的集成假设，并默认开启校验。拿到 M601 正式数据手册后必须确认多项式、初值和温度编码；若不一致，应在本模块内调整并补充测试，不能把当前假设当成已验证事实。

驱动按示例使用 `raw / 256 + 40` 的换算，保存为摄氏百分之一度，并拒绝超出 `-40.00°C` 到 `125.00°C` 的读数。该换算和传感器读数不能直接宣称为真实人体核心体温、皮温或医疗精度数据；协议 Quality 由滤波后的连续性、斜率和佩戴状态给出，核心估算仍必须通过独立参考数据的置信度门控。

### 佩戴有效区间和断报处理

`-40.00°C` 到 `125.00°C` 是 M601 的电气/物理读数范围，不是佩戴判定。应用估算层另用默认 `30.00°C` 到 `45.00°C` 的产品区间过滤环境读数；例如脱离人体后常见的 `23.00°C` 会被标记为 `RIDER_TEMP_STATUS_NOT_WORN`（status=4），不会成为有效核心温度。该区间定义在 `include/rider_core_temp.h`，量产时可按结构和实测校准。

无设备、CRC 失败、未佩戴或样本陈旧时，固件撤销不可用的体温字段。通过 M601 校验后，还需连续约 30 秒有效接触才建立可信皮温。疑似脱落若累计降幅不足 0.50°C，在高于 31.50°C 时复核稳定平台 10 个样本或完整回升 5 个样本，再重新确认接触 30 个样本。期间继续监测累计降幅。真实脱落锁定后须取得重新升温和贴肤证据，再重新确认接触及 V2 冷启动。见[算法说明](../../docs/algorithm.md)。

M601 每次转换完成即提交采样，CRC 错误仅重读一次暂存器。总线持续为低、全零数据、无 presence 和定时器异常均不生成温度。LOG2 记录区间最终失败次数及 CRC 重试次数，便于追踪 5 秒采样点之间短暂的读数故障。

## 串口诊断日志

当前排障配置的 boot/OTA 调试和应用 UART0 统一从 `PA0` 输出（芯片夹接线），终端固定使用 `115200 / 8N1 / no flow control / ASCII`；源码或配置修改后必须重新编译并烧录，旧镜像不会自动改变。串口脚位、波特率分频、ASCII 日志约束、字段说明和排障顺序见独立文档：[OpenCoreBodyTemp 调试说明](./DEBUG.md)。

## 构建和验证

仅旧板使用下面的 SDK 默认目标，可能调用下载脚本。片内充电板用上文的 [v004 构建命令](#v004-固件)。

```sh
make ac632n_rider_core_temp
```

### Windows Workbench 构建和烧录

OpenCoreBodyTemp 的 bd19 Makefile 必须保留 `CONFIG_DATA_TRANS_CASE_ENABLE`。该宏让
`cpu/bd19/tools/download.c` 生成标准的 `download/data_trans/download.bat` 调用；如果缺少它，
构建仍可能成功并生成 `app.bin`，但 Windows 后处理脚本只会打包文件，不会真正写入开发板，
Workbench 会显示“设备离线”。

建议使用 Workbench CLI 验证完整链路：

```sh
ac632n-workbench-cli.exe build --project <project-dir> --target ac632n_rider_core_temp
ac632n-workbench-cli.exe flash --project <project-dir>
```

烧录成功的日志应同时包含 `Online flash id`、`Write sector` 或 `Write block`，不能只看“已复制文件”。
如果下载器在一次失败尝试后消失，重新插拔开发板或在 Workbench 点击 Update，确认出现 `USB 大容量存储设备`
后再执行 `flash`。

CLion 代码索引目标为 `ac632n_rider_core_temp_indexing`，固件链接仍由 `apps/rider_core_temp/board/bd19/Makefile` 负责。当前开发机若未安装杰理 q32s 工具链（`clang`、`lto-wrapper`、`lto-ar`），只能完成 Make dry-run、CMake 配置和主机侧语法/索引检查，不能声称固件已完成链接或可烧录。

硬件验收应覆盖传感器断开与 CRC 故障、两灯三闪后持续熄灭、双连接互不干扰、无心率仍采集 Skin、首次 10 分钟预热、断流后 CORE 不可用及 HTS 单次 NaN、短缺口恢复和长缺口冷启动。判据与操作步骤见 [BLE 协议验收](docs/BLE_PROTOCOL.md#真机验收)。

## 扩展方式和禁止事项

新增产品协议字段先修改 `core_temp_profile.h` 与 `core_temp_gatt.c`，新增传感器状态先扩展 `rider_core_temp.h` 和 `modules/temp`；只有稳定地被多个应用使用时才考虑提取公共组件。任何结构变化都要同步根 `AGENT.md` 和 README。

禁止：

- 引入其他应用的产品实现来复用 BLE 生命周期或协议逻辑。
- 在 `apps/common`、`cpu/bd19` 或 CMake 中实现 Rider 业务规则。
- 用未验证的温度值伪造质量、电量或医疗结论。
- 在没有 M601 正式 CRC 资料和真实硬件测试的情况下删除校验或宣称时序可靠。
