import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:icxl_rtemp_companion/app_info.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';
import 'package:icxl_rtemp_companion/ota/firmware_import.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/app_update_page.dart';
import 'package:icxl_rtemp_companion/updates/app_updates.dart';
import 'package:icxl_rtemp_companion/updates/android_installer.dart';
import 'package:icxl_rtemp_companion/updates/github_releases.dart';
import 'package:icxl_rtemp_companion/ui/device_page.dart';
import 'package:icxl_rtemp_companion/ui/ota_recovery_dialog.dart';
import 'package:icxl_rtemp_companion/ui/rider_header.dart';
import 'package:icxl_rtemp_companion/ui/scan_signal.dart';
import 'package:permission_handler/permission_handler.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({
    super.key,
    required this.controller,
    this.firmwareFiles,
    this.updates,
  });
  final AppUpdates? updates;
  final Stream<FirmwarePackage>? firmwareFiles;
  final BleController controller;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  BleController get c => widget.controller;
  final _pending = FirmwareInbox();
  late final AppUpdates? _updates =
      widget.updates ??
      (Platform.isAndroid
          ? AppUpdates(GitHubReleases.shared, AndroidInstaller())
          : null);
  AppLifecycleListener? _lifecycle;
  StreamSubscription<FirmwarePackage>? _files;
  String? _connectingId;
  String? _notice;
  bool _scanAction = false;
  bool _showSettings = false;
  bool _deviceOpen = false;
  bool get _busy => _connectingId != null || _scanAction || _deviceOpen;

  @override
  void initState() {
    super.initState();
    c.addListener(_refresh);
    _files = widget.firmwareFiles?.listen(
      _pending.receive,
      onError: _pending.reject,
    );
    if (!const bool.fromEnvironment('RIDER_DEMO')) {
      _lifecycle = AppLifecycleListener(onResume: () => _updates?.reconcile());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _updates?.check();
      });
    }
    if (const bool.fromEnvironment('RIDER_DEMO')) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _demo();
      });
    }
  }

  void _refresh() {
    if (mounted && !_deviceOpen) setState(() {});
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    if (widget.updates == null) _updates?.dispose();
    _files?.cancel();
    _pending.dispose();
    c.removeListener(_refresh);
    super.dispose();
  }

  // A route owns one session. Button, system Back and iOS back swipe all
  // resolve this same push, then release the connection before the next scan.
  Future<void> _showDevice() async {
    if (!mounted || _deviceOpen) return;
    setState(() => _deviceOpen = true);
    final controller = c;
    try {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => DevicePage(controller: controller, pending: _pending),
        ),
      );
    } finally {
      try {
        if (controller.mockMode) {
          controller.setMockMode(false);
        } else {
          await controller.disconnect();
        }
      } finally {
        if (mounted) setState(() => _deviceOpen = false);
      }
    }
  }

  Future<void> _scan() async {
    if (_busy) return;
    setState(() {
      _scanAction = true;
      _notice = null;
      _showSettings = false;
    });
    try {
      if (c.status.connection == ConnectionStateUi.scanning) {
        await c.stopScan();
      } else if (await c.ensurePermissions()) {
        if (mounted) await c.startScan();
      } else if (mounted) {
        setState(() {
          _notice = '请允许蓝牙及附近设备权限后重新扫描。';
          _showSettings = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _notice = '扫描未完成。请确认蓝牙已打开后重试。');
    } finally {
      if (mounted) setState(() => _scanAction = false);
    }
  }

  Future<void> _connect(ScanResult r) async {
    if (_busy) return;
    setState(() {
      _connectingId = r.device.remoteId.str;
      _notice = null;
    });
    try {
      await c.connect(r.device);
      final recovery = c.recovery;
      if (mounted &&
          recovery != null &&
          recovery.loader == r.device.remoteId.str) {
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => OtaRecoveryDialog(controller: c, record: recovery),
        );
      }
      if (mounted && c.status.connection == ConnectionStateUi.connected) {
        await _showDevice();
      }
    } catch (_) {
      if (mounted) setState(() => _notice = '连接失败，请靠近胸带后重试。');
    } finally {
      if (mounted) setState(() => _connectingId = null);
    }
  }

  Future<void> _demo() async {
    if (_busy) return;
    setState(() => _scanAction = true);
    try {
      if (c.status.connection == ConnectionStateUi.scanning) await c.stopScan();
      if (!mounted) return;
      c.setMockMode(true);
      await _showDevice();
    } finally {
      if (mounted) setState(() => _scanAction = false);
    }
  }

  Widget _firmwareNotice() => ValueListenableBuilder(
    valueListenable: _pending,
    builder: (context, event, _) {
      if (event == null) return const SizedBox.shrink();
      final file = event.file;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  file == null ? '无法打开升级包' : '已打开升级包',
                  style: AppTokens.section,
                ),
              ),
              IconButton(
                tooltip: file == null ? '关闭' : '移除升级包',
                onPressed: _pending.clear,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          if (file != null) ...[
            Text(file.name, style: AppTokens.body),
            const SizedBox(height: 4),
            const Text('连接设备后核对升级包，再确认升级。', style: AppTokens.caption),
          ] else
            Text(event.error!, style: AppTokens.body),
          const SizedBox(height: AppTokens.gap),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final scanning = c.status.connection == ConnectionStateUi.scanning;
    final results = c.scanResults;
    final message = _notice ?? c.status.lastError;
    return Scaffold(
      key: const ValueKey('scan-page'),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: AppTokens.maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(
                      vertical: AppTokens.gap,
                    ),
                    children: [
                      Padding(
                        padding: AppTokens.inset,
                        child: Row(
                          children: [
                            const Expanded(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text('连接设备', style: AppTokens.headline),
                              ),
                            ),
                            if (_updates case final AppUpdates updates)
                              ListenableBuilder(
                                listenable: updates,
                                builder: (context, _) => TextButton(
                                  onPressed: _busy
                                      ? null
                                      : () {
                                          if (!updates.busy &&
                                              updates.step != AppStep.ready &&
                                              updates.latest == null) {
                                            updates.check(manual: true);
                                          }
                                          Navigator.push<void>(
                                            context,
                                            MaterialPageRoute(
                                              builder: (_) => AppUpdatePage(
                                                updates: updates,
                                              ),
                                            ),
                                          );
                                        },
                                  child: Text(
                                    updates.notify ? '有新版本' : 'App 更新',
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Padding(
                        padding: AppTokens.inset,
                        child: Text(
                          '打开 $deviceModel，让手机靠近胸带。',
                          style: AppTokens.body,
                        ),
                      ),
                      RiderHeader(scanning: scanning),
                      const SizedBox(height: AppTokens.gap),
                      Padding(
                        padding: AppTokens.inset,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _firmwareNotice(),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    scanning ? '正在查找胸带…' : '附近的设备',
                                    style: AppTokens.section,
                                  ),
                                ),
                                if (!scanning || results.isNotEmpty)
                                  Text(
                                    '${results.length} 台',
                                    style: AppTokens.note,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (message != null) ...[
                              Text(message, style: AppTokens.body),
                              if (_showSettings)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton(
                                    onPressed: openAppSettings,
                                    child: const Text('打开设置'),
                                  ),
                                ),
                            ] else if (results.isEmpty && !scanning)
                              Text(
                                '未发现设备，点按下方按钮开始扫描。',
                                style: AppTokens.note.copyWith(
                                  color: AppTokens.slate,
                                ),
                              ),
                            for (final (i, r) in results.indexed) ...[
                              ScanSignal(
                                key: ValueKey(r.device.remoteId.str),
                                index: i + 1,
                                rssi: r.rssi,
                                connecting:
                                    _connectingId == r.device.remoteId.str,
                                onTap: _busy ? null : () => _connect(r),
                              ),
                              const Divider(),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.margin,
                    12,
                    AppTokens.margin,
                    18,
                  ),
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _scan,
                    icon: Icon(
                      scanning
                          ? Icons.stop_rounded
                          : Icons.bluetooth_searching_rounded,
                    ),
                    label: Text(scanning ? '停止扫描' : '扫描'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
