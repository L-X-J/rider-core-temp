# OpenCoreBodyTemp 项目结构

[简体中文](../README.md) · [English](../README.en.md) · [构建与下载](build.md) · [贡献指南](../CONTRIBUTING.md)

从 [GT-M601 采样](../apps/rider_core_temp/modules/temp/)到 [App 导出 CSV](../mobile/lib/export/)，温度数据有两条路径。骑行中，固件通过 BLE 通知实时读数。手机不在附近时，设备仍会把每五秒的采样写入 Flash，骑行结束后可通过 App 读取历史。两份 CSV 的时钟来源和列定义见 [App 导出说明](../mobile/README.md#设备日志导出)。

## 按任务找文件

| 任务 | 实现 | 对照资料 |
| --- | --- | --- |
| 接传感器、调试电源和指示灯 | [板级驱动](../apps/rider_core_temp/board/bd19/) · [按键](../apps/rider_core_temp/modules/power/) | [引脚表](../apps/rider_core_temp/docs/BOARD_PINOUT.md) · [串口和灯态](../apps/rider_core_temp/DEBUG.md) |
| 理解温度、心率与预热 | [温度模块](../apps/rider_core_temp/modules/temp/) · [校准工具](../tools/rider_core_temp_calibrate.py) | [算法、数据和验证边界](algorithm.md) |
| 接入手机或码表 | [GATT 与编码](../apps/rider_core_temp/modules/bt/) · [Flutter 接收端](../mobile/lib/ble/) | [Rider 协议](../apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [CORE 兼容性笔记](ble-compatibility.md) |
| 读取历史和导出 | [循环日志](../apps/rider_core_temp/modules/log/) · [设备历史读取](../mobile/lib/ble/history_reader.dart) | [Flash 分区](build.md#flash-分区) · [导出步骤](../mobile/README.md#设备日志导出) |
| 修改 App 或升级流程 | [Flutter 界面](../mobile/lib/ui/) · [OTA](../mobile/lib/ota/) · [Android](../mobile/android/) · [iOS](../mobile/ios/) | [界面规范](../DESIGN.md) · [升级确认与恢复](../mobile/README.md#本地-ota-升级) |
| 制板和装配 | [PCB](../hardware/pcb/) · [外壳](../hardware/enclosure/) · [渲染与装配演示](../hardware/render/) | [硬件版本记录](../hardware/README.md) · [原理图规范](../hardware/SCHEMATIC_RULES.md) |
| 验证和打包 | [脚本](../scripts/) · [主机测试](../tools/) · [App 测试](../mobile/test/) | [GitHub Actions](../.github/workflows/build.yml) · [构建指南](build.md) |
| App 和固件发版 | [Android 构建](../.github/workflows/android-release.yml) · [固件构建](../.github/workflows/firmware-release.yml) · [自动发布](../.github/workflows/publish-release.yml) · [客户端](../mobile/lib/updates/) | [发版说明](releases.md) · [首次登记](build.md#首次登记-v004) |

## SDK 与构建目录

[固件](../apps/rider_core_temp/)保留在杰理 SDK 的应用目录中。板级 Makefile 通过相对路径引用 [共享组件](../apps/common/)、[BD19 平台库](../cpu/bd19/)和 [SDK 头文件](../include_lib/)，构建时需保留它们的相对位置。上游 SDK 参考手册在 [doc/](../doc/)，Rider 项目文档在 [docs/](./)。工具链下载地址、版权和组件来源见[第三方说明](dependencies.md)。

`dist/` 用于本地生成的当前构建。[outputs/](../outputs/) 保留历史交付记录，使用前请核对版本。下载与某次提交对应的文件，请在该次 [Actions 运行](https://github.com/L-X-J/OpenCoreBodyTemp/actions)中选择产物。
