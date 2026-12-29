<div align="center">

# Rider CoreTemp

**A cycling temperature sensor that clips onto a chest strap and connects to a bike computer and a phone at the same time.**

[简体中文](README.md) · [Android 1.5.2](docs/android-signing.md) · [Firmware 0.5.1](apps/rider_core_temp/) · [PCB](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [Enclosure](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3) · [BLE protocol](apps/rider_core_temp/docs/BLE_PROTOCOL.md)

<img src="hardware/render/Rider-Compact-v0.0.3.png" width="70%" alt="Rider v0.0.3 compact enclosure with strap clip, USB-C port and copper skin contact"> <img src="docs/images/temperature.png" width="22.6%" alt="App 1.5.2 showing the temperature dial, heart rate and sensor battery">

<sub>Front and back of the v0.0.3 enclosure, rendered from the assembly model. App 1.5.2 shows simulated readings and a sample firmware version.</sub>

</div>

A GT-M601 probe measures skin temperature. An AC6321A4 transmits readings over Bluetooth Low Energy. View temperatures on a compatible bike computer or use the phone app to inspect live charts, check the sensor and export a CSV file.

**Core temperature is an experimental estimate.** Firmware 0.5.1 needs stable skin contact and ten complete minutes of valid heart rate data from a compatible bike computer before it publishes the first estimate. The estimate disappears when heart rate data expires. The model still needs validation against human reference measurements. Do not rely on it for medical decisions or heat alerts.

## Try the app

- **Install Android 1.5.2** — Sign in to GitHub, open [Android release APK](https://github.com/L-X-J/rider-core-temp/actions/workflows/android-release.yml) and download `rider-core-temp-android-arm64-release` from the latest `master` run that completed signing. Use an ARM64 phone running Android 10 or later. [Verify the certificate](docs/android-signing.md) before installing. If you used an older test build, export your data before uninstalling it.
- **Without hardware** — Run the [Android app](mobile/) in demo mode using the commands below to explore simulated readings and charts.
- **With a sensor** — Allow Bluetooth scanning and connect to `ICXL-RTemp`. See the [DURA notes](apps/rider_core_temp/docs/BLE_PROTOCOL.md#dura-心率接入) to check heart rate forwarding.

## Firmware 0.5.1 · v004

Sign in to GitHub, open [Firmware release](https://github.com/L-X-J/rider-core-temp/actions/workflows/firmware-release.yml) and download **rider-core-temp-firmware-v004** from a `master` run that completed packaging. After extraction, run `shasum -a 256 -c SHA256SUMS`. Use `.elf` for debugging, `.fw` with the Jieli tools and `.ufw` in the app.

**For AC6321A4 boards with L2, C13, DC/DC and on-chip charging only.** Do not install on legacy LDO or external-charger boards such as v0.0.3-SL. Use wired programming when migrating from a version older than 0.5.0 because the [flash layout](docs/build.md#flash-分区) changed. End-to-end OTA is awaiting hardware validation.

[Source](apps/rider_core_temp/) · [Pinout](apps/rider_core_temp/docs/BOARD_PINOUT.md) · [BLE protocol](apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [Serial diagnostics](apps/rider_core_temp/DEBUG.md) · [Algorithm](docs/algorithm.md)

## PCB v0.0.6 preview

![Front and back of the v0.0.6 PCB](hardware/pcb/v0.0.6/Rider-v0.0.6-Preview.png)

This is a fabrication preview of the v0.0.6 prototype. R6 moved to the underside and the battery pad positions changed. Fit with the v0.0.3 enclosure shown above still needs testing. The public fabrication files below cover earlier boards.

## Earlier hardware and software

The [`rider-freeze-20261209` archive](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209) below documents earlier boards with an external charger.

| Component | Files and guides |
| --- | --- |
| Firmware 0.3.0 | [Source](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp) · [Pinout](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BOARD_PINOUT.md) · [ELF, FW, UFW and build notes](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-core-temp-0.3.0/BUILD.md) |
| PCB v0.0.3-SL | [Board revisions and assembly](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [Archived designs](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/eda) |
| Enclosure v0.0.3 | [Print files](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-v0.0.3-print.zip) · [STEP](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.step) · [Parametric source](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.py) · [Assembly drawings](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-CoreTemp-v0.0.3-装配图集.pdf) |
| Flutter app 1.1.0 | [Android and iOS source](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/flutter/icxl_rtemp_companion) · [User guide](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/flutter/icxl_rtemp_companion/README.md) · [Test notes](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-companion-1.1.0/BUILD.md) |
| Integration | [GATT and frame formats](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [Estimation model and validation limits](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/doc/ICXL-CoreTemp-Ride/单M601温度算法研究与验证.md) |

The archive also contains v0.0.2 fabrication files. Match the Gerbers, BOM and placement file to one PCB revision. Check sensor, antenna and battery clearances before printing. Firmware 0.3.0 was packaged offline. OTA has not been verified on a device.

## Run from source

Each push to `master` checks Android and firmware independently. A product builds when both its build inputs and its version change in that push. Maintainers can also [start a build manually](docs/releases.md).

Install Flutter 3.38.5, JDK 17 and Android SDK 36. Connect an Android phone or start an emulator to try the [1.5.2 app](mobile/). Omit `--dart-define=RIDER_DEMO=true` to connect to a real sensor.

```sh
git clone --depth 1 --filter=blob:none --sparse https://github.com/L-X-J/rider-core-temp.git
cd rider-core-temp
git sparse-checkout set mobile scripts
cd mobile
flutter pub get --enforce-lockfile
flutter run --dart-define=RIDER_DEMO=true
```

Run `git sparse-checkout disable` at the repository root for the full tree. Use the [v004 build script](docs/build.md#linux-x86_64) for boards with on-chip charging. The SDK default target is for legacy boards.

## License and credits

The firmware builds on the Jieli AC63 Bluetooth SDK. See the original copyright notices and [license](LICENSE). Check the terms for prebuilt libraries, toolchains, mobile dependencies and vendor models separately.
