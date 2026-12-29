# Rider CoreTemp · Android

[安装与签名校验](../docs/android-signing.md) · [构建记录](https://github.com/L-X-J/rider-core-temp/actions/workflows/android-release.yml) · [版本与依赖](pubspec.yaml)

App 1.5.2 支持 Android 10 及以上的 ARM64 手机。连接 `ICXL-RTemp` 后可查看实时曲线、导出 CSV 或选择本地升级文件。只使用与设备板型匹配、来源可信的固件。模拟模式无法升级。

## 开发

安装 Flutter 3.38.5、JDK 17 和 Android SDK 36，连接 Android 真机或启动模拟器。在 `mobile/` 目录运行以下命令。

```sh
flutter pub get --enforce-lockfile
flutter run --dart-define=RIDER_DEMO=true
```

连接真实胸带时运行 `flutter run`。Android 12 及以上需要附近设备权限，Android 10 和 11 扫描 BLE 设备需要定位权限。

在仓库根目录执行 `./scripts/build-android.sh` 运行分析和测试并生成调试签名的 ARM64 测试包。维护者使用[独立签名流程](../docs/android-signing.md)生成可分发的 APK。

| 目录 | 内容 |
| --- | --- |
| [lib/ble](lib/ble/) | 连接、GATT 协议与日志读取 |
| [lib/ui](lib/ui/) | 扫描页、设备页、温度与心率图表 |
| [lib/export](lib/export/) | CSV 导出 |
| [lib/ota](lib/ota/) | 本地固件导入、校验和升级会话 |
| [android/app](android/app/) | 文件打开、原生蓝牙与杰理 OTA 适配 |
| [test](test/) | 帧解析、日志、导出、升级与界面测试 |
