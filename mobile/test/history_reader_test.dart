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
      expect(
        csv,
        '记录序号,连续段,段内时间（秒）,开机时间（秒）,皮温（℃）,核心温度（℃）,心率（次/分）,电量（%）,充电状态,按键\n'
        '1,1,0,5,36.00,37.12,182,70,2,1\n'
        '2,1,5,10,,,,100,1,0\n',
      );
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
