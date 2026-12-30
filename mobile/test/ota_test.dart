import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/ble/uuids.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/ota/compatibility.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';
import 'package:icxl_rtemp_companion/ota/firmware_import.dart';
import 'package:icxl_rtemp_companion/ota/ota_updater.dart';
import 'package:icxl_rtemp_companion/ui/ota_page.dart';
import 'package:icxl_rtemp_companion/ui/ota_recovery_dialog.dart';
import 'package:icxl_rtemp_companion/updates/firmware_updates.dart';
import 'package:icxl_rtemp_companion/updates/github_http.dart';

import 'release_fixture.dart';

const _target = (session: 1, deviceId: '11:22:33:44:55:66');
const _name = 'OCBT-T1-0.7.0.ufw';
Uint8List _bytes() => Uint8List(512)..setAll(496, 'JLUFW'.codeUnits);

class _Source implements FirmwareSource {
  @override
  Future<FirmwarePackage?> select() async =>
      FirmwarePackage.fromBytes(_name, _bytes());
}

class _Link extends BleController {
  @override
  OtaTarget? otaTarget = _target;
  @override
  DeviceStatus status = const DeviceStatus(
    connection: ConnectionStateUi.connected,
    batteryPercent: 75,
    firmwareVersion: '0.6.0',
  );

  @override
  String? updateModel = 'OCBT-T1';
  @override
  String? updateIdentity = FirmwarePolicy.identity;
  void dropLink() {
    otaTarget = null;
    notifyListeners();
  }

  final result = Completer<String?>();
  int starts = 0;
  FirmwarePackage? reviewed;
  OtaProgress? report;

  @override
  Future<String?> upgradeFirmware(
    OtaTarget target,
    FirmwarePackage package,
    OtaProgress progress,
  ) {
    starts++;
    reviewed = package;
    report = progress;
    progress(OtaPhase.checking, 1);
    return result.future;
  }

  @override
  Future<String?> resumeFirmware(OtaRecovery record, OtaProgress progress) {
    starts++;
    progress(OtaPhase.writing, 1);
    return result.future;
  }
}

void main() {
  test('scan includes the exact old name alongside the OCBT prefix', () {
    for (final name in ['OCBT-T1', 'OCBT-T2', 'ICXL-RTemp']) {
      expect(matchesDeviceName(name), isTrue, reason: name);
    }
    for (final name in [
      '',
      'XOCBT-T1',
      'ICXL-RTemp2',
      'XICXL-RTemp',
      'icxl-rtemp',
      'ICXL-',
    ]) {
      expect(matchesDeviceName(name), isFalse, reason: name);
    }
  });

  test(
    'legacy sensor can migrate to T1 without overriding an incompatible DIS',
    () async {
      String? target(String name, String? model, {bool hasModel = true}) =>
          FirmwarePolicy.updateTarget(
            advertisedName: name,
            hasModel: hasModel,
            reportedModel: model,
          );
      final link = _Link()
        ..updateModel = target('ICXL-RTemp', 'CoreTemp-Rider')
        ..updateIdentity = 'RCT1:unverified';
      final feed = Feed()..add('firmware-OCBT-T1-0.6.2');
      final updates = FirmwareUpdates(link, feed.repo);
      addTearDown(link.dispose);
      addTearDown(updates.dispose);
      await updates.check(manual: true);
      expect(updates.latest?.name, 'OCBT-T1-0.6.2.ufw');
      final file = FirmwarePackage.fromBytes('OCBT-T1-0.6.2.ufw', _bytes());
      expect(link.packageBlockReason(_target, file), isNull);
      link.updateIdentity = 'RCT1:legacy';
      expect(link.packageBlockReason(_target, file), isNotNull);
      expect(target('ICXL-RTemp', 'OCBT-T1'), 'OCBT-T1');
      expect(target('ICXL-RTemp', null, hasModel: false), 'OCBT-T1');
      for (final other in [
        target('ICXL-RTemp', null),
        target('ICXL-RTemp', 'OCBT-T2'),
        target('OCBT-T2', 'CoreTemp-Rider'),
        target('ICXL-RTemp2', 'CoreTemp-Rider'),
      ]) {
        expect(FirmwarePolicy.modelBlock(other), isNotNull);
      }
    },
  );

  test(
    'T1 local packages accept both historical names and reject other targets',
    () {
      final link = _Link()..updateIdentity = 'RCT1:unverified';
      addTearDown(link.dispose);
      for (final name in [
        _name,
        'OCBT-T1-v004-0.7.0.ufw',
        'rider-core-temp-v004-0.7.0.ufw',
      ]) {
        final file = FirmwarePackage.fromBytes(name, _bytes());
        expect(file.modelHint, 'OCBT-T1');
        expect(file.versionHint, '0.7.0');
        expect(link.packageBlockReason(_target, file), isNull, reason: name);
      }
      for (final name in [
        'OCBT-T2-0.7.0.ufw',
        'OCBT-T1-v003-0.7.0.ufw',
        'rider-core-temp-0.7.0.ufw',
        'rider-core-temp-v005-0.7.0.ufw',
      ]) {
        final file = FirmwarePackage.fromBytes(name, _bytes());
        expect(link.packageBlockReason(_target, file), isNotNull, reason: name);
      }
    },
  );

  test(
    'unknown or different device model blocks both local and online T1 updates',
    () async {
      for (final model in [null, '', 'OCBT-T2', 'OCBT-T1-Plus']) {
        final link = _Link()
          ..updateModel = model
          ..updateIdentity = null;
        final feed = Feed()..add('firmware-OCBT-T1-0.7.0');
        final updates = FirmwareUpdates(link, feed.repo);
        addTearDown(link.dispose);
        addTearDown(updates.dispose);
        expect(
          link.packageBlockReason(
            _target,
            FirmwarePackage.fromBytes(_name, _bytes()),
          ),
          isNotNull,
        );
        expect(updates.blocked, isNotNull);
        await updates.check(manual: true);
        expect(feed.requests, isEmpty);
      }
    },
  );

  testWidgets('another model gets one warning and no T1 offer', (tester) async {
    final link = _Link()..updateModel = 'OCBT-T2';
    link.status = link.status.copyWith(deviceName: 'OCBT-T2');
    final updates = FirmwareUpdates(link, Feed().repo);
    addTearDown(link.dispose);
    addTearDown(updates.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OtaPage(controller: link, target: _target, updates: updates),
      ),
    );
    expect(find.text('OCBT-T2'), findsOneWidget);
    expect(find.textContaining('不适用 OCBT-T1'), findsOneWidget);
    expect(find.text('下载并核对固件'), findsNothing);
  });

  testWidgets(
    'legacy local or imported packages cannot jump across the log layout',
    (tester) async {
      final link = _Link()..updateIdentity = null;
      link.status = link.status.copyWith(firmwareVersion: '0.4.9');
      addTearDown(link.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: OtaPage(
            controller: link,
            target: _target,
            initialPackage: FirmwarePackage.fromBytes(
              'rider-core-temp-v004-0.5.1.ufw',
              _bytes(),
            ),
          ),
        ),
      );
      expect(find.textContaining('有线方式迁移'), findsOneWidget);
      await tester.tap(find.text('开始升级'));
      await tester.pumpAndSettle();
      expect(find.text('确认升级'), findsNothing);
      expect(link.starts, 0);
    },
  );

  testWidgets(
    'unregistered device can review an online update before confirming',
    (tester) async {
      final link = _Link()..updateIdentity = 'RCT1:unverified';
      link.status = link.status.copyWith(firmwareVersion: '0.6.2');
      final feed = Feed()..add('firmware-OCBT-T1-0.7.0');
      final updates = FirmwareUpdates(link, feed.repo);
      addTearDown(link.dispose);
      addTearDown(updates.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: OtaPage(controller: link, target: _target, updates: updates),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(updates.blocked, isNull);
      expect(find.textContaining('OCBT-T1 ·'), findsOneWidget);
      expect(find.textContaining('v004'), findsNothing);
      await tester.ensureVisible(find.text('下载并核对固件'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('下载并核对固件'));
      await tester.pumpAndSettle();
      expect(link.starts, 0);
      expect(find.text('已校验在线固件'), findsOneWidget);
      await tester.tap(find.text('开始升级'));
      await tester.pumpAndSettle();
      expect(find.textContaining('单备份升级中断'), findsOneWidget);
      await tester.tap(find.text('确认升级'));
      await tester.pumpAndSettle();
      expect(link.starts, 1);
      expect(link.reviewed!.onlineMinimum, '0.5.0');
      link.otaTarget = null;
      link.result.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('固件版本待核对'), findsOneWidget);
      expect(find.text('升级完成'), findsNothing);
    },
  );

  test(
    'reject wrong file, missing trailer and oversize, freeze reviewed bytes',
    () {
      final bytes = _bytes();
      final error = throwsA(isA<OtaException>());
      expect(() => FirmwarePackage.fromBytes('image.fw', bytes), error);
      expect(() => FirmwarePackage.fromBytes(_name, Uint8List(0)), error);
      expect(
        () => FirmwarePackage.fromBytes(_name, bytes.sublist(0, 510)),
        error,
      );
      expect(
        () => FirmwarePackage.checkFile(_name, FirmwarePackage.maxBytes + 1),
        error,
      );
      final file = FirmwarePackage.fromBytes(_name, bytes);
      bytes[0] = 1;
      expect(file.bytes.first, 0);
      expect(() => file.bytes[0] = 1, throwsUnsupportedError);
      expect(file.versionHint, '0.7.0');
    },
  );

  testWidgets('firmware arriving after disconnect cannot enter review', (
    tester,
  ) async {
    final link = _Link();
    final feed = Feed()..add('firmware-OCBT-T1-0.7.0');
    final updates = FirmwareUpdates(link, feed.repo);
    addTearDown(link.dispose);
    addTearDown(updates.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OtaPage(controller: link, target: _target, updates: updates),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    final delayed = Completer<Reply>();
    feed.override = (_, _) => delayed.future;
    await tester.ensureVisible(find.text('下载并核对固件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下载并核对固件'));
    await tester.pump();
    expect(find.text('取消下载'), findsOneWidget);
    link.dropLink();
    delayed.complete(reply(_bytes()));
    await tester.pumpAndSettle();
    expect(find.text('已校验在线固件'), findsNothing);
    expect(find.text('开始升级'), findsNothing);
    expect(link.starts, 0);
  });

  testWidgets(
    'offline check leaves local review, confirmation and readback available',
    (tester) async {
      final link = _Link()..updateIdentity = null;
      final feed = Feed()
        ..override = (_, _) async => throw const SocketException('offline');
      final updates = FirmwareUpdates(link, feed.repo);
      addTearDown(link.dispose);
      addTearDown(updates.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: OtaPage(
            controller: link,
            target: _target,
            updates: updates,
            source: _Source(),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(updates.message, contains('网络'));
      for (final text in ['选择本地文件', '开始升级', '确认升级']) {
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }
      expect(link.starts, 1);
      expect(link.reviewed!.onlineMinimum, isNull);
      link.result.complete('0.7.0');
      await tester.pumpAndSettle();
      expect(find.text('升级完成'), findsOneWidget);
    },
  );

  test('external files must pass the same validation as picked files', () {
    for (final name in ['x.csv', '../fake.ufw', 'fake\u202e.ufw']) {
      expect(
        () => FirmwareImport.decode({'name': name, 'bytes': _bytes()}),
        throwsA(isA<OtaException>()),
      );
    }
    expect(
      () => FirmwareImport.decode({'name': _name, 'bytes': Uint8List(512)}),
      throwsA(isA<OtaException>()),
    );
    expect(
      () => FirmwareImport.decode({'error': '无法读取文件'}),
      throwsA(isA<OtaException>()),
    );
  });

  testWidgets(
    'external open cannot replace a confirmed package or trigger an early restart',
    (tester) async {
      final link = _Link()..updateIdentity = 'RCT1:unverified';
      final pending = FirmwareInbox();
      addTearDown(link.dispose);
      addTearDown(pending.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: OtaPage(controller: link, target: _target, pending: pending),
        ),
      );
      final file = FirmwareImport.decode({'name': _name, 'bytes': _bytes()});
      pending.receive(file);
      await tester.pumpAndSettle();
      pending.reject(const OtaException('升级包损坏'));
      await tester.pumpAndSettle();
      expect(find.text('升级包损坏'), findsOneWidget);
      expect(find.text('开始升级'), findsNothing);
      pending.receive(file);
      await tester.pumpAndSettle();
      expect(link.starts, 0);
      expect(find.text(_name), findsOneWidget);
      await tester.tap(find.text('开始升级'));
      await tester.pumpAndSettle();
      pending.receive(FirmwarePackage.fromBytes('other.UFW', _bytes()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认升级'));
      await tester.pumpAndSettle();
      expect(link.starts, 1);
      expect(link.reviewed, same(file));
      expect(find.textContaining('请重启设备'), findsNothing);
      link.result.complete('0.7.0');
      await tester.pumpAndSettle();
      expect(find.text('升级完成'), findsOneWidget);
      expect(find.textContaining('已重新连接'), findsOneWidget);
    },
  );

  testWidgets('only a verified preflight reconnect allows a manual retry', (
    tester,
  ) async {
    final link = _Link();
    addTearDown(link.dispose);
    final file = FirmwarePackage.fromBytes(_name, _bytes());
    await tester.pumpWidget(
      MaterialApp(
        home: OtaPage(controller: link, target: _target, initialPackage: file),
      ),
    );
    await tester.tap(find.text('开始升级'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认升级'));
    await tester.pumpAndSettle();
    final restored = (session: 2, deviceId: _target.deviceId);
    link.otaTarget = restored;
    link.result.completeError(OtaRetryReady('准备超时，已重新连接原设备', restored));
    await tester.pumpAndSettle();
    expect(find.textContaining('已重新连接原设备'), findsOneWidget);
    expect(find.text(_name), findsOneWidget);
    await tester.tap(find.text('开始升级'));
    await tester.pumpAndSettle();
    expect(find.text('确认升级'), findsOneWidget);
    expect(link.starts, 1);
    link.otaTarget = (session: 3, deviceId: _target.deviceId);
    await tester.tap(find.text('确认升级'));
    await tester.pumpAndSettle();
    expect(link.starts, 1);
  });

  testWidgets('a loader requires confirmation and a matching DIS readback', (
    tester,
  ) async {
    final link = _Link();
    addTearDown(link.dispose);
    final record = (
      original: 'original',
      loader: 'loader',
      name: _name,
      digest: FirmwarePackage.fromBytes(_name, _bytes()).sha256Hex,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) =>
                    OtaRecoveryDialog(controller: link, record: record),
              ),
              child: const Text('连接'),
            ),
          ),
        ),
      ),
    );
    for (final text in ['连接', '取消', '连接', '确认继续升级']) {
      expect(link.starts, 0);
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }
    expect(link.starts, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('100%'), findsOneWidget);
    expect(find.text('升级完成'), findsNothing);
    link.result.complete('0.6.0');
    await tester.pumpAndSettle();
    expect(find.text('固件版本待核对'), findsOneWidget);
  });

  testWidgets('failed transfer never asks the rider to reboot', (tester) async {
    final link = _Link();
    addTearDown(link.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OtaPage(
          controller: link,
          target: _target,
          initialPackage: FirmwarePackage.fromBytes(_name, _bytes()),
        ),
      ),
    );
    await tester.tap(find.text('开始升级'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认升级'));
    await tester.pumpAndSettle();
    link.otaTarget = null;
    link.result.completeError(const OtaException('升级超时'));
    await tester.pumpAndSettle();
    expect(find.text('升级未完成'), findsOneWidget);
    expect(find.textContaining('请重启设备'), findsNothing);
  });

  testWidgets('low battery or a replaced session prevents confirmed OTA', (
    tester,
  ) async {
    final link = _Link();
    addTearDown(link.dispose);
    link.status = link.status.copyWith(batteryPercent: 19);
    expect(link.otaBlockReason(_target), contains('20%'));
    link.status = link.status.copyWith(batteryPercent: 20);
    await tester.pumpWidget(
      MaterialApp(
        home: OtaPage(controller: link, target: _target, source: _Source()),
      ),
    );
    await tester.tap(find.text('选择本地文件'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('开始升级'));
    await tester.tap(find.text('开始升级'));
    await tester.pumpAndSettle();
    link.otaTarget = (session: 2, deviceId: _target.deviceId);
    await tester.tap(find.text('确认升级'));
    await tester.pumpAndSettle();
    expect(link.starts, 0);
  });

  testWidgets(
    'cancel never starts, 100% is not success, mismatched revision stays unverified',
    (tester) async {
      final link = _Link();
      addTearDown(link.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => OtaPage(
                    controller: link,
                    target: _target,
                    source: _Source(),
                  ),
                ),
              ),
              child: const Text('进入'),
            ),
          ),
        ),
      );
      for (final text in ['进入', '选择本地文件', '开始升级', '取消', '开始升级', '确认升级']) {
        expect(link.starts, 0);
        await tester.ensureVisible(find.text(text));
        await tester.tap(find.text(text));
        await tester.pumpAndSettle();
      }
      expect(link.starts, 1);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.textContaining('正在检查升级包'), findsOneWidget);
      link.report!(OtaPhase.preparing, 1);
      await tester.pumpAndSettle();
      expect(find.textContaining('正在传输引导程序'), findsOneWidget);
      expect(find.text('升级完成'), findsNothing);
      link.result.complete('0.4.0');
      await tester.pumpAndSettle();
      expect(find.text('固件版本待核对'), findsOneWidget);
    },
  );

  testWidgets(
    'preflight error is explicit and resume accepts no replacement bytes',
    (tester) async {
      const channel = MethodChannel('com.icxl.rtemp/ota');
      final messenger = tester.binding.defaultBinaryMessenger;
      final file = FirmwarePackage.fromBytes(_name, _bytes());
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'pending') {
          return {'original': 'known', 'name': _name, 'digest': file.sha256Hex};
        }
        throw PlatformException(
          code: 'timeout',
          details: {'beforeTransfer': true},
        );
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final updater = OtaUpdater();
      await expectLater(
        updater.install('known', file, (_, _) {}),
        throwsA(isA<OtaPreflightException>()),
      );
      expect(calls.first.arguments['name'], _name);
      final record = await OtaUpdater.pending('loader', []);
      await expectLater(
        updater.resume(record!, (_, _) {}),
        throwsA(
          allOf(isA<OtaException>(), isNot(isA<OtaPreflightException>())),
        ),
      );
      expect(calls.last.method, 'resume');
      expect(calls.last.arguments, {
        'device': 'loader',
        'original': 'known',
        'digest': file.sha256Hex,
        'id': isA<int>(),
      });
    },
  );

  testWidgets(
    'native timeout releases the session and later SDK errors keep the opcode',
    (tester) async {
      const channel = MethodChannel('com.icxl.rtemp/ota');
      final messenger = tester.binding.defaultBinaryMessenger;
      final file = FirmwarePackage.fromBytes(_name, _bytes());
      final pending = Completer<bool>();
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'release') return null;
        if (calls.length == 1) return pending.future;
        throw PlatformException(code: '0x3007 / 0xE1', message: '设备未响应');
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> run() =>
          OtaUpdater().install(_target.deviceId, file, (_, _) {});
      final timedOut = expectLater(run(), throwsA(isA<OtaException>()));
      await expectLater(run(), throwsA(isA<OtaException>()));
      await tester.pump(const Duration(seconds: 31));
      await timedOut;
      expect(calls.map((e) => e.method), ['start', 'release']);
      expect(calls.first.arguments['device'], _target.deviceId);
      expect(calls.first.arguments['firmware'], file.bytes);
      expect(calls.last.arguments['id'], calls.first.arguments['id']);
      pending.complete(true);
      await expectLater(
        run(),
        throwsA(
          isA<OtaException>().having(
            (e) => e.message,
            'message',
            contains('0x3007 / 0xE1'),
          ),
        ),
      );
    },
  );
}
