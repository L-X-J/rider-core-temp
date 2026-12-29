<div align="center">

# Rider CoreTemp

**夹在骑行胸带上的温度传感器，可同时连接码表和手机。**

[English](README-en.md) · [Android 测试包 1.1.0](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-companion-1.1.0/ICXL-RTemp-1.1.0-arm64-release.apk) · [固件](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/README.md) · [PCB](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [3D 外壳](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3) · [BLE 协议](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md)

<img src="hardware/render/Rider-Compact-v0.0.3.png" width="70%" alt="Rider v0.0.3 紧凑外壳的胸带夹、USB-C 接口与贴肤铜片"> <img src="docs/images/temperature.png" width="22.6%" alt="App 1.5.2 设备页，显示温度表盘、心率和胸带电量">

<sub>左图为 v0.0.3 紧凑外壳正反面渲染。右图为 App 1.5.2 设备页，读数和固件版本为模拟数据。目前可下载的测试包为 1.1.0。</sub>

</div>

Rider 用 GT-M601 探头测量贴肤温度，由 AC6321A4 通过低功耗蓝牙发送读数。骑行时可以在兼容的码表上查看温度，也可以用手机看实时曲线、检查传感器状态、导出 CSV。

**皮温是实测值，核心温度是实验估值。** 固件 0.3.0 需要稳定贴肤和持续转发的心率，冷启动时累计 10 个完整的有效心率分钟后才会显示核心温度。心率过期后估值会消失。模型仍待人体参考验证，请勿用于医疗判断或热风险预警。

## 先体验 App

- **没有硬件**　打开 [Android ARM64 测试包 1.1.0](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-companion-1.1.0/ICXL-RTemp-1.1.0-arm64-release.apk)，点击 **Download raw file** 下载。核对 [SHA-256](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-companion-1.1.0/SHA256SUMS) 后安装，在扫描页选择「体验模拟设备」。此包使用调试签名，适用于 Android 10 及以上。
- **已有胸带**　开启蓝牙并授权扫描，连接 `ICXL-RTemp`。需要心率时，按 [DURA 接入说明](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md#dura-心率接入)核对码表是否在转发心率。

## PCB v0.0.6 预览

![PCB v0.0.6 正反面与焊盘布局](hardware/pcb/v0.0.6/Rider-v0.0.6-Preview.png)

这是 v0.0.6 首件设计的制板预览。底面 R6 和电池焊孔的位置已调整，与上方 v0.0.3 外壳的配合仍待试装。下方公开归档中的制板文件适用于早期版本。

## 已公开的配套文件

下表的穿戴版资料固定在 [`rider-freeze-20261209`](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209)，对应 [`dev` 的公开版本](https://github.com/L-X-J/rider-core-temp/tree/dev)。默认分支 `master` 保留[早期开发板固件](apps/rider_core_temp/README.md)，接线和穿戴版有差异。

| 模块 | 文件与说明 |
| --- | --- |
| 固件 0.3.0 | [源码](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp) · [引脚表](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BOARD_PINOUT.md) · [ELF、FW、UFW 与构建记录](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-core-temp-0.3.0/BUILD.md) |
| PCB v0.0.3-SL | [硬件版本与装配](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [设计文件归档](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/eda) |
| 外壳 v0.0.3 | [打印包 STL](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-v0.0.3-print.zip) · [整机 STEP](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.step) · [参数化源码](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.py) · [装配图集](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-CoreTemp-v0.0.3-装配图集.pdf) |
| Flutter App 1.1.0 | [Android 与 iOS 源码](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/flutter/icxl_rtemp_companion) · [操作说明](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/flutter/icxl_rtemp_companion/README.md) · [测试记录](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-companion-1.1.0/BUILD.md) |
| 协议与算法 | [GATT 与数据帧](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [温度模型和验证边界](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/doc/ICXL-CoreTemp-Ride/单M601温度算法研究与验证.md) |

归档里也有 v0.0.2 的制造文件。制板前请按 PCB 版本核对 Gerber、物料和贴片坐标。打印前核实探头、天线与电池的装配空间。固件 0.3.0 已完成离线打包，尚未验证实机 OTA。

## 从源码运行

只体验 App 时可跳过 SDK 和大尺寸模型。安装 Flutter 3.38.5，连接 Android 手机或启动模拟器后执行以下命令。iOS 需要 macOS、Xcode 和 iOS 18 及以上的运行环境。

```sh
git clone --depth 1 --branch rider-freeze-20261209 --filter=blob:none --sparse https://github.com/L-X-J/rider-core-temp.git
cd rider-core-temp
git sparse-checkout set flutter/icxl_rtemp_companion
cd flutter/icxl_rtemp_companion
flutter pub get --enforce-lockfile
flutter run
```

要查看完整工程，回到仓库根目录执行 `git sparse-checkout disable`。固件需要杰理 q32s 工具链，构建目标为 `ac632n_rider_core_temp`。先读[板级构建说明](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/README.md#构建和验证)，确认目标板与下载器状态。

## 许可与来源

固件基于杰理 AC63 Bluetooth SDK，保留原始版权和[许可证](LICENSE)。预编译库、工具链、移动端依赖和厂商模型的使用条件请分别核对。
