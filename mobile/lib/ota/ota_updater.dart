import 'dart:async';

import 'package:flutter/services.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';

enum OtaPhase {
  connecting,
  authenticating,
  checking,
  preparing,
  reconnecting,
  writing,
  restarting,
  restoring,
  verifying,
}

typedef OtaProgress = void Function(OtaPhase phase, double? fraction);

/// The iOS transport explicitly confirmed that it never started the loader.
class OtaPreflightException extends OtaException {
  const OtaPreflightException(super.message);
}

typedef OtaRecovery = ({
  String original,
  String loader,
  String name,
  String digest,
});

/// Only the native SDK's terminal callback completes start. File-check and
/// loader progress can both reach 100% before the firmware has been applied.
class OtaUpdater {
  static const _channel = MethodChannel('com.icxl.rtemp/ota');
  static int _nextId = 0;
  static bool _active = false;

  static Future<OtaRecovery?> pending(
    String loader,
    List<List<int>> msd,
  ) async {
    if (_active) return null;
    try {
      final data = await _channel.invokeMapMethod<String, dynamic>('pending', {
        'id': 0,
        'device': loader,
        'manufacturer': msd.map(Uint8List.fromList).toList(),
      });
      if (data
          case {
            'original': final String original,
            'name': final String name,
            'digest': final String digest,
          }
          when original.isNotEmpty &&
              FirmwarePackage.versionFromName(name) != null &&
              RegExp(r'^[0-9a-f]{64}$').hasMatch(digest)) {
        return (original: original, loader: loader, name: name, digest: digest);
      }
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
    return null;
  }

  static Future<void> verified(String original, String digest) async {
    try {
      await _channel.invokeMethod<void>('verified', {
        'id': 0,
        'original': original,
        'digest': digest,
      });
    } on PlatformException {
      // Best-effort cache cleanup cannot invalidate a successful DIS read.
    } on MissingPluginException {
      return;
    }
  }

  Future<void> install(
    String deviceId,
    FirmwarePackage package,
    OtaProgress progress,
  ) => _run('start', {
    'device': deviceId,
    'name': package.name,
    'firmware': package.bytes,
  }, progress);

  // Only the native copy approved on the original application link can be used.
  Future<void> resume(OtaRecovery record, OtaProgress progress) =>
      _run('resume', {
        'device': record.loader,
        'original': record.original,
        'digest': record.digest,
      }, progress);

  Future<void> _run(
    String method,
    Map<String, Object> arguments,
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
        _channel.invokeMethod<bool>(method, {'id': id, ...arguments}),
        stalled.future,
      ]);
      if (success != true) throw const OtaException('未收到升级完成确认。');
    } on PlatformException catch (error) {
      final message = '${error.message ?? '升级失败'}（${error.code}）';
      if (error.details case {'beforeTransfer': true} when method == 'start') {
        throw OtaPreflightException(message);
      }
      throw OtaException(message);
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
