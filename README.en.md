<div align="center">

# OpenCoreBodyTemp

**A chest-strap temperature logger for cyclists. Connect a phone and a bike computer at the same time.**

[简体中文](README.md) · [Builds](https://github.com/L-X-J/OpenCoreBodyTemp/actions) · [Firmware](apps/rider_core_temp/) · [PCB](hardware/pcb/) · [Enclosure](hardware/enclosure/) · [OCBT app](mobile/)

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

Use OCBT 1.6.4 or later for files named `OCBT-T1-0.6.2.ufw`. Starting with firmware 0.6.3, connect a USB-C data cable to your computer and press and release the power button five times within 10 seconds to enter [USB download mode](apps/rider_core_temp/README.md#usb-线刷). During development, all OCBT builds from 1.6.3 allow firmware updates without board registration. Crossing the 0.5.0 log layout boundary still requires [wired migration](docs/build.md#首次登记-v004). Export your data first and keep a compatible wired recovery image on hand.

## Download or build

In [GitHub Actions](https://github.com/L-X-J/OpenCoreBodyTemp/actions), choose **Android release APK** for a signed APK, [Firmware release](https://github.com/L-X-J/OpenCoreBodyTemp/actions/workflows/firmware-release.yml) for OCBT-T1 firmware or **OpenCoreBodyTemp** for development builds. Open a successful run for your commit and download its **Artifacts**. Android and firmware workflows [publish a GitHub Release](docs/releases.md) after verification when a push to `master` changes both the corresponding build inputs and version. Manual runs only produce artifacts. The workflows never flash devices.

**iOS beta builds**  When the same push to `master` changes the app version and Flutter or iOS build inputs, [iOS TestFlight](.github/workflows/ios-release.yml) tags that commit. Once [configured](docs/releases.md#ios-testflight), Xcode Cloud archives, signs and uploads the build to TestFlight.

| Artifact | Contents | Local command from the repository root |
| --- | --- | --- |
| `rider-core-temp-android-arm64-release` | ARM64 APK with the [project signing certificate](docs/android-signing.md) | Maintainers on a provisioned Mac run `./scripts/build-android.sh --release` |
| `rider-core-temp-android-arm64-test` | ARM64 APK with a debug signature | `./scripts/build-android.sh` with JDK 17, Android SDK and Flutter 3.38.5 |
| `rider-core-temp-ios-unsigned` | Unsigned app for inspection, opt in with `build_ios` on manual runs | [Build with Xcode](docs/build.md#ios) |
| `OCBT-T1-firmware` | ELF, wired FW and OTA UFW | On x86-64 Linux, install [dependencies](docs/build.md#固件), run `./scripts/setup-jieli.sh` once, then `./scripts/build-firmware.sh` |
| `rider-core-temp-hardware` | Versioned fabrication files, mechanical references and historical prints | `./scripts/package-hardware.sh` |

Local output goes to `dist/`. Run `shasum -a 256 -c SHA256SUMS` inside the extracted artifact folder. Debug keys may differ between builds. Export local data before uninstalling an app to change signatures.

## Match the hardware

[![Front and back of the v0.0.6 PCB](hardware/pcb/v0.0.6/Rider-v0.0.6-Preview.png)](hardware/pcb/v0.0.6/README.md)

- **PCB v0.0.6** is a first-article design. Use the [schematic preview](hardware/pcb/v0.0.6/Rider-v0.0.6-Schematic.png), [Gerber](hardware/pcb/v0.0.6/Rider-v0.0.6-Gerber.zip), [BOM](hardware/pcb/v0.0.6/Rider-v0.0.6-BOM.csv), [placement and stencil files](hardware/pcb/v0.0.6/) from the same revision. The editable design lives in the team's online JLCEDA Pro project. This repository includes exported files for this revision.
- **OCBT-T1 firmware** targets AC6321A4 boards v0.0.4–v0.0.6 with L2, C13, DC/DC and on-chip charging. The default SDK target is for legacy boards. Leave the battery disconnected until the [bench checks](hardware/pcb/v0.0.6/README.md#定版前验收) pass. Keep a matching wired recovery image. Single-bank OTA is awaiting end-to-end hardware validation. Use wired programming for the first migration to the 0.5.0 partition layout.
- **Enclosure revisions are independent.** [v0.0.3](hardware/enclosure/v0.0.3/) has printable parts. [v0.0.5](hardware/enclosure/v0.0.5/) provides mechanical references. Check bottom-side R6 and battery wiring before adapting an older case to v0.0.6.

## Develop and contribute

Run `python3 -B -m unittest discover -s tools -p 'test_rider_*.py'` with a native C compiler. The [project map](docs/), [BLE contract](apps/rider_core_temp/docs/BLE_PROTOCOL.md), [pinout](apps/rider_core_temp/docs/BOARD_PINOUT.md), [algorithm notes](docs/algorithm.md) and [contribution guide](CONTRIBUTING.md) are primarily in Chinese. Please omit device identifiers and personal ride data from [bug reports](.github/ISSUE_TEMPLATE/bug_report.md). See [security reporting](SECURITY.md).

Based on the [Jieli AC63 Bluetooth SDK](https://github.com/Jieli-Tech/fw-AC63_BT_SDK). See [Apache-2.0](LICENSE) and the [third-party notes](docs/dependencies.md) for SDK binaries, toolchains, mobile dependencies and hardware assets.
