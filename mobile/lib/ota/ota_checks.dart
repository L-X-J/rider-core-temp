import 'dart:typed_data';

enum OtaCheckState {
  waiting,
  passed,
  denied,
  error,
  invalid,
  timeout,
  unanswered,
}

class OtaCheck {
  const OtaCheck(this.sn, this.state, {this.code, this.offset, this.length});

  final int sn;
  final OtaCheckState state;
  final int? code;
  final int? offset;
  final int? length;
}

// The single-bank loader can start a new E1/E2 exchange with the same SN.
typedef OtaChecks = Map<(bool loader, int op), OtaCheck>;
typedef OtaCheckListener = void Function(OtaChecks checks);

/// Passive decoder for RCSP OTA preparation only. The SDK alone controls the
/// transfer. One tracker belongs to one confirmed attempt, never to a device.
class OtaCheckTracker {
  OtaCheckTracker(this._notify);

  final OtaCheckListener? _notify;
  final OtaChecks _checks = {};
  final _buffer = <int>[];
  bool _loader = false;

  void observe(Map event) {
    final loader = event['loader'] == true;
    if (event case {'op': final int op, 'sn': final int sn}) {
      if ((op != 0xe1 && op != 0xe2) || sn < 0 || sn > 255) return;
      if (_loader && !loader) return;
      if (loader != _loader) {
        finish();
        _loader = loader;
      }
      _buffer.clear();
      if (op == 0xe1) _checks.remove((loader, 0xe2));
      _checks[(loader, op)] = OtaCheck(sn, OtaCheckState.waiting);
      _publish();
    } else if (event['reply'] case final Uint8List bytes) {
      if (loader != _loader || bytes.length > 512) return;
      _buffer.addAll(bytes);
      _decode();
    }
  }

  void _decode() {
    // FE DC BA, flags, opcode, big-endian length, status, SN, data, EF.
    // A notification may split a response or contain more than one frame.
    while (_buffer.length >= 7) {
      final op = _buffer[4];
      final size = (_buffer[5] << 8) | _buffer[6];
      if (_buffer[0] != 0xfe ||
          _buffer[1] != 0xdc ||
          _buffer[2] != 0xba ||
          _buffer[3] & 0x80 != 0 ||
          (op != 0xe1 && op != 0xe2) ||
          size < 2 ||
          size > 8) {
        _buffer.removeAt(0);
        continue;
      }
      final end = 7 + size;
      if (_buffer.length <= end) return;
      if (_buffer[end] != 0xef) {
        _buffer.removeAt(0);
        continue;
      }
      final request = _checks[(_loader, op)];
      final sn = _buffer[8];
      if (request?.state == OtaCheckState.waiting && request?.sn == sn) {
        final status = _buffer[7];
        final OtaCheck result;
        if (status != 0) {
          result = OtaCheck(sn, OtaCheckState.error, code: status);
        } else if (op == 0xe1 && size == 8) {
          final data = ByteData.sublistView(
            Uint8List.fromList(_buffer.sublist(9, end)),
          );
          result = OtaCheck(
            sn,
            OtaCheckState.passed,
            offset: data.getUint32(0),
            length: data.getUint16(4),
          );
        } else if (op == 0xe2 && size == 3) {
          final code = _buffer[9];
          result = OtaCheck(
            sn,
            code == 0 ? OtaCheckState.passed : OtaCheckState.denied,
            code: code,
          );
        } else {
          result = OtaCheck(sn, OtaCheckState.invalid);
        }
        _checks[(_loader, op)] = result;
        _publish();
      }
      _buffer.removeRange(0, end + 1);
    }
  }

  void _publish() => _notify?.call(Map.unmodifiable(_checks));

  void finish({bool timeout = false}) {
    bool changed = false;
    _checks.updateAll((_, check) {
      if (check.state != OtaCheckState.waiting) return check;
      changed = true;
      return OtaCheck(
        check.sn,
        timeout ? OtaCheckState.timeout : OtaCheckState.unanswered,
      );
    });
    if (changed) _publish();
  }

  String get timeoutMessage {
    final first = _checks[(_loader, 0xe1)];
    final second = _checks[(_loader, 0xe2)];
    if (second?.state == OtaCheckState.timeout) return 'E2 升级许可查询超时';
    if (first?.state == OtaCheckState.timeout) return 'E1 文件偏移查询超时';
    if (first?.state == OtaCheckState.passed &&
        second?.state == OtaCheckState.passed) {
      return 'E1、E2 均已通过，等待传输开始超时';
    }
    if (first == null && second == null) return '升级准备超时，未检测到 E1 或 E2 请求';
    return '升级准备超时';
  }
}
