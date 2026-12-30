import 'dart:async';

import 'package:flutter/services.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';

enum OtaPhase {
  connecting,
  authenticating,
  checking,
  reconnecting,
  writing,
  restarting,
  restoring,
  verifying,
}

typedef OtaProgress = void Function(OtaPhase phase, double? fraction);

/// Only the native SDK's terminal callback completes start. File-check and
/// loader progress can both reach 100% before the firmware has been applied.
class OtaUpdater {
  static const _channel = MethodChannel('com.icxl.rtemp/ota');
  static int _nextId = 0;
  static bool _active = false;

  Future<void> install(
    String deviceId,
    FirmwarePackage package,
    OtaProgress progress,
  ) async {
    if (_active) throw const OtaException('已有升级正在进行。');
    _active = true;
    final id = ++_nextId;
    final stalled = Completer<bool?>();
    Timer? watchdog;
    void report(OtaPhase phase, double? fraction) {
      watchdog?.cancel();
      watchdog = Timer(
        Duration(
          seconds: switch (phase) {
            OtaPhase.connecting || OtaPhase.authenticating => 30,
            _ => 90,
          },
        ),
        () => stalled.completeError(const OtaException('升级长时间没有响应，请检查设备状态。')),
      );
      progress(phase, fraction);
    }

    try {
      _channel.setMethodCallHandler((call) async {
        final event = call.arguments;
        if (call.method != 'progress' ||
            event is! Map ||
            event['id'] != id ||
            stalled.isCompleted) {
          return;
        }
        final phase = OtaPhase.values.asNameMap()[event['phase']];
        final value = event['fraction'];
        if (phase != null) {
          report(
            phase,
            value is num && value.isFinite
                ? value.toDouble().clamp(0.0, 1.0)
                : null,
          );
        }
      });
      report(OtaPhase.connecting, null);
      final success = await Future.any([
        _channel.invokeMethod<bool>('start', {
          'id': id,
          'device': deviceId,
          'firmware': package.bytes,
        }),
        stalled.future,
      ]);
      if (success != true) throw const OtaException('未收到升级完成确认。');
    } on PlatformException catch (error) {
      throw OtaException('${error.message ?? '升级失败'}（${error.code}）');
    } on MissingPluginException {
      throw const OtaException('此平台未提供杰理 OTA 服务。');
    } finally {
      watchdog?.cancel();
      _channel.setMethodCallHandler(null);
      try {
        if (stalled.isCompleted) {
          await _channel
              .invokeMethod<void>('release', {'id': id})
              .timeout(const Duration(seconds: 5));
        }
      } finally {
        _active = false;
      }
    }
  }
}
