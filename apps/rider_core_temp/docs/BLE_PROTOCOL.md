# Rider CoreTemp BLE 协议（App 交接）

来源：`apps/rider_core_temp`（分支 `dev`），固件设备名固定为 `ICXL-RTemp`。多字节均为小端。Central 必须按 UUID 发现服务/特征，不要依赖句柄序号。

## 连接注意

- 调试快照帧固定 **41 字节**。默认 ATT MTU 不够：连上后先 `requestMtu`（≥44，建议 247），再写 CCCD 打开 Notify。
- 温度无效哨兵：`0x7FFF`（int16）。
- 0.5.0 起，电源键事件随设备历史日志导出。实时调试帧仍不含按键。
- 电量 `0x180F / 0x2A19` 使用 `AD_CH_VBAT` 估算。默认旧板沿用 3.30–4.20 V 曲线。v0.0.4 在读数低于 2.73 V 时报告 0%，2.73 V 至不足 4.13 V 报告 1–99%，达到 4.13 V 报告 100%。设备无独立电量计，百分比不能用来判断充电终止或过放保护。
- 0.4.0 的片内充电板在 [调试帧偏移 36](#充电状态) 独立报告充电状态。`0x2A19` 仍是单字节百分比。
- 0.4.0 沿用 Core V2。冷启动需可信贴肤和 10 个有效的分钟心率观测。等待期间继续采集 Skin，Core 为 `0x7FFF`。

## GATT 一览

| 服务 / 特征 | UUID | 属性 |
|---|---|---|
| Core Body Temperature Service | `00002100-5B1E-4347-B07C-97B514DAE121` | Primary |
| Core Body Temperature | `00002101-5B1E-4347-B07C-97B514DAE121` | Read, Notify |
| CoreTemp Control Point | `00002102-5B1E-4347-B07C-97B514DAE121` | Write, Indicate |
| Health Thermometer | `0x1809` | Primary |
| Temperature Measurement | `0x2A1C` | Read, Notify |
| Temperature Type | `0x2A1D` | Read |
| Battery Service | `0x180F` | Primary |
| Battery Level | `0x2A19` | Read, Notify |
| Device Information | `0x180A` | Primary |
| Manufacturer / Model / Firmware | `0x2A29` / `0x2A24` / `0x2A26` | Read |
| Rider Debug Snapshot Service | `00002110-5B1E-4347-B07C-97B514DAE121` | Primary |
| Rider Debug Snapshot | `00002111-5B1E-4347-B07C-97B514DAE121` | Read, Notify |
| Rider History Service | `00002120-5B1E-4347-B07C-97B514DAE121` | Primary |
| Rider History | `00002121-5B1E-4347-B07C-97B514DAE121` | Read, Write（有响应） |
| Rider Update Identity Service | `00002130-5B1E-4347-B07C-97B514DAE121` | Primary |
| Rider Update Identity | `00002131-5B1E-4347-B07C-97B514DAE121` | Read |

句柄仅供固件对照（可变）：`0x2101` value=`0x000E` CCCD=`0x000F`；`0x2111` value=`0x0026` CCCD=`0x0027`；Battery value=`0x001B` CCCD=`0x001C`。

## 调试快照 `0x2111`（推荐 App 主通道）

订阅 CCCD 后约 **200 ms** 推送一帧（采样仍约 1 Hz，同秒可能重复 `sequence`）。帧长 **41**。

| 偏移 | 长度 | 字段 |
|---:|---:|---|
| 0 | 1 | `protocol_version`（当前 **`2`**，含 M601 总线诊断） |
| 1 | 1 | `flags` |
| 2 | 4 | `sequence` uint32 |
| 6 | 2 | `sensor_temperature_centi` int16（原始 Sensor） |
| 8 | 2 | `contact_temperature_centi` int16 |
| 10 | 2 | `skin_temperature_centi` int16（滤波可信皮温） |
| 12 | 2 | `core_estimate_centi` int16（算法候选） |
| 14 | 2 | `published_core_centi` int16（对外发布核心温） |
| 16 | 2 | `slope_centi_per_min` |
| 18 | 2 | `skin_baseline_centi` |
| 20 | 2 | `skin_delta_1m_centi` |
| 22 | 2 | `skin_delta_5m_centi` |
| 24 | 2 | `heart_rate_delta_1m` |
| 26 | 2 | `core_history_seconds` uint16 |
| 28 | 2 | `contact_samples` uint16 |
| 30 | 1 | `typical_samples` |
| 31 | 1 | `heart_rate` |
| 32 | 1 | `quality` |
| 33 | 1 | `sensor_status` |
| 34 | 1 | `temperature_state` |
| 35 | 1 | `core_state` |
| 36 | 1 | v2 诊断位。高 4 位为充电状态，低 2 位为 `m601_bus_flags`，位 3–2 保留 |
| 37 | 1 | `m601_fail_phase`（v2） |
| 38 | 1 | `m601_fail_streak`（v2） |
| 39 | 1 | `model_version` |
| 40 | 1 | `heart_rate_used` |

模型版本 `@39=2` 时，V1 专用的四个 int16 字段（偏移 18、20、22、24）均为不可用哨兵 `0x7FFF`。偏移 26 是本次连续心率观测段已覆盖的秒数。

### 充电状态

对 `protocol_version == 2` 的帧取 `frame[36] >> 4`。从固件 0.4.0 起，`v004` 在读和通知时均采集板级状态。即使电量、温度序号不变，或 M601 无有效读数，下一帧也能体现插拔和充满。旧版 v2 的高 4 位为零，v1 的该字节另有含义。

| 值 | App 显示 | 判定 |
|---:|---|---|
| 0 | 只显示电量 | 旧固件或外置充电板，无状态来源 |
| 1 | 电池供电 | 未插线或已检测到拔线 |
| 2 | 充电中 | 有效输入、校准通过，片内充电已使能 |
| 3 | 已充满 | 收到 SDK 充满事件并停充，保持至拔线。输入异常时优先报异常 |
| 4 | 输入异常 | 输入无法维持充电，已停充 |
| 5 | 充电已停用 | 校准不通过、使能失败或意外停止 |

其他值按未上报处理。例 `@36=0x23` 表示充电中，M601 的两个标志均置位。该字段描述控制器状态，无法测量电池电流。标准电量服务、CORE、HTS、RCSP、GATT 句柄和调试帧长度均不变。

### M601 诊断（`protocol_version >= 2`）

读取 `m601_bus_flags` 时取 `frame[36] & 0x03`。偏移 37、38 仍为失败阶段与连续失败次数。

| bit | 含义 |
|---:|---|
| 0x01 | 最近一次 reset 检测到 presence（DQ 被拉低） |
| 0x02 | reset 前 DQ 空闲为高（外部上拉看起来在） |

`m601_fail_phase`：

| 值 | 含义 |
|---:|---|
| 0 | OK / 无失败 |
| 1 | CONVERT 前 reset 无 presence → 常见断线/脚错/没供电 |
| 2 | READ 前 reset 无 presence |
| 3 | CRC 错误 |
| 4 | 温度超范围 |
| 5 | 转换定时器创建失败 |

`m601_fail_streak`：连续失败次数（饱和 255）。成功读温后清 0。

排障读法：`@0==2` 且 `@33==1` 时看 `@37`：若为 `1` 再结合 `@36` 的 `0x02`（上拉）有无，优先查 PB7 接线。

### flags 位

| bit | 含义 |
|---:|---|
| 0x01 | Sensor 有效 |
| 0x02 | Contact 有效 |
| 0x04 | Skin 有效 |
| 0x08 | Core estimate 有效 |
| 0x10 | Published core 有效 |
| 0x20 | Heart rate 有效 |
| 0x40 | Core verified |
| 0x80 | Data stale |

### 三曲线建议映射

- 原始：`sensor_temperature_centi` @6
- 滤波：`skin_temperature_centi` @10（也可用 contact @8 做对比）
- 核心：`published_core_centi` @14

温度单位：有符号百分之一摄氏度，例 `3675` → `36.75°C`。

### sensor_status（@33，与驱动一致）

| 值 | 含义 |
|---:|---|
| 0 | OK |
| 1 | 无设备（presence 失败） |
| 2 | CRC 错误 |
| 3 | 超范围 |
| 4 | 未佩戴 |

### 状态枚举（串口/调试一致）

- 皮温 `temperature_state`：`0` NO_DEVICE / `1` NOT_WORN / `2` CONTACT_SETTLING / `3` SKIN_TRUSTED / `4` DETACH_SUSPECTED / `5` STALE
- Core `core_state`：`0` EMPTY / `1` WARMUP / `2` READY / `3` HOLD / `4` INVALID

## 升级兼容性

固件 0.6.0 在原有 GATT 表末尾追加 `2130` 服务与 `2131` 特征，原有句柄、广播、`2111` 和 `2121` 均保持不变。使用上表完整的 128 位 UUID 发现。特征值句柄 `0x0033`，只读 ASCII，无末尾 NUL、无写入、无订阅。只接受完整匹配的值。

| `2131` 的值 | 设备状态与处理 |
| --- | --- |
| 缺失、读取失败或未知值 | 禁止在线升级。历史设备可继续采集和导出 |
| `RCT1:legacy` | 历史板级配置，禁止 v004 升级 |
| `RCT1:unverified` | v004 未登记或 VM 记录与 BTIF 不符，需核板 |
| `RCT1:factory` | 有线登记镜像回读通过，换回普通镜像后再核对 |
| `RCT1:layout` | 无法确认已挂载 512 KiB Flash 上的 64 KiB RLOG，禁止升级 |
| `RCT1:v004:rlog64-v1` | 已登记的 v004 普通镜像，分区有效。继续核验版本、供电及连接 |

设备不能检测 L2、C13 是否焊接。登记依赖人工确认实物和[有线工序](../../../docs/build.md#首次登记-v004)，记录绑定本机 BTIF 基地址。它防止常见误用，无法抵御伪造固件或完整克隆。`2A24`、名称、版本、日志服务及升级包名都不能单独证明实物板型。固件版本只来自 `RIDER_CORE_TEMP_FIRMWARE_VERSION` 和 `180A/2A26`。

App 在正常链路读取元数据，确认升级时复读 `2A26`、`2131`、`2A19`。只有移交给 SDK 后才启用 `AE02` 通知。升级后重连升级前的设备，在线路径复查板型及分区，回读版本须与目标完全一致。连接变化、超时、无法读取和版本未变均不能显示成功。

## 设备循环日志

固件 0.5.0 起，使用独立的 `2120/2121`。控制写入只选择快照和读取范围，不能修改或清除日志。不占用 CORE、调试通知和 OTA 通道。以服务和特征的完整 UUID 识别功能。

1. 写 `01` 申请一次导出，再读同一特征。状态 1 时提示用户在 30 秒内短按并松开电源键，约每 450 ms 轮询。确认后第一次读取固定快照，返回起始槽号和总槽数，数据区为空。状态 0 且总数 0 表示空日志。
2. 按从旧到新的顺序，写 `02 + 起始槽号 u32 LE + 槽数 u8` 后读取。每次可取 1～40 槽。回复含所请求的起始槽号、槽数和连续记录。槽号按 32 位无符号数回绕。相同请求可以重读。设备继续写入，如果未读部分已被覆盖，整次导出作废。
3. 完成或取消时写 `03`。断连、确认超时、确认后 15 秒未成功请求新页或会话达到 10 分钟均释放读取权。一次仅允许一个连接读取。短按用于现场确认，沿用已有 BLE 安全配置，不提供加密或身份认证保证。

所有响应按顺序包含版本 `01`、状态 u8、起始槽号 u32、槽数 u16、数据、CRC16 u16。多字节字段均小端。CRC-16/CCITT-FALSE 覆盖末两字节之前的所有字节，初值 `0xffff`，多项式 `0x1021`，无反射、无末尾异或。状态 0 成功，1 等待按键，2 存储不可用，3 其他连接占用，4 已过期，5 已覆盖或读取失败。客户端核对版本、状态、序号、长度、数量和 CRC 后才写出 CSV。

每个数据槽 5 字节，按小端 40 位整数解码。温度仅记录可信皮温和满足发布条件的核心估值，保持百分之一摄氏度精度。

| 位（最低位为 0） | 内容 |
|---|---|
| 0–10 | 皮温，原码加 2500 后除以 100。2047 为空 |
| 11–20 | 核心温度，原码加 3200 后除以 100。1023 为空 |
| 21–28 | 心率 BPM，0 为空 |
| 29–35 | 电量百分比，0～100 |
| 36–38 | [充电状态](#充电状态)，0～5 |
| 39 | 该采样区间有电源键按下事件为 1，多次按下合并 |

第五字节为 `7F` 的槽是时间标记，前四字节为下一条采样的开机秒数。开机、采样中断恢复、计时器回绕及关机前补记按键时开始新段。标记不生成 CSV 行。每段相邻采样按 5 秒推算，最早一段的时间标记若已被覆盖，开机秒数留空。示例 `4C 04 D0 D6 A8` 表示 36.00°C、37.12°C、182 BPM、70%、充电中、按过键。

## 兼容通道摘要

- **`0x2101`**：CORE 兼容帧，订阅后约 1 Hz（Skin 可信后才附带皮温）；Core 预热期可为 `0x7FFF`。
- **HTS `0x2A1C`** 按 IEEE 11073 FLOAT 编码，精度为 `10^-2 °C`。有效时约每 10 秒通知；同一订阅方收到过有效值后，失效时通知一次 NaN（mantissa `0x007FFFFF`），成功送出后暂停至下一次就绪。
- **Control Point `0x2102`**：当前主要实现外部心率 `0x13`；其它操作返回不支持。

更细的算法门控与板级说明见同目录上层 `README.md` / `DEBUG.md`。

## DURA 心率接入

VERTIX 2S 保持向 DURA 提供光学心率。DURA 作为 Central 连接 Rider 并向控制点写入它当前使用的心率。Rider 只运行 Peripheral/GATT Server。固件日志中的 `dura_forwarded` 标明这条输入路径；标准控制点本身不能鉴别写入端是否为 DURA。

**依据。** [官方开发者说明](https://help.corebodytemp.com/hc/en-us/articles/34477210707602-Developer-Information)、[官方仓库](https://github.com/CoreBodyTemp/CoreBodyTemp)、[服务规范 PDF](https://github.com/CoreBodyTemp/CoreBodyTemp/blob/main/CoreTemp%20BLE%20Service%20Specification.pdf) §3.1、§3.2 和表 15–17、[连接说明 PDF](https://github.com/CoreBodyTemp/CoreBodyTemp/blob/main/CORE%20Connectivity%20Implementation%20Notes.pdf) §2.1、§4.1.1、§4.2.1。[CHANGELOG](https://github.com/CoreBodyTemp/CoreBodyTemp/blob/main/CHANGELOG.md) 把兼容官方固件 0.8.7+ 的条目标题写为 v2.1；PDF 封面的修订表将直接输入心率和 HSI 归入 v2.2。Rider 按 PDF 的字节表实现，继续使用自己的固件版本号。

### 广播与测量映射

主广播为可连接广播，含 Flags、AD type `07` 的完整 CORE 128 位服务 UUID 和 HTS `1809`。扫描响应保留完整产品名 `ICXL-RTemp`。两个 Central 共享上方 GATT 表，各自配置 CCCD。公开 CORE 特征无需加密或 PIN。服务发现由客户端执行；固件能记录连接、具体读写和订阅，完整发现结果应在客户端核对。

| `2101` 字段顺序 | Rider 编码 |
|---|---|
| Flags | bit 0 皮温、1 保留数据、2 质量与状态、3 华氏、4 心率、5 HSI。Rider 使用摄氏，位 1、3、5、6、7 恒为零 |
| Core | 必有，SINT16 小端，单位 0.01 °C。无可发布估算时为 `FF 7F` |
| Skin | 仅 bit 0 置位时提供，SINT16 小端，单位 0.01 °C，来自通过贴肤门控的 M601 |
| Quality & State | 一字节。低三位为 0/1/2/3/4/7（无效/差/一般/好/优秀/未知）。bit 3、6、7 为零。bits 5–4 为 01 表示支持但未收到有效心率，10 表示正在接收 |
| HR | 仅 bit 4 置位时提供，UINT8 BPM。无新鲜心率时清除此位并省略字节 |
| Heat Strain Index | 规范单位为 0.1。Rider 无此模型，省略字段 |

写温度 CCCD `01 00` 后约每秒一帧。订阅后，尚未取得体温时仍能读取不可用状态。例：`15 FF 7F AC 0D 23 A8` 表示 Core 未就绪、可信皮温 35.00 °C、质量好、正接收 168 BPM。算法是否已经使用心率不能从该帧的高半字节推断。

### 控制点事务

先向 `2102` 的 CCCD 写 `02 00`，再对特征做 **Write with response**。ATT 写响应只确认写请求；下表中的三字节结果是同一连接上的 **Indication**。客户端等待其完成后再发下一条。

| 写入十六进制 | 结果 | 对心率的影响 |
|---|---|---|
| `13 A8` | `80 13 01` | 更新为 168 BPM。参数仅一个无符号字节，无多字节换序 |
| `13` | `80 13 01` | 无参数是显式关闭。关闭发送方自己的输入，绝不产生有效的 0 BPM |
| `13 00` 或 `13 A8 00` | `80 13 03` | 无效参数，保留上一有效样本和时间戳 |
| `0D FF` 等未实现命令 | `80 0D 02` | 不扫描、不配对心率外设 |
| 另一连接覆盖仍有效的输入 | `80 13 04` | 保留当前输入所有者 |
| 无操作码的空写 | ATT `0x0D` | 无操作码可回显 |
| 未开指示 / 同一连接上一事务未完成 | ATT `0xFD` / `0xFE` | 不改变业务状态 |

没有有效 BPM 的规范停止命令是单字节 `13`。PDF 未给出生理学上下限；Rider 接受 1–255，以本地策略拒绝数值零，不自行截断有效字节。此直接写入场景不要求实现仅供配对外部 HRM 的 BLE/ANT+ 条件命令。

### 目标板与容量

硬件 BOM 的 U1 为 AC6321A4。固件目标为 AC632N/bd19，入口为 `app_main.c`。仓库包含杰理 AC63_BT_SDK v2.4.0 更新提交 `0438c86`，当前板级 Makefile 编译宏为 `SDK_VERSION_CFG_DEFINE=0x240001`、`SDK_VERSION_DATE_DEFINE=20241231`。板级 Flash 宏配置为 512 KiB，与 AC6321A4 样板的下载器读数一致。此构建保留原生 btstack、btctrler 和 `gatt_common`，使用静态 profile、按句柄的 ATT 回调以及可连接广播配置。

| 资源 | 当前 Rider 目标 |
|---|---|
| 连接槽 | 从 1 个 Server、0 个 Client 改为 2 个 Server、0 个 Client。控制器启用 slave multilink，有空位时继续广播 |
| GATT 表 | 含历史日志服务。开启 RCSP 时共 9 服务、16 特征、7 个 CCCD、48 条属性，652 字节。关闭 RCSP 时为 8/14/6/42，590 字节 |
| CCCD 容量 | 此次链接库的 CCCD 查找/设置循环上限均为 24 个共享槽。两连接全部订阅最多占 14 个；公开接口未给出单独的特征数上限 |
| ATT | 本地 MTU 247、共享发送环形缓冲 512 字节。每个客户端独立协商 MTU，DURA 的 CORE 帧可放入默认 MTU，Flutter 调试帧需 MTU ≥ 44 |
| 升级服务 | `AE00` 保留单个 RCSP 会话，仅由订阅 `AE02` 的连接认领。普通 CORE/Flutter 订阅不启动升级。未做真机 OTA |

### 从接收到估算

- `modules/temp/rider_heart_rate.c` 记录来源、BPM、设备单调毫秒时间、距上次接收的间隔、样本年龄和超时次数。某次连续写入间隔为 `interval_ms` 时，更新频率约为 `1000 / interval_ms` Hz；首个样本没有间隔。
- 以 `include/rider_heart_rate.h` 的 `RIDER_HEART_RATE_STALE_MS` 配置有效期，默认 10000 ms。恰好 10 秒仍有效，超过即 STALE，每次断流仅计一次。主动关闭或发送端断开即不可用；另一 Central 断开不清除它。重新接收有效写入会建立新的数据段，历史心率趋势不会跨越中断。
- V2 将新鲜的 DURA 心率作为进入骑行估算的条件。M601 仍以约 1 Hz 采样并独立上报可信 Skin。V2 只在可信贴肤且心率有效时积累分钟平均 BPM，按每个完整分钟的观测更新模型。冷启动以 37.1 °C、方差 0.01 °C² 初始化，达到 10 个有效分钟的产品预热门槛才发布。初值、皮温和上一次骑行的候选都不能直接填入 Core。
- `13` 关闭、发送端断开或心率超时后，Core 对外立即不可用。上次估算已就绪、缺口不超过 60 秒且持续可信佩戴时，可保留模型内部状态，重获心率并完成一个全新的有效分钟后才恢复输出。长中断或重新佩戴后走冷启动。0.2.0 的 V1 皮温回退只用于旧数据解释。
- 按服务规范表 15，仍持续收到相同 BPM 超过 15 秒会降低质量。规范未指定降幅，Rider 将可评级质量降一级。记录用 `core_data_quality` 在该次估算实际采用心率时加 16。串口可核对该记录值，App 私有帧 `@40` 仍表示算法使用情况。码表自行生成 FIT，公开 BLE 测量没有单独的“算法已使用”位。

### 真机验收

1. 在后续获准烧录的产品板上读取 DIS `2A26`，确认版本 `0.6.0`，并核对私有调试帧 `@39=2`。记录 Rider 板型、DURA 和 VERTIX 2S 固件版本、手机平台。保留一份可重新烧录的上版镜像。温度候选与真实参考温度的准确度需要单独验证。
2. 用 nRF Connect 扫描 `2100` 的完整 UUID，查看主广播与扫描响应，连接并按 UUID 发现表中服务。读 `2101`，打开它的 Notify 和 `2102` 的 Indicate，按上表逐项写入。核对 ATT 状态和随后独立出现的结果指示。没有传感器读数时 Core 应为 `FF 7F`。
3. 保持连接，写入变化的心率，然后停止发送超过 10 秒。核对 HR flag 清除、超时只计一次、温度仍采集。恢复写入，再用间隔小于 10 秒的相同 BPM 连续写入超过 15 秒，核对一次降级。断开发送端并重连，重订阅后输入应恢复。完成后断开 nRF Connect，释放连接槽。
4. 保持原有手表 → 码表心率链路，先确认 DURA 正在显示手表心率。在 DURA 的体温传感器入口搜索、连接 Rider，开始活动。把 DURA 显示的心率变化与 Rider 串口里同一连接的 `0x13`、BPM、接收间隔对应起来。只看到设备名、温度或订阅均不足以判定心率转发成功。
5. 在 DURA 已连接时，使用真实 Flutter App 连接 `ICXL-RTemp`。确认 MTU 足够、`2111` 持续返回 41 字节 v2 帧、电池读取和温度曲线正常。断开手机应保留 DURA 心率；断开 DURA 应立即使心率失效而手机采集继续。再做一次手机先连、DURA 后连，同时检查两边自动重连和重订阅。
6. 自冷启动开始保持可信贴肤并持续写入新鲜心率。在第 10 个有效分钟之前确认 `2101` 的 Core 为 `FF 7F`，到达条件后温度灯应快闪三下后熄灭，Core/Skin 同时有效。停止心率后核对 `2101` 的无效 Core、HTS 订阅方的一次 NaN，以及持续可读的 Skin。分别恢复短缺口与长中断，核对完整分钟及冷启动门槛。
7. 用 DURA 导出一次真实骑行活动，与串口的连接句柄、心率写入和模型就绪记录对齐。BLE 传输成功只能验证数据通路；评价当前胸带的准确度需要独立的骑行参考核心温度数据。
