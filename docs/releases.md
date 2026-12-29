# App 与固件发版

Android 和固件使用各自的工作流，均支持自动构建和手动补打。产物保留 14 天。构建不会自动创建标签或 [GitHub Release](https://github.com/L-X-J/rider-core-temp/releases)。

## 自动构建条件

每次推送或合并到 `master`，两条工作流先分别检查本次推送前后的完整差异。只有同一产品的构建输入和版本都发生变化，才运行该产品的打包任务。两端都满足时会分别构建。检查未通过时不会读取 Android 签名凭据。

| 产品 | 版本字段 | 同一次推送中还要有的改动 |
| --- | --- | --- |
| Android | [pubspec.yaml](../mobile/pubspec.yaml) 的 `version: X.Y.Z+N`，版本名或构建号变化均可 | Flutter 代码、Android 原生代码或配置、资源、依赖或 Flutter SDK 配置 |
| 固件 | [rider_core_temp.h](../apps/rider_core_temp/include/rider_core_temp.h) 的 `RIDER_CORE_TEMP_FIRMWARE_VERSION` | Rider、共用组件、BD19、SDK 的源码或板级配置，或者固件编译与打包输入 |

- 同一次推送可以包含多个提交。例如先改代码，再提交版本号，最后一起推送即可。分两次推送时，两次都不会自动打包。需要补打时，在对应工作流选择 **Run workflow → master → Run workflow**。
- 单改版本号、说明、测试或另一个产品的代码不会触发对应的打包。版本文件中的其他配置变化也可以算作构建输入，例如在同一头文件更新板级参数和固件版本。
- 只有检查任务成功的运行没有下载文件。请在 **Artifacts** 中确认下表的产物名称。具体判断见 [release-changes.py](../scripts/release-changes.py)。

## 选择构建产物

| 项目 | 固定入口 | 取用的 Artifact | 版本依据 |
| --- | --- | --- | --- |
| Android | [Android release APK](https://github.com/L-X-J/rider-core-temp/actions/workflows/android-release.yml) | `rider-core-temp-android-arm64-release` | [pubspec.yaml](../mobile/pubspec.yaml) 的版本名和 `+` 后的构建号 |
| 固件 | [Firmware release](https://github.com/L-X-J/rider-core-temp/actions/workflows/firmware-release.yml) | `rider-core-temp-firmware-v004` | [RIDER_CORE_TEMP_FIRMWARE_VERSION](../apps/rider_core_temp/include/rider_core_temp.h) 和板型 `v004` |

1. 记录成功运行的链接和完整提交 SHA。解压后验证 `SHA256SUMS`。只使用这次运行中已核对的文件，避免在发布阶段重新构建。
2. **Android** 核对包名、递增的 `versionCode` 和[项目签名证书](android-signing.md)。只分发 `*-release.apk`，排除调试包和 `android-unsigned-*`。
3. **固件** 核对[板型和分区](build.md#固件)。App 只读取原名的 `.ufw`，`.fw` 用于杰理工具，`.elf` 用于调试。保留其他文件和校验清单供维护者核查。离线打包与 App 文件校验均不能替代实机升级、重启和版本回读。
4. 确认发布对象、版本、说明和附件后再创建 Release。标签指向构建所用提交，上传已验证的独立附件和对应校验清单。上线后再下载一次，复核文件名、字节数和 SHA-256。已发版本如需更正，应另发新版本。
