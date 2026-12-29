# Android APK 构建与签名

[Android 源码](../mobile/) · [构建工作流](../.github/workflows/android-release.yml) · [历史运行](https://github.com/L-X-J/rider-core-temp/actions/workflows/android-release.yml)

App 支持 Android 10 及以上的 ARM64 手机，包名为 `com.icxl.icxl_rtemp_companion`。版本名和版本号取自 [pubspec.yaml](../mobile/pubspec.yaml)。发布更新时递增 `+` 后的版本号，并沿用同一张签名证书。

## 下载安装

登录 GitHub，在 **Actions → Android release APK** 选择 `master` 上签名任务成功的运行，核对提交后下载 **rider-core-temp-android-arm64-release**。解压包内包含可安装的 `*-release.apk` 和 `SHA256SUMS`。签名包保留 14 天。`android-unsigned-*` 是流程中间文件，不能直接安装。

**从旧测试包迁移时，先把需要的数据导出到应用外。** 旧调试签名和项目专用签名不同，无法直接覆盖安装。卸载会清除应用数据。后续同签名的新版本可正常更新。详见 [Android 应用签名](https://developer.android.com/studio/publish/app-signing)。

在解压目录中校验文件和证书。`apksigner` 来自 Android SDK Build Tools。

```sh
shasum -a 256 -c SHA256SUMS
apksigner verify --verbose --print-certs *-release.apk
```

本项目的正式签名应只有一位签名者。核对输出中的 `Signer #1 certificate SHA-256 digest` 与下方指纹。APK 的文件摘要会随构建变化。

```text
4c314a4fc876b0e8a92789d26a029e43c7d68e2f36e91e28cd08098bdce14302
```

## 本地构建

使用 [Flutter 3.38.5](../mobile/.fvmrc)、JDK 17、Android SDK Platform 36、Build Tools 36.0.0 和匹配的 NDK。设置 `ANDROID_HOME`，运行 `flutter doctor -v` 检查环境。从仓库根目录执行以下命令。

| 用途 | 命令 | 输出目录 |
| --- | --- | --- |
| 开发测试，使用本机调试证书 | `./scripts/build-android.sh` | `dist/android/` |
| 仅构建未签名 APK | `./scripts/build-android.sh --unsigned` | `dist/android-unsigned/` |
| 已配置签名的维护者在 macOS 打包 | `./scripts/build-android.sh --release` | `dist/android-release/` |

脚本按锁文件获取依赖，校验 [JL OTA 1.11.0 build 11015](https://github.com/Jieli-Tech/Android-JL_OTA/tree/4bf054e1ae6e549b617e266cea733576c80c55d5/libs) 的 AAR，执行静态分析、Flutter 测试及 ARM64 构建。随附[原许可](../mobile/android/app/libs/LICENSE-Jieli.txt)。`--offline` 只对 Pub 生效。直接调用 `flutter build apk --release` 仍使用调试证书，适合本机调试。

维护者的 PKCS#12 文件和小写证书指纹分别放在 `~/.android/rider-core-temp/release.p12` 与 `release.sha256`。目录权限为 `700`，文件为 `600`。密码放在 macOS 登录钥匙串中，服务为 `net.icxl.rider-core-temp.android-release`，账户为 `rider-core-temp`。只在审核过的代码上执行签名。请另行妥善保管加密备份，避免丢失密钥导致无法更新。

## GitHub Actions

在仓库 **Settings → Environments** 创建 `android-release`，部署规则仅允许 `master` 分支。使用 [Environment secrets](https://docs.github.com/en/actions/how-tos/write-workflows/choose-what-workflows-do/use-secrets) 保存敏感内容。普通变量只保存公开指纹。

| 类型 | 名称 | 内容 |
| --- | --- | --- |
| Secret | `ANDROID_KEYSTORE_BASE64` | 专用 PKCS#12 文件的单行 Base64，密钥别名为 `rider-core-temp` |
| Secret | `ANDROID_KEYSTORE_PASSWORD` | 密钥库和私钥共用的密码 |
| Variable | `ANDROID_SIGNING_CERT_SHA256` | 证书 SHA-256，64 位小写十六进制，无分隔符 |

向 `master` 同时推送 App 构建输入和版本变更时会[自动构建](releases.md#自动构建条件)。手动补打时，在 **Actions → Android release APK → Run workflow** 选择 `master`。变更检查、构建和测试都不接触签名材料。签名作业在新的 runner 上校验包名、版本、ABI 与对齐，使用 [apksigner](https://developer.android.com/tools/apksigner) 签名，再核对证书。缺少凭据或指纹不匹配会终止任务。工作流不会创建 GitHub Release。

请保护 `master` 的写入权限，审查工作流和签名脚本变更。Fork 进行独立分发时应使用自己的密钥并更新指纹说明。切勿提交签名文件、Base64 内容或密码。
