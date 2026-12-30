<div align="center">

# OpenCoreBodyTemp

**A chest-strap temperature logger for cyclists. Connect a phone and a bike computer at the same time.**

[简体中文](README.md) · [Builds](https://github.com/L-X-J/OpenCoreBodyTemp/actions) · [Firmware](apps/rider_core_temp/) · [PCB](#pcb-v006-preview) · [Enclosure](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3) · [OCBT app](mobile/)

<img src="hardware/render/Rider-Compact-v0.0.3.png" width="70%" alt="Rider v0.0.3 compact enclosure with strap clip, USB-C port and copper skin contact"> <img src="docs/images/temperature.png" width="22.6%" alt="App 1.6.2 showing the temperature dial, heart rate and sensor battery">

<sub>Front and back of the v0.0.3 enclosure, rendered from the assembly model. App 1.6.2 shows simulated readings.</sub>

</div>

A GT-M601 probe measures skin temperature. The AC6321A4 sends readings over BLE and logs a sample every five seconds, even without a phone. After a ride, open OCBT, connect to `OCBT-T1`, request a history export and briefly press the device button to confirm. Live and stored data export as separate CSV files.

**Core temperature is an experimental estimate.** The model needs stable skin contact and ten complete minutes of fresh heart rate data forwarded by a compatible bike computer. Without fresh heart rate the estimate disappears, while valid skin readings continue. The model has not been validated against human reference measurements. Do not rely on it for medical decisions or heat alerts.

## Try the app without hardware

Use Flutter 3.38.5 and a connected phone or emulator. The app targets Android 10+ and iOS 18+.

```sh
git clone --depth 1 --filter=blob:none --sparse https://github.com/L-X-J/OpenCoreBodyTemp.git
cd OpenCoreBodyTemp
git sparse-checkout set mobile
cd mobile
flutter pub get --enforce-lockfile
flutter run --dart-define=RIDER_DEMO=true
```

Run `flutter run` without the demo flag to scan for hardware. The [mobile guide](mobile/README.md) covers BLE permissions, exports and local updates. This checkout skips the SDK and models. Run `git sparse-checkout disable` at the repository root to get the full project.

## Online updates

Check for OCBT updates on the Android scan screen. On Android and iOS, open the connected sensor’s firmware page for online updates or local UFW files. The app uses [GitHub Releases](https://github.com/L-X-J/OpenCoreBodyTemp/releases) and asks for confirmation before installation. See the [release procedure](docs/releases.md).

**Older sensors**  Install OCBT 1.6.5 or later to connect to `ICXL-RTemp`. Export your data, then [update compatible sensors](mobile/README.md#旧设备迁移) in the app. After restarting, the sensor advertises as `OCBT-T1`.

**Upgrading from 1.6.0**  Version 1.6.0 only recognizes the previous repository address. Once the first renamed OCBT build is released, install it manually from the new repository to restore in-app updates on Android.

Use OCBT 1.6.4 or later for files named `OCBT-T1-0.6.2.ufw`. Devices already running 0.6.2 need no reflash. During development, all OCBT builds from 1.6.3 allow firmware updates without board registration. Crossing the 0.5.0 log layout boundary still requires [wired migration](docs/build.md#首次登记-v004). Export your data first and keep a compatible wired recovery image on hand.

## Download or build

In [GitHub Actions](https://github.com/L-X-J/OpenCoreBodyTemp/actions), choose **Android release APK** for a signed APK, [Firmware release](https://github.com/L-X-J/OpenCoreBodyTemp/actions/workflows/firmware-release.yml) for OCBT-T1 firmware or **OpenCoreBodyTemp** for development builds. Open a successful run for your commit and download its **Artifacts**. When a push to `master` changes both a product’s build inputs and its version, that product’s workflow [publishes a GitHub Release](docs/releases.md) automatically after verification. Manual runs only produce artifacts. The workflows never flash devices.

| Artifact | Contents | Local command from the repository root |
| --- | --- | --- |
| `rider-core-temp-android-arm64-release` | ARM64 APK with the [project signing certificate](docs/android-signing.md) | Maintainers on a provisioned Mac run `./scripts/build-android.sh --release` |
| `rider-core-temp-android-arm64-test` | ARM64 APK with a debug signature | `./scripts/build-android.sh` with JDK 17, Android SDK and Flutter 3.38.5 |
| `rider-core-temp-ios-unsigned` | Unsigned app for inspection, opt in with `build_ios` on manual runs | [Build with Xcode](docs/build.md#ios) |
| `OCBT-T1-firmware` | ELF, wired FW and OTA UFW | On x86-64 Linux, install [dependencies](docs/build.md#固件), run `./scripts/setup-jieli.sh` once, then `./scripts/build-firmware.sh` |

Local output goes to `dist/`. Run `shasum -a 256 -c SHA256SUMS` inside the extracted artifact folder. Debug keys may differ between builds. Export local data before uninstalling an app to change signatures.

OCBT-T1 firmware targets AC6321A4 boards v0.0.4–v0.0.6 with L2, C13, DC/DC and on-chip charging. Check the [hardware configuration](apps/rider_core_temp/README.md#v004-固件) before upgrading. Legacy LDO boards and external chargers are incompatible.

## PCB v0.0.6 preview

![Front and back of the v0.0.6 PCB](hardware/pcb/v0.0.6/Rider-v0.0.6-Preview.png)

This is a fabrication preview of the v0.0.6 prototype. R6 moved to the underside and the battery pad positions changed. Fit with the v0.0.3 enclosure shown above still needs testing. The public fabrication files below cover earlier boards.

## Earlier hardware and software

The [`rider-freeze-20261209` archive](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209) below documents earlier boards with an external charger.

| Component | Files and guides |
| --- | --- |
| Firmware 0.3.0 | [Source](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/apps/rider_core_temp) · [Pinout](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BOARD_PINOUT.md) · [ELF, FW, UFW and build notes](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/outputs/rider-core-temp-0.3.0/BUILD.md) |
| PCB v0.0.3-SL | [Board revisions and assembly](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [Archived designs](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/eda) |
| Enclosure v0.0.3 | [Print files](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-v0.0.3-print.zip) · [STEP](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.step) · [Parametric source](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.py) · [Assembly drawings](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-CoreTemp-v0.0.3-装配图集.pdf) |
| Flutter app 1.1.0 | [Android and iOS source](https://github.com/L-X-J/OpenCoreBodyTemp/tree/rider-freeze-20261209/flutter/icxl_rtemp_companion) · [User guide](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/flutter/icxl_rtemp_companion/README.md) · [Test notes](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/outputs/rider-companion-1.1.0/BUILD.md) |
| Integration | [GATT and frame formats](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [Estimation model and validation limits](https://github.com/L-X-J/OpenCoreBodyTemp/blob/rider-freeze-20261209/doc/ICXL-CoreTemp-Ride/单M601温度算法研究与验证.md) |

The archive also contains v0.0.2 fabrication files. Match the Gerbers, BOM and placement file to one PCB revision. Check sensor, antenna and battery clearances before printing. Firmware 0.3.0 was packaged offline. OTA has not been verified on a device.

## Develop and contribute

Run `python3 -B -m unittest discover -s tools -p 'test_rider_*.py'` with a native C compiler. The [project map](docs/), [BLE contract](apps/rider_core_temp/docs/BLE_PROTOCOL.md), [pinout](apps/rider_core_temp/docs/BOARD_PINOUT.md), [algorithm notes](docs/algorithm.md) and [contribution guide](CONTRIBUTING.md) are primarily in Chinese. Please omit device identifiers and personal ride data from [bug reports](.github/ISSUE_TEMPLATE/bug_report.md). See [security reporting](SECURITY.md).

Based on the [Jieli AC63 Bluetooth SDK](https://github.com/Jieli-Tech/fw-AC63_BT_SDK). See [Apache-2.0](LICENSE) and the [third-party notes](docs/dependencies.md) for SDK binaries, toolchains, mobile dependencies and hardware assets.
