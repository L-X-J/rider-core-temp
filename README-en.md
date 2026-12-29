<div align="center">

# Rider CoreTemp

**A cycling temperature sensor that clips onto a chest strap and connects to a bike computer and a phone at the same time.**

[简体中文](README.md) · [Android 1.5.2](docs/android-signing.md) · [Firmware](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/README.md) · [PCB](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [Enclosure](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3) · [BLE protocol](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md)

<img src="hardware/render/Rider-Compact-v0.0.3.png" width="70%" alt="Rider v0.0.3 compact enclosure with strap clip, USB-C port and copper skin contact"> <img src="docs/images/temperature.png" width="22.6%" alt="App 1.5.2 showing the temperature dial, heart rate and sensor battery">

<sub>Front and back of the v0.0.3 enclosure, rendered from the assembly model. App 1.5.2 shows simulated readings and a sample firmware version.</sub>

</div>

A GT-M601 probe measures skin temperature. An AC6321A4 transmits readings over Bluetooth Low Energy. View temperatures on a compatible bike computer or use the phone app to inspect live charts, check the sensor and export a CSV file.

**Core temperature is an experimental estimate.** Firmware 0.3.0 needs stable skin contact and ten complete minutes of valid heart rate data from a compatible bike computer before it publishes the first estimate. The estimate disappears when heart rate data expires. The model still needs validation against human reference measurements. Do not rely on it for medical decisions or heat alerts.

## Try the app

- **Install Android 1.5.2** — Sign in to GitHub, open [Android release APK](https://github.com/L-X-J/rider-core-temp/actions/workflows/android-release.yml) and download `rider-core-temp-android-arm64-release` from the latest successful `master` run. Use an ARM64 phone running Android 10 or later. [Verify the certificate](docs/android-signing.md) before installing. If you used an older test build, export your data before uninstalling it.
- **Without hardware** — Run the [Android app](mobile/) in demo mode using the commands below to explore simulated readings and charts.
- **With a sensor** — Allow Bluetooth scanning and connect to `ICXL-RTemp`. See the [DURA notes](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md#dura-心率接入) to check heart rate forwarding.

## PCB v0.0.6 preview

![Front and back of the v0.0.6 PCB](hardware/pcb/v0.0.6/Rider-v0.0.6-Preview.png)

This is a fabrication preview of the v0.0.6 prototype. R6 moved to the underside and the battery pad positions changed. Fit with the v0.0.3 enclosure shown above still needs testing. The public fabrication files below cover earlier boards.

## Public hardware and software files

The wearable files below are pinned to [`rider-freeze-20261209`](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209), a public snapshot of [`dev`](https://github.com/L-X-J/rider-core-temp/tree/dev). The default branch `master` contains [earlier development board firmware](apps/rider_core_temp/README.md) with a different pinout.

| Component | Files and guides |
| --- | --- |
| Firmware 0.3.0 | [Source](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp) · [Pinout](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BOARD_PINOUT.md) · [ELF, FW, UFW and build notes](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-core-temp-0.3.0/BUILD.md) |
| PCB v0.0.3-SL | [Board revisions and assembly](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [Archived designs](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/eda) |
| Enclosure v0.0.3 | [Print files](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-v0.0.3-print.zip) · [STEP](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.step) · [Parametric source](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/RiderCompact.py) · [Assembly drawings](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3/Rider-CoreTemp-v0.0.3-装配图集.pdf) |
| Flutter app 1.1.0 | [Android and iOS source](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/flutter/icxl_rtemp_companion) · [User guide](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/flutter/icxl_rtemp_companion/README.md) · [Test notes](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/outputs/rider-companion-1.1.0/BUILD.md) |
| Integration | [GATT and frame formats](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/docs/BLE_PROTOCOL.md) · [Estimation model and validation limits](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/doc/ICXL-CoreTemp-Ride/单M601温度算法研究与验证.md) |

The archive also contains v0.0.2 fabrication files. Match the Gerbers, BOM and placement file to one PCB revision. Check sensor, antenna and battery clearances before printing. Firmware 0.3.0 was packaged offline. OTA has not been verified on a device.

## Run from source

Install Flutter 3.38.5, JDK 17 and Android SDK 36. Connect an Android phone or start an emulator to try the [1.5.2 app](mobile/). Omit `--dart-define=RIDER_DEMO=true` to connect to a real sensor.

```sh
git clone --depth 1 --filter=blob:none --sparse https://github.com/L-X-J/rider-core-temp.git
cd rider-core-temp
git sparse-checkout set mobile scripts
cd mobile
flutter pub get --enforce-lockfile
flutter run --dart-define=RIDER_DEMO=true
```

Run `git sparse-checkout disable` at the repository root for the full source tree. Firmware uses the Jieli q32s toolchain and the `ac632n_rider_core_temp` Make target. Review the [board build instructions](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/README.md#构建和验证) and check your target board and programmer before running it.

## License and credits

The firmware builds on the Jieli AC63 Bluetooth SDK. See the original copyright notices and [license](LICENSE). Check the terms for prebuilt libraries, toolchains, mobile dependencies and vendor models separately.
