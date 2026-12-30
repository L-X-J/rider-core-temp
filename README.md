<div align="center">

# OpenCoreBodyTemp

**骑行胸带上的温度记录器，能同时连接码表和手机。**

[English](README-en.md) · [构建与下载](docs/build.md) · [固件](apps/rider_core_temp/) · [PCB](#pcb-v006-预览) · [3D 外壳](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3) · [OCBT App](mobile/) · [文档](docs/)

<img src="hardware/render/Rider-Compact-v0.0.3.png" width="70%" alt="Rider v0.0.3 紧凑外壳的胸带夹、USB-C 接口与贴肤铜片"> <img src="docs/images/temperature.png" width="22.6%" alt="App 1.6.2 设备页，显示温度表盘、心率和胸带电量">

<sub>左图为 v0.0.3 紧凑外壳正反面渲染。右图为 App 1.6.2 设备页，读数为模拟数据。</sub>

</div>

胸带用 GT-M601 探头采集贴肤温度，通过蓝牙低功耗（BLE）发送给手机和骑行码表。骑行时可以把手机留在家里。设备每 5 秒把温度、心率和电量写入循环日志，骑行结束后，在 OCBT 中选择「导出设备日志 CSV」，短按胸带电源键确认即可。

**皮温来自探头，核心温度来自实验模型。** 可信贴肤后即可查看皮温。码表持续转发心率时，模型在取得 10 个完整的有效心率分钟后才会发布首次估值。心率过期或佩戴失效时，核心温度留空。估值尚未经过人体参考验证，请勿用于医疗判断或热风险预警。

## 从这里开始

| 我想做什么 | 从哪里开始 |
| --- | --- |
| 没有胸带，先看看 App | 运行下方的[离线演示](#离线演示)，查看温度表盘和曲线 |
| 已有设备，连接或导出 | 搜索 `OCBT-T1`，查看 [App 操作说明](mobile/README.md) 和 [DURA 心率接入](apps/rider_core_temp/docs/BLE_PROTOCOL.md#dura-心率接入) |
| 自制一台 | 先看[PCB 预览](#pcb-v006-预览)，再选[结构资料](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3)，最后核对[固件配置](apps/rider_core_temp/README.md#v004-固件) |
| 开发固件或接入其他设备 | [固件源码](apps/rider_core_temp/) · [GATT 与数据帧](apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [算法与验证](docs/algorithm.md) · [调试串口](apps/rider_core_temp/DEBUG.md) |

## 离线演示

安装 Flutter 3.38.5，连接 Android 手机或启动模拟器后运行以下命令。演示模式使用模拟帧，无需胸带或 BLE 连接。

```sh
git clone --depth 1 --filter=blob:none --sparse https://github.com/L-X-J/OpenCoreBodyTemp.git
cd OpenCoreBodyTemp
git sparse-checkout set mobile
cd mobile
flutter pub get --enforce-lockfile
flutter run --dart-define=RIDER_DEMO=true
```

真机连接时直接运行 `flutter run`。App 支持 Android 10 及以上和 iOS 18 及以上。上面只检出 App，省去 SDK 和模型的下载。需要完整工程时在仓库根目录运行 `git sparse-checkout disable`。

## 在线更新

OCBT 的 Android 版首页有「App 更新」入口，可在未连接设备时检查安装包。Android 和 iOS 连接胸带后，可在设备页「固件升级」检查更新或选择本地 UFW。官方在线来源为 [GitHub Releases](https://github.com/L-X-J/OpenCoreBodyTemp/releases)，安装和升级均需用户确认。首次安装或旧测试签名迁移见[签名说明](docs/android-signing.md)。

**旧胸带迁移**　先安装 OCBT 1.6.5 或更高版本，再连接 `ICXL-RTemp` 导出记录。符合条件的设备可在 App 内直接升级，重启后广播 `OCBT-T1`。详见[旧设备迁移](mobile/README.md#旧设备迁移)。

**仍在用 1.6.0 的用户**　该版本只认旧仓库地址。新版 OCBT 发布后，Android 用户需从新仓库手动[下载安装一次](docs/android-signing.md#下载安装)，之后即可在 App 内更新。

**固件按设备型号选择。** 使用 `OCBT-T1-0.6.2.ufw` 这类新文件名时，请先更新至 OCBT 1.6.4 或更高版本。已经运行 0.6.2 的胸带无需重刷。研发阶段，从 OCBT 1.6.3 起，所有 App 包都允许未登记的设备检查更新和升级。跨越 0.5.0 日志分区边界仍需[有线迁移](docs/build.md#首次登记-v004)。单备份升级中断可能需要有线恢复，请先导出数据。详见[App 操作](mobile/README.md#在线更新)与[发布及验收流程](docs/releases.md)。

## 构建与下载

在 [GitHub Actions](https://github.com/L-X-J/OpenCoreBodyTemp/actions) 中选择 **Android release APK** 获取专用证书签名的安装包，选择 [Firmware release](https://github.com/L-X-J/OpenCoreBodyTemp/actions/workflows/firmware-release.yml) 获取 OCBT-T1 固件，选择 **OpenCoreBodyTemp** 获取开发构建。在目标提交对应的成功运行中下载 **Artifacts**。推送到 `master` 时，若同一产品的构建输入和版本一起变更，该产品通过校验后会[自动发布 GitHub Release](docs/releases.md)。手动补打只生成产物。工作流不会烧录设备。

| 产物 | 内容 | 从仓库根目录本地构建 |
| --- | --- | --- |
| `rider-core-temp-android-arm64-release` | 专用证书签名的 ARM64 APK，见[安装与验签](docs/android-signing.md) | 维护者运行 `./scripts/build-android.sh --release` |
| `rider-core-temp-android-arm64-test` | 调试签名的 ARM64 APK | `./scripts/build-android.sh` |
| `rider-core-temp-ios-unsigned` | 手动勾选 `build_ios`，生成无签名 App | [macOS 与 Xcode 构建](docs/build.md#ios) |
| `OCBT-T1-firmware` | AC6321A4 的 ELF、FW 和 UFW | Linux x86_64 [安装工具链](docs/build.md#固件)后运行 `./scripts/build-firmware.sh` |

本地产物在 `dist/`。初次安装、签名差异、校验、分区与有线恢复见[构建指南](docs/build.md)。只有 `.ufw` 用于 App 选包。单备份 OTA 仍待完整实机验证。

OCBT-T1 固件仅适用于实装 L2、C13 并启用 DC/DC 和片内充电的 v0.0.4 至 v0.0.6 板。旧 LDO 和外置充电板不能使用此固件。核对[板级配置](apps/rider_core_temp/README.md#v004-固件)后再升级。

## PCB v0.0.6 预览

![PCB v0.0.6 正反面与焊盘布局](hardware/pcb/v0.0.6/Rider-v0.0.6-Preview.png)

这是 v0.0.6 首件设计的制板预览。底面 R6 和电池焊孔的位置已调整，与上方 v0.0.3 外壳的配合仍待试装。下方公开归档中的制板文件适用于早期版本。

## 早期硬件与软件归档

下表是 [`rider-freeze-20261209`](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209) 的历史归档，供使用外置充电板的开发者查阅。

| 模块 | 文件与说明 |
| --- | --- |
| 固件 0.3.0 | [源码](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/apps/rider_core_temp) · [引脚表](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BOARD_PINOUT.md) · [ELF、FW、UFW 与构建记录](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/outputs/rider-core-temp-0.3.0/BUILD.md) |
| PCB v0.0.3-SL | [硬件版本与装配](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [设计文件归档](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/eda) |
| 外壳 v0.0.3 | [打印包 STL](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-v0.0.3-print.zip) · [整机 STEP](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.step) · [参数化源码](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.py) · [装配图集](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-CoreTemp-v0.0.3-装配图集.pdf) |
| Flutter App 1.1.0 | [Android 与 iOS 源码](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/flutter/icxl_rtemp_companion) · [操作说明](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/flutter/icxl_rtemp_companion/README.md) · [测试记录](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/outputs/rider-companion-1.1.0/BUILD.md) |
| 协议与算法 | [GATT 与数据帧](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [温度模型和验证边界](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/doc/ICXL-CoreTemp-Ride/单M601温度算法研究与验证.md) |

归档里也有 v0.0.2 的制造文件。制板前请按 PCB 版本核对 Gerber、物料和贴片坐标。打印前核实探头、天线与电池的装配空间。固件 0.3.0 已完成离线打包，尚未验证实机 OTA。

## 参与开发

[项目结构](docs/) · [贡献指南](CONTRIBUTING.md) · [问题模板](.github/ISSUE_TEMPLATE/bug_report.md) · [安全与隐私](SECURITY.md) · [SDK 与第三方依赖](docs/dependencies.md)

固件基于 [杰理 AC63 Bluetooth SDK](https://github.com/Jieli-Tech/fw-AC63_BT_SDK)。仓库沿用 [Apache-2.0](LICENSE)。SDK 预编译库、工具链、移动端依赖、厂商资料和模型的授权范围见[第三方说明](docs/dependencies.md)。
