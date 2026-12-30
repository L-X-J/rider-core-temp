# OpenCoreBodyTemp 调试说明

本文档记录 AC632N 上 OpenCoreBodyTemp 固件的调试方法。片内充电板使用 `v004` 配置，旧板使用默认目标。

## 1. 调试 UART

当前 UART0 配置如下：

| 项目 | 配置 |
| --- | --- |
| 芯片/板级 | AC632N / bd19 |
| 输出引脚 | `PA0`（应用为 `IO_PORTA_00`，boot 配置为 `PA00`）；排障用芯片夹 |
| 输入引脚 | 未启用（`NO_CONFIG_PORT`） |
| 终端波特率 | `115200 baud` |
| 帧格式 | 8 data bits, no parity, 1 stop bit（8N1） |
| 流控 | none |
| 电平 | 使用适配 AC632N 的 3.3 V TTL USB-UART 转接器 |

板级 `debug_uart_init()` 调用预编译 SDK 的 `uart_init()`，不是 M601 的通信接口。M601 在本固件中由 `PB7` 独占 1-Wire 总线，不能把 PB7 当作串口脚位。

Rider 的 boot/OTA 调试和应用日志统一复用 `PA0 / 115200`（排障配置，可用芯片夹夹 PA0）。应用阶段由 `TCFG_UART0_TX_PORT`、`TCFG_UART0_BAUDRATE` 配置；boot/OTA 阶段由 `CONFIG_UBOOT_DEBUG_PIN`、`CONFIG_UBOOT_DEBUG_BAUD_RATE` 生成 `isd_config.ini` 中的 `UTTX=PA00`、`UTBD=115200`。两个阶段顺序运行，不会同时驱动 PA0。SDK 公共默认值仍可能是 `PA05 / 1000000`，但 Rider 板级配置必须覆盖它。

本目标使用 `DOWNLOAD_MODEL=USB`。`CONFIG_SERIAL_BAUD_RATE`、`CONFIG_LOADER_BAUD_RATE` 等下载通信默认值不属于这根应用日志线，也不需要为了查看日志而修改。

### 烧录版本确认

当前固件版本为 `0.6.4`，唯一真相源是 `include/rider_core_temp.h` 中的 `RIDER_CORE_TEMP_FIRMWARE_VERSION`。`app_main()` 会初始化 J12 板级诊断并启动 BLE；当前 `RIDER_POWER_KEY_ENABLE=1`，穿戴板的 PA1 电源键执行两秒开机确认、运行态扫描和长按软关机。启动日志中的 Firmware Revision 直接引用该版本宏，BLE Device Information `0x2A26` 也应返回同一版本。

升级前读 [`2131`](docs/BLE_PROTOCOL.md#升级兼容性)。有线登记镜像在串口输出 `RIDER-FACTORY-V004`，写入后读回应为 `RCT1:factory`。换回普通镜像并冷启动后，`RCT1:v004:rlog64-v1` 表示登记和分区均已确认。App 1.6.3 起研发期间允许未登记设备升级，升级成功不能证明设备已登记。需要核实登记时，按[首次登记步骤](../../docs/build.md#首次登记-v004)核对 VM、BTIF 及实物。分区异常时先核对 RLOG 挂载和打包地址。保留串口版本与 `2A26` 回读记录，分享前移除设备地址。

### 接线

```text
USB-UART RX  ->  AC632N PA0 / IO_PORTA_00
USB-UART GND ->  AC632N GND
USB-UART TX  ->  不接（固件未启用 UART0 RX）
```

不要使用 RS-232 电平转接器；确认 USB-UART 转接器支持标准 `115200` 选项，并与开发板共地。

### 波特率分频

SDK 的 UART 初始化使用 `clk_get("uart")` 返回的 24 MHz 时钟，并按以下公式计算分频寄存器：

```text
divider = ((uart_clock + baud / 2) / baud) / 4 - 1
```

对于当前 `115200` 配置：

```text
divider     = 51
actual baud = 24000000 / (4 * (51 + 1)) = 115384 baud
error       = (115384 - 115200) / 115200 = +0.16%
```

这是整数分频带来的正常误差，终端仍选择标准 `115200` 即可。修改 `TCFG_UART0_BAUDRATE` 后必须重新编译并烧录固件。

### 截图中的持续乱码

截图状态栏已经显示 `115200 8N1` 和 `ASCII`，但接收内容仍是随机汉字、方框和符号。这不是 ASCII 开关或结束符设置造成的：ASCII 只决定终端如何显示已经收到的字节，不能修正发送端和接收端的波特率。截图里的 `结束符 None` 和“显示发送数据”也只作用于主机发送方向；当前固件未启用 UART0 RX，不会改变接收结果。

旧镜像存在两种 `1000000 baud` 来源：旧应用从 `PA0` 输出，旧的 boot/OTA 默认配置从 `PA5` 输出。当前 Rider 配置已经把应用/boot 统一到 `PA0 / 115200`，因此 USB-UART 的 RX 只能接 `PA0`，不能接旧的 `PB5`/`PA5`。用 `115200` 接收任何旧的 1000000-baud 镜像都会把每一帧错误采样成截图中的乱码。

当前源码已经改为 `115200`，但源码修改不会改变板上正在运行的镜像。必须按以下顺序处理：

1. 按第 5 节选择与实板一致的构建配置。
2. 将新生成的固件重新烧录到 AC632N。
3. 重新打开串口，选择 `115200 / 8N1 / no flow control / ASCII`。
4. 确认 USB-UART 的 `RX -> PA0`、`GND -> GND`；不要接旧过渡脚 `PB5` 或旧 boot 口 `PA5`，不要把 `RX` 接到 USB-UART 自己的 `TX`，也不要把 PB7 当作调试串口。

重新烧录后，boot/OTA 和应用阶段都应在同一个 `115200` 终端中可读；应用日志应出现 `[Info]`、`[SETUP]`、`[RIDER_TEMP]` 或 `[RIDER_BOARD]` 等 ASCII 标签。若仍然是随机字节，先断电重启并确认实际烧录的是本次构建产物，再检查 RX/PA0、共地和 3.3 V TTL 电平；不要通过反复切换终端字符集来排查。

## 2. ASCII 日志约束

Rider 产品日志统一使用 ASCII 文本：

- `log_info()` 的格式字符串、标签和受控的 `%s` 参数只能包含 ASCII 字符。
- 换行使用 `CR/LF`，由现有日志宏追加 `\r\n`。
- M601 scratchpad、BLE payload、广播字节等二进制数据只能调用 `put_buf()`，以十六进制 ASCII 输出；禁止使用 `printf("%s", raw_buffer)`。
- 目标 Makefile 直接编译的 C 源文件由 `tools/test_rider_core_temp_serial.py` 扫描，同时检查原始 UTF-8、`\xNN`、`\uNNNN` 和八进制转义。
- 当前 RCSP/OTA 路径由 `CONFIG_APP_OTA_ENABLE=1` 编译启用；重新构建并烧录后应确认 `AE00/AE01/AE02` 服务可发现。若启用额外 SDK 模块，应重新确认其动态字符串和缓冲区不会直接写入串口。

运行检查：

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -m unittest tools/test_rider_core_temp_serial.py
```

## 3. 日志内容

常用日志标签：

| 标签 | 内容 |
| --- | --- |
| `[RIDER_TEMP]` | M601 presence、转换、scratchpad、CRC、原始温度和采样状态 |
| `[RIDER_ESTIMATOR]` | Sensor/Skin/Core 三条时间线、佩戴状态、历史窗口、模型和心率使用情况 |
| `[RIDER_GATT]` | ATT 读写、CCCD、CORE 通知和 HTS 指示、广播和十六进制 payload |
| `[RIDER_BOARD_DIAG]` | J12 按键、LED 诊断和板级状态快照 |
| `[RIDER_BOARD]` | UART/板级启动和 GPIO 清理信息 |

状态快照中的关键字段：

- `ble=0/1/2`：未启动 / 广播 / 已连接。
- `sensor_seq`、`skin_seq`、`core_seq`：分别对应三条数据时间线的来源序号。
- `32767`：对应温度当前无有效值。
- `contact_samples`：可信皮温门控样本数，达到约 30 后才允许可信皮温。
- `typical`：连续 `33.5~41°C` 的典型贴肤证据计数，不会提前解锁可信皮温。
- 冷启动时观察分钟心率历史。V2 需要 10 个完整有效分钟，单次心率写入不能使 Core 就绪。
- 用调试帧 `@40` 核对已发布估算是否采用心率。`hr_valid` 只表示当前收到有效 BPM。

调试帧 `@39` 应为模型版本 2。皮温仍有 NO_DEVICE、NOT_WORN、CONTACT_SETTLING、SKIN_TRUSTED、DETACH_SUSPECTED、STALE 状态；观察 CORE 的 `READY`、有效位和数值，缺失时应读到 `0x7FFF`。

若持续出现 `status=2`，应优先核对 M601 CRC 多项式和 PB7 上拉/时序；若持续出现 `status=1`，应核对 PB7 连线、外部上拉和传感器供电；若持续出现 `status=4`，应确认传感器贴合位置并按实际佩戴曲线校准区间。

### 片内充电与射频验证

1. 在符合[硬件验收要求](../../hardware/README.md#v004-片内充电与-usb-烧录)的板上核对 `Firmware name: OCBT-T1`、`Firmware version: 0.6.4` 和 `BLE TX level=10`。在相同位置、佩戴方向和电量下对比旧版的 RSSI、掉线次数、功耗和低电压复位记录。档位日志只能确认配置。
2. 分别从插线冷启动和运行中插线开始。串口 `charger event=… state=…` 中的 `state` 应与 [调试帧](docs/BLE_PROTOCOL.md#充电状态) 的 `frame[36] >> 4` 一致。以 `state` 判定状态，SDK 事件编号单独记录。电量不变时也要检查更新。
3. 正常充电应为 2，红灯常亮。充满应为 3，只有 PA8 常亮。后续 `CHARGE_CLOSE` 不应清除充满提示。短按时检查电源提示优先，释放后恢复。拔线后为 1，恢复 BLE 和温度灯。长按关机后确认停充、灭灯，重新插线验证唤醒。
4. 输入异常为 4，校准不通过或使能失败为 5，两种情况均只闪红灯。若 M601 的两个标志均为 1，正常充电、充满、拔线的字节 36 应依次为 `23`、`33`、`13`（十六进制）。需另外测量电池端电压、电流和温升。

### USB 线刷验证

1. 确认机型为 OCBT-T1、固件为 0.6.4 或更新版本。先关闭烧录工具的自动写入功能，用 Type-C 数据线连接电脑。板级驱动确认有效输入后，PA0 应输出 `USB key window open`。在开机提示期和正常运行中分别测试。
2. 从提示起 10 秒内短按并松开 PA1 五次。预期串口输出 `USB download requested by KEY1`，应用停止采样和 BLE，电脑识别杰理 USB 下载设备。以主机枚举为准，串口输出只表示应用发起了请求。
3. 有电池供电且未开始烧录时，先保持插线 30 秒，确认下载设备仍在线。拔线后保持断开，预期 LDOIN 检测信号持续低约 2 秒触发 P33 复位，随后 PA0 输出启动版本，蓝牙重新广播。继续用电池运行至少 30 秒，检查无反复复位。再插线验证五连按仍有效。**擦写或校验期间禁止拔线。**
4. 正常启动后直接插拔充电线，确认拔线不重启。只有进入 ROM 前才设置 PINR1，应用启动即关闭。需在实板确认软复位进入 ROM 后此配置仍生效。若未恢复，保留串口日志并重新连接电脑检查下载设备。
5. 分别检查未插线、四次短按、超时后补按、长按关机、四次后拔插再按一次。均不应进入烧录模式。充满不延长窗口。蓝牙 OTA 已占用时应拒绝切换，待升级结束后重新插线。
6. 如未识别，先核对供电、数据线、USB 正反插和电脑端设备列表。检查下载设备是否交给运行烧录工具的虚拟机。应用无法启动时按[硬件恢复说明](../../hardware/README.md#v004-片内充电与-usb-烧录)处理。

### 设备日志验收

1. 核对下载器的 512 KiB 容量、`RLOG` 大小 `0x10000`、范围 `[0x6e000,0x7e000)` 和 BLE RCSP 空间检查。看到 `RLOG unavailable` 时核对烧录分区，看到 `flash verify failed` 时停止写入并检查供电和 Flash。不要直接擦除设备数据。
2. 断开手机运行至少一分钟，期间短按一次电源键，改变充电状态。用 App 1.6.2+11 连接并导出设备日志，在提示出现后短按确认。检查 5 秒节拍、按键位和充电状态。核心温度预热时 CSV 应留空。
3. 验证断连重试、断电重启分段、写满后覆盖最早扇区。双连接时确认 DURA 通知仍正常，另一台手机无法读取确认给首台手机的快照。迁移前后对照蓝牙地址和配对状态。实机另测写入时的功耗、1-Wire 时序和 BLE 连续性。

### DURA 2 骑行复测与 HEX 取证

下表来自主机运行生产 GATT 发送路径，模拟心率 140 BPM、队列忙后恢复。时间是模拟开机毫秒数。此表只用于核对字段，实机数据需独立留存。

| 毫秒 | 状态 | 2101 Notify | 2A1C Indicate |
|---:|---|---|---|
| 630000 | 皮温 33.70°C，Core 已就绪 | `15 B3 0E 2A 0D 22 8C` | `00 B3 0E 00 FE` |
| 633000 | 降至 33.55°C，疑似脱落 | `14 FF 7F 20 8C` | `00 FF FF 7F 00`，一次 |
| 677000 | 皮温恢复，重新预热 | `15 FF 7F 1B 0D 22 8C` | 暂停 |
| 1277000 | 完成 10 个新有效分钟 | `15 B3 0E 1B 0D 22 8C` | `00 B3 0E 00 FE` |

1. 在获准更新的 v004 板上重新发现服务，保存板型、`2A26`、DURA 2 和心率源版本、App 版本、连接句柄、MTU 和实际 CCCD 写入。按每个连接分别核对 `2101`、`2111` 的 `01 00` 和 `2A1C` 的 `02 00`。旧 HTS 客户端可能需要更新。Rider 关闭了 SDK 通用 GATT Server 的 Info/Debug，保留产品日志及 SDK 警告、错误。
2. 室内骑行台胸前佩戴，记录风扇状态、开始和结束时间及接触变化，持续 30～45 分钟。稳定段先检查 V2 冷启动，在可控条件下单独测试短暂松动、摘下重戴和心率中断。记录 DURA 实时画面，保留未修改的 FIT、设备历史 CSV、调试流、UART 及可用的空口抓包。
3. UART 的 `TX accepted` 给出连接、UUID、序号、开机毫秒和长度，随后是十六进制。它只证明本地栈接受发送。核对接收端或空口抓包才能确认交付。对照 `2111` 原始、接触、有效位、阶段和 `Estimator` 的 `history_s/reset/resume`，核对 `2101` 移除失效 Skin 和恢复时的长度变化。HTS 只在该订阅曾收到有效 Core 后发一次 NaN。
4. 逐段搜索心率偏移，报告重叠点数、平均绝对差和相关系数。只统计 FIT 骑行窗口，不套用上次的 981 秒偏移。按日志锚点和 M601 序号对齐发送与接收证据。逐项标出旧皮温、0°C、HSI 和真实缺失。若 DURA 收到正确帧仍显示或写入旧值，单列码表兼容问题。缺接收证据时保留待定结论。
5. 台架另测 PB7 在双 BLE 连接、Flash 轮转下的复位、读位时序和中断延迟，对齐 CRC 重读、总线低电平、序号及恢复。升级前导出历史，核对混合扇区的 LOG1 行没有新增诊断值。写入 LOG2 后禁止依赖旧固件恢复历史。

### 骑行估算排障

以下灯态在拔线后检查。

1. 红灯广播时慢闪；从零连接进入已连接时快闪三下后熄灭。先核对 DURA 的 `0x13` 和 `dura_forwarded`，仅有 BLE 连接不会开始骑行估算。
2. 检查 `skin_valid`。固定胸带位置的皮温可信且心率持续新鲜时，V2 才积累分钟平均心率。冷启动需 10 个有效分钟。等待、预热期间温度灯可慢闪，CRC 错误也显示同样的慢闪，可凭 `2111` 的驱动状态与佩戴状态区分。
3. 检查 `2101` 的 Core 字段和 `2111` 的有效位。就绪时温度灯三闪后熄灭。关闭心率输入、其所属连接断开或超过 10 秒未更新后，Core 应不可用，Skin 应继续采集。已收到有效值的 HTS 订阅方应收到一次 NaN。
4. 已就绪模型短暂断流后，若佩戴一直可信、缺口不超过 60 秒，恢复后至少要再取得完整一分钟心率才能发布；中断更久则重新预热。记录骑行会话、两端固件与参考核心温度后才可评估误差，V1 的离线系数与标定结果不适用于 V2。

典型输出仍是可复制的 ASCII 文本，例如：

```text
[Info]: [RIDER_TEMP] M601 init: port=PB7 convert_delay_ms=15 crc_check=1
[Info]: [RIDER_GATT] Rider connection: handle=0040
```

## 4. 排障顺序

### 输出乱码

1. 终端改为 `115200 / 8N1 / no flow control`。
2. 确认 USB-UART 的 `RX` 接 PA0，而不是 PB5、旧 boot 口 PA5 或 USB-UART 的 TX。
3. 确认开发板与转接器共地，并确认转接器为 3.3 V TTL 电平。
4. 修改过波特率后重新执行构建和烧录；旧固件仍可能是之前的配置。

### 完全没有输出

1. 检查 `TCFG_UART0_ENABLE` 是否为 `ENABLE_THIS_MOUDLE`。
2. 检查 `TCFG_UART0_TX_PORT` 是否为 `IO_PORTA_00`，且 `CONFIG_UBOOT_DEBUG_PIN` 为 `PA00`。
3. 不要等待 UART0 RX 回显；当前固件只启用 TX。
4. 等待 M601 初始化和 BLE 生命周期日志；J12 诊断仍可通过 IOKey1/IOKey2 触发状态输出。

### 看到十六进制行

这是 `put_buf()` 的预期结果，不是串口编码错误。它用于显示原始 scratchpad、BLE 帧和广播字节；每个字节都会被转换为 ASCII 十六进制字符。

DURA 联调时，保存 `0x2102` 的写请求、结果指示、连接句柄和单调时钟，与手表、码表显示的心率对齐。双连接顺序、超时和恢复的通过条件见[DURA 心率接入、协议映射与真机验收](docs/BLE_PROTOCOL.md#dura-心率接入)。

## 5. 构建与硬件验证

在 macOS 仓库根目录用 OrbStack 构建片内充电板的 ELF。该命令不打包、不烧录。默认的 `make ac632n_rider_core_temp` 适用于旧板，不能用于验证片内充电。

```sh
orb -m jieli make -C apps/rider_core_temp/board/bd19 -j8 RIDER_PROFILE=v004 all
```

烧录后按本说明连接串口，确认出现 Firmware Revision `0.6.4`、M601 初始化和 BLE 生命周期日志，并扫描到 `OCBT-T1`。连接调试 App 后至少连续观察 60 个 `M601 read` 序号：正常接线和稳定贴肤时 `status=0`、`crc=计算值/接收值` 应持续一致，不应再按固定周期出现 `status=2`；若仍有 CRC，记录对应 9 字节 `put_buf`、`bus_flags` 和供电波形后再判断外部上拉或硬件干扰。测试穿戴板电源键 PA1 时，按住至少 2 秒完成开机确认；运行中持续按住约 2 秒应进入关机快闪，随后执行软关机。
