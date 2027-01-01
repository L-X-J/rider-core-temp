import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';
import 'package:icxl_rtemp_companion/ota/ota_checks.dart';
import 'package:icxl_rtemp_companion/ota/ota_updater.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/ota_package_details.dart';
import 'package:icxl_rtemp_companion/ui/ota_progress.dart';

class OtaRecoveryDialog extends StatefulWidget {
  const OtaRecoveryDialog({
    super.key,
    required this.controller,
    required this.record,
  });

  final BleController controller;
  final OtaRecovery record;

  @override
  State<OtaRecoveryDialog> createState() => _OtaRecoveryDialogState();
}

class _OtaRecoveryDialogState extends State<OtaRecoveryDialog> {
  OtaPhase? _phase;
  OtaChecks _checks = const {};
  double? _fraction;
  String? _result;
  String? _message;

  Future<void> _resume() async {
    if (_phase != null || _result != null) return;
    setState(() => _phase = OtaPhase.connecting);
    try {
      final revision = await widget.controller.resumeFirmware(
        widget.record,
        (phase, fraction) {
          if (!mounted) return;
          setState(() {
            _phase = phase;
            _fraction = fraction;
          });
        },
        onChecks: (checks) {
          if (mounted) setState(() => _checks = checks);
        },
      );
      final expected = FirmwarePackage.versionFromName(widget.record.name);
      final verified = revision != null && revision == expected;
      _result = verified ? '升级完成' : '固件版本待核对';
      _message = revision == null
          ? '未读到原设备版本，请保持供电，重新连接核对。'
          : '原设备报告版本 $revision，目标版本 $expected。';
    } catch (error) {
      _result = '升级未完成';
      final detail = error is OtaException ? error.message : '未能确认升级结果。';
      _message = '$detail\n保持供电，重新扫描。无法继续时请联系维护者有线恢复。';
    } finally {
      if (mounted) setState(() => _phase = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    final running = _phase != null;
    return PopScope(
      canPop: !running,
      child: AlertDialog(
        scrollable: true,
        title: Text(_result ?? (running ? '正在继续升级' : '继续上次升级？')),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(record.name, style: AppTokens.status),
            const SizedBox(height: 12),
            if (_checks.isNotEmpty) OtaCheckSummary(_checks),
            if (_message case final String message)
              Text(message)
            else if (_phase case final OtaPhase phase) ...[
              Text(phase.label(_fraction, loader: true)),
              const SizedBox(height: 12),
              LinearProgressIndicator(value: _fraction),
              if (_fraction case final double value)
                Text('${(value * 100).floor()}%'),
              const SizedBox(height: 12),
              const OtaPrecautions(),
            ] else ...[
              Text('原设备\n${record.original}', style: AppTokens.note),
              OtaDisclosure(
                title: const Text('核对原包 SHA-256', style: AppTokens.note),
                child: SelectableText(record.digest, style: AppTokens.note),
              ),
              const SizedBox(height: 12),
              const OtaPrecautions(),
              const SizedBox(height: 12),
              const Text('无法读取电量，请接好电源并断开其他连接。仅继续原包，中断可能需要有线恢复。'),
            ],
          ],
        ),
        actions: running
            ? null
            : [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(_result == null ? '取消' : '关闭'),
                ),
                if (_result == null)
                  FilledButton(onPressed: _resume, child: const Text('确认继续升级')),
              ],
      ),
    );
  }
}
