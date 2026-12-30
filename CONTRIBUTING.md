# 参与 OpenCoreBodyTemp

欢迎提交中文或英文反馈。先看[项目首页](README.md)和[硬件版本](hardware/pcb/)，确认PCB 版本、固件和 App 版本。维护者可在 [Actions](https://github.com/L-X-J/OpenCoreBodyTemp/actions) 对照同一提交的构建结果。

## 反馈问题

请附上预期与实际行为、最短复现步骤、PCB 底面丝印、固件版本（BLE `0x2A26`）、App 版本和手机系统。BLE 问题还需说明码表型号、是否双连接、心率来源和断连顺序。对硬件问题，请标出文件版本和位号。只保留复现所必需的脱敏片段，见[隐私与安全](SECURITY.md)。

## 选择修改位置

| 要改的内容 | 入口 | 建议验证 |
| --- | --- | --- |
| 传感器、估算、GATT、日志 | [固件](apps/rider_core_temp/) · [协议](apps/rider_core_temp/docs/BLE_PROTOCOL.md) | 主机测试、相应板型编译，注明实机覆盖 |
| Flutter、平台 BLE、OTA | [mobile](mobile/) · [设计规范](DESIGN.md) | 静态分析、相关测试、受影响平台编译 |
| PCB 或原理图 | [EDA 协作](hardware/README.md#eda-协作) · [原理图规范](hardware/SCHEMATIC_RULES.md) | 标注板号、原理图检查、网表差异、最终全板 DRC 与尚待实测项目 |
| 外壳与装配 | [结构资料](hardware/enclosure/) | 核对板号、单位、导出完整性和实物配合范围 |

从仓库根目录运行相关检查。主机需要 Python 3.10+ 和 C 编译器。具体环境见[构建指南](docs/build.md)。

```sh
python3 -B -m unittest discover -s tools -p 'test_rider_*.py' -v
./scripts/build-android.sh
./scripts/build-firmware.sh
./scripts/package-hardware.sh
```

## 提交变更

- 一个 PR 解决一个明确问题。创建 PR 时请核对目标仓库为 `L-X-J/OpenCoreBodyTemp`，并选择包含该功能的基线分支。
- 涉及固件源码、板级或固件构建配置的推送，按[版本规则](AGENT.md)提前递增 [RIDER_CORE_TEMP_FIRMWARE_VERSION](apps/rider_core_temp/include/rider_core_temp.h)，不得复用已烧录的版本。同步固件说明、调试文档和[算法记录](docs/algorithm.md)。
- 变更 BLE 帧、日志或 OTA 时，说明兼容范围、失败行为、恢复路径和设备端验证。App 与固件独立发版，不能用 App 版本代替设备版本。
- 说明实际运行的命令及结果。主机模拟、编译、离线打包、实机和装配证据分别列出。请勿提交本地路径、凭据、个人日志、IDE 缓存或新的构建产物。
