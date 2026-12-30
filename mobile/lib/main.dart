import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/app_info.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/ota/firmware_import.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/scan_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const OcbtApp());
}

class OcbtApp extends StatefulWidget {
  const OcbtApp({super.key});

  @override
  State<OcbtApp> createState() => _OcbtAppState();
}

class _OcbtAppState extends State<OcbtApp> {
  late final BleController _controller;

  @override
  void initState() {
    super.initState();
    _controller = BleController();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      themeMode: ThemeMode.light,
      home: ScanPage(
        controller: _controller,
        firmwareFiles: FirmwareImport.files,
      ),
    );
  }
}
