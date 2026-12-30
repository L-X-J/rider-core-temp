<div align="center">

# Rider CoreTemp

**A cycling temperature sensor that clips onto a chest strap and connects to a bike computer and a phone at the same time.**

[简体中文](README.md) · [Android 1.6.0](docs/android-signing.md) · [Firmware 0.6.0](apps/rider_core_temp/) · [PCB](https://github.com/L-X-J/rider-core-temp/blob/rider-freeze-20261209/apps/rider_core_temp/hardware/README.md) · [Enclosure](https://github.com/L-X-J/rider-core-temp/tree/rider-freeze-20261209/apps/rider_core_temp/hardware/mechanical/v0.0.3) · [BLE protocol](apps/rider_core_temp/docs/BLE_PROTOCOL.md)

<img src="hardware/render/Rider-Compact-v0.0.3.png" width="70%" alt="Rider v0.0.3 compact enclosure with strap clip, USB-C port and copper skin contact"> <img src="docs/images/temperature.png" width="22.6%" alt="App 1.5.2 showing the temperature dial, heart rate and sensor battery">

<sub>Front and back of the v0.0.3 enclosure, rendered from the assembly model. App 1.5.2 shows simulated readings and a sample firmware version.</sub>

</div>

A GT-M601 probe measures skin temperature. An AC6321A4 transmits readings over Bluetooth Low Energy. View temperatures on a compatible bike computer or use the phone app to inspect live charts, check the sensor and export a CSV file.

**Core temperature is an experimental estimate.** Firmware 0.6.0 needs stable skin contact and ten complete minutes of valid heart rate data from a compatible bike computer before it publishes the first estimate. The estimate disappears when heart rate data expires. The model still needs validation against human reference measurements. Do not rely on it for medical decisions or heat alerts.

## Try the app

- **Install Android 1.6.0** — Download the signed ARM64 APK from `android-1.6.0-9` on [GitHub Releases](https://github.com/L-X-J/rider-core-temp/releases). Use Android 10 or later and [verify the certificate](docs/android-signing.md). Export your data before removing an older test build. Check for subsequent app updates on the scan screen.
- **Without hardware** — Run the [Android app](mobile/) in demo mode using the commands below to explore simulated readings and charts.
- **With a sensor** — Allow Bluetooth scanning and connect to `ICXL-RTemp`. See the [DURA notes](apps/rider_core_temp/docs/BLE_PROTOCOL.md#dura-心率接入) to check heart rate forwarding.

## Firmware 0.6.0 · v004

Get the `.ufw` file, `update.json` and `SHA256SUMS` from `firmware-v004-0.6.0` on [GitHub Releases](https://github.com/L-X-J/rider-core-temp/releases). Registered, compatible sensors can check for subsequent updates in the app. The [firmware build](https://github.com/L-X-J/rider-core-temp/actions/workflows/firmware-release.yml) also provides the `.elf` for debugging and the `.fw` for wired programming.

**For AC6321A4 boards with L2, C13, DC/DC and on-chip charging only.** Do not install on legacy LDO or external-charger boards such as v0.0.3-SL. Sensors running 0.5.1 or earlier need [board verification and wired provisioning](docs/build.md#首次登记-v004) first. End-to-end OTA still needs hardware validation.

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

When a push to `master` changes both a product’s build inputs and its version, that product’s workflow [publishes a GitHub Release](docs/releases.md) automatically after verification. Manual runs only produce artifacts. Installing an APK or updating a sensor still requires user confirmation.

Install Flutter 3.38.5, JDK 17 and Android SDK 36. Connect an Android phone or start an emulator to try the [1.6.0 app](mobile/). Omit `--dart-define=RIDER_DEMO=true` to connect to a real sensor.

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
