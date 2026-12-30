import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:icxl_rtemp_companion/ble/history_reader.dart';
import 'package:icxl_rtemp_companion/export/csv_exporter.dart';

List<int> hex(String value) =>
    value.split(' ').map((b) => int.parse(b, radix: 16)).toList();

void main() {
  // Byte-for-byte fixture also asserted by tools/test_rider_log.c.
  const info = '01 00 00 00 00 00 03 00 be 23';
  const full =
      '01 00 00 00 00 00 03 00 05 00 00 00 7f 4c 04 d0 d6 a8 ff ff 1f 80 1c a0 12';
  const page1 = '01 00 00 00 00 00 02 00 05 00 00 00 7f 4c 04 d0 d6 a8 da 4f';
  const page2 = '01 00 02 00 00 00 01 00 ff ff 1f 80 1c c6 c3';

  Future<String> export(
    List<String> frames,
    List<List<int>> writes, {
    int mtu = 247,
  }) async {
    final rows =
        await HistoryReader(
          read: () async => hex(frames.removeAt(0)),
          write: (bytes) async => writes.add(bytes),
          isConnected: () => true,
          mtu: mtu,
        ).download(
          cancelled: () => false,
          onWaitForKey: () {},
          onProgress: (_, _) {},
        );
    return CsvExporter().buildHistoryCsv(rows);
  }

  test(
    'decode C snapshot into chronological CSV with nulls and full battery',
    () async {
      final commands = <List<int>>[];
      final csv = await export([info, full], commands);
      expect(commands, [
        [1],
        [2, 0, 0, 0, 0, 3],
        [3],
      ]);
      final lines = csv.trimRight().split('\n');
      expect(
        lines[0],
        startsWith(
          '记录序号,连续段,段内时间（秒）,开机时间（秒）,皮温（℃）,核心温度（℃）,心率（次/分）,电量（%）,充电状态,按键,日志版本,',
        ),
      );
      expect(lines[1], startsWith('1,1,0,5,36.00,37.12,182,70,2,1,LOG1,'));
      expect(lines[2], startsWith('2,1,5,10,,,,100,1,0,LOG1,'));
      for (final line in lines.skip(1)) {
        expect(line.split(','), hasLength(lines[0].split(',').length));
        expect(line.split(',').skip(11).every((v) => v.isEmpty), isTrue);
      }
      commands.clear();
      expect(await export([info, page1, page2], commands, mtu: 23), csv);
      expect(commands, [
        [1],
        [2, 0, 0, 0, 0, 2],
        [2, 2, 0, 0, 0, 1],
        [3],
      ]);
    },
  );

  test(
    'bad CRC, stale offset, busy or overwritten snapshot never export partial CSV',
    () async {
      for (final frames in [
        [info, '${full.substring(0, full.length - 2)}00'],
        [info, page1, page1],
        ['01 03 00 00 00 00 00 00 6f ae'],
        [info, page1, '01 05 00 00 00 00 00 00 4a 0f'],
      ]) {
        final commands = <List<int>>[];
        await expectLater(
          export(frames, commands, mtu: frames.length == 2 ? 247 : 23),
          throwsA(isA<HistoryException>()),
        );
        expect(commands.last, [3]);
      }
    },
  );

  final fixture = File('test/fixtures/history_v2.txt').readAsLinesSync();

  test('C LOG1 and LOG2 pages yield identical CSV at MTU 247 and 23', () async {
    final commands = <List<int>>[];
    final fullCsv = await export(fixture.take(3).toList(), commands);
    expect(commands, [
      [1],
      [2, 0, 0, 0, 0, 2],
      [2, 2, 0, 0, 0, 4],
      [3],
    ]);
    commands.clear();
    final small = await export(fixture.skip(3).toList(), commands, mtu: 23);
    expect(small, fullCsv);
    expect(commands.map((c) => c.first), [1, 2, 4, 5, 4, 5, 4, 5, 4, 5, 3]);
    // A smaller budget reported by the device wins over a larger client MTU.
    expect(await export(fixture.skip(3).toList(), []), fullCsv);
    final lines = fullCsv.trimRight().split('\n');
    expect(lines, hasLength(5));
    final columns = lines.first.split(',');
    for (final line in lines.skip(1)) {
      expect(line.split(','), hasLength(columns.length));
    }
    expect(lines[1], startsWith('1,1,0,5,36.00,37.12,182,70,2,1,LOG1,'));
    expect(lines[1].split(',').skip(11).every((v) => v.isEmpty), isTrue);
    expect(
      lines[2],
      '3,2,0,5,36.00,37.12,182,70,2,1,LOG2,101,36.01,1,OK,36.00,1,OK,SKIN_TRUSTED,FRESH,1,1,READY,602,0,BOOT,FRESH,1,1,0,0,',
    );
    expect(
      lines[3],
      '4,2,5,10,,,81,100,1,0,LOG2,106,33.55,1,OK,33.61,1,OK,DETACH_SUSPECTED,FRESH,0,0,HOLD,0,0,SUSPECT,FRESH,0,0,0,1,CRC',
    );
    expect(
      lines[4],
      '5,2,10,15,,,,100,1,0,LOG2,111,,0,CRC_ERROR,,0,CRC_ERROR,STALE,STALE,0,0,INVALID,0,0,SENSOR,UNAVAILABLE,0,0,1,1,CRC',
    );
  });

  test(
    'partial, repeated, mixed-version and corrupt halves cannot yield a CSV',
    () async {
      for (final replacement in [
        fixture[5],
        fixture[8],
        page1,
        fixture[6].replaceFirst('00 00 00 00', '00 00 00 01'),
        fixture[6].substring(0, 29),
      ]) {
        final pages = fixture.skip(3).toList()..[3] = replacement;
        final commands = <List<int>>[];
        await expectLater(
          export(pages, commands, mtu: 23),
          throwsA(isA<HistoryException>()),
        );
        expect(commands.last, [3]);
      }
    },
  );

  test('a lost connection cannot close or read the next session', () async {
    var connected = true;
    final commands = <List<int>>[];
    final reader = HistoryReader(
      read: () async {
        connected = false;
        return hex(info);
      },
      write: (bytes) async => commands.add(bytes),
      isConnected: () => connected,
      mtu: 247,
    );
    await expectLater(
      reader.download(
        cancelled: () => false,
        onWaitForKey: () {},
        onProgress: (_, _) {},
      ),
      throwsA(isA<HistoryException>()),
    );
    expect(commands, [
      [1],
    ]);
  });
}
