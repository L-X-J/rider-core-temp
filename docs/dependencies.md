# SDK 与第三方依赖

[项目首页](../README.md) · [构建指南](build.md) · [仓库许可证](../LICENSE)

固件基于 [杰理 AC63 Bluetooth SDK](https://github.com/Jieli-Tech/fw-AC63_BT_SDK)，仓库保留原提交历史和 Apache-2.0 许可证。Rider 的产品代码、配套应用和制造资料与上游通用 SDK 一起维护。分发前请保留各组件的原始版权与许可说明，单独核对第三方二进制、资料和模型的使用条件。

## 依赖与来源

| 组件 | 来源与边界 |
| --- | --- |
| AC63 SDK | [公共组件](../apps/common/)、[BD19 平台](../cpu/bd19/)、[接口](../include_lib/)和[预编译库](../cpu/bd19/liba/)。Rider 的产品逻辑只在 [apps/rider_core_temp](../apps/rider_core_temp/) 内。平台库包含预编译目标代码。 |
| Linux 构建工具 | 由杰理提供的 [q32s 工具链](https://pkgman.jieliapp.com/s/linux-toolchain) 和[后处理工具](https://pkgman.jieliapp.com/s/linux-postbuild)。[安装脚本](../scripts/setup-jieli.sh) 使用带版本的 HTTPS 下载地址和固定摘要。镜像压缩使用 SDK 随附的 [lz4_packet](../cpu/bd19/tools/lz4_packet)。 |
| Android OTA | [Android-JL_OTA](https://github.com/Jieli-Tech/Android-JL_OTA/tree/4bf054e1ae6e549b617e266cea733576c80c55d5/libs) 1.11.0 build 11015。仓库包含 AAR 与[原许可](../mobile/android/app/libs/LICENSE-Jieli.txt)。更换依赖时同步复核[构建脚本](../scripts/build-android.sh)中的摘要。 |
| iOS OTA | [iOS-JL_OTA v2.6.0](https://github.com/Jieli-Tech/iOS-JL_OTA/tree/v2.6.0)，由 [JieliOta.podspec](../mobile/ios/JieliOta.podspec) 引入。 |
| Flutter 与 BLE | 版本见 [pubspec.lock](../mobile/pubspec.lock)。锁定的 [flutter_blue_plus 2.3.12](https://pub.dev/packages/flutter_blue_plus/versions/2.3.12) 使用独立许可，对营利组织和商业用途有额外条件。请核对对应版本包中的 `LICENSE` 和 `NOTICE.md`，另见[上游许可说明](https://pub.dev/packages/flutter_blue_plus/license)。 |
| 硬件与结构 | 早期制造文件与外壳见[版本归档](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/)。厂商手册、封装、器件 STEP、商标和电商资料保留各自来源与条款。未在此另行指定硬件许可。 |

## SDK 参考资料

- [杰理 AC63 开发文档](https://doc.zh-jieli.com/AC63/zh-cn/master/index.html) · [工具链与开发环境](https://doc.zh-jieli.com/Tools/zh-cn/dev_tools/dev_env/index.html) · [强制升级工具](https://doc.zh-jieli.com/Tools/zh-cn/dev_tools/forced_upgrade/index.html)
- [芯片手册](../doc/datasheet/AC632N/AC6321A/) · [开发板说明](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/doc/datasheet/AC632N/AC632N开发板/AC632_DevKitBoard_V2.0_板卡说明.md) · [SDK 架构](../doc/architure/) · [常见问题](../doc/FAQ/)
- HID、Mesh 和 SPP/LE 参考工程请查阅杰理 SDK。蓝牙协议栈资质和开发板资料不能用于声明 Rider 整机通过认证。
