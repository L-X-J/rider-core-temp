import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';
import 'package:icxl_rtemp_companion/ota/firmware_import.dart';
import 'package:icxl_rtemp_companion/ota/ota_updater.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/device_battery.dart';
import 'package:icxl_rtemp_companion/ui/rider_header.dart';

class OtaPage extends StatefulWidget {
  const OtaPage({
    super.key,
    required this.controller,
    required this.target,
    this.source = const LocalFirmwareSource(),
    this.initialPackage,
    this.pending,
  });

  final BleController controller;
  final OtaTarget target;
  final FirmwareSource source;
  final FirmwarePackage? initialPackage;
  final FirmwareInbox? pending;

  @override
  State<OtaPage> createState() => _OtaPageState();
}

class _OtaPageState extends State<OtaPage> {
  FirmwarePackage? _package;
  DeviceStatus? _before;
  bool _picking = false;
  bool _confirming = false;
  String? _error;
  OtaPhase? _phase;
  double? _fraction;
  String? _revision;

  bool get _running => _phase != null;

  @override
  void initState() {
    super.initState();
    _package = widget.initialPackage;
    widget.pending?.addListener(_import);
  }

  @override
  void dispose() {
    widget.pending?.removeListener(_import);
    super.dispose();
  }

  void _import() {
    final event = widget.pending?.value;
    if (event == null || ModalRoute.of(context)?.isActive != true) return;
    widget.pending!.clear();
    // A new external file must never silently replace reviewed bytes under
    // a confirmation dialog, while a picker is up or during transfer.
    if (_running || _confirming || _picking || _before != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('当前升级流程尚未退出，请稍后重新打开文件。')));
      return;
    }
    setState(() {
      _package = event.file;
      _error = event.error;
    });
  }

  Future<void> _select() async {
    if (_picking || _running) return;
    setState(() {
      _picking = true;
      _error = null;
    });
    try {
      final selection = await widget.source.select();
      if (mounted && selection != null) _package = selection;
    } catch (error) {
      _package = null;
      _error = error is OtaException ? error.message : '无法读取文件，请将升级包存到手机后重新选择。';
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _confirm() async {
    final file = _package;
    if (file == null || _running || _picking || _confirming) return;
    _confirming = true;
    final controller = widget.controller;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('确认升级这台设备？'),
        scrollable: true,
        content: Text(
          '${widget.target.deviceId}\n${file.name}\n\n'
          '请确认固件来源和板型匹配。单备份升级中断可能需要有线恢复。'
          '请断开码表等其他连接，保持供电，升级时不要退出 App。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('确认升级'),
          ),
        ],
      ),
    );
    _confirming = false;
    if (!mounted ||
        proceed != true ||
        _running ||
        controller.otaBlockReason(widget.target) != null) {
      return;
    }
    setState(() {
      _error = null;
      _before = controller.status;
      _phase = OtaPhase.connecting;
    });
    try {
      _revision = await controller.upgradeFirmware(widget.target, file, (
        phase,
        fraction,
      ) {
        if (!mounted) return;
        setState(() {
          _phase = phase;
          _fraction = fraction;
        });
      });
    } on OtaException catch (error) {
      _error = error.message;
      if (controller.otaTarget == widget.target) _before = null;
    } catch (_) {
      _error = '未能确认升级结果，请检查蓝牙连接和设备状态。';
    } finally {
      if (mounted) setState(() => _phase = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_running,
      child: Scaffold(
        backgroundColor: AppTokens.live,
        appBar: AppBar(
          title: const FittedBox(fit: BoxFit.scaleDown, child: Text('固件升级')),
          automaticallyImplyLeading: false,
          actionsPadding: const EdgeInsets.only(right: AppTokens.margin),
          actions: [
            // Once OTA owns the connection, the saved level is no longer live.
            if (_before == null)
              ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) =>
                    widget.controller.otaTarget == widget.target
                    ? DeviceBattery(status: widget.controller.status)
                    : const SizedBox.shrink(),
              ),
          ],
          leading: _running
              ? null
              : Center(
                  child: IconButton.filled(
                    tooltip: '返回',
                    style: IconButton.styleFrom(
                      backgroundColor: AppTokens.disc,
                      foregroundColor: AppTokens.ink,
                      minimumSize: const Size.square(48),
                    ),
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: AppTokens.maxWidth),
              child: ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) {
                  final status = _before ?? widget.controller.status;
                  final version = status.firmwareVersion ?? '未读取';
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: ListView(
                          key: ValueKey((_before != null, _running, _package)),
                          padding: const EdgeInsets.only(bottom: AppTokens.gap),
                          children: [
                            const RiderHeader(detail: true),
                            const SizedBox(height: 18),
                            Padding(
                              padding: AppTokens.inset,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    status.deviceName ?? 'ICXL-RTemp',
                                    style: AppTokens.objectTitle,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    widget.target.deviceId,
                                    style: AppTokens.note,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    '${_before == null ? '当前固件' : '升级前固件'}  $version',
                                    style: AppTokens.body,
                                  ),
                                  const SizedBox(height: 16),
                                  const Divider(color: AppTokens.ruleLive),
                                  const SizedBox(height: 18),
                                  if (_before == null)
                                    ..._selection(context, status)
                                  else if (_running)
                                    ..._transfer()
                                  else
                                    ..._result(context),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!_running)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppTokens.margin,
                            12,
                            AppTokens.margin,
                            18,
                          ),
                          child: _action(),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _selection(BuildContext context, DeviceStatus status) {
    final theme = Theme.of(context);
    final file = _package;
    final blocked = widget.controller.otaBlockReason(widget.target);
    final sameDevice = widget.controller.otaTarget == widget.target;
    return [
      Text('本地升级包', style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      if (file == null)
        const Text('从手机文件中选择与这块 Rider 板匹配的 .ufw 文件。')
      else ...[
        Text(file.name, style: AppTokens.status),
        Text('${file.bytes.length} 字节', style: AppTokens.note),
        const SizedBox(height: 12),
        Text('SHA-256 · 请与发布方提供的值核对', style: AppTokens.note),
        SelectableText(
          file.sha256Hex,
          style: AppTokens.note.copyWith(fontFamily: 'monospace'),
        ),
      ],
      if (_error != null) Text(_error!, style: AppTokens.status),
      const SizedBox(height: 12),
      if (file != null)
        TextButton.icon(
          onPressed: _picking || !sameDevice ? null : _select,
          icon: const Icon(Icons.folder_open_rounded),
          label: Text(_picking ? '读取中…' : '重新选择文件'),
        ),
      const SizedBox(height: 24),
      const Text('升级会暂停采集并自动重连。请让手机靠近设备，保持此页打开。'),
      if (file != null && file.name.toLowerCase().contains('-v004-')) ...[
        const SizedBox(height: 8),
        const Text('v004 固件仅适用于装有 L2、C13 的 DC/DC 片内充电板。'),
      ],
      if (file?.versionHint == '0.5.0' &&
          !widget.controller.supportsHistory) ...[
        const SizedBox(height: 8),
        const Text('0.5.0 调整了 Flash 分区，旧版首次迁移建议使用有线烧录。'),
      ],
      if (status.firmwareVersion == '0.3.1-rc.1') ...[
        const SizedBox(height: 8),
        const Text('此版本曾在 0xE1 查询时超时。若再次出现，请检查设备端升级支持。'),
      ],
      if (blocked != null) ...[
        const SizedBox(height: 8),
        Text(blocked, style: AppTokens.status),
      ],
    ];
  }

  Widget _action() {
    final style = FilledButton.styleFrom(
      minimumSize: const Size(48, AppTokens.pinned),
    );
    if (_before != null) {
      return FilledButton.icon(
        style: style,
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.arrow_back_rounded),
        label: const Text('返回设备页'),
      );
    }
    if (_package == null) {
      return FilledButton.icon(
        style: style,
        onPressed: _picking || widget.controller.otaTarget != widget.target
            ? null
            : _select,
        icon: const Icon(Icons.folder_open_rounded),
        label: Text(_picking ? '读取中…' : '选择本地文件'),
      );
    }
    return FilledButton.icon(
      style: style,
      onPressed:
          !_picking && widget.controller.otaBlockReason(widget.target) == null
          ? _confirm
          : null,
      icon: const Icon(Icons.system_update_alt_rounded),
      label: const Text('开始升级'),
    );
  }

  List<Widget> _transfer() {
    final label = switch (_phase!) {
      OtaPhase.connecting => '正在连接升级服务',
      OtaPhase.authenticating => '正在认证设备',
      OtaPhase.checking => '正在检查升级包',
      OtaPhase.reconnecting => '正在重连升级设备',
      OtaPhase.writing => '正在传输固件',
      OtaPhase.verifying => '正在重连并读取固件版本',
    };
    final percent = _fraction == null ? null : '${(_fraction! * 100).floor()}%';
    return [
      Text(label, style: AppTokens.section, textAlign: TextAlign.center),
      if (percent != null)
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(percent, style: AppTokens.setting),
        ),
      const SizedBox(height: 14),
      LinearProgressIndicator(value: _fraction),
      const SizedBox(height: 16),
      Text(_package!.name),
      const SizedBox(height: 12),
      const Text('请勿关闭蓝牙、断开电源或退出 App。单个阶段达到 100% 后还需等待设备确认。'),
    ];
  }

  List<Widget> _result(BuildContext context) {
    final expected = _package!.versionHint;
    final previous = _before!.firmwareVersion;
    final verified =
        _revision != null &&
        _revision != previous &&
        (expected == null ? previous != null : _revision == expected);
    final theme = Theme.of(context);
    return [
      Text(
        _error != null
            ? '升级未完成'
            : verified
            ? '升级完成'
            : '固件版本待核对',
        style: theme.textTheme.titleLarge?.copyWith(
          color: _error == null
              ? theme.colorScheme.primary
              : theme.colorScheme.error,
        ),
      ),
      const SizedBox(height: 10),
      if (_error == null) ...[
        const Text('请重启设备，再连接核对版本。', style: AppTokens.status),
        const SizedBox(height: 12),
      ],
      Text(_package!.name),
      const SizedBox(height: 12),
      if (_error != null)
        Text('$_error\n请保持设备供电，重新连接后核对版本。如无法正常启动，请使用同板型的有线恢复镜像。')
      else if (_revision == null)
        const Text('升级服务已返回完成，但未读到设备版本。')
      else
        Text('设备报告的固件版本为 $_revision。${verified ? '' : '请核对升级包和设备版本。'}'),
    ];
  }
}
