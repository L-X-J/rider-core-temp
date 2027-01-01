import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/app_info.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';
import 'package:icxl_rtemp_companion/ota/firmware_import.dart';
import 'package:icxl_rtemp_companion/ota/ota_checks.dart';
import 'package:icxl_rtemp_companion/ota/ota_updater.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/device_battery.dart';
import 'package:icxl_rtemp_companion/ui/ota_package_details.dart';
import 'package:icxl_rtemp_companion/ui/ota_progress.dart';
import 'package:icxl_rtemp_companion/ui/rider_header.dart';
import 'package:icxl_rtemp_companion/updates/firmware_updates.dart';
import 'package:icxl_rtemp_companion/updates/github_http.dart';
import 'package:icxl_rtemp_companion/updates/github_releases.dart';
import 'package:icxl_rtemp_companion/updates/release.dart';

class OtaPage extends StatefulWidget {
  const OtaPage({
    super.key,
    required this.controller,
    required this.target,
    this.source = const LocalFirmwareSource(),
    this.initialPackage,
    this.updates,
    this.pending,
  });

  final BleController controller;
  final OtaTarget target;
  final FirmwareSource source;
  final FirmwarePackage? initialPackage;
  final FirmwareUpdates? updates;
  final FirmwareInbox? pending;

  @override
  State<OtaPage> createState() => _OtaPageState();
}

class _OtaPageState extends State<OtaPage> {
  late OtaTarget _target = widget.target;
  FirmwarePackage? _package;
  DeviceStatus? _before;
  bool _picking = false;
  Download? _download;
  double _received = 0;
  bool _confirming = false;
  String? _error;
  OtaPhase? _phase;
  OtaChecks _checks = const {};
  double? _fraction;
  String? _revision;

  OtaStep _transferStep = OtaStep.pending;
  bool _retry = false;

  void _clearAttempt() {
    _retry = false;
    _checks = const {};
    _transferStep = OtaStep.pending;
    _fraction = null;
    _revision = null;
  }

  bool get _running => _phase != null;

  String? get _timeoutCommand {
    for (final entry in _checks.entries) {
      if (entry.value.state == OtaCheckState.timeout) {
        return entry.key.$2 == 0xe1 ? 'E1' : 'E2';
      }
    }
    return null;
  }

  bool get _verified =>
      !_running &&
      _error == null &&
      _revision != null &&
      _revision != _before?.firmwareVersion &&
      _revision == _package?.versionHint;

  @override
  void initState() {
    super.initState();
    _package = widget.initialPackage;
    widget.pending?.addListener(_import);
  }

  @override
  void dispose() {
    _download?.cancel();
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
      _clearAttempt();
      _package = event.file;
      _error = event.error;
    });
  }

  Future<void> _select() async {
    if (_picking || _running) return;
    setState(() {
      _clearAttempt();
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

  Future<void> _online(FirmwareUpdates updates, Release release) async {
    final controller = widget.controller;
    if (_picking ||
        _running ||
        _confirming ||
        controller.otaBlockReason(_target) != null ||
        release.firmwareBlock(
              controller.status.firmwareVersion,
              controller.updateIdentity,
            ) !=
            null) {
      return;
    }
    final task = Download((fraction) {
      if (mounted) setState(() => _received = fraction);
    });
    void cancelOnDisconnect() {
      if (controller.otaTarget != _target) task.cancel();
    }

    controller.addListener(cancelOnDisconnect);
    setState(() {
      _clearAttempt();
      _picking = true;
      _download = task;
      _received = 0;
      _error = null;
    });
    try {
      final file = await OnlineFirmwareSource(
        updates.releases.http,
        release,
        task,
      ).select();
      if (!mounted) return;
      final reason = controller.packageBlockReason(_target, file);
      if (reason != null) throw OtaException(reason);
      _package = file;
    } catch (e) {
      _error = switch (e) {
        UpdateError() => e.message,
        OtaException() => e.message,
        _ => '下载失败，请检查网络后重试。',
      };
    } finally {
      controller.removeListener(cancelOnDisconnect);
      if (mounted) {
        setState(() {
          _download = null;
          _picking = false;
        });
      }
    }
  }

  Widget _offer(FirmwareUpdates updates) {
    final release = updates.latest;
    final blocked = updates.blocked;
    final task = _download;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (release == null) ...[
          const Text('在线更新', style: AppTokens.section),
          const SizedBox(height: 8),
        ],
        if (blocked != null)
          Text(blocked)
        else if (task != null) ...[
          Text(
            '正在下载固件  ${(_received * 100).floor()}%',
            style: AppTokens.status,
          ),
          const SizedBox(height: 10),
          LinearProgressIndicator(value: _received),
          TextButton(onPressed: task.cancel, child: const Text('取消下载')),
        ] else ...[
          if (release != null) ...[
            Row(
              children: [
                const Icon(Icons.cloud_outlined, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '$deviceModel · ${release.sizeLabel} · GitHub Releases',
                    style: AppTokens.note,
                  ),
                ),
              ],
            ),
            if (release.notes.isNotEmpty)
              OtaDisclosure(
                title: const Text('更新内容', style: AppTokens.body),
                child: Text(release.notes),
              ),
            const Text('升级前请先导出记录。', style: AppTokens.note),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed:
                  _picking || widget.controller.otaBlockReason(_target) != null
                  ? null
                  : () => _online(updates, release),
              icon: const Icon(Icons.download_rounded),
              label: Text(_error == null ? '下载并核对固件' : '重新下载'),
            ),
          ],
          if (updates.message case final String text) Text(text),
          if (release == null)
            TextButton(
              onPressed: _picking || updates.checking
                  ? null
                  : () => updates.check(manual: true),
              child: Text(updates.checking ? '正在检查更新…' : '检查固件更新'),
            ),
        ],
        if (release == null) ...[
          const SizedBox(height: 16),
          const Divider(color: AppTokens.ruleLive),
          const SizedBox(height: 18),
        ],
      ],
    );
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
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(file.name, style: AppTokens.status),
            const SizedBox(height: 4),
            Text(_target.deviceId, style: AppTokens.note),
            const SizedBox(height: 18),
            const OtaPrecautions(),
            const SizedBox(height: 18),
            const Text('请核对型号和来源，先导出记录并断开码表。单备份升级中断可能需要有线恢复。'),
          ],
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
        controller.packageBlockReason(_target, file) != null) {
      return;
    }
    setState(() {
      _error = null;
      _clearAttempt();
      _before = controller.status;
      _phase = OtaPhase.connecting;
    });
    try {
      _revision = await controller.upgradeFirmware(
        _target,
        file,
        (phase, fraction) {
          if (!mounted) return;
          setState(() {
            _phase = phase;
            _fraction = fraction;
            // Preparation can reach 100%. Only SDK completion starts the
            // reboot path. Preflight recovery also emits restoring/verifying.
            _transferStep = switch (phase) {
              // The loader can run its own checks before the firmware.
              OtaPhase.checking => OtaStep.pending,
              OtaPhase.preparing || OtaPhase.writing => OtaStep.active,
              OtaPhase.restarting => OtaStep.done,
              _ => _transferStep,
            };
          });
        },
        onChecks: (checks) {
          if (mounted) setState(() => _checks = checks);
        },
      );
      _transferStep = OtaStep.done;
    } on OtaException catch (error) {
      _error = error.message;
      if (error is OtaRetryReady &&
          error.target.deviceId == _target.deviceId &&
          error.target == controller.otaTarget &&
          controller.status.firmwareVersion == _before?.firmwareVersion) {
        _target = error.target;
        _retry = true;
        if (_timeoutCommand case final command?) {
          _error = '$command 超时 · 已重新连接原设备';
        }
      }
      if (controller.otaTarget == _target) _before = null;
    } catch (_) {
      _error = '未能确认升级结果，请检查蓝牙连接和设备状态。';
    } finally {
      if (mounted) setState(() => _phase = null);
    }
  }

  Widget _sensor() {
    final phase = _phase;
    final value = _running ? _fraction : null;
    final Widget? display;
    if (value != null) {
      display = Text('${(value * 100).floor()}%', style: AppTokens.stat);
    } else if (phase != null) {
      display = Icon(phase.icon, size: 52);
    } else if (_before != null || _retry) {
      display = Icon(
        _verified
            ? Icons.check_rounded
            : _timeoutCommand != null
            ? Icons.timer_off_outlined
            : Icons.priority_high_rounded,
        size: 52,
      );
    } else {
      display = null;
    }
    return RiderHeader(detail: true, display: display, progress: value);
  }

  Widget _steps() {
    final current = _running ? OtaStep.active : OtaStep.warning;
    return OtaCheckSummary(
      _checks,
      transfer: _transferStep == OtaStep.active ? current : _transferStep,
      verification: _verified
          ? OtaStep.done
          : _transferStep == OtaStep.done
          ? current
          : OtaStep.pending,
    );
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
                builder: (context, _) => widget.controller.otaTarget == _target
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
                listenable: Listenable.merge([
                  widget.controller,
                  widget.updates,
                ]),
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
                            _sensor(),
                            const SizedBox(height: 18),
                            Padding(
                              padding: AppTokens.inset,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (_before != null || _retry) ...[
                                    Wrap(
                                      alignment: WrapAlignment.center,
                                      spacing: 16,
                                      children: [
                                        Text(
                                          status.deviceName ?? deviceModel,
                                          style: AppTokens.body.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          '$version → ${_package?.versionHint ?? '待核对'}',
                                          style: AppTokens.body,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                  ],
                                  if (_before == null)
                                    ..._selection(context, status)
                                  else if (_running)
                                    ..._transfer()
                                  else
                                    ..._result(),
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
    final blocked = file == null
        ? widget.controller.otaBlockReason(_target)
        : widget.controller.packageBlockReason(_target, file);
    final sameDevice = widget.controller.otaTarget == _target;
    final updates = sameDevice && file == null ? widget.updates : null;
    final nextVersion = file?.versionHint ?? updates?.latest?.tag.version;
    return [
      if (!_retry) ...[
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 10,
          children: [
            Text(
              status.deviceName ?? deviceModel,
              style: AppTokens.objectTitle,
            ),
            if (updates != null && updates.latest != null)
              IconButton(
                tooltip: '检查固件更新',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: _picking || updates.checking
                    ? null
                    : () => updates.check(manual: true),
              )
            else if (nextVersion == null)
              Text(
                '当前固件  ${status.firmwareVersion ?? '未读取'}',
                style: AppTokens.note,
              ),
          ],
        ),
        const SizedBox(height: 16),
        const Divider(color: AppTokens.ruleLive),
        const SizedBox(height: 18),
      ],
      if (blocked != null &&
          (file != null ||
              !sameDevice ||
              blocked != widget.updates?.blocked)) ...[
        Text(blocked, style: AppTokens.status),
        const SizedBox(height: 12),
      ],
      if (_error != null) ...[
        Text(
          _error!,
          style: AppTokens.status,
          textAlign: _retry ? TextAlign.center : TextAlign.start,
        ),
        const SizedBox(height: 18),
      ],
      if (_retry) ...[
        _steps(),
        const Divider(color: AppTokens.ruleLive),
        const SizedBox(height: 18),
      ],
      if (!_retry && nextVersion != null) ...[
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(status.firmwareVersion ?? '未读取', style: AppTokens.target),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 28,
                  semanticLabel: '升级到',
                ),
              ),
              Text(nextVersion, style: AppTokens.rowValue),
            ],
          ),
        ),
        const SizedBox(height: 22),
      ],
      if (updates != null) _offer(updates),
      if (file == null && updates?.latest == null) ...[
        Text('本地升级包', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        const Text('从手机中选择与设备型号匹配的 .ufw 文件。'),
      ],
      if (file != null) ...[
        OtaPackageDetails(file: file, deviceId: _target.deviceId),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            if (widget.updates != null)
              TextButton.icon(
                onPressed: _picking
                    ? null
                    : () => setState(() {
                        _clearAttempt();
                        _package = null;
                        _error = null;
                      }),
                icon: const Icon(Icons.cloud_outlined),
                label: const Text('返回在线更新'),
              ),
            TextButton.icon(
              onPressed: _picking || !sameDevice ? null : _select,
              icon: const Icon(Icons.folder_open_rounded),
              label: Text(_picking ? '读取中…' : '重新选择文件'),
            ),
          ],
        ),
        if (!_retry) ...[const SizedBox(height: 20), const OtaPrecautions()],
      ],
      if (status.firmwareVersion == '0.3.1-rc.1') ...[
        const SizedBox(height: 8),
        const Text('此版本曾在 0xE1 查询时超时。若再次出现，请检查设备端升级支持。'),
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
      if (widget.updates?.latest != null &&
          widget.controller.otaTarget == _target) {
        return TextButton.icon(
          onPressed: _picking ? null : _select,
          icon: const Icon(Icons.folder_open_rounded),
          label: const Text('选择本地文件'),
        );
      }
      return FilledButton.icon(
        style: style,
        onPressed: _picking || widget.controller.otaTarget != _target
            ? null
            : _select,
        icon: const Icon(Icons.folder_open_rounded),
        label: Text(_picking && _download == null ? '读取中…' : '选择本地文件'),
      );
    }
    return FilledButton.icon(
      style: style,
      onPressed:
          !_picking &&
              widget.controller.packageBlockReason(_target, _package!) == null
          ? _confirm
          : null,
      icon: Icon(
        _retry ? Icons.refresh_rounded : Icons.system_update_alt_rounded,
      ),
      label: Text(_retry ? '重试升级' : '开始升级'),
    );
  }

  List<Widget> _transfer() {
    final restoring =
        _transferStep != OtaStep.done &&
        (_phase == OtaPhase.restoring || _phase == OtaPhase.verifying);
    return [
      Semantics(
        liveRegion: true,
        child: Text(
          restoring
              ? '正在恢复原连接'
              : _phase!.label(
                  _fraction,
                  loader: _checks.keys.any((key) => key.$1),
                ),
          style: AppTokens.section,
          textAlign: TextAlign.center,
        ),
      ),
      const SizedBox(height: 20),
      if (_fraction == null) ...[
        const LinearProgressIndicator(),
        const SizedBox(height: 22),
      ],
      _steps(),
      const SizedBox(height: 22),
      const OtaPrecautions(),
    ];
  }

  List<Widget> _result() {
    return [
      Text(
        _error != null
            ? '升级未完成'
            : _verified
            ? '升级完成'
            : '固件版本待核对',
        style: AppTokens.objectTitle,
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 8),
      Text(
        _error ??
            (_verified
                ? '已重新连接，固件版本为 $_revision。'
                : _revision == null
                ? '请保持供电，重新连接核对版本。'
                : '设备报告版本 $_revision，请核对升级包。'),
        style: AppTokens.body,
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 20),
      _steps(),
      if (_error != null) const Text('保持供电，重新扫描原设备并核对原包。无法继续时请联系维护者有线恢复。'),
      const SizedBox(height: 16),
      OtaPackageDetails(file: _package!, deviceId: _target.deviceId),
    ];
  }
}
