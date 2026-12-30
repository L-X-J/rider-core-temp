import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/ota/compatibility.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';
import 'package:icxl_rtemp_companion/ota/firmware_import.dart';
import 'package:icxl_rtemp_companion/ota/ota_updater.dart';
import 'package:icxl_rtemp_companion/ui/ota_page.dart';
import 'package:icxl_rtemp_companion/updates/firmware_updates.dart';
import 'package:icxl_rtemp_companion/updates/github_http.dart';

import 'release_fixture.dart';

const _target = (session: 1, deviceId: '11:22:33:44:55:66');
const _name = 'rider-core-temp-v004-0.7.0.ufw';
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
  String? updateIdentity = FirmwarePolicy.identity;
  void dropLink() {
    otaTarget = null;
    notifyListeners();
  }

  final result = Completer<String?>();
  int starts = 0;
  FirmwarePackage? reviewed;

  @override
  Future<String?> upgradeFirmware(
    OtaTarget target,
    FirmwarePackage package,
    OtaProgress progress,
  ) {
    starts++;
    reviewed = package;
    progress(OtaPhase.checking, 1);
    return result.future;
  }
}

void main() {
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
    'online source only opens review and never starts the SDK on download',
    (tester) async {
      final link = _Link();
      final feed = Feed()..add('firmware-v004-0.7.0');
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
    final feed = Feed()..add('firmware-v004-0.7.0');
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
      final link = _Link();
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
      final link = _Link();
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
      expect(find.text('升级完成'), findsNothing);
      link.result.complete('0.4.0');
      await tester.pumpAndSettle();
      expect(find.text('固件版本待核对'), findsOneWidget);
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
