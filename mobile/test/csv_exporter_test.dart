import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icxl_rtemp_companion/export/csv_exporter.dart';
import 'package:icxl_rtemp_companion/models/temp_sample.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'share curve and history as single UTF-8 CSV files without a text payload',
    () async {
      final folder = await Directory.systemTemp.createTemp('rtemp-csv-');
      addTearDown(() => folder.delete(recursive: true));
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      const share = MethodChannel('dev.fluttercommunity.plus/share');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(paths, (_) async => folder.path);
      messenger.setMockMethodCallHandler(share, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(paths, null);
        messenger.setMockMethodCallHandler(share, null);
      });

      final exporter = CsvExporter();
      final files = [
        await exporter.exportAndShare([]),
        await exporter.exportHistory([]),
      ];
      expect(calls, hasLength(2));
      expect(files[1], contains('icxl_rtemp_history_'));
      for (final (i, call) in calls.indexed) {
        expect(call.method, 'share');
        expect(call.arguments, {
          'paths': [files[i]],
          'mimeTypes': ['text/csv'],
        });
        final file = File(files[i]);
        expect(file.path, endsWith('.csv'));
        expect((await file.readAsBytes()).take(3), [0xef, 0xbb, 0xbf]);
        expect(await file.readAsString(), startsWith(i == 0 ? '采样时间' : '记录序号'));
      }
    },
  );

  test('CSV header and null formatting', () {
    final csv = CsvExporter().buildCsv([
      TempSample(
        timestamp: DateTime.utc(2026, 9, 2, 6, 0, 0),
        sensorRaw: 36.5,
        skinFiltered: null,
        core: 37.0,
      ),
    ]);
    expect(csv.startsWith('采样时间（UTC）,传感器原始温度（℃）,滤波皮温（℃）,核心温度（℃）\n'), isTrue);
    expect(csv.contains('2026-09-02T06:00:00.000Z,36.50,,37.00'), isTrue);
  });
}
