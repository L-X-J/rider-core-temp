import 'dart:math' show min;
import 'dart:typed_data';

import 'package:icxl_rtemp_companion/models/history_sample.dart';

class HistoryException implements Exception {
  const HistoryException(this.message);
  final String message;
}

/// A single snapshot over 2121. Never concatenate replies from two exports.
class HistoryReader {
  HistoryReader({
    required this.read,
    required this.write,
    required this.isConnected,
    required this.mtu,
  });

  final Future<List<int>> Function() read;
  final Future<void> Function(List<int>) write;
  final bool Function() isConnected;
  final int mtu;

  static const _maxSlots = 16 * 796;
  static const _legacyBytes = 5;
  static const _recordBytes = 20;
  static const _overhead = 10;

  Future<List<HistorySample>> download({
    required bool Function() cancelled,
    required void Function() onWaitForKey,
    required void Function(int received, int total) onProgress,
  }) async {
    void checkLink() {
      if (cancelled()) throw const HistoryException('已取消导出');
      if (!isConnected()) throw const HistoryException('设备已断开，请重新连接后导出');
    }

    int? version;
    Future<ByteData> response() async {
      checkLink();
      final bytes = await read();
      checkLink();
      if (bytes.length < _overhead) throw const HistoryException('日志响应不完整，请重试');
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      version ??= data.getUint8(0);
      if ((version != 1 && version != 2) || version != data.getUint8(0)) {
        throw const HistoryException('设备日志版本不兼容');
      }
      if (_crc(bytes) != data.getUint16(bytes.length - 2, Endian.little)) {
        throw const HistoryException('日志校验失败，请重新导出');
      }
      switch (data.getUint8(1)) {
        case 0:
        case 1:
          return data;
        case 2:
          throw const HistoryException('设备日志区不可用，请检查固件分区或稍后重试');
        case 3:
          throw const HistoryException('另一台设备正在读取日志，请稍后重试');
        case 4:
          throw const HistoryException('导出请求已过期，请重新导出');
        case 5:
          throw const HistoryException('日志已被覆盖或读取中断，请重新导出');
        default:
          throw const HistoryException('未知的设备日志状态');
      }
    }

    Future<ByteData> fetch(int opcode, int sequence, int n, int length) async {
      checkLink();
      final cmd = ByteData(6)
        ..setUint8(0, opcode)
        ..setUint32(1, sequence, Endian.little)
        ..setUint8(5, n);
      await write(cmd.buffer.asUint8List());
      final page = await response();
      // The high byte identifies a half-slot at the minimum ATT MTU.
      final count = n | (opcode == 2 ? 0 : (opcode - 3) << 8);
      if (page.getUint8(1) != 0 ||
          page.getUint32(2, Endian.little) != sequence ||
          page.getUint16(6, Endian.little) != count ||
          page.lengthInBytes != _overhead + length) {
        throw const HistoryException('日志顺序或长度异常，请重新导出');
      }
      return page;
    }

    if (mtu < 23) throw const HistoryException('连接 MTU 异常，请重新连接');
    checkLink();
    try {
      await write(const [1]);
      final wait = Stopwatch()..start();
      var info = await response();
      if (info.getUint8(1) == 1) onWaitForKey();
      while (info.getUint8(1) == 1) {
        if (wait.elapsed >= const Duration(seconds: 30)) {
          throw const HistoryException('按键确认超时，请重新导出');
        }
        await Future<void>.delayed(const Duration(milliseconds: 450));
        info = await response();
      }
      final first = info.getUint32(2, Endian.little);
      final total = info.getUint16(6, Endian.little);
      if (info.lengthInBytes != (version == 2 ? 13 : _overhead) ||
          total > _maxSlots) {
        throw const HistoryException('设备日志数量异常');
      }
      final legacy = version == 2 ? info.getUint16(8, Endian.little) : total;
      final limit = version == 2 ? info.getUint8(10) : 40 * _legacyBytes;
      if (legacy > total ||
          total - legacy > 16 * 184 ||
          limit < 11 ||
          limit > 235) {
        throw const HistoryException('日志格式或分页上限异常');
      }
      // Leave a byte below MTU-1 on both ends to avoid automatic Read Blob.
      final budget = min(limit, mtu - 2 - _overhead);
      final decoder = _HistoryDecoder();
      var received = 0;
      while (received < total) {
        checkLink();
        onProgress(received, total);
        final sequence = (first + received) & 0xffffffff;
        final old = received < legacy;
        final width = old ? _legacyBytes : _recordBytes;
        final n = min(budget ~/ width, (old ? legacy : total) - received);
        if (n == 0) {
          // LOG2 at MTU 23..31. Both halves have their own slot ID and CRC.
          final row = Uint8List(_recordBytes);
          for (var half = 0; half < 2; ++half) {
            final page = await fetch(4 + half, sequence, 1, 10);
            row.setRange(
              half * 10,
              half * 10 + 10,
              Uint8List.sublistView(page, 8, 18),
            );
          }
          decoder.add(ByteData.sublistView(row), 0, sequence, legacy: false);
          received++;
        } else {
          final page = await fetch(2, sequence, n, n * width);
          for (var i = 0; i < n; ++i) {
            decoder.add(
              page,
              8 + i * width,
              (sequence + i) & 0xffffffff,
              legacy: old,
            );
          }
          received += n;
        }
      }
      if (total > 0) onProgress(total, total);
      return decoder.samples;
    } finally {
      // A stale task must never close a newer connection's session.
      if (isConnected()) {
        try {
          await write(const [3]);
        } catch (_) {
          // The device also invalidates idle requests and disconnected peers.
        }
      }
    }
  }

  static int _crc(List<int> bytes) {
    var crc = 0xffff;
    for (var i = 0; i < bytes.length - 2; ++i) {
      crc ^= bytes[i] << 8;
      for (var bit = 0; bit < 8; ++bit) {
        crc = ((crc << 1) ^ ((crc & 0x8000) == 0 ? 0 : 0x1021)) & 0xffff;
      }
    }
    return crc;
  }
}

class _HistoryDecoder {
  final samples = <HistorySample>[];
  int _segment = 0;
  int _elapsed = 0;
  int? _uptime;
  bool _newSegment = true;

  void add(ByteData data, int offset, int sequence, {required bool legacy}) {
    final low = data.getUint32(offset, Endian.little);
    final high = data.getUint8(offset + 4);
    if (high == 0x7f) {
      final continuation = !legacy && data.getUint8(offset + 5) == 1;
      if (!legacy &&
          (data.getUint8(offset + 5) > 1 ||
              Uint8List.sublistView(
                data,
                offset + 6,
                offset + 20,
              ).any((b) => b != 0))) {
        throw const HistoryException('日志时间标记异常');
      }
      _newSegment = !continuation || samples.isEmpty;
      _uptime = low;
      return;
    }
    final skin = low & 0x7ff;
    final core = (low >> 11) & 0x3ff;
    final bpm = (low >> 21) & 0xff;
    final battery = (low >> 29) | ((high & 0x0f) << 3);
    final charge = (high >> 4) & 7;
    if (charge > 5 || battery > 100) {
      throw const HistoryException('日志字段异常，请检查设备数据');
    }
    if (_newSegment) {
      _segment++;
      _elapsed = 0;
      _newSegment = false;
    }
    samples.add(
      HistorySample(
        sequence: sequence,
        segment: _segment,
        elapsedSeconds: _elapsed,
        uptimeSeconds: _uptime,
        skinCenti: skin == 0x7ff ? null : skin + 2500,
        coreCenti: core == 0x3ff ? null : core + 3200,
        bpm: bpm == 0 ? null : bpm,
        batteryPercent: battery,
        chargeState: charge,
        keyPressed: (high & 0x80) != 0,
        diagnostics: legacy
            ? null
            : _diagnostics(data, offset, skin, core, bpm),
      ),
    );
    _elapsed += 5;
    if (_uptime != null) _uptime = _uptime! + 5;
  }

  static HistoryDiagnostics _diagnostics(
    ByteData data,
    int start,
    int skin,
    int core,
    int bpm,
  ) {
    const status = [
      'OK',
      'NO_DEVICE',
      'CRC_ERROR',
      'RANGE_ERROR',
      'NOT_WORN',
      'STALE',
      'TIMER',
    ];
    const wear = [
      'NO_DEVICE',
      'NOT_WORN',
      'CONTACT_SETTLING',
      'SKIN_TRUSTED',
      'DETACH_SUSPECTED',
      'STALE',
    ];
    const freshness = ['UNAVAILABLE', 'FRESH', 'STALE'];
    const model = ['EMPTY', 'WARMUP', 'READY', 'HOLD', 'INVALID'];
    const resets = [
      'BOOT',
      'CONTACT',
      'SUSPECT',
      'DETACHED',
      'SENSOR',
      'STALE',
      'HR_ABSENT',
      'HR_TIMEOUT',
      'HR_STREAM',
      'MODEL_RANGE',
      'QUALITY',
    ];
    const phases = [
      '',
      'NO_PRESENCE_CONVERT',
      'NO_PRESENCE_READ',
      'CRC',
      'RANGE',
      'TIMER',
      'BUS_LOW',
    ];
    const bad = HistoryException('日志诊断字段或有效位异常');
    final raw = data.getInt16(start + 5, Endian.little);
    final contact = data.getInt16(start + 7, Endian.little);
    final state = data.getUint8(start + 9);
    final flags = data.getUint8(start + 10);
    final reason = data.getUint8(start + 13);
    final errors = data.getUint8(start + 14);
    final extra = data.getUint8(start + 19);
    final driver = state & 7;
    final worn = (state >> 3) & 7;
    final fresh = state >> 6;
    final coreState = (flags >> 4) & 7;
    final hrState = (extra >> 3) & 3;
    final mask =
        (raw == 0x7fff ? 0 : 1) |
        (contact == 0x7fff ? 0 : 2) |
        (skin == 0x7ff ? 0 : 4) |
        (core == 0x3ff ? 0 : 8);
    if (driver >= status.length ||
        driver == 4 ||
        worn >= wear.length ||
        fresh >= freshness.length ||
        coreState >= model.length ||
        (reason & 15) >= resets.length ||
        (reason >> 4) >= phases.length ||
        (extra & 7) >= status.length ||
        hrState >= freshness.length ||
        extra >= 128 ||
        (flags & 15) != mask ||
        (driver == 0) != (raw != 0x7fff) ||
        (hrState == 1) != (bpm != 0) ||
        (contact != 0x7fff && (fresh != 1 || raw == 0x7fff)) ||
        (skin != 0x7ff && (worn != 3 || contact != skin + 2500)) ||
        (core != 0x3ff &&
            (coreState != 2 || skin == 0x7ff || bpm == 0 || flags < 128))) {
      throw bad;
    }
    return HistoryDiagnostics(
      sequence: data.getUint32(start + 15, Endian.little),
      rawCenti: raw == 0x7fff ? null : raw,
      contactCenti: contact == 0x7fff ? null : contact,
      driver: status[driver],
      filter: status[extra & 7],
      wear: worn == 4 && contact == 0x7fff ? 'DETACHED' : wear[worn],
      freshness: freshness[fresh],
      model: model[coreState],
      historySeconds: data.getUint16(start + 11, Endian.little),
      resume: (extra & 32) != 0,
      reset: resets[reason & 15],
      hrState: freshness[hrState],
      hrObserved: (extra & 64) != 0,
      hrUsed: (flags & 128) != 0,
      failures: errors & 15,
      crcRetries: errors >> 4,
      lastError: phases[reason >> 4],
    );
  }
}
