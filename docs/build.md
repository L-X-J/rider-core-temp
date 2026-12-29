# Rider CoreTemp 构建与下载

[项目首页](../README.md) · [固件源码](../apps/rider_core_temp/) · [板级脚位](../apps/rider_core_temp/docs/BOARD_PINOUT.md) · [Android 构建与签名](android-signing.md)

## 固件

**先核实目标板。** 下方脚本只生成 `v004`，适用于实装 L2、C13 的 AC6321A4 DC/DC 片内充电板。旧 LDO 板、外置充电板或缺少 DC/DC 器件的早期板禁止使用。默认的 `make ac632n_rider_core_temp` 走旧板流程。

### GitHub Actions

1. 登录 GitHub，打开 [Firmware release](https://github.com/L-X-J/rider-core-temp/actions/workflows/firmware-release.yml)。向 `master` 同时推送固件构建输入和版本变更时会[自动构建](releases.md#自动构建条件)。需要手动补打时选择 **Run workflow → master → Run workflow**。
2. 选择打包成功的运行，核对分支、提交和版本，在 **Artifacts** 下载 `rider-core-temp-firmware-v004`。压缩包保留 14 天。解压后在该目录运行 `shasum -a 256 -c SHA256SUMS`，Linux 也可使用 `sha256sum -c SHA256SUMS`。三个文件都应显示 `OK`。
3. App 升级只选择与板型匹配的 `.ufw`，保留原文件名。首次从 0.5.0 之前的分区迁移请先阅读[分区说明](#flash-分区)和[OTA 实机记录](#ota-实机记录)。

[工作流](../.github/workflows/firmware-release.yml)先运行主机测试，校验杰理工具链后再交叉编译、离线打包。版本取自 [RIDER_CORE_TEMP_FIRMWARE_VERSION](../apps/rider_core_temp/include/rider_core_temp.h)，同时检查 ELF 内的版本、日志分区配置、RCSP 升级空间和 UFW 文件尾。工作流只读仓库，无需 Android 签名凭据，不烧录设备，也不创建 GitHub Release。

### Linux x86_64

只检出 App 的开发者可在仓库根目录运行 `git sparse-checkout add apps/common apps/rider_core_temp cpu/bd19 include_lib scripts tools docs`。完整检出无需这一步。

使用无 USB 设备直通的独立 Linux 构建环境。以下依赖适用于 Ubuntu。请在路径不含空格的目录构建。

```sh
sudo apt-get update
sudo apt-get install -y build-essential python3 curl ca-certificates xz-utils \
  libsm6 libice6 libxkbcommon0 libfontconfig1 libfreetype6 libgl1 \
  libgbm1 libdrm2 libegl1 libxrender1 libx11-xcb1 libxcb-randr0 libxext6

# 用主机 C 编译器运行测试
python3 -B -m unittest discover -s tools -p 'test_rider_*.py' -v

# 首次安装，下载到当前用户的缓存目录，校验 SHA-256 后解包
./scripts/setup-jieli.sh

# 后续构建只需这一条
./scripts/build-firmware.sh
```

默认安装到 `~/.cache/rider-core-temp/jieli`。已有兼容工具链时可直接设置 `JIELI_ROOT`，其下需要 `q32s/bin`、`common` 和 `post-build`。安装脚本不会覆盖已有目录。升级工具时请选新目录并核对[工具来源和校验值](../scripts/setup-jieli.sh)。CI 不依赖开发者机器的 `/opt/utils`、Windows、USB 下载器或自托管 runner。

### macOS 与 OrbStack

在名为 `jieli` 的 OrbStack x86_64 Ubuntu 虚拟机中先装上面的系统依赖，然后从仓库根目录运行以下命令。

```sh
orb -m jieli bash scripts/setup-jieli.sh
orb -m jieli bash scripts/build-firmware.sh
```

固件编译和链接由[板级 Makefile](../apps/rider_core_temp/board/bd19/Makefile)完成。仅构建 ELF 时见[固件说明](../apps/rider_core_temp/README.md#v004-固件)。

### 取用文件

[构建脚本](../scripts/build-firmware.sh) 从空临时目录编译，按同一组板级参数预处理下载配置，提取镜像并离线打包。仅接受明确的离线打包结果，检查 RCSP 空间和 UFW 文件尾。若报告设备直通，请换到无 USB 外设的虚拟机。

| `dist/firmware/` 下的文件 | 用途 |
| --- | --- |
| `rider-core-temp-v004-<版本>.elf` | 带符号的 q32s 程序，供分析与调试 |
| `rider-core-temp-v004-<版本>.fw` | 杰理工具使用的固件包，首次迁移前确认同板型有线恢复流程 |
| `rider-core-temp-v004-<版本>.ufw` | 手机 App 选择的本地 OTA 包，保留文件名以便重启后对照设备版本 |
| `SHA256SUMS` | 本次构建的文件摘要 |

### Flash 分区

0.5.0 引入 64 KiB 循环日志。下表记录 512 KiB 板上 0.5.1 的离线打包结果，区间左闭右开。后续版本以对应构建日志为准。

| 区域 | 起止地址 | 容量 |
| --- | --- | --- |
| 固件 | `0x00000–0x2c000` | 176 KiB |
| VM | `0x2c000–0x6d000` | 260 KiB |
| EXIF | `0x6d000–0x6e000` | 4 KiB |
| RLOG | `0x6e000–0x7e000` | 64 KiB |
| BTIF | `0x7e000–0x7f000` | 4 KiB |
| 末尾预留 | `0x7f000–0x80000` | 4 KiB |

### OTA 实机记录

从 0.5.0 之前的版本首次迁移时分区发生变化，建议先在测试板上有线烧录，保留同板型恢复镜像。设备使用单备份 OTA。旧版 0.3.1-rc.1 用杰理 Android 工具升级到 0.4.0 时，两次均在 `0xE1` 查询文件偏移处超时（`0x3007`），未开始传输。本 App 的完整蓝牙升级链路仍待实机验证。

操作前请阅读 [App 说明](../mobile/README.md)。升级后读取 `0x2A26` 对照版本，并按[调试说明](../apps/rider_core_temp/DEBUG.md)核对设备日志。离线打包成功不能证明实机能恢复、充电合格或蓝牙升级成功。
