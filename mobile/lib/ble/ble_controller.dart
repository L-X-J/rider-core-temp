import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:icxl_rtemp_companion/app_info.dart';
import 'package:icxl_rtemp_companion/ble/frame_parser.dart';
import 'package:icxl_rtemp_companion/ble/uuids.dart';
import 'package:icxl_rtemp_companion/ble/history_reader.dart';
import 'package:icxl_rtemp_companion/models/history_sample.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/models/temp_sample.dart';
import 'package:icxl_rtemp_companion/ota/compatibility.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';
import 'package:icxl_rtemp_companion/ota/ota_checks.dart';
import 'package:icxl_rtemp_companion/ota/ota_updater.dart';
import 'package:permission_handler/permission_handler.dart';

typedef OtaTarget = ({int session, String deviceId});

/// Only a verified reconnect after a failed preflight may rebind the review.
class OtaRetryReady extends OtaException {
  const OtaRetryReady(super.message, this.target);
  final OtaTarget target;
}

/// BLE + mock controller for OCBT devices.
///
/// Critical connect order: **requestMtu(247) before setNotifyValue(true)**
/// so the 41-byte notify payload is not fragmented on Android.
class BleController extends ChangeNotifier {
  BleController({FrameParser parser = const FrameParser()}) : _parser = parser;

  final FrameParser _parser;

  DeviceStatus _status = const DeviceStatus();
  DeviceStatus get status => _status;

  final List<TempSample> _samples = <TempSample>[];
  List<TempSample> get samples => List.unmodifiable(_samples);

  final StreamController<TempSample> _sampleController =
      StreamController<TempSample>.broadcast();
  Stream<TempSample> get sampleStream => _sampleController.stream;

  /// Rolling chart window (last 5 minutes).
  static const Duration chartWindow = Duration(minutes: 5);
  static const int maxSamples = 1200;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _history;
  bool get supportsHistory => _history != null;
  OtaTarget? _otaTarget;
  OtaTarget? get otaTarget => _otaTarget;
  OtaRecovery? _recovery;
  OtaRecovery? get recovery => _recovery;
  BluetoothCharacteristic? _batteryLevel;
  BluetoothCharacteristic? _identityChar;
  BluetoothCharacteristic? _modelChar;
  BluetoothCharacteristic? _revisionChar;
  String? _updateModel;
  // The display label has a default and cannot establish the device model.
  String? get updateModel => FirmwarePolicy.updateTarget(
    advertisedName: _device?.advName,
    hasModel: _modelChar != null,
    reportedModel: _updateModel,
  );
  String? _updateIdentity;
  String? get updateIdentity => _updateIdentity;
  bool get upgrading => _upgrading;
  bool _upgrading = false;
  int? _exportSession;
  bool _cancelRequested = false;
  StreamSubscription<List<ScanResult>>? _scanSub;
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  Timer? _mockTimer;
  Timer? _telemetryTimer;
  final Stopwatch _frameAge = Stopwatch();
  Future<void> _linkCleanup = Future<void>.value();
  int _session = 0;
  int _scanId = 0;
  bool _mockMode = false;
  bool get mockMode => _mockMode;

  final List<ScanResult> _scanResults = <ScanResult>[];
  List<ScanResult> get scanResults => List.unmodifiable(_scanResults);

  Future<bool> ensurePermissions() async {
    if (kIsWeb) return false;
    if (Platform.isIOS) return (await Permission.bluetooth.request()).isGranted;
    if (!Platform.isAndroid) return false;
    // On API <= 30 the permission plugin checks legacy BLUETOOTH for both
    // groups. flutter_blue_plus requests fine location when it starts the
    // legacy scan. API >= 31 needs only Nearby Devices.
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
    ].request();
    return statuses[Permission.bluetoothScan]?.isGranted == true &&
        statuses[Permission.bluetoothConnect]?.isGranted == true;
  }

  Future<void> startScan({
    Duration timeout = const Duration(seconds: 12),
  }) async {
    if (_mockMode || _disposed || _upgrading) return;
    await stopScan();
    if (_mockMode || _disposed || _upgrading) return;
    final scan = ++_scanId;
    _recovery = null;
    bool current() => !_disposed && !_mockMode && scan == _scanId;
    _scanResults.clear();
    _setStatus(
      _status.copyWith(
        connection: ConnectionStateUi.scanning,
        clearError: true,
      ),
    );

    final supported = await FlutterBluePlus.isSupported;
    if (!current()) return;
    if (!supported) {
      _setStatus(
        _status.copyWith(
          connection: ConnectionStateUi.disconnected,
          lastError: '此设备不支持蓝牙',
        ),
      );
      return;
    }

    try {
      await FlutterBluePlus.adapterState
          .where((s) => s == BluetoothAdapterState.on)
          .first
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      if (!current()) return;
      _setStatus(
        _status.copyWith(
          connection: ConnectionStateUi.disconnected,
          lastError: '请先打开蓝牙',
        ),
      );
      return;
    }

    if (!current()) return;

    _scanSub = FlutterBluePlus.onScanResults.listen(
      (results) {
        if (!current()) return;
        // Native keywords match substrings. Check the current advertisement
        // again so a cached OS name or a partial legacy name cannot pass.
        final filtered = results.where(
          (r) => matchesDeviceName(r.advertisementData.advName),
        );

        _scanResults
          ..clear()
          ..addAll(filtered);
        final seen = <String>{};
        _scanResults.retainWhere((r) => seen.add(r.device.remoteId.str));
        notifyListeners();
      },
      onError: (Object e) {
        if (!current()) return;
        // The plugin stops the scan when its result stream reports an error.
        _setStatus(
          _status.copyWith(
            connection: ConnectionStateUi.disconnected,
            lastError: '扫描错误: $e',
          ),
        );
      },
    );

    try {
      await FlutterBluePlus.startScan(
        timeout: timeout,
        withKeywords: const [kDeviceNamePrefix, legacyDeviceName],
        // The signal meter needs new RSSI even when the payload is unchanged.
        continuousUpdates: true,
        androidUsesFineLocation: false,
      );
    } catch (e) {
      if (!current()) return;
      final details = e.toString();
      final message = details.contains('ACCESS_FINE_LOCATION')
          ? '此 Android 版本扫描蓝牙需要定位权限，请在应用设置中允许后重试。'
          : details.contains('Location services are required')
          ? '此 Android 版本需要开启系统定位服务才能扫描附近设备。'
          : '无法开始扫描: $e';
      _setStatus(
        _status.copyWith(
          connection: ConnectionStateUi.disconnected,
          lastError: message,
        ),
      );
      return;
    }

    Future<void>.delayed(timeout, () {
      if (current() && _status.connection == ConnectionStateUi.scanning) {
        _setStatus(
          _status.copyWith(connection: ConnectionStateUi.disconnected),
        );
      }
    });
  }

  Future<void> stopScan() async {
    final scan = ++_scanId;
    final sub = _scanSub;
    _scanSub = null;
    await sub?.cancel();
    if (sub != null || _status.connection == ConnectionStateUi.scanning) {
      try {
        await FlutterBluePlus.stopScan();
      } catch (_) {}
    }
    if (!_disposed &&
        scan == _scanId &&
        _status.connection == ConnectionStateUi.scanning) {
      _setStatus(_status.copyWith(connection: ConnectionStateUi.disconnected));
    }
  }

  Future<void> connect(BluetoothDevice device) async {
    if (_mockMode || _disposed || _upgrading) return;
    await _connect(device);
  }

  Future<void> _connect(
    BluetoothDevice device, {
    bool afterOta = false,
    OtaProgress? progress,
  }) async {
    final session = ++_session;
    bool current() => !_disposed && !_mockMode && _session == session;
    await stopScan();
    if (!current()) return;
    await _releaseLink(disconnectDevice: true);
    if (!current()) return;

    _device = device;
    if (!afterOta) _samples.clear();
    _setStatus(
      DeviceStatus(
        connection: ConnectionStateUi.connecting,
        deviceName: matchesDeviceName(device.advName)
            ? device.advName
            : deviceModel,
      ),
    );
    var physicalLinkEstablished = false;
    _connSub = device.connectionState.listen((state) {
      if (current() &&
          state == BluetoothConnectionState.disconnected &&
          physicalLinkEstablished) {
        ++_session;
        unawaited(_releaseLink(disconnectDevice: false));
        _setStatus(
          DeviceStatus(
            deviceName: _status.deviceName,
            lastError: _status.connection == ConnectionStateUi.connected
                ? '设备已断开'
                : '连接失败: 设备已断开',
          ),
        );
      }
    });

    try {
      await device.connect(
        license: License.nonprofit,
        timeout: const Duration(seconds: 15),
        mtu: null,
      );
      if (!current()) return;
      physicalLinkEstablished = true;
      final services = await device.discoverServices();
      if (!current()) return;
      BluetoothCharacteristic? notifyChar;
      BluetoothCharacteristic? firmwareChar;
      BluetoothCharacteristic? batteryChar;
      for (final service in services) {
        if (service.uuid == kOtaServiceUuid &&
            service.characteristics.any(
              (c) =>
                  c.uuid == kOtaWriteUuid && c.properties.writeWithoutResponse,
            ) &&
            service.characteristics.any(
              (c) => c.uuid == kOtaNotifyUuid && c.properties.notify,
            )) {
          // Discovery only. The native updater claims AE02 after confirmation.
          _otaTarget = (session: session, deviceId: device.remoteId.str);
        }
        for (final c in service.characteristics) {
          if (c.uuid == kNotifyCharacteristicUuid) notifyChar = c;
          if (service.uuid == kHistoryServiceUuid &&
              c.uuid == kHistoryCharacteristicUuid &&
              c.properties.read &&
              c.properties.write) {
            _history = c;
          }
          if (service.uuid == kDeviceInformationServiceUuid) {
            if (c.uuid == kDeviceModelUuid) _modelChar = c;
            if (c.uuid == kFirmwareRevisionUuid && c.properties.read) {
              _revisionChar = firmwareChar = c;
            }
          }
          if (service.uuid == kUpdateIdentityService &&
              c.uuid == kUpdateIdentity &&
              c.properties.read) {
            _identityChar = c;
          }
          if (service.uuid == kBatteryServiceUuid &&
              c.uuid == kBatteryLevelUuid &&
              c.properties.read) {
            _batteryLevel = batteryChar = c;
          }
        }
      }
      if (notifyChar == null) {
        if (_otaTarget != null && services.length == 1) {
          // A single-bank loader has no telemetry, DIS or battery service.
          final loader = ++_session;
          await _releaseLink(disconnectDevice: true);
          if (_disposed || loader != _session) return;
          if (!afterOta && !kIsWeb && Platform.isIOS && !device.isConnected) {
            final adv = _scanResults
                .where((r) => r.device == device)
                .firstOrNull;
            final saved = await OtaUpdater.pending(
              device.remoteId.str,
              adv?.advertisementData.msd ?? const [],
            );
            if (_disposed || loader != _session) return;
            _recovery = saved;
          }
          _setStatus(
            DeviceStatus(
              deviceName: _status.deviceName,
              lastError: _recovery == null
                  ? '胸带处于升级模式，无法采集。请保持供电，用原升级包恢复。如无法继续，请联系维护者有线恢复。'
                  : '胸带处于升级模式。请保持供电，核对上次的升级包。',
            ),
          );
          return;
        }
        throw StateError('未找到通知特征 $kNotifyCharacteristicUuid');
      }
      // The debug frame needs ATT MTU >= 44. iOS negotiates automatically.
      if (!kIsWeb && Platform.isAndroid) {
        try {
          await device.requestMtu(247);
        } catch (e) {
          debugPrint('requestMtu(247) failed: $e');
        }
      }
      if (!current()) return;
      _notifySub = notifyChar.onValueReceived.listen((value) {
        if (current()) _onNotify(value);
      });
      await notifyChar.setNotifyValue(true);
      if (!current()) return;
      if (!device.isConnected) throw StateError('设备已断开');
      _setStatus(_status.copyWith(connection: ConnectionStateUi.connected));
      progress?.call(OtaPhase.verifying, null);
      final initial = _startTelemetry(
        device,
        firmwareChar,
        batteryChar,
        session,
      );
      if (afterOta) await initial;
    } catch (e) {
      if (!current()) return;
      ++_session;
      final cleanup = _releaseLink(disconnectDevice: true);
      _setStatus(
        DeviceStatus(deviceName: _status.deviceName, lastError: '连接失败: $e'),
      );
      await cleanup;
    }
  }

  /// A delayed GATT result must never populate a subsequent connection to
  /// the same device. Skip a poll if the previous one is still in flight.
  Future<void> _startTelemetry(
    BluetoothDevice device,
    BluetoothCharacteristic? firmware,
    BluetoothCharacteristic? battery,
    int session,
  ) async {
    bool current() => !_disposed && !_mockMode && _session == session;
    final elapsed = Stopwatch()..start();
    var nextMetadataReadMs = 0;
    Future<void> poll() async {
      if (!current()) return;
      final readMetadata = elapsed.elapsedMilliseconds >= nextMetadataReadMs;
      if (readMetadata) {
        nextMetadataReadMs = elapsed.elapsedMilliseconds + 60000;
      }
      if (readMetadata &&
          _otaTarget != null &&
          _modelChar != null &&
          _updateModel == null) {
        try {
          final model = utf8.decode(await _modelChar!.read(timeout: 4));
          if (!current()) return;
          _updateModel = model;
          // The original advertisement can still be cached after OTA.
          if (model == deviceModel && _status.deviceName == legacyDeviceName) {
            _setStatus(_status.copyWith(deviceName: deviceModel));
          } else {
            notifyListeners();
          }
        } catch (_) {
          if (!current()) return;
        }
      }
      if (readMetadata && _identityChar != null && _updateIdentity == null) {
        try {
          final id = ascii.decode(await _identityChar!.read(timeout: 4));
          if (!current()) return;
          _updateIdentity = id;
          notifyListeners();
        } catch (_) {
          if (!current()) return;
        }
      }
      if (readMetadata && firmware != null && _status.firmwareVersion == null) {
        try {
          final bytes = await firmware.read(timeout: 4);
          if (!current()) return;
          final revision = utf8.decode(bytes);
          if (revision.isNotEmpty) {
            _setStatus(_status.copyWith(firmwareVersion: revision));
          }
        } catch (e) {
          debugPrint('Firmware revision read failed: $e');
        }
      }
      if (!current()) return;
      int? dbm;
      try {
        final reading = await device.readRssi(timeout: 3);
        // HCI RSSI 127 means unavailable.
        if (reading >= -127 && reading <= 20) dbm = reading;
      } catch (e) {
        debugPrint('RSSI read failed: $e');
      }
      if (!current()) return;
      if (dbm != _status.rssiDbm) {
        _setStatus(_status.copyWith(rssiDbm: dbm, clearRssi: dbm == null));
      }
      if (readMetadata && battery != null && current()) {
        try {
          final value = await battery.read(timeout: 4);
          if (!current()) return;
          if (value.isNotEmpty && value.first <= 100) {
            _setStatus(_status.copyWith(batteryPercent: value.first));
          }
        } catch (e) {
          debugPrint('Battery read failed: $e');
        }
      }
    }

    var busy = false;
    Future<void> tick({bool initial = false}) async {
      if (!current()) return;
      // 2111 normally arrives every 200 ms. Loss of the debug stream is
      // unknown, distinct from a fresh frame reporting no incoming BPM.
      if (_frameAge.isRunning &&
          _frameAge.elapsed >= const Duration(seconds: 5)) {
        _frameAge.stop();
        _setStatus(_status.withoutLiveFrame());
      }
      if (busy || _exportSession == session || (_upgrading && !initial)) return;
      busy = true;
      await poll().whenComplete(() => busy = false);
    }

    if (!current()) return;
    _telemetryTimer = Timer.periodic(const Duration(seconds: 3), (_) => tick());
    await tick(initial: true);
  }

  void _onNotify(List<int> value) {
    final sample = _parser.parse(value);
    if (sample == null) return;
    _frameAge
      ..reset()
      ..start();
    _appendSample(sample);
    _setStatus(
      _status.copyWith(
        protocolVersion: sample.protocolVersion,
        flags: sample.flags,
        sequence: sample.sequence,
        quality: sample.quality,
        sensorStatus: sample.sensorStatus,
        temperatureState: sample.temperatureState,
        coreState: sample.coreState,
        chargeState: sample.chargeState,
        heartRateBpm: sample.heartRateBpm,
        clearHeartRate: sample.heartRateBpm == null,
        heartRateUsed: sample.heartRateUsed,
      ),
    );
  }

  void _appendSample(TempSample sample) {
    _samples.add(sample);
    if (!_sampleController.isClosed) {
      _sampleController.add(sample);
    }
    final cutoff = DateTime.now().subtract(chartWindow);
    while (_samples.isNotEmpty && _samples.first.timestamp.isBefore(cutoff)) {
      _samples.removeAt(0);
    }
    while (_samples.length > maxSamples) {
      _samples.removeAt(0);
    }
  }

  void cancelHistory() {
    _cancelRequested = true;
  }

  Future<List<HistorySample>> downloadHistory({
    required void Function() onWaitForKey,
    required void Function(int received, int total) onProgress,
  }) async {
    if (_upgrading) throw const HistoryException('正在升级固件');
    final session = _session;
    final link = _device;
    final history = _history;
    if (link == null || history == null) {
      throw const HistoryException('当前设备不支持历史日志');
    }
    if (_exportSession == session) throw const HistoryException('正在导出日志');
    _exportSession = session;
    _cancelRequested = false;
    bool current() => !_disposed && session == _session && link.isConnected;
    try {
      final rows =
          await HistoryReader(
            read: () => history.read(timeout: 5),
            write: (bytes) => history.write(bytes, timeout: 5),
            isConnected: current,
            mtu: link.mtuNow,
          ).download(
            cancelled: () => _cancelRequested,
            onWaitForKey: onWaitForKey,
            onProgress: onProgress,
          );
      if (!current()) throw const HistoryException('设备已断开，请重新连接后导出');
      if (_cancelRequested) throw const HistoryException('已取消导出');
      return rows;
    } finally {
      if (_exportSession == session) _exportSession = null;
    }
  }

  String? otaBlockReason(OtaTarget target) {
    if (_upgrading) return '正在升级固件。';
    if (_disposed ||
        mockMode ||
        status.connection != ConnectionStateUi.connected ||
        target != otaTarget) {
      return '设备连接已变化，请返回后重新连接。';
    }
    if (_exportSession == _session) return '请先完成或取消日志导出。';
    return FirmwarePolicy.modelBlock(updateModel) ?? _powerBlockReason();
  }

  String? packageBlockReason(OtaTarget target, FirmwarePackage file) =>
      otaBlockReason(target) ??
      FirmwarePolicy.packageBlock(
        current: status.firmwareVersion,
        profile: updateIdentity,
        target: file.versionHint,
        modelHint: file.modelHint,
        onlineMinimum: file.onlineMinimum,
      );

  String? _powerBlockReason() {
    if (status.chargeState == ChargeState.inputFault) return '供电异常，请检查充电连接。';
    final battery = status.batteryPercent;
    if (battery == null) return '等待读取设备电量。';
    if (battery < 20) return '电量不足 20%，请先充电。';
    return null;
  }

  /// Single-bank OTA reboots into a loader that may change its BLE address.
  /// The native updater manages that link. Read 2A26 from the original
  /// application endpoint after the SDK reports completion.
  Future<String?> upgradeFirmware(
    OtaTarget target,
    FirmwarePackage package,
    OtaProgress progress, {
    OtaCheckListener? onChecks,
  }) async {
    final reason = packageBlockReason(target, package);
    if (reason != null) throw OtaException(reason);
    final device = _device;
    if (device == null || !device.isConnected) {
      throw const OtaException('设备已断开，请重新连接。');
    }
    _upgrading = true;
    try {
      // Re-read on this same application GATT before handing it to the SDK.
      // A stale cached reading, failed read or a different session cannot pass.
      final String? model;
      final String revision;
      final String? identity;
      try {
        final modelChar = _modelChar;
        model = FirmwarePolicy.updateTarget(
          advertisedName: device.advName,
          hasModel: modelChar != null,
          reportedModel: modelChar == null
              ? null
              : utf8.decode(await modelChar.read(timeout: 4)),
        );
        revision = utf8.decode(await _revisionChar!.read(timeout: 4));
        identity = _identityChar == null
            ? null
            : ascii.decode(await _identityChar!.read(timeout: 4));
      } catch (_) {
        throw const OtaException('无法复核设备型号、固件版本或升级状态，请重新连接。');
      }
      if (_disposed ||
          target != _otaTarget ||
          !device.isConnected ||
          revision != status.firmwareVersion) {
        throw const OtaException('设备或版本已变化，请重新连接后核对。');
      }
      final profileError =
          FirmwarePolicy.modelBlock(model) ??
          FirmwarePolicy.profileBlock(identity);
      if (profileError != null) throw OtaException(profileError);
      // Normal telemetry caches 2A19 for a minute. Check power again at
      // confirmation, while the application GATT is still available.
      final List<int>? level;
      try {
        level = await _batteryLevel?.read(timeout: 4);
      } catch (_) {
        throw const OtaException('无法复核设备电量，请检查连接后重试。');
      }
      if (_disposed || target != _otaTarget || !device.isConnected) {
        throw const OtaException('设备已断开，请重新连接。');
      }
      if (level == null || level.length != 1 || level.first > 100) {
        throw const OtaException('设备未返回有效电量，请检查后重试。');
      }
      _setStatus(_status.copyWith(batteryPercent: level.first));
      final powerError = _powerBlockReason();
      if (powerError != null) throw OtaException(powerError);
      final handoff = ++_session;
      final cleanup = _releaseLink(disconnectDevice: true);
      _setStatus(DeviceStatus(deviceName: _status.deviceName));
      await cleanup;
      if (_disposed || _session != handoff || device.isConnected) {
        throw const OtaException('未能安全切换到升级连接，请重新连接设备。');
      }
      try {
        await OtaUpdater(
          onChecks: onChecks,
        ).install(target.deviceId, package, progress);
      } on OtaPreflightException catch (error) {
        if (!_disposed && _session == handoff) {
          progress(OtaPhase.restoring, null);
          await _connect(device, afterOta: true, progress: progress);
          final restored = otaTarget;
          if (!_disposed &&
              restored != null &&
              restored.deviceId == target.deviceId &&
              device.isConnected &&
              status.connection == ConnectionStateUi.connected &&
              status.firmwareVersion == revision &&
              updateModel == model &&
              updateIdentity == identity &&
              (_identityChar == null || identity != null)) {
            throw OtaRetryReady('${error.message}。已重新连接原设备，请确认后重试。', restored);
          }
        }
        rethrow;
      }
      return await _restoreAfterOta(
        device,
        handoff,
        progress,
        package.versionHint,
        package.sha256Hex,
      );
    } finally {
      _upgrading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> resumeFirmware(
    OtaRecovery record,
    OtaProgress progress, {
    OtaCheckListener? onChecks,
  }) async {
    if (_disposed ||
        _mockMode ||
        _upgrading ||
        _exportSession != null ||
        _device != null ||
        _recovery != record ||
        kIsWeb ||
        !Platform.isIOS) {
      throw const OtaException('升级连接已变化，请重新扫描原设备。');
    }
    _upgrading = true;
    _recovery = null;
    final handoff = ++_session;
    try {
      await OtaUpdater(onChecks: onChecks).resume(record, progress);
      return await _restoreAfterOta(
        BluetoothDevice.fromId(record.original),
        handoff,
        progress,
        FirmwarePackage.versionFromName(record.name),
        record.digest,
      );
    } finally {
      _upgrading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<String?> _restoreAfterOta(
    BluetoothDevice device,
    int handoff,
    OtaProgress progress,
    String? expected,
    String digest,
  ) async {
    progress(OtaPhase.restarting, null);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (_disposed || _session != handoff) return null;
    for (var attempt = 0; attempt < 3 && !_disposed; attempt++) {
      progress(OtaPhase.restoring, null);
      await _connect(device, afterOta: true, progress: progress);
      if (_disposed) return null;
      if (_device == device &&
          device.isConnected &&
          _status.connection == ConnectionStateUi.connected) {
        // An upgrade can introduce 2131 on a previously unregistered unit.
        if (_identityChar != null && updateIdentity == null) {
          throw const OtaException('重连后无法读取升级状态，请重新连接并核对版本。');
        }
        final error =
            FirmwarePolicy.modelBlock(updateModel) ??
            FirmwarePolicy.profileBlock(updateIdentity);
        if (error != null) throw OtaException(error);
        final version = _status.firmwareVersion;
        if (version != null) {
          if (!kIsWeb && Platform.isIOS && version == expected) {
            await OtaUpdater.verified(device.remoteId.str, digest);
          }
          return version;
        }
      }
      if (attempt < 2) await Future<void>.delayed(const Duration(seconds: 2));
    }
    return null;
  }

  Future<void> _releaseLink({required bool disconnectDevice}) {
    _recovery = null;
    _otaTarget = null;
    _batteryLevel = null;
    _identityChar = null;
    _modelChar = null;
    _updateModel = null;
    _revisionChar = null;
    _updateIdentity = null;
    _history = null;
    _frameAge.stop();
    _telemetryTimer?.cancel();
    _telemetryTimer = null;
    final notify = _notifySub;
    final conn = _connSub;
    final device = _device;
    _notifySub = null;
    _connSub = null;
    _device = null;
    if (device == null && notify == null && conn == null) return _linkCleanup;
    // Wait for the physical disconnect before reconnecting, even on a quick
    // switch through demo mode to the same peripheral.
    return _linkCleanup = _linkCleanup
        .then((_) async {
          try {
            await notify?.cancel();
            await conn?.cancel();
          } finally {
            if (disconnectDevice && device != null) {
              await device.disconnect();
            }
          }
        })
        .catchError((Object e) {
          debugPrint('Disconnect failed: $e');
        });
  }

  Future<void> disconnect({bool clearSamples = false}) async {
    if (_upgrading) return;
    ++_session;
    _stopMock();
    _mockMode = false;
    final cleanup = _releaseLink(disconnectDevice: true);
    if (clearSamples) _samples.clear();
    _setStatus(const DeviceStatus());
    await cleanup;
  }

  // ── Mock / offline demo ──────────────────────────────────────────

  void setMockMode(bool enabled) {
    if (_disposed || _upgrading || _mockMode == enabled) return;
    ++_session;
    _mockMode = enabled;
    if (enabled) {
      unawaited(stopScan());
      unawaited(_releaseLink(disconnectDevice: true));
      _samples.clear();
      _startMock();
    } else {
      _stopMock();
      _setStatus(const DeviceStatus());
      _samples.clear();
    }
  }

  void _startMock() {
    _stopMock();
    _setStatus(
      const DeviceStatus(
        connection: ConnectionStateUi.mock,
        deviceName: '$deviceModel (Mock)',
        batteryPercent: 87,
      ),
    );
    final rng = Random(42);
    var t = 0.0;
    _mockTimer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      t += 0.2;
      // Sine-ish physiology around body temperature.
      final core = 36.6 + 0.3 * sin(t / 20) + rng.nextDouble() * 0.04;
      final skin = core - 0.8 + 0.15 * sin(t / 8) + rng.nextDouble() * 0.05;
      final raw = skin + 0.2 * sin(t / 3) + (rng.nextDouble() - 0.5) * 0.15;

      // Occasionally inject 0x7FFF gaps (~2%).
      final gap = rng.nextDouble() < 0.02;
      final missingSensor = gap && rng.nextBool();
      final missingSkin = gap && rng.nextBool();
      final frame = FrameParser.buildMockFrame(
        protocolVersion: 2,
        flags:
            0x20 |
            (missingSensor ? 0 : 0x01) |
            (missingSkin ? 0 : 0x06) |
            (gap ? 0 : 0x18),
        heartRateBpm: (132 + 12 * sin(t / 13)).round(),
        heartRateUsed: !gap,
        quality: 3,
        sensorStatus: 0,
        temperatureState: 3,
        coreState: gap ? 1 : 2,
        sequence: t.floor(),
        sensorRawC: raw,
        skinFilteredC: skin,
        coreC: core,
        invalidateSensor: missingSensor,
        invalidateSkin: missingSkin,
        invalidateCore: gap,
      );
      _onNotify(frame);
    });
  }

  void _stopMock() {
    _mockTimer?.cancel();
    _mockTimer = null;
  }

  void clearSamples() {
    _samples.clear();
    if (!_disposed) notifyListeners();
  }

  bool _disposed = false;

  void _setStatus(DeviceStatus s) {
    _status = s;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopMock();
    ++_session;
    unawaited(_releaseLink(disconnectDevice: true));
    unawaited(stopScan());
    if (!_sampleController.isClosed) {
      _sampleController.close();
    }
    super.dispose();
  }
}
