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
  static const _slotBytes = 5;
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

    Future<ByteData> response() async {
      checkLink();
      final bytes = await read();
      checkLink();
      if (bytes.length < _overhead) throw const HistoryException('日志响应不完整，请重试');
      final data = ByteData.sublistView(Uint8List.fromList(bytes));
      if (data.getUint8(0) != 1) throw const HistoryException('设备日志版本不兼容');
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

    // Stay below MTU-1, including the protocol header and CRC. A full-size
    // ATT read may otherwise trigger an additional Read Blob on some phones.
    final perPage = ((mtu - 2 - _overhead) ~/ _slotBytes).clamp(1, 40);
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
      if (info.lengthInBytes != _overhead || total > _maxSlots) {
        throw const HistoryException('设备日志数量异常');
      }
      final decoder = _HistoryDecoder();
      var received = 0;
      while (received < total) {
        checkLink();
        onProgress(received, total);
        final n = min(perPage, total - received);
        final sequence = (first + received) & 0xffffffff;
        final cmd = ByteData(6)
          ..setUint8(0, 2)
          ..setUint32(1, sequence, Endian.little)
          ..setUint8(5, n);
        await write(cmd.buffer.asUint8List());
        final page = await response();
        if (page.getUint8(1) != 0 ||
            page.getUint32(2, Endian.little) != sequence ||
            page.getUint16(6, Endian.little) != n ||
            page.lengthInBytes != _overhead + n * _slotBytes) {
          throw const HistoryException('日志顺序或长度异常，请重新导出');
        }
        for (var i = 0; i < n; ++i) {
          decoder.add(page, 8 + i * _slotBytes, (sequence + i) & 0xffffffff);
        }
        received += n;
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

  void add(ByteData data, int offset, int sequence) {
    final low = data.getUint32(offset, Endian.little);
    final high = data.getUint8(offset + 4);
    if (high == 0x7f) {
      _newSegment = true;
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
        uptimeSeconds: _uptime == null ? null : _uptime! + _elapsed,
        skinCenti: skin == 0x7ff ? null : skin + 2500,
        coreCenti: core == 0x3ff ? null : core + 3200,
        bpm: bpm == 0 ? null : bpm,
        batteryPercent: battery,
        chargeState: charge,
        keyPressed: (high & 0x80) != 0,
      ),
    );
    _elapsed += 5;
  }
}
