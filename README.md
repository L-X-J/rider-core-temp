<div align="center">

# Rider CoreTemp

**夹在骑行胸带上的温度传感器，可同时连接码表和手机。**

[English](README-en.md) · [Android 1.5.2](docs/android-signing.md) · [固件 0.5.1](apps/rider_core_temp/) · [PCB](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [3D 外壳](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3) · [BLE 协议](apps/rider_core_temp/docs/BLE_PROTOCOL.md)

<img src="hardware/render/Rider-Compact-v0.0.3.png" width="70%" alt="Rider v0.0.3 紧凑外壳的胸带夹、USB-C 接口与贴肤铜片"> <img src="docs/images/temperature.png" width="22.6%" alt="App 1.5.2 设备页，显示温度表盘、心率和胸带电量">

<sub>左图为 v0.0.3 紧凑外壳正反面渲染。右图为 App 1.5.2 设备页，读数和固件版本为模拟数据。</sub>

</div>

Rider 用 GT-M601 探头测量贴肤温度，由 AC6321A4 通过低功耗蓝牙发送读数。骑行时可以在兼容的码表上查看温度，也可以用手机看实时曲线、检查传感器状态、导出 CSV。

**皮温是实测值，核心温度是实验估值。** 固件 0.5.1 需要稳定贴肤和持续转发的心率，冷启动时累计 10 个完整的有效心率分钟后才会显示核心温度。心率过期后估值会消失。模型仍待人体参考验证，请勿用于医疗判断或热风险预警。

## 先体验 App

- **安装 Android 1.5.2**　登录 GitHub，打开 [Android release APK](https://github.com/L-X-J/rider-core-temp/actions/workflows/android-release.yml)，选择 `master` 最近一次签名成功的运行，在 **Artifacts** 下载 `rider-core-temp-android-arm64-release`。支持 Android 10 及以上的 ARM64 手机。解压后按[签名说明](docs/android-signing.md)核对证书。旧测试包用户请先导出数据，卸载后再安装。
- **没有硬件**　用 [App 源码](mobile/)运行下方的离线演示，查看模拟数据和曲线。
- **已有胸带**　开启蓝牙并授权扫描，连接 `ICXL-RTemp`。需要心率时，按 [DURA 接入说明](apps/rider_core_temp/docs/BLE_PROTOCOL.md#dura-心率接入)核对码表是否在转发心率。

## 固件 0.5.1 · v004

登录 GitHub，在 [Firmware release](https://github.com/L-X-J/rider-core-temp/actions/workflows/firmware-release.yml) 选择 `master` 上打包成功的运行，下载 **rider-core-temp-firmware-v004**。解压后按[构建与下载说明](docs/build.md#github-actions)核对 SHA-256。包内提供调试用 `.elf`、杰理工具使用的 `.fw` 和 App 读取的 `.ufw`。

**仅适用于装有 L2、C13 的 AC6321A4 DC/DC 片内充电板。** 旧 LDO 板和外置充电板（包括 v0.0.3-SL）不能使用。首次从 0.5.0 之前的版本迁移涉及[分区变化](docs/build.md#flash-分区)，建议有线烧录。完整 OTA 链路仍待实机验证。

[固件源码](apps/rider_core_temp/) · [引脚对照](apps/rider_core_temp/docs/BOARD_PINOUT.md) · [BLE 协议](apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [串口调试](apps/rider_core_temp/DEBUG.md) · [算法记录](docs/algorithm.md)

## PCB v0.0.6 预览

![PCB v0.0.6 正反面与焊盘布局](hardware/pcb/v0.0.6/Rider-v0.0.6-Preview.png)

这是 v0.0.6 首件设计的制板预览。底面 R6 和电池焊孔的位置已调整，与上方 v0.0.3 外壳的配合仍待试装。下方公开归档中的制板文件适用于早期版本。

## 早期硬件与软件归档

下表是 [`rider-freeze-20261209`](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209) 的历史归档，供使用外置充电板的开发者查阅。

| 模块 | 文件与说明 |
| --- | --- |
| 固件 0.3.0 | [源码](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp) · [引脚表](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BOARD_PINOUT.md) · [ELF、FW、UFW 与构建记录](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-core-temp-0.3.0/BUILD.md) |
| PCB v0.0.3-SL | [硬件版本与装配](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [设计文件归档](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/eda) |
| 外壳 v0.0.3 | [打印包 STL](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-v0.0.3-print.zip) · [整机 STEP](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.step) · [参数化源码](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.py) · [装配图集](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-CoreTemp-v0.0.3-装配图集.pdf) |
| Flutter App 1.1.0 | [Android 与 iOS 源码](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/flutter/icxl_rtemp_companion) · [操作说明](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/flutter/icxl_rtemp_companion/README.md) · [测试记录](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-companion-1.1.0/BUILD.md) |
| 协议与算法 | [GATT 与数据帧](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [温度模型和验证边界](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/doc/ICXL-CoreTemp-Ride/单M601温度算法研究与验证.md) |

归档里也有 v0.0.2 的制造文件。制板前请按 PCB 版本核对 Gerber、物料和贴片坐标。打印前核实探头、天线与电池的装配空间。固件 0.3.0 已完成离线打包，尚未验证实机 OTA。

## 从源码运行

向 `master` 推送时，App 和固件分别检查代码和版本。两者在同一次推送中都有变化时，对应工作流自动打包。也可手动重建。详见[自动构建条件](docs/releases.md#自动构建条件)。

在 Android 上体验 1.5.2 可只检出 [App 源码](mobile/)和构建脚本。安装 Flutter 3.38.5、JDK 17 和 Android SDK 36，连接 Android 手机或启动模拟器后执行以下命令。连接真实设备时去掉 `--dart-define=RIDER_DEMO=true`。

```sh
git clone --depth 1 --filter=blob:none --sparse https://github.com/L-X-J/rider-core-temp.git
cd rider-core-temp
git sparse-checkout set mobile scripts
cd mobile
flutter pub get --enforce-lockfile
flutter run --dart-define=RIDER_DEMO=true
```

在仓库根目录运行 `git sparse-checkout disable` 即可获取完整工程。构建片内充电板固件请使用 [v004 构建脚本](docs/build.md#linux-x86_64)。SDK 默认目标用于旧板。

## 许可与来源

固件基于杰理 AC63 Bluetooth SDK，保留原始版权和[许可证](LICENSE)。预编译库、工具链、移动端依赖和厂商模型的使用条件请分别核对。
