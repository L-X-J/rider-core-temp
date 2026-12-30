import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/device_battery.dart';
import 'package:icxl_rtemp_companion/ui/scan_page.dart';
import 'package:icxl_rtemp_companion/ui/scan_signal.dart';
import 'package:icxl_rtemp_companion/ui/status_labels.dart';
import 'package:icxl_rtemp_companion/ui/status_panel.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/models/temp_sample.dart';

// Model the two events of a manual physical disconnect: the link listener
// notifies immediately, then the plugin's disconnect Future completes later.
class _TestLink extends BleController {
  bool connected = false;
  int disconnects = 0;

  @override
  DeviceStatus get status => DeviceStatus(
    connection: connected
        ? ConnectionStateUi.connected
        : ConnectionStateUi.disconnected,
    deviceName: 'OCBT-test',
  );
  @override
  List<ScanResult> get scanResults => [
    ScanResult(
      device: BluetoothDevice.fromId('11:22:33:44:55:66'),
      advertisementData: AdvertisementData(
        advName: 'OCBT-test',
        txPowerLevel: null,
        appearance: null,
        connectable: true,
        manufacturerData: {},
        serviceData: {},
        serviceUuids: [],
      ),
      rssi: -61,
      timeStamp: DateTime(2026),
    ),
  ];
  @override
  Future<void> connect(BluetoothDevice device) async {
    connected = true;
    notifyListeners();
  }

  @override
  Future<void> disconnect({bool clearSamples = false}) async {
    disconnects++;
    connected = false;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 30));
  }
}

void main() {
  testWidgets(
    'disconnect and system back each leave the scan route available',
    (tester) async {
      final controller = _TestLink();
      final navigator = GlobalKey<NavigatorState>();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          theme: buildAppTheme(),
          home: ScanPage(controller: controller),
        ),
      );

      expect(find.text('体验模拟设备'), findsNothing);
      expect(find.text('OCBT-test'), findsNothing);
      expect(find.textContaining('OCBT-T1'), findsOneWidget);
      expect(find.text('11:22:33:44:55:66'), findsNothing);
      expect(find.textContaining('dBm'), findsNothing);
      final device = find.byType(ScanSignal);
      final leave = find.byKey(const ValueKey('disconnect-device'));
      await tester.pumpAndSettle();
      for (final useBack in [false, true]) {
        await tester.ensureVisible(device);
        await tester.tap(device);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        expect(find.byKey(const ValueKey('device-page')), findsOneWidget);
        if (useBack) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(leave);
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(controller.mockMode, isFalse);
        expect(find.byKey(const ValueKey('scan-page')), findsOneWidget);
        expect(navigator.currentState!.canPop(), isFalse);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('manual disconnect handles the link event and completion once', (
    tester,
  ) async {
    final controller = _TestLink();
    addTearDown(controller.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        home: ScanPage(controller: controller),
      ),
    );
    final entry = find.byType(ScanSignal);
    await tester.ensureVisible(entry);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    final leave = find.byKey(const ValueKey('disconnect-device'));
    expect(leave, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(DeviceBattery),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('暂未读取胸带电量'), findsOneWidget);
    await tester.tap(leave);
    await tester.pumpAndSettle();
    expect(controller.disconnects, 1);
    expect(find.byKey(const ValueKey('scan-page')), findsOneWidget);
    expect(navigator.currentState!.canPop(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'device diagnostics show received values and independent HR use',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: StatusPanel(
              status: const DeviceStatus(
                connection: ConnectionStateUi.connected,
                deviceName: 'OCBT-T1',
                batteryPercent: 80,
                firmwareVersion: '0.3.0',
                flags: 0x20,
                heartRateBpm: 148,
                heartRateUsed: false,
                rssiDbm: -63,
                sensorStatus: 0,
                temperatureState: 3,
                coreState: 2,
              ),
            ),
          ),
        ),
      );

      expect(find.text('0.3.0'), findsOneWidget);
      expect(find.text('148 BPM', findRichText: true), findsOneWidget);
      expect(find.text('尚未用于估算'), findsOneWidget);
      expect(find.text('-63 dBm', findRichText: true), findsOneWidget);
      expect(find.text('电量'), findsNothing);
      expect(find.text('80%'), findsNothing);
      await tester.tap(find.text('传感器诊断'));
      await tester.pumpAndSettle();
      expect(find.text('可信皮温'), findsOneWidget);
      expect(find.text('就绪'), findsOneWidget);
    },
  );

  testWidgets(
    'live charge state clears on a stale stream without losing 2A19',
    (tester) async {
      Future<void> show(DeviceStatus status) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(actions: [DeviceBattery(status: status)]),
          ),
        ),
      );

      const status = DeviceStatus(
        connection: ConnectionStateUi.connected,
        batteryPercent: 80,
        chargeState: ChargeState.charging,
      );
      await show(status.copyWith(rssiDbm: -53));
      expect(find.text('80%'), findsOneWidget);
      expect(find.byIcon(Icons.bolt_rounded), findsOneWidget);
      await tester.tap(find.byType(DeviceBattery));
      await tester.pumpAndSettle();
      expect(find.text('胸带电量 80% · 充电中'), findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      await show(
        status.copyWith(chargeState: ChargeState.full, batteryPercent: 100),
      );
      expect(find.byTooltip('胸带电量 100% · 已充满'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await show(status.withoutLiveFrame());
      expect(find.text('80%'), findsOneWidget);
      expect(find.byTooltip('胸带电量 80%'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);
      await show(const DeviceStatus(chargeState: ChargeState.inputFault));
      expect(find.byTooltip('暂未读取胸带电量 · 输入异常'), findsOneWidget);
      expect(find.text('0%'), findsNothing);
      await show(
        status.copyWith(chargeState: ChargeState.blocked, batteryPercent: 0),
      );
      expect(find.byTooltip('胸带电量 0% · 充电已停用'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('0%')).style?.color,
        AppTokens.pointer,
      );
    },
  );

  test('StatusLabels maps known firmware codes', () {
    expect(StatusLabels.sensor(0), '正常');
    expect(StatusLabels.sensor(4), '未佩戴');
    expect(StatusLabels.temperature(3), '可信皮温');
    expect(StatusLabels.core(2), '就绪');
    expect(StatusLabels.sensor(99), '状态99');
    expect(StatusLabels.sensor(null), '—');
  });
}
