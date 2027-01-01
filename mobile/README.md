# <img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" width="44" alt=""> OCBT · OpenCoreBodyTemp 配套 App

Use **OCBT** to connect to **OCBT-T1** over BLE, view live temperatures, export a ride as CSV or select a local UFW update. The [offline demo](../README.en.md#try-the-app-without-hardware) works without a sensor.

Android 10+ · iOS 18.0+ · Flutter 3.38.5

[项目首页](../README.md) · [构建与安装](../docs/build.md#android) · [BLE 协议](../apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [设备日志](#设备日志导出) · [在线更新](#在线更新) · [本地升级](#本地-ota-升级)

<p align="center">
  <img src="../docs/images/scan.png" width="28%" alt="扫描胸带">
  <img src="../docs/images/temperature.png" width="28%" alt="模拟温度和心率">
  <img src="../docs/images/ota.png" width="28%" alt="低电量时的固件升级提示">
</p>

截图使用模拟数据，图中的设备版本仅为示例。

## 连接胸带

打开 OCBT，开启蓝牙并按系统提示授权。设备开机后，在首页点「扫描」，点按对应的信号条连接。App 显示广播名以 `OCBT-` 开头的设备和旧名 `ICXL-RTemp` 的胸带。若只想看界面，可以直接[启动模拟模式](#运行步骤)。

连接后先看贴肤温度。核心温度是实验估值，需码表[持续转发心率](../apps/rider_core_temp/docs/BLE_PROTOCOL.md#dura-心率接入)并完成预热。参考[数据有效条件](../docs/algorithm.md)判断读数暂时空缺的原因。

App 使用 [Celeste Gumwall 设计规范](../DESIGN.md)。[统一 Token](lib/theme/app_theme.dart) 控制浅色界面的配色、字型和间距。[图标源文件](assets/branding/ocbt_app_icon.svg) 沿用温度表盘的轮胎刻度，温度计兼作红色指针。

- 首页点「扫描」后，天线波纹向外扩散。胸带插图的红蓝灯按[设备广播与预热的节奏](../apps/rider_core_temp/README.md#两盏状态灯与电源键)亮 500 毫秒、灭 500 毫秒，表示手机正在搜索。此时尚未读取设备的实际灯态。开启系统「减少动态效果」后改为静态提示。
- 1.5.1 起，附近设备每行用 12 格图形表示扫描信号强度。颜色深的格子越多，信号越强。扫描时信号格会更新，点按整行即可连接。设备页仍显示连接后的实时 dBm。
- 设备页用左右箭头切换核心温度、贴肤温度和传感器原始温度。首次等待数据时刻度以 37 °C 居中，数据中断时保留对应刻度位置。无有效数据时指针隐藏、读数显示「—」。刻度位置不会作为测量值写入曲线或 CSV。向下滚动可查看诊断、升级固件、查看曲线和导出 CSV。

## 运行步骤

```bash
# 本次构建使用 Flutter 3.38.5 和仓库锁定的插件版本

cd mobile
flutter pub get --enforce-lockfile

# Android 真机
flutter run

# 无硬件演示
flutter run --dart-define=RIDER_DEMO=true

# 仅分析 / 单测
flutter analyze
flutter test
```

在仓库根目录执行 `./scripts/build-android.sh` 生成调试签名的 ARM64 测试 APK 和校验文件。正式签名包由 **Android release APK** 工作流生成，下载与安装前请阅读[签名与安装说明](../docs/android-signing.md)。

- **Android**：`minSdk = 29`；12 及以上使用附近设备权限，10 和 11 的 BLE 扫描使用定位权限。
- **iOS**　部署目标 **18.0**。首次扫描时会请求蓝牙权限（`NSBluetoothAlwaysUsageDescription`）。内测包请按 [Xcode Cloud 与 TestFlight 说明](../docs/releases.md#ios-testflight)配置，手动运行 `build_ios` 只生成无签名检查包。

## UUID 对照表

| 用途 | UUID | 说明 |
|------|------|------|
| 广播名 | `OCBT-*` 或 `ICXL-RTemp` | 前者匹配前缀，后者完整匹配，区分大小写，不采信系统缓存名称 |
| 设备日志 | `00002120-5B1E-4347-B07C-97B514DAE121` / `00002121-5B1E-4347-B07C-97B514DAE121` | 服务 / 读写特征，仅固件 0.5.0 起可用 |
| 温度 Notify 特征 | `00002111-5B1E-4347-B07C-97B514DAE121` | 41 字节 LE 调试快照 |
| 设备固件版本 | `180A / 2A26` | 连接后直接读设备报告的字符串，与 App 版本、调试协议版本独立 |
| 升级兼容性 | `00002130-5B1E-4347-B07C-97B514DAE121` / `00002131-5B1E-4347-B07C-97B514DAE121` | 固件 0.6.0 起提供只读兼容状态，研发期间允许缺少此特征或未登记 |
| RCSP OTA | `AE00 / AE01 / AE02` | 升级服务 / 无响应写入 / 通知。仅在确认升级后订阅 |
| Battery Service | `0000180F-0000-1000-8000-00805F9B34FB` | 标准电量服务 |
| Battery Level | `00002A19-0000-1000-8000-00805F9B34FB` | 0–100，连接后读取（并周期性刷新） |

**务必按 UUID 匹配特征，不要依赖 handle 序号。**

## 订阅前协商 MTU

41 字节 Notify 需要 ATT MTU 至少 44，固件 0.6.1 起在 MTU 不足时暂停调试通知。连接流程约定：

1. `connect`（本工程显式传入 `mtu: null`，避免默认 512）
2. `discoverServices`
3. **`requestMtu(247)`**（Android；iOS 系统自行协商）
4. 再对 `0x2111` 调用 **`setNotifyValue(true)`**（写 CCCD）

连接顺序见 [BleController](lib/ble/ble_controller.dart)。

## 帧格式（41 字节，小端）

| 偏移 | 字段 | 类型 | 备注 |
|------|------|------|------|
| 0 | protocol_version | uint8 | 固件确认 |
| 1 | flags | uint8 | 固件确认 |
| 2–5 | sequence | uint32 LE | 固件确认 |
| 6–7 | sensor_raw | int16 LE | 单位 0.01 °C |
| 10–11 | skin_filtered | int16 LE | 单位 0.01 °C |
| 14–15 | published_core | int16 LE | 单位 0.01 °C |
| 31 | heart_rate | uint8 | BPM。`flags & 0x20` 表示固件当前有新鲜心率，无效时不显示 BPM |
| 32 | quality | uint8 | 固件确认 |
| 33 | driver_status | uint8 | 0.6.1 起与佩戴状态独立，旧固件可能返回滤波后的状态 |
| 34 | temperature_state | uint8 | 固件确认 |
| 35 | core_state | uint8 | 固件确认 |
| 36 | diagnostics | uint8 | 仅 v2 取高四位为充电状态，最低两位留给 M601 |
| 40 | heart_rate_used | uint8 | 当前核心温度估值是否采用心率，与“已收到”分别显示 |

无效温度哨兵：**`0x7FFF`**（有符号 int16 = **32767**）→ 解析为 `null`，曲线跳过、CSV 留空。

## 设备页核对

1. 连接 Rider，核对设备页的固件版本与在 nRF Connect 中读取的 `2A26` 相同。设备未提供可读值时不能用 App 版本代填。
2. 保持连接，改变手机与 Rider 的距离。设备页约每 3 秒读取一次连接 RSSI，单位 dBm。这是手机到 Rider 的链路，不表示 DURA 或手表的信号。演示模式没有真实 RSSI 或固件版本。
3. 在 DURA 开始转发心率后，核对 App 的 BPM；预热时可以已收到心率而尚未用于已发布估值。停止转发超过固件有效期（0.3.0 默认为 10 秒），BPM 应消失。现有帧没有单独的超时原因或发送设备身份字段。若 App 整个调试流静默逾 5 秒，下一轮检查会显示等待状态上报，直至收到新帧。
4. 点击断开应返回扫描页，并能再次打开设备。用蓝牙关闭或 Rider 关机测试意外断连，不能把上一次连接的 RSSI、BPM 当成实时值。
5. App 1.5.2 起，设备页和升级核对页右上角显示胸带电池。低于 20% 时数字变红，未读到电量时显示「—」。点按图标可查看电池供电、充电中、已充满、输入异常或充电已停用等状态。百分比来自 `0x2A19`，充电状态来自 [`0x2111` 调试帧](../apps/rider_core_temp/docs/BLE_PROTOCOL.md#充电状态)。旧固件或调试流过期时保留已读取的百分比，隐藏充电标记。断开连接或开始升级后隐藏电池。

## 旧设备迁移

OCBT 1.6.5+14 同时识别 `OCBT-` 前缀和完整旧广播名 `ICXL-RTemp`。1.6.2 至 1.6.4 只能扫描新名称。旧版 Android 1.6.0 使用旧仓库地址，请先从新仓库[手动安装新版 App](../docs/android-signing.md#下载安装)。iOS 通过原安装渠道更新。

1. 打开新版 App 扫描并连接 `ICXL-RTemp`，先导出重要记录。旧固件的型号为 `CoreTemp-Rider`，App 会按 OCBT-T1 检查兼容性。
2. 确认实物为 DC/DC 片内充电板，断开码表，在设备页选择「固件升级」。可在线更新或直接选择 `OCBT-T1-0.6.2.ufw`，无需改名。低于 0.5.0 的旧分区须先[有线迁移](../docs/build.md#首次登记-v004)。旧 LDO 板、外置充电板及分区异常的设备不能使用该固件。
3. 等待重启和自动回读，核对版本 `0.6.2`。重新扫描时，原胸带会显示为 `OCBT-T1`。

## 在线更新

OCBT 分别检查 App 和固件在 [GitHub Releases](https://github.com/L-X-J/OpenCoreBodyTemp/releases) 上的版本。自动检查只更新入口文字，不弹窗也不自动下载。普通检查共用 6 小时列表缓存。手动检查可刷新，遇到 GitHub 限流需稍候。离线仍可连接、读取实时数据与历史、导出 CSV 和核对本地包。

**Android App**　启动后在首页点「App 更新」或「有新版本」，无需蓝牙权限或连接胸带。核对当前版本、最新适用版本、大小和说明。可稍后提醒（24 小时）或忽略该构建号。打开更新页仍可手动查看。点「下载更新」，下载可取消或重试。验包通过后点「确认安装」，按系统提示授权并确认。重新打开后 App 会回读已安装版本号和证书。若旧包使用调试签名，先将数据导出到应用外，再按[迁移说明](../docs/android-signing.md)自行处理旧版。iOS 不显示此入口。

**设备固件**　Android 和 iOS 连接后读取设备报告的型号、版本和[升级兼容性](../apps/rider_core_temp/docs/BLE_PROTOCOL.md#升级兼容性)。符合条件的设备在连接稳定后自动检查。打开设备页「固件升级」，可点「检查固件更新」。查看当前与目标版本、设备型号、文件大小、说明和风险，再点「下载并核对固件」。下载可取消。长度、SHA-256 和 UFW 格式均通过后才进入核对页。此时仍在采集。点「开始升级」并确认后才移交蓝牙连接。单备份中断可能需要有线恢复，请先导出数据并断开码表。

**型号匹配**　App 1.6.4+13 起支持 `OCBT-T1-<版本>.ufw`。已使用 `OCBT-T1` 广播名的胸带请先更新 App，固件已是 0.6.2 的无需重刷。升级时按设备型号 `2A24` 匹配，旧型号按[迁移规则](#旧设备迁移)处理。只有设备没有这个特征时才按实际广播名完整匹配。其他型号不能使用 T1 固件。

**研发阶段的升级条件**　从 1.6.3+12 起，Android 和 iOS 的所有构建均允许 `RCT1:unverified` 或缺少 `2131` 的设备检查更新、选择本地包和打开系统文件。App 和普通固件均不会写入板型登记。请自行核对实物是否适用 OCBT-T1 固件，未登记的设备无法通过该特征确认日志分区已挂载。

已知旧板、登记模式、异常分区、未知兼容状态、错包、同版、降级和跨分区升级仍会被拦截。设备提供 `2131` 时，确认升级前会复读。读取失败请重新连接。

## 本地 OTA 升级

App 1.4.0 起支持在 Android 和 iOS 选择本地 `.ufw`。**Rider 使用单备份，升级中断可能需要有线恢复。** 请先准备同板型恢复镜像。OCBT-T1 固件只适用于装有 L2、C13 且启用 DC/DC 和片内充电的板。旧于 [0.5.0](../docs/build.md#flash-分区) 的固件直接升到 0.5.0、0.5.1 或任何更高版均须有线迁移。

1. 把来源可信且设备型号匹配的 `.ufw` 保存到手机。1.5.0 起，可在 Android 文件管理器或 iOS「文件」中选择「用 OCBT 打开」。未连接时，首页会保留文件名，点「×」可移除。连接支持升级的 Rider 后，App 自动进入核对页。已连接时直接进入该页。若正在导出日志，请先完成或取消导出。模拟设备和缺少 RCSP 服务的设备无法升级。
2. 若系统未列出 App，仍可在设备页点「固件升级」→「选择本地文件」。确认当前版本和文件名，点开升级包一栏核对设备标识、字节数及发布清单中的 SHA-256。App 检查扩展名、大小（192 字节至 2 MiB）和 `JLUFW` 文件尾，无法据此验证发布者签名或自动识别板型。请保留原文件名，如 `OCBT-T1-0.6.2.ufw`。新版 App 也接受历史文件名 `OCBT-T1-v004-<版本>.ufw` 和 `rider-core-temp-v004-<版本>.ufw`。早于 0.5.0 的同布局历史包仍可在人工核对后手动升级。不要选择 `.fw` 或 `.bin`。
3. 断开码表等其他连接，保持供电、手机靠近设备，点击「开始升级」和「确认升级」。App 会复核型号、版本、兼容状态和设备电量，读不到、低于 20% 或设备报告供电异常时停止。升级时采集暂停，请保持 App 在前台，勿断电或关闭蓝牙。
4. 单阶段进度达到 100% 时请继续保持供电，等待 SDK 完成。App 会自动重连原设备，核对型号并读取 `2A26`。保持设备供电，等待重启和自动回读。只有原设备回读版本与目标一致才显示「升级完成」。版本未变化、无法核实或与文件名提示不符时显示「固件版本待核对」。失败时请保持设备供电，重新连接核对版本。无法正常启动时使用同板型有线恢复镜像。

### 升级准备状态

升级页的胸带和百分比显示当前阶段进度。下方四个图标依次表示 E1 文件、E2 许可、传输和版本核对。沙漏表示正在处理，打勾表示该步通过，划线计时器表示应答超时，感叹号表示未完成。引导程序达到 100% 后，仍需等待固件传输、重启和版本核对。

点开「应答详情」可查看 **E1 文件信息**返回的偏移和长度，二者均为 0 也是有效应答。**E2 升级许可**显示设备是否允许升级，拒绝或指令失败时保留返回码。

「未见请求」表示 App 尚未观察到对应写入。「等待设备应答」表示已向蓝牙系统提交写入。「应答超时」表示到期仍未收到与该指令和序号匹配的应答，单凭此状态无法确定丢包位置。重连后保留本次结果，再次确认升级后重新记录。iOS 可分别显示首次连接和升级模式的检查，Android 显示交给 SDK 内部重连前的检查。

### iOS 升级中断

在线和本地升级使用同一套恢复流程。单备份设备先传输引导程序，再切换蓝牙连接传输固件。引导程序达到 100% 后要继续等待，直至 App 重连原设备并核对版本。

- **刚确认就超时**　若尚未传输，App 会尝试恢复原连接。设备标识、型号、版本和兼容状态复核通过后，原包留在核对页。确认重试前不会再次开始升级。
- **能扫描但没有实时数据**　若只发现完整的 `AE00` 升级服务，App 会提示设备处于升级模式。请接好电源，用原来的 iPhone 重新扫描并选中胸带。若提示「继续上次升级？」，请核对原设备、包名和摘要，再点「确认继续升级」。此时读不到电量，App 会重新匹配升级广播并认证，只能继续原包。
- **无法继续**　旧版 App 中断、系统清理缓存或记录不匹配时，可能找不到原包。保持供电，联系维护者核对[实机恢复记录](../docs/build.md#ota-实机记录)和同板型有线恢复方案。不要按广播名给未知设备刷包。

### 升级实现

`LocalFirmwareSource` 接收应用内选择器的文件。`FirmwareFiles` 通过 `com.icxl.rtemp/firmware` 交付系统打开的文件，两种入口统一由 `FirmwarePackage` 校验并冻结字节。Android 读取授权的 `content://`，兼容无扩展名的文档 ID 和通用二进制 MIME 类型，因此系统有时也会对其他二进制文件列出本 App。iOS 注册 `.ufw` 文档并协调读取文件提供方的 URL。待核对文件只在本次进程内保留。确认弹窗、选包及传输期间不会被外部打开的文件替换。`OnlineFirmwareSource` 将校验过的相同字节交给共享核对页。`FirmwarePolicy` 统一处理分区和降级拦截。Flutter 释放实时连接后，原生层按原设备标识连接。Android 由杰理 SDK 管理重连。iOS 使用 `cmdOTAData` 和代理回调，由 `RiderOta` 处理两个阶段的连接、认证与流控，按 SDK 指定的原 UUID 或广播中的原蓝牙地址匹配设备。正常升级经用户确认和复核后，iOS 在受保护的应用缓存保留最近一次的原设备标识、文件名、原始字节和 SHA-256。版本核对成功后清除记录。恢复时复算摘要，限定所选设备、单备份和强制升级状态，禁止另选文件。

[在线更新模块](lib/updates/) 中 `GitHubHttp` 负责受限网络请求和下载，`UpdateStore` 保存列表、清单缓存和提醒偏好，`GitHubReleases` 与 `release.dart` 负责清单校验及选版。`AppUpdates` 和 `FirmwareUpdates` 将安装状态与 BLE 连接会话分开。Android `com.icxl.rtemp/update` 只操作私有缓存中的固定安装包。发布契约、示例和信任边界见[发版说明](../docs/releases.md)。

- Android 依赖 [JL OTA 1.11.0 build 11015](https://github.com/Jieli-Tech/Android-JL_OTA/tree/4bf054e1ae6e549b617e266cea733576c80c55d5/libs)。AAR 和[许可证](android/app/libs/LICENSE-Jieli.txt)在 `android/app/libs/`。AAR 的 SHA-256 为 `6f8dec58c53c33dc9b1189d6aa1ecc4a0fe6a43ecf44bb4c79bbee723e0d2550`。
- iOS 由 `ios/JieliOta.podspec` 在构建时从 [iOS-JL_OTA v2.6.0](https://github.com/Jieli-Tech/iOS-JL_OTA/tree/v2.6.0/libs/Release2.6.0) 引入 JL_OTALib、JL_HashPair、JL_AdvParse 和 JLLogHelper。首次安装依赖需要联网。

## 设备日志导出

App **1.6.2+11** 同时读取旧版协议 01 和固件 **0.6.1** 起使用的协议 02，按快照提供的 LOG1 前缀长度切换槽宽。日志前 10 列保留原顺序，新增「日志版本」和 21 列诊断。LOG1 诊断列留空。旧版 App 遇到新版传输协议会提示不兼容。升级前请先导出需要保留的历史。

LOG2 增加 M601 序号、原始温度、驱动状态、接触温度、滤波与佩戴状态、新鲜度、各温度有效位、模型状态、连续观测秒数、恢复预热、中断原因、心率状态及实际参与、区间失败和 CRC 重试次数及最近错误阶段。原始有效且佩戴被拒绝时仍写出原始值。读数不可用时数值为空，按驱动状态查错。连续记录通常保留约 3 小时 49 分至 4 小时 04 分。

协议 02 按协商 MTU 和固件上限分页。MTU 247 每页最多 11 条 LOG2，MTU 23 分两次读取同一槽，各自验证槽号、片号和 CRC。协议细节见[设备循环日志](../apps/rider_core_temp/docs/BLE_PROTOCOL.md#设备循环日志)。实时曲线继续使用 `2111`，标准 HTS 的 `2A1C` 自固件 0.6.1 改用 Indicate。

从 1.5.0 起，设备日志和当前曲线 CSV 均改用中文表头，文件为带 BOM 的 UTF-8，列顺序、数值含义和空值规则不变。依赖英文列名的导入脚本请同步更新。两种导出都只分享一个 `text/csv` 附件，不附带说明文字。

App 1.3.0 起，在设备页下方选择「导出设备日志 CSV」。提示出现后，30 秒内短按并松开一次设备电源键，保持连接直至系统分享面板出现，选择保存文件。长按会关机。导出只读，覆盖之前可以重复下载。旧固件仍能导出当前曲线。取消、断连、日志被覆盖或校验失败时不输出残缺 CSV。

文件名为 `icxl_rtemp_history_日期_时间.csv`。文件名使用导出时间。设备没有可靠的日历时钟，采样时间按段还原。以下示例只列出前 10 列。

```csv
记录序号,连续段,段内时间（秒）,开机时间（秒）,皮温（℃）,核心温度（℃）,心率（次/分）,电量（%）,充电状态,按键
1,1,0,5,36.00,37.12,182,70,2,1
2,1,5,10,,,,100,1,0
```

「记录序号」是 Flash 槽号，时间标记占槽但不占 CSV 行。「连续段」是本次文件中的分段编号。「段内时间」从每段第一条记录算起。「开机时间」是推算的开机秒数，时间标记已覆盖时为空。缺失的温度和心率留空。充电状态码见[协议说明](../apps/rider_core_temp/docs/BLE_PROTOCOL.md#充电状态)。「按键」为 1 表示期间按过电源键，包含导出确认按键。文件保存在应用文档目录，分享前请核对接收对象。

## 当前曲线 CSV 格式

表头：

```text
采样时间（UTC）,传感器原始温度（℃）,滤波皮温（℃）,核心温度（℃）
```

- 采样时间为 UTC ISO-8601
- 温度列：保留两位小数；哨兵/`null` 为空字段
- 导出路径：应用文档目录，并通过 `share_plus` 拉起系统分享

## 模拟模式

首页已移除模拟设备卡片。开发时运行 `flutter run --dart-define=RIDER_DEMO=true` 可直接进入模拟设备页。

- 每 **200 ms** 用 `FrameParser.buildMockFrame` 生成帧（约 5 Hz）
- 体温在体核附近做正弦 + 轻微噪声
- 约 2% 概率注入 `0x7FFF` 缺口，用于验证曲线断点与 CSV 空值
- 不发起真实 BLE；电量等为演示值

## 按键

实时快照不含按键。电源键事件从设备历史日志还原。

## 工程结构（lib）

```text
lib/
  main.dart
  ble/
    uuids.dart
    frame_parser.dart
    history_reader.dart
    ble_controller.dart
    ble_service.dart          # 兼容 re-export
  models/
    temp_sample.dart
    history_sample.dart
    device_status.dart
  export/
    csv_exporter.dart
  ota/
    compatibility.dart
    firmware.dart
    firmware_import.dart
    ota_checks.dart
    ota_updater.dart
  updates/
    android_installer.dart
    app_updates.dart
    firmware_updates.dart
    github_http.dart
    github_releases.dart
    release.dart
    update_store.dart
  theme/
    app_theme.dart
  ui/
    app_update_page.dart
    device_battery.dart
    device_page.dart
    home_page.dart
    ota_package_details.dart
    ota_page.dart
    ota_progress.dart
    ota_recovery_dialog.dart
    scan_page.dart
    scan_signal.dart
    rider_header.dart
    temperature_dial.dart
    status_labels.dart
    status_panel.dart
    temp_chart.dart
```
