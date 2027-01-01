# 构建与下载

[首页](../README.md) · [GitHub Actions](https://github.com/L-X-J/OpenCoreBodyTemp/actions) · [工作流源码](../.github/workflows/build.yml) · [硬件选版](../hardware/pcb/)

固件版本取自 [RIDER_CORE_TEMP_FIRMWARE_VERSION](../apps/rider_core_temp/include/rider_core_temp.h)，App 版本取自 [pubspec.yaml](../mobile/pubspec.yaml)。板号、固件版本和 App 版本分别维护。

以下命令从完整仓库的根目录执行。如果按首页的演示步骤只检出了 App，在仓库根目录运行 `git sparse-checkout disable` 即可补齐文件。首次获取完整工程可直接运行以下命令。

```sh
git clone --depth 1 https://github.com/L-X-J/OpenCoreBodyTemp.git
cd OpenCoreBodyTemp
```

## 下载构建产物

用户从 [GitHub Releases](https://github.com/L-X-J/OpenCoreBodyTemp/releases) 下载 Android APK 或固件。iOS 内测包通过 [TestFlight](releases.md#ios-testflight) 提供。推送到 `master` 时，同一产品的构建输入和版本一起变更并通过校验，就会[自动发布该产品](releases.md)。普通开发构建只用于测试。

安装带项目专用签名的 Android APK 时，请按[下载安装与证书核验](android-signing.md)选择 **Android release APK**。以下步骤适用于 **OpenCoreBodyTemp** 开发构建。

1. 登录 GitHub，打开 **Actions → OpenCoreBodyTemp**，核对分支、提交和运行结果。优先选择维护者确认的提交，避免给设备安装来源不明的 PR 构建。
2. 在该次运行页底部的 **Artifacts** 下载所需文件。开发分支推送、拉取请求和手动运行均会执行主机测试、Android、固件和硬件任务。推送到 `master` 时，Android 和固件由独立工作流按版本判断是否打包，开发构建跳过这两项。手动运行时可勾选 `build_ios` 额外构建未签名的 iOS App。
3. 解压后进入含 `SHA256SUMS` 的目录运行 `shasum -a 256 -c SHA256SUMS`，Linux 也可以用 `sha256sum -c SHA256SUMS`。清单用于检查文件完整性，仍需核实构建来源。

构建产物保留 14 天。**OpenCoreBodyTemp** 开发工作流使用只读仓库权限，不需要发布密钥，不写 Release 或操作用户设备。Fork 需要在自己的仓库启用 Actions。手动运行入口要求默认分支已包含该工作流。

## Android

使用 Flutter 3.38.5、JDK 17、Android SDK Platform 36 和能安装匹配 NDK 的 Android SDK。Gradle 版本由 [Wrapper 配置](../mobile/android/gradle/wrapper/gradle-wrapper.properties) 指定。Flutter 版本由 [mobile/.fvmrc](../mobile/.fvmrc) 固定。先用 `flutter doctor -v` 确认 Android 工具链可用。

```sh
./scripts/build-android.sh
```

脚本校验杰理 OTA AAR，按锁文件安装依赖，运行 Flutter 静态分析和测试，构建 Release 模式的 ARM64 APK，再检查 ZIP 和 ABI。已缓存 Dart 包时可用 `./scripts/build-android.sh --offline`，该选项只作用于 Pub，Gradle 和 Flutter 引擎仍需已有缓存或联网下载。

默认输出到 `dist/android/` 的测试 APK 使用[调试签名](../mobile/android/app/build.gradle.kts)，不同机器或 Actions 运行的签名可能不同。维护者可在配置好的 Mac 上执行 `./scripts/build-android.sh --release`。向 `master` 同时推送 App 代码和版本变更，或手动运行 [Android release APK](../.github/workflows/android-release.yml) 生成固定签名包。首次从调试签名迁移前请先导出数据，卸载会清除应用数据。详见[安装与签名说明](android-signing.md)。

App 1.6.0 起，合并后的 Release Manifest 应包含 `INTERNET`、`REQUEST_INSTALL_PACKAGES`，禁用明文流量，安装回调接收器不可导出，不申请通用存储权限。可用 Build Tools 36.0.0 的 `aapt dump permissions <apk>`、`aapt dump xmltree <apk> AndroidManifest.xml` 和 `aapt dump badging <apk>` 检查最终文件，再按[签名说明](android-signing.md)核对证书。调试签名不能覆盖正式签名。

开发和 BLE 使用步骤见 [App 指南](../mobile/README.md)。不连接设备也可以在 `mobile/` 中运行 `flutter run --dart-define=RIDER_DEMO=true`。

## iOS

完成云端配置后，签名内测包由 [iOS TestFlight](../.github/workflows/ios-release.yml) 和 Xcode Cloud 协作构建。触发规则、归档配置和失败重试见 [iOS TestFlight 发版说明](releases.md#ios-testflight)。

本地检查需要 macOS、Xcode、CocoaPods 和相同的 Flutter 版本。首次构建会下载[原生 OTA 依赖](../mobile/ios/JieliOta.podspec)。

```sh
cd mobile
flutter pub get --enforce-lockfile
flutter build ios --release --no-codesign --no-pub
```

输出 `build/ios/iphoneos/Runner.app`。手动工作流中的 `rider-core-temp-ios-unsigned` 将其压缩为 `Runner.app.zip`。该包用于检查编译结果，无法直接安装。真机调试需用自己的签名团队配置 `ios/Runner.xcworkspace`。

## 固件

**先核实目标板。** 下方脚本只生成 OCBT-T1 固件，内部采用 `RIDER_PROFILE=v004`，适用于实装 L2、C13 的 AC6321A4 DC/DC 片内充电板。旧 LDO 板、外置充电板或缺少 DC/DC 器件的早期板禁止使用。默认的 `make ac632n_rider_core_temp` 和根目录 `build.sh` 走旧板流程。

### GitHub Actions

1. 登录 GitHub，打开 [Firmware release](https://github.com/L-X-J/OpenCoreBodyTemp/actions/workflows/firmware-release.yml)。向 `master` 同时推送固件构建输入和版本变更时会[自动构建](releases.md#自动构建条件)。需要手动补打时选择 **Run workflow → master → Run workflow**。
2. 选择打包成功的运行，核对分支、提交和版本，在 **Artifacts** 下载 `OCBT-T1-firmware`。压缩包保留 14 天。解压后在该目录运行 `shasum -a 256 -c SHA256SUMS`，Linux 也可使用 `sha256sum -c SHA256SUMS`。三个文件都应显示 `OK`。
3. App 升级只选择与型号匹配的 `.ufw`，保留原文件名。`OCBT-T1-0.6.2.ufw` 这类文件名需要 App 1.6.4 或更高版本。首次从 0.5.0 之前的分区迁移请先阅读[分区说明](#flash-分区)和[OTA 实机记录](#ota-实机记录)。

[工作流](../.github/workflows/firmware-release.yml)先运行主机测试，校验杰理工具链后再交叉编译、离线打包。版本取自 [RIDER_CORE_TEMP_FIRMWARE_VERSION](../apps/rider_core_temp/include/rider_core_temp.h)，同时检查 ELF 内的版本、日志分区配置、RCSP 升级空间和 UFW 文件尾。固件构建作业只读仓库，无需 Android 签名凭据，不烧录设备。由 `master` 推送触发的构建成功后，独立的[发布任务](releases.md#正式发布操作)校验并公开普通 UFW、更新清单和摘要。手动补打只生成产物。

### Linux x86_64

使用无 USB 设备直通的独立 Linux 构建环境。以下依赖适用于 Ubuntu。请在路径不含空格的目录构建。

```sh
sudo apt-get update
sudo apt-get install -y build-essential python3 curl ca-certificates xz-utils \
  libsm6 libice6 libxkbcommon0 libfontconfig1 libfreetype6 libgl1 \
  libgbm1 libdrm2 libegl1 libxrender1 libx11-xcb1 libxcb-randr0 libxext6

# 首次安装，下载到当前用户的缓存目录，校验 SHA-256 后解包
./scripts/setup-jieli.sh

# 后续构建只需这一条
./scripts/build-firmware.sh
```

默认安装到 `~/.cache/rider-core-temp/jieli`。已有兼容工具链时可直接设置 `JIELI_ROOT`，其下需要 `q32s/bin`、`common` 和 `post-build`。安装脚本不会覆盖已有目录。升级工具时请选新目录并核对[工具来源和校验值](../scripts/setup-jieli.sh)。CI 不依赖开发者机器的 `/opt/utils`、Windows、USB 下载器或自托管 runner。

### macOS 与 CLion

在名为 `jieli` 的 OrbStack x86_64 Ubuntu 虚拟机中先装上面的系统依赖，然后从仓库根目录运行以下命令。

```sh
orb -m jieli bash scripts/setup-jieli.sh
orb -m jieli bash scripts/build-firmware.sh
```

CLion 打开仓库根目录，选择 [clion-ac632n-index](../CMakePresets.json)。`ac632n_rider_core_temp_indexing` 用于代码导航。可将 `JL_EXTERNAL_INCLUDE_DIR` 指向可访问的 q32s 头文件目录。固件编译和链接由[板级 Makefile](../apps/rider_core_temp/board/bd19/Makefile)完成，宿主机 Clang 只运行主机测试。需要单独编译 ELF 或对照旧板时见[固件说明](../apps/rider_core_temp/README.md#v004-固件)。

### 取用文件

[构建脚本](../scripts/build-firmware.sh) 从空临时目录编译，按同一组板级参数预处理下载配置，提取镜像并离线打包。仅接受明确的离线打包结果，检查 RCSP 空间和 UFW 文件尾。若报告设备直通，请换到无 USB 外设的虚拟机。

| `dist/firmware/` 下的文件 | 用途 |
| --- | --- |
| `OCBT-T1-<版本>.elf` | 带符号的 q32s 程序，供分析与调试 |
| `OCBT-T1-<版本>.fw` | 杰理工具使用的固件包，首次迁移前确认同板型有线恢复流程 |
| `OCBT-T1-<版本>.ufw` | 手机 App 选择的本地 OTA 包，保留文件名以便重启后对照设备版本 |
| `SHA256SUMS` | 本次构建的文件摘要 |

### DURA 实验构建

仅供本地、已核实硬件的互操作测试。使用上文的无 USB 直通 x86_64 环境，并指定独立的输出目录。例如在已有工具链的 Mac 上运行以下命令。

```sh
orb -m jieli env JIELI_ROOT=/opt/jieli RIDER_DIST="$PWD/dist/local-ocbt-test" bash scripts/build-firmware.sh --dura-experiment
```

仅该选项设置 `RIDER_DURA_EXPERIMENT=1`。与登记模式互斥，在 GitHub Actions 中拒绝。产物单独保存在 `$RIDER_DIST/dura-experiment/`，目录存在时拒绝覆盖。保留 UFW 的型号版本文件名和本次离线打包的 USB 输入。实验标识见启动日志和[同步诊断](../apps/rider_core_temp/DEBUG.md#无串口链路诊断)。仅限隔离测试，勿上传至发布目录。任何已刷入版本都不得再用于不同内容的镜像。去掉参数即可恢复普通 2101 策略，重新发包前先分配新版本。

### Flash 分区

0.5.0 引入 64 KiB 循环日志。下表记录 512 KiB 板上这一版的离线打包结果，区间左闭右开。后续版本以对应构建日志为准。

| 区域 | 起止地址 | 容量 |
| --- | --- | --- |
| 固件 | `0x00000–0x2c000` | 176 KiB |
| VM | `0x2c000–0x6d000` | 260 KiB |
| EXIF | `0x6d000–0x6e000` | 4 KiB |
| RLOG | `0x6e000–0x7e000` | 64 KiB |
| BTIF | `0x7e000–0x7f000` | 4 KiB |
| 末尾预留 | `0x7f000–0x80000` | 4 KiB |

### 首次登记 v004

研发阶段，OCBT 1.6.3 起所有 App 包均允许未登记设备更新固件。以下流程用于需要写入或校验登记记录的设备。实物核对、旧分区迁移和同板型有线恢复要求不变。

固件 0.6.0 首次引入[只读升级兼容性特征](../apps/rider_core_temp/docs/BLE_PROTOCOL.md#升级兼容性)。现有 0.5.0 和 0.5.1 虽有 64 KiB 日志分区，仍缺少可信板型记录。旧于 0.5.0 的设备跳到任何 0.5.0 或更高版本都跨越分区边界，必须先有线迁移。**任何旧板、板型不明或没有通过硬件验收的板都不得写入 v004 镜像。**

1. 由维护者逐台核对 AC6321A4、PCB 实物、L2、C13、DC/DC 和片内充电配置，遵守[供电与充电验收要求](../hardware/README.md#v004-片内充电与-usb-烧录)。先导出可读取的记录，留存对应板型的有线恢复镜像，确认版本和分区。旧布局的 VM、BTIF 和日志可能无法保留。
2. 在无 USB 直通的 Linux x86_64 环境，用同一份源码分别执行 `./scripts/build-firmware.sh` 和 `./scripts/build-firmware.sh --provision-v004`。后者仅在本地生成 `dist/factory-v004/*-FACTORY-ONLY.fw` 与摘要。两个命令都只离线打包。登记镜像没有可分发的 UFW，不得进入 Release 或交付用户。
3. 获准后在已核验的板上通过有线工具使用登记专用 FW。该镜像在启动时尝试写入用户 VM 项 49，内容为 `RCT`、格式字节 `1`、`v004` 及本机 BTIF 的 6 字节基地址。核对 `2131` 返回 `RCT1:factory`。若未登记、读取异常或存在不匹配记录，停止并排查，勿把其他板的 VM 复制过去。
4. 保留新布局的 VM 和 BTIF，通过有线工具换回普通 FW，禁止全擦。核对 `VM_OPT=1`、`BTIF_OPT=1` 和打包日志中 RLOG 的 `[0x6e000, 0x7e000)`。断电重启后回读 `2A26`、`2131`，版本正确且返回 `RCT1:v004:rlog64-v1` 才能确认登记成功。重置 VM 或改变基地址会使原登记失效。固件报告日志分区异常时 App 会阻止升级。普通镜像和 App 均无登记写入口。

上述工序需要台架验证与实际断电回读。设备没有直接检测 L2、C13 的信号，登记记录不能代替实物检查。保留同板型有线恢复能力，任何登记、分区或升级结果无法核实时停止分发。

### OTA 实机记录

从早于 0.5.0 的版本升级至 0.5.0 或之后的版本需要在测试板上先验证有线迁移，保留同板型恢复镜像。设备使用单备份 OTA。旧版 0.3.1-rc.1 用杰理 Android 工具升级到 0.4.0 时，两次均在 `0xE1` 查询文件偏移处超时（`0x3007`），未开始传输。

OCBT iOS 1.6.5 使用 [OCBT-T1 0.6.2 正式包](https://github.com/L-X-J/OpenCoreBodyTemp/releases/tag/firmware-OCBT-T1-0.6.2)时，两次在 `0xE1` 查询文件偏移、`0xE2` 查询升级条件时分别超时，均为零字节。缺少同步串口记录，无法确定应答在哪一步丢失。另一次在引导程序传完、重连切到固件传输时，App 在 JL_OTALib 2.6.0 内部重连回调处崩溃。胸带只提供 `AE00`，没有 `2111` 实时通知。

在 macOS 核对原设备地址和发布包 SHA-256 后，通过杰理 SDK 从单备份强制升级状态写入同一包。重启后回读型号 `OCBT-T1`、版本 `0.6.2`，并收到 3 帧 41 字节的 `2111` 通知。该结果仅验证这台设备的恢复。新版 iOS App 两阶段升级仍待独立实机验收。

操作前请阅读 [App 升级流程](../mobile/README.md#本地-ota-升级)。升级后读取 `0x2A26` 对照版本，并按[调试说明](../apps/rider_core_temp/DEBUG.md#设备日志验收)核对设备日志。离线打包成功不能证明实机能恢复、充电合格或蓝牙升级成功。

## 硬件资料

使用 Bash、`unzip` 和 `shasum`。精简版 Ubuntu 可安装 `unzip` 与 `libdigest-sha-perl`。

```sh
./scripts/package-hardware.sh
```

脚本检查指定文件是否存在、ZIP 是否完整，再在 `dist/hardware/` 下按版本整理并生成校验清单。请分别查阅 [PCB 交接说明](../hardware/pcb/v0.0.6/README.md) 和[外壳适配表](../hardware/enclosure/README.md)。此步骤不从 EDA 重新导出文件，也不执行电气、制板或装配检查。
