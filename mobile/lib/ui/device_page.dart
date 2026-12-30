import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/app_info.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/ble/history_reader.dart';
import 'package:icxl_rtemp_companion/export/csv_exporter.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/ota/firmware_import.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/device_battery.dart';
import 'package:icxl_rtemp_companion/ui/ota_page.dart';
import 'package:icxl_rtemp_companion/updates/firmware_updates.dart';
import 'package:icxl_rtemp_companion/updates/github_releases.dart';
import 'package:icxl_rtemp_companion/ui/temperature_dial.dart';
import 'package:icxl_rtemp_companion/ui/status_panel.dart';
import 'package:icxl_rtemp_companion/ui/temp_chart.dart';

class DevicePage extends StatefulWidget {
  const DevicePage({
    super.key,
    required this.controller,
    required this.pending,
  });
  final FirmwareInbox pending;
  final BleController controller;
  @override
  State<DevicePage> createState() => _DevicePageState();
}

class _DevicePageState extends State<DevicePage> {
  final _exporter = CsvExporter();
  late final FirmwareUpdates _updates;
  bool _exporting = false;
  bool _leaving = false;
  String? _historyMessage;
  double? _progress;
  bool _cancelling = false;
  final _shareAnchor = GlobalKey();

  Rect? get _origin {
    final box = _shareAnchor.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  @override
  void initState() {
    super.initState();
    _updates = FirmwareUpdates(widget.controller, GitHubReleases.shared);
    widget.pending.addListener(_offerFirmware);
    WidgetsBinding.instance.addPostFrameCallback((_) => _offerFirmware());
  }

  // Opening a document only leads to review. Never interrupt a download or
  // push another route over an existing confirmation or upgrade.
  void _offerFirmware() {
    if (!mounted ||
        widget.pending.value == null ||
        _leaving ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (widget.pending.value?.error case final String error) {
      widget.pending.clear();
      _message(error);
      return;
    }
    if (_exporting) {
      _message('已收到升级包，导出结束后可核对。');
      return;
    }
    final target = widget.controller.otaTarget;
    if (target == null ||
        widget.controller.status.connection != ConnectionStateUi.connected) {
      _message('已保留升级包，请连接支持升级的胸带。');
      return;
    }
    _openOta(target);
  }

  void _openOta(OtaTarget target) {
    final file = widget.pending.value?.file;
    widget.pending.clear();
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => OtaPage(
          controller: widget.controller,
          target: target,
          initialPackage: file,
          updates: _updates,
          pending: widget.pending,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _updates.dispose();
    widget.pending.removeListener(_offerFirmware);
    if (_historyMessage != null) widget.controller.cancelHistory();
    super.dispose();
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> _exportHistory() async {
    if (_exporting) return;
    setState(() {
      _exporting = true;
      _cancelling = false;
      _historyMessage = '正在请求设备日志…';
    });
    try {
      final rows = await widget.controller.downloadHistory(
        onWaitForKey: () {
          if (!mounted) return;
          setState(() => _historyMessage = '请在 30 秒内短按一次设备电源键，确认读取日志。');
        },
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _progress = received / total;
            _historyMessage = '正在读取设备日志  ${(_progress! * 100).floor()}%';
          });
        },
      );
      if (!mounted || _leaving || _cancelling) return;
      if (rows.isEmpty) {
        _message('设备暂无日志，开机至少 5 秒后再试。');
        return;
      }
      setState(() => _historyMessage = '正在生成 CSV，共 ${rows.length} 条记录');
      await _exporter.exportHistory(rows, origin: _origin);
    } on HistoryException catch (error) {
      _message(error.message);
    } catch (_) {
      _message('设备日志导出失败，请检查蓝牙连接后重试。');
    } finally {
      if (mounted) {
        setState(() {
          _exporting = false;
          _historyMessage = null;
          _progress = null;
        });
        _offerFirmware();
      }
    }
  }

  void _leave() {
    if (_leaving ||
        ModalRoute.of(context)?.isCurrent != true ||
        !Navigator.of(context).canPop()) {
      return;
    }
    _leaving = true;
    Navigator.of(context).pop();
  }

  Future<void> _export() async {
    if (_exporting || widget.controller.samples.isEmpty) return;
    setState(() => _exporting = true);
    try {
      await _exporter.exportAndShare(
        widget.controller.samples,
        origin: _origin,
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('导出失败，请重试。')));
      }
    } finally {
      if (mounted) {
        setState(() => _exporting = false);
        _offerFirmware();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        final st = c.status;
        final mock = st.connection == ConnectionStateUi.mock;
        final live = st.connection == ConnectionStateUi.connected || mock;
        final target = c.otaTarget;
        final samples = c.samples;
        final latest = live && st.flags != null && samples.isNotEmpty
            ? samples.last
            : null;
        return Scaffold(
          key: const ValueKey('device-page'),
          backgroundColor: AppTokens.live,
          appBar: AppBar(
            automaticallyImplyLeading: false,
            toolbarHeight: MediaQuery.textScalerOf(context).scale(58) + 24,
            centerTitle: false,
            leadingWidth: 64,
            leading: Align(
              alignment: Alignment.centerRight,
              child: IconButton.filled(
                key: const ValueKey('disconnect-device'),
                tooltip: mock
                    ? '退出模拟'
                    : live
                    ? '断开连接'
                    : '返回设备',
                style: IconButton.styleFrom(
                  backgroundColor: AppTokens.disc,
                  foregroundColor: AppTokens.ink,
                  minimumSize: const Size.square(48),
                ),
                onPressed: _leave,
                icon: Icon(
                  live ? Icons.link_off_rounded : Icons.chevron_left_rounded,
                ),
              ),
            ),
            titleSpacing: 12,
            title: Column(
              key: _shareAnchor,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    st.deviceName ?? deviceModel,
                    style: AppTokens.objectTitle,
                  ),
                ),
                const SizedBox(height: 3),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    mock
                        ? '模拟数据'
                        : !live
                        ? '设备已断开'
                        : latest == null
                        ? '等待设备上报'
                        : '实时测量中',
                    style: AppTokens.body,
                  ),
                ),
              ],
            ),
            actionsPadding: const EdgeInsets.only(right: AppTokens.margin),
            actions: [if (live) DeviceBattery(status: st)],
          ),
          body: SafeArea(
            top: false,
            bottom: false,
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AppTokens.maxWidth,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (!live)
                          const Padding(
                            padding: AppTokens.inset,
                            child: Text(
                              '下方曲线保留本次记录。返回设备页可重新连接。',
                              style: AppTokens.body,
                            ),
                          ),
                        TemperatureDial(sample: latest, live: live),
                        const SizedBox(height: AppTokens.gap),
                        Padding(
                          padding: AppTokens.inset,
                          child: StatusPanel(status: st),
                        ),
                        if (!mock && live)
                          Padding(
                            padding: AppTokens.inset,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const Divider(color: AppTokens.ruleLive),
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  enabled: !_exporting && target != null,
                                  title: const Text(
                                    '固件升级',
                                    style: AppTokens.body,
                                  ),
                                  subtitle: ListenableBuilder(
                                    listenable: _updates,
                                    builder: (_, _) => Text(
                                      target == null
                                          ? '当前设备未提供 RCSP 升级服务'
                                          : _updates.latest != null
                                          ? '有新固件  ${st.firmwareVersion} → ${_updates.latest!.tag.version}'
                                          : _updates.checking
                                          ? '正在检查更新…'
                                          : _updates.blocked != null
                                          ? '在线升级不可用 · 查看原因及本地升级'
                                          : '检查更新或选择本地文件',
                                      style: AppTokens.note,
                                    ),
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                  ),
                                  onTap: target == null || _exporting
                                      ? null
                                      : () => _openOta(target),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: AppTokens.gap),
                      ],
                    ),
                  ),
                ),
                ColoredBox(
                  color: AppTokens.mint,
                  child: SafeArea(
                    top: false,
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: AppTokens.maxWidth,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppTokens.margin,
                            vertical: AppTokens.gap,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              TempChart(samples: samples),
                              const SizedBox(height: 20),
                              FilledButton.icon(
                                onPressed: _exporting || samples.isEmpty
                                    ? null
                                    : _export,
                                icon: const Icon(Icons.ios_share_rounded),
                                label: Text(
                                  _exporting && _historyMessage == null
                                      ? '正在导出…'
                                      : '导出当前曲线 CSV',
                                ),
                              ),
                              if (!mock && live) ...[
                                const SizedBox(height: AppTokens.gap),
                                Text('设备循环日志', style: AppTokens.section),
                                const SizedBox(height: 6),
                                Text(
                                  _cancelling && _historyMessage != null
                                      ? '正在取消…'
                                      : _historyMessage ??
                                            (c.supportsHistory
                                                ? '每 5 秒记录一次。导出设备中保留的全部记录，含未连接手机时的数据。'
                                                : '当前设备未提供日志服务，需固件 0.5.0 或更新版本。'),
                                  style: AppTokens.body,
                                ),
                                if (_progress != null) ...[
                                  const SizedBox(height: 10),
                                  LinearProgressIndicator(value: _progress),
                                ],
                                const SizedBox(height: 10),
                                if (_historyMessage == null)
                                  FilledButton.icon(
                                    key: const ValueKey('export-device-log'),
                                    onPressed: !_exporting && c.supportsHistory
                                        ? _exportHistory
                                        : null,
                                    icon: const Icon(
                                      Icons.file_download_outlined,
                                      size: 19,
                                    ),
                                    label: const Text('导出设备日志 CSV'),
                                  )
                                else if (_progress != 1)
                                  TextButton(
                                    onPressed: _cancelling
                                        ? null
                                        : () {
                                            setState(() => _cancelling = true);
                                            c.cancelHistory();
                                          },
                                    child: const Text('取消导出'),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
