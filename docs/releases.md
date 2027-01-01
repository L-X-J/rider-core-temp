# App 与固件发版

**推送或合并到 `master` 即可发版。** Android 和 OCBT-T1 固件分别判断是否需要构建，各自在构建和发布校验通过后自动创建标签和正式 [GitHub Release](https://github.com/L-X-J/OpenCoreBodyTemp/releases)，无需填写运行 ID、确认草稿或点击发布。手动补打只生成 Actions 产物。构建产物保留 14 天。iOS 走独立的 [TestFlight 流程](#ios-testflight)。

## 自动构建条件

每次推送或合并到 `master`，各工作流分别比较推送前后的完整差异。只有同一产品的构建输入和版本都发生变化，才运行该产品的打包任务。三个任务独立运行。检查未通过时不会读取 Android 签名凭据。

| 产品 | 版本字段 | 同一次推送中还要有的改动 |
| --- | --- | --- |
| Android | [pubspec.yaml](../mobile/pubspec.yaml) 的 `version: X.Y.Z+N`，版本名或构建号变化均可 | Flutter 代码、Android 原生代码或配置、资源、依赖或 Flutter SDK 配置 |
| iOS | 与 Android 共用 [pubspec.yaml](../mobile/pubspec.yaml) 的 `version: X.Y.Z+N` | Flutter 代码、iOS 原生代码或配置、资源、依赖或 Flutter SDK 配置 |
| 固件 | [rider_core_temp.h](../apps/rider_core_temp/include/rider_core_temp.h) 的 `RIDER_CORE_TEMP_FIRMWARE_VERSION` | Rider、共用组件、BD19、SDK 的源码或板级配置，或者固件编译与打包输入 |

- 同一次推送可以包含多个提交。例如先改代码，再提交版本号，最后一起推送即可。若先单独推送代码，再单独推送版本，两次都不会自动打包或发版。Android 和固件需要补打时，在对应工作流选择 **Run workflow → master → Run workflow**。
- 单改版本号、说明、测试或另一个产品的代码不会触发对应的打包。版本文件中的其他配置变化也可以算作构建输入，例如在同一头文件更新板级参数和固件版本。
- 如果只有变更检查成功而打包被跳过，工作流不会创建标签或 Release。具体判断见 [release-changes.py](../scripts/release-changes.py)。

## iOS TestFlight

1. 在同一次推送中修改 App 版本和相应构建输入。仅改 Android 原生代码并升版只构建 Android，仅改 iOS 原生代码并升版只构建 iOS。改共享 Flutter 代码并升版会触发两端。
2. [iOS TestFlight](../.github/workflows/ios-release.yml) 先以只读权限检查差异。通过后，独立作业用本次运行的仓库令牌创建 `ios-testflight-X.Y.Z-N` 标签，指向推送的完整 SHA。相同版本和提交重跑不会重复触发，同名标签指向其他提交会失败。此流程不创建 GitHub Release。
3. 在 App Store Connect 的 **Xcode Cloud** 核对标签、提交和归档结果，再到 **OCBT → TestFlight** 确认版本已处理完成。GitHub 任务成功仅表示标签就绪。内测包不自动邀请测试员或提交 App Store 审核。

**云端配置**　关联 `L-X-J/OpenCoreBodyTemp` 和已有 App `com.icxl.ocbt`，选择 `mobile/ios/Runner.xcworkspace` 与共享方案 `Runner`。工作流 `OCBT · iOS TestFlight` 只监听[以指定前缀开头的标签](https://developer.apple.com/documentation/xcode/configuring-start-conditions) `ios-testflight-`，关闭默认分支触发。仅有 Build 操作不会上传。按以下步骤在 Xcode 完成配置，无需手动启动构建。

1. 打开工作区，进入 **Report Navigator → Cloud**，右键工作流，选择 **Edit Workflow**。确认 **Tag Changes** 只匹配上述前缀。
2. 在 **Actions** 旁点 **+ → Archive**，选 iOS、`Runner` 和 **TestFlight (Internal Testing Only)**。保留归档，移除重复的普通 Build 操作。
3. 在 **Post-Actions** 旁点 **+ → TestFlight Internal Testing**，工件选 **Archive - iOS**，群组选 **OCBT CI Uploads** 并保存。[这项操作需要内部群组](https://developer.apple.com/documentation/xcode/distributing-your-xcode-cloud-builds-through-testflight)。为实现只上传，专用组保持零成员，关闭群组的自动分发。向组内添加成员可能会让他们收到后续构建。

如果 Xcode 提示 `Runner` 可能只存在于本机，先核对触发标签所指提交是否包含[共享方案](../mobile/ios/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme)和[工作区](../mobile/ios/Runner.xcworkspace/contents.xcworkspacedata)。保留 Xcode 生成的[云端关联文件](../mobile/ios/Runner.xcodeproj/xcshareddata/xcodecloud/manifest.json)，并确认 Runner 目标使用正确的开发团队和自动签名。

[克隆后脚本](../mobile/ios/ci_scripts/ci_post_clone.sh) 核对版本标签、提交、应用标识和 `master` 历史，再按 `.fvmrc`、`pubspec.lock`、`Podfile.lock` 准备 Flutter 与 CocoaPods。版本名取 `X.Y.Z`，`+N` 参与触发和标签命名。TestFlight 的实际构建号使用 [Xcode Cloud 自动递增编号](https://developer.apple.com/documentation/xcode/setting-the-next-build-number-for-xcode-cloud-builds)，同一版本首次接入时应高于已上传编号。

**重试与停用**　创建标签失败时先检查 Actions 日志。标签已创建但归档或上传失败时，修复环境问题后在 Xcode Cloud 重试原构建。需要改代码时随新版本推送。若需暂停上传，在 Xcode Cloud 停用该工作流。不要移动或复用已有标签。GitHub 开发工作流中的 `build_ios` 仍仅生成无签名检查包。

## 选择构建产物

| 项目 | 固定入口 | 取用的 Artifact | 版本依据 |
| --- | --- | --- | --- |
| Android | [Android release APK](https://github.com/L-X-J/OpenCoreBodyTemp/actions/workflows/android-release.yml) | `rider-core-temp-android-arm64-release` | [pubspec.yaml](../mobile/pubspec.yaml) 的版本名和 `+` 后的构建号 |
| 固件 | [Firmware release](https://github.com/L-X-J/OpenCoreBodyTemp/actions/workflows/firmware-release.yml) | `OCBT-T1-firmware` | [RIDER_CORE_TEMP_FIRMWARE_VERSION](../apps/rider_core_temp/include/rider_core_temp.h) 和型号 `OCBT-T1` |

1. 发布流程直接使用本次运行的最终产物。需要手动核对时，从对应运行的 **Artifacts** 下载上表中的文件，记录运行链接和完整提交 SHA。
2. **Android** 核对包名、递增的 `versionCode` 和[项目签名证书](android-signing.md)。只分发 `*-release.apk`，排除调试包和 `android-unsigned-*`。
3. **固件** 核对[型号、硬件和分区](build.md#固件)。App 只读取原名的 `.ufw`，`.fw` 用于杰理工具，`.elf` 用于调试。保留其他文件和校验清单供维护者核查。离线打包与 App 文件校验均不能替代实机升级、重启和版本回读。
4. 校验和需要从解压目录执行 `shasum -a 256 -c SHA256SUMS`（macOS）或 `sha256sum -c SHA256SUMS`（Linux）。保留本次实测的运行 ID、SHA 和附件摘要。

## 正式发布操作

1. 将构建输入与递增的版本放在同一次推送中。工作流不会等待人工确认，建议合入 `master` 前按[真机验收清单](#真机验收清单)检查对应产品。只修改发版工作流或文档不会补发历史版本。
2. 如需指定面向用户的说明，可在 `docs/release-notes/<标签>.md` 写入 1 至 4000 个字符的 UTF-8 纯文本。CI 从该次构建提交读取，缺少文件时自动使用提交标题，并把 `@` 替换为全角字符以免触发通知。若标题为空则使用产品标签。Release 和 `update.json` 共用同一份说明。
3. 推送后查看对应产品的 **Actions** 运行。Android 签名成功或固件打包成功后会调用[共用工作流](../.github/workflows/publish-release.yml)。它自动核对版本、创建标签、上传三个附件并核验草稿，通过后立即转为正式版。运行摘要会给出 Release 链接。
4. 在 [Releases](https://github.com/L-X-J/OpenCoreBodyTemp/releases) 复核标签指向的提交、说明和附件摘要。用兼容的旧版 App 检查，确认只出现该产品适用的版本。用户安装 APK 或执行设备 OTA 仍须在客户端确认。

| 构建版本 | 自动生成的标签 | 可选的版本说明 |
| --- | --- | --- |
| Android `1.6.5+14` | `android-1.6.5-14` | [Android 更新说明](release-notes/android-1.6.5-14.md) |
| OCBT-T1 `0.6.2` | `firmware-OCBT-T1-0.6.2` | [固件更新说明](release-notes/firmware-OCBT-T1-0.6.2.md) |

### 后续发布 Android

在 `mobile/pubspec.yaml` 把 `version` 提升至例如 `1.6.5+14`。构建号必须严格高于已有正式版，即使版本名变化也不能复用。让 App 代码与版本变化在同一次推送进入 `master`。工作流使用 `android-release` 专用证书签名，验签和发布检查通过后自动发布 `android-1.6.5-14`。首次升级到支持在线检查的客户端，需要从官方发布页下载正式 APK 并按系统提示安装。旧调试签名需[先导出数据再迁移](android-signing.md)。

### 后续发布固件

在 `RIDER_CORE_TEMP_FIRMWARE_VERSION` 提升稳定 SemVer，例如 `0.6.2`，同步模块、调试和算法记录。先核对 v004 板级配置、日志分区、旧版兼容性、单备份恢复和实际 `2A26`。让固件输入与版本变化在同一次推送进入 `master`，工作流校验后自动发布 `firmware-OCBT-T1-0.6.2`。跨越 0.5.0 分区边界须先[有线迁移](build.md#首次登记-v004)。仍广播旧名称的设备请按[旧设备迁移说明](../mobile/README.md#旧设备迁移)更新固件。同一型号的兼容硬件沿用原有升级路径。硬件不兼容时应启用新型号，独立定义构建产物、标签前缀、只读识别值、最低版本及分区策略，客户端显式支持后才可升级。

### 校验与故障处理

- 两个产品通过[可复用工作流](https://docs.github.com/en/actions/reference/workflows-and-actions/reusing-workflow-configurations)传递本次运行的最终 Artifact ID。下载时要求摘要匹配。跳过打包、构建或签名失败、PR、其他分支、Fork 和手动补打均不会发布。发布脚本复核仓库、事件、分支、调用工作流以及推送 SHA 对应的产品和版本。
- Android 的 `versionCode` 和 OCBT-T1 的稳定 SemVer 必须分别高于该产品在本次推送前的值和已有 Release 中的值。Android 只提高版本名仍可构建，但发布校验会失败。每个产品的写入任务串行执行。若新版本先发布，旧版本将被拒绝。
- [打包脚本](../scripts/release_bundle.py) 从构建 SHA 读取版本，校验原产物 `SHA256SUMS`。Android 用 `aapt`、`apksigner`、`zipalign` 核对包、证书、版本、ABI、最低 SDK、调试标志和对齐。公开 APK 名中的 `+` 改为 `-`，签名字节保持原样。固件检查同一构建的 ELF 版本、型号和内部板级标识、登记镜像标记、FW 和 UFW 摘要、UFW 长度与文件尾。只选普通镜像的 UFW。两个产品都不重新构建、不重新签名。
- 准备作业只读仓库。仅[写入作业](../scripts/publish_release.py)使用 `contents: write`、短期工作流令牌和按 ID 锁定的中间包。发布流程不使用 Android 签名环境。写入前重新校验清单与附件，拒绝同名 Release、重复或倒退的构建号及同型号旧版本。`firmware-v004-` 与 `firmware-OCBT-T1-` 共用版本历史，切换命名后也不能重复发布同一版本。仅创建指向构建 SHA 的新标签，不移动已有标签。上传后检查草稿说明、附件名和 GitHub 返回的摘要，再复核标签并公开。流程不设置仓库级 latest。参见 [GitHub Releases API](https://docs.github.com/en/rest/releases/releases) 与 [Release 附件 API](https://docs.github.com/en/rest/releases/assets)。
- 校验失败先看步骤日志。若已创建标签或草稿，保留现场并人工核对引用、附件和可见状态。发布请求超时时也先检查线上实际结果。不要直接重跑覆盖、移动或删除原标签。已发布版本需要修正时递增对应产品的版本，重新验收。

## update.json 完整示例

`schema` 为整数。每版公开一个负载、`update.json` 和 `SHA256SUMS`，最后一个文件包含负载与清单原始字节的 SHA-256。`asset.size` 为字节数。`commit` 为 40 位构建提交 SHA。版本、产品、文件名和摘要必须与 Release 一致。清单不接受自定义下载地址。客户端忽略未知格式版本。改变必需字段语义时提升 `schema`。Android 与历史 `firmware-v004-` 固件沿用版本 1。新固件清单使用版本 2，以 `model` 指定目标产品，省去内部板级字段 `board`。

Android 示例来自已有的项目签名构建 `1.5.2+8`，用于说明格式。正式发布时由 CI 读取本次构建的实际值。

```json
{
  "schema": 1,
  "product": "android",
  "platform": "android",
  "version": "1.5.2",
  "versionCode": 8,
  "packageName": "com.icxl.icxl_rtemp_companion",
  "abi": "arm64-v8a",
  "minSdk": 29,
  "certificateSha256": "4c314a4fc876b0e8a92789d26a029e43c7d68e2f36e91e28cd08098bdce14302",
  "commit": "b45dcd6ab79d57aad6e0b2ce880e50d4acb77b5c",
  "notes": "改善设备页的电池和充电状态显示。",
  "asset": {
    "name": "rider-core-temp-android-1.5.2-8-arm64-release.apk",
    "size": 18145236,
    "sha256": "a1e7801edb4baada58083d8c3c695b07d116e9cc1e30d5c02447d1dc8e6527c2"
  }
}
```

固件示例使用本地 `0.6.2` 包的文件名、长度与摘要。连续 40 个 `f` 代表示例提交。实际发布以该次构建的清单为准。`minimumVersion` 描述可升级的最低版本，客户端还要核对设备型号和可用的兼容状态。

```json
{
  "schema": 2,
  "product": "firmware",
  "model": "OCBT-T1",
  "version": "0.6.2",
  "minimumVersion": "0.5.0",
  "partition": "rlog64-v1",
  "method": "jl-rcsp-single-bank",
  "commit": "ffffffffffffffffffffffffffffffffffffffff",
  "notes": "固件名、蓝牙广播名和设备型号统一为 OCBT-T1。",
  "asset": {
    "name": "OCBT-T1-0.6.2.ufw",
    "size": 407744,
    "sha256": "7c76161fa822f96019b22a0ede8bf18090177bc71668af0a5e6c0644bf250788"
  }
}
```

## 客户端选版和信任边界

OCBT 固定访问 `L-X-J/OpenCoreBodyTemp`。仓库改名后，旧版列表缓存和 ETag 失效。APK 文件名沿用 `rider-core-temp-android-` 前缀。App 1.6.4 起识别 `firmware-OCBT-T1-<版本>`、清单中的 `model` 和 `OCBT-T1-<版本>.ufw`，三者须一致。历史 `firmware-v004-` 标签仍需版本 1 清单、`board` 为 `v004` 及原始 v004 包名。旧胸带从 App 1.6.5 起可按[迁移说明](../mobile/README.md#旧设备迁移)直接升级。

- [更新模块](../mobile/lib/updates/) 匿名读取[本仓库 Releases 列表](https://docs.github.com/en/rest/releases/releases#list-releases)，每页 100 条，按页码最多 50 页。列表未读完就中止选版。自动检查共用 6 小时缓存，手动检查用 ETag 重新验证，`304` 沿用缓存。网络请求和空闲读取超时 15 秒，`403`、`429` 参考 `Retry-After` 或重置时间暂停请求。网络故障不会阻塞 BLE、CSV 或本地选包。
- 忽略草稿、预发布、历史无关标签、无效清单和不匹配附件。Android 只选包名、架构、正式证书、系统版本匹配的稳定包，按实际安装的 `versionCode` 决定是否可更新。固件按严格 SemVer 比较，`0.10.0` 高于 `0.9.9`。研发期间 App 1.6.3 起所有构建均允许未登记或缺少 `2131` 的设备更新。拒绝同版、降级、低于最低版、跨分区、错包和设备报告的不兼容状态。设备型号、版本和可用的兼容状态由当前连接读取，离线包也受[兼容规则](../mobile/lib/ota/compatibility.dart)约束。
- 只从 `https://github.com/L-X-J/OpenCoreBodyTemp/releases/download/<tag>/<name>` 下载。逐跳检查 HTTPS、域名、端口和用户信息，最多 4 次跳转，仅允许 `release-assets.githubusercontent.com`、`objects.githubusercontent.com` 和 `github-releases.githubusercontent.com`。App 不携带 GitHub 令牌，不保存签名跳转链接。API 提供附件摘要时也会比对。APK 最大 150 MiB，UFW 为 192 字节至 2 MiB，清单上限 32 KiB。
- SHA-256 能发现下载损坏、截断或与清单不符。若发布权限被滥用，攻击者能同时替换文件和清单。Android 还要求项目签名与已安装证书一致。UFW 尾标、板型登记和 SDK 握手都不能独立证明发布者身份。当前固件信任 GitHub 仓库、审查过的工作流和有权向 `master` 合入代码的人员。应保护 `master`、发布标签和写权限，严格审查工作流改动。
- **固件清单签名评估**　建议后续使用独立保管的 Ed25519 发布密钥，对最终 `update.json` 原始 UTF-8 字节签名，附加 `update.json.sig`。App 内置可信公钥及密钥 ID，先验证签名，再使用已签的产品、型号、分区、版本、提交与负载摘要。需预置下一把公钥，制定吊销与最低接受版本策略，启用新格式后拒绝缺签和降回无签格式。设备直接阻止非授权固件还需引导程序支持。这一版未实施独立签名，也未增加签名 Secrets。

## 本地验证

在仓库根目录执行 `python3 -B scripts/test_release.py -v`。测试替换全部 GitHub 写入，覆盖自动触发来源、更新说明、首次发版递增、重复版本、错误型号、错误板级配置、登记镜像、上传摘要不匹配、标签移动和成功路径。`actionlint .github/workflows/*.yml` 检查工作流语法。使用 `./scripts/build-android.sh --offline` 和[固件离线打包](build.md#固件)验证实际构建。已有正式产物可解压后按以下形式在本机生成待检查的三个文件。请指定存在的构建 SHA、原始解压目录和未使用的输出目录。

```sh
python3 -B scripts/release_bundle.py android "$BUILD_SHA" "$INPUT" "$OUTPUT"
(cd "$OUTPUT" && shasum -a 256 -c SHA256SUMS)
```

固件改用 `firmware` 并填写对应的构建 SHA。追加 `--before "$BEFORE_SHA"` 可复现 CI 对推送前后版本的递增检查。此命令只在本地打包。上述示例均不表示已公开 Release 或已通过真机验收。

## 真机验收清单

- [ ] 在 Android 10 和较新的 ARM64 手机上，从同签名低版本验证授权拒绝、取消、重试、系统确认、进程重启和版本回读。检查数据保留，旧调试签名只提示导出迁移。验证稍后提醒和忽略只作用于目标版本。
- [ ] 在 Android 与 iOS 各验证 `ICXL-RTemp` 可迁移到 `OCBT-T1`。验证已登记、未登记及缺少 `2131` 的 OCBT-T1 均可检查兼容更新，其他型号不可安装 T1 固件，旧板、登记模式、异常分区及未知状态仍被拦截。核对实物、串口版本、`2A24`、`2A26`、`2131`，验证断电重启与普通镜像更新后仍能正确识别。旧版跨 `0.5.0` 边界必须提示有线迁移。
- [ ] 验证低于 20%、读不到电量、供电异常、导出中、设备更换和下载校验失败时禁止升级。断网仍可连接、采集、查历史、导出两种 CSV、选择和系统打开兼容的本地 UFW。
- [ ] 在可有线恢复的测试板上核对单备份警告、确认前无 `AE02` 订阅、确认后停止采集、认证、传输、重启与重连。关注曾发生的 `0xE1` 超时和 RCSP 栈空间。相同设备回读目标版本才显示成功。断连、中断或回读不符不能误报，按同板型恢复预案处理。
- [ ] 自动发布后复核真实附件链接、跳转、摘要及两个产品独立选版。记录实际运行 ID、SHA、系统和板型，报告中隐去设备标识。
