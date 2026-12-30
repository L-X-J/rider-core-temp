/// SemVer 2.0 precedence. Build metadata does not change precedence.
/// Release tags use only the stable X.Y.Z subset. Devices can also report RCs.
class FirmwareVersion implements Comparable<FirmwareVersion> {
  FirmwareVersion._(this.core, this.pre);
  final List<String> core;
  final List<String> pre;

  static final _pattern = RegExp(
    r'^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)'
    r'(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?'
    r'(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$',
  );
  static final _digits = RegExp(r'^[0-9]+$');

  static FirmwareVersion? parse(String? text, {bool stable = false}) {
    if (text == null || text.length > 100) return null;
    final match = _pattern.firstMatch(text);
    if (match == null || match.end != text.length) return null;
    final pre = match[4]?.split('.') ?? [];
    if (stable && (pre.isNotEmpty || text.contains('+'))) return null;
    if (pre.any(
      (s) => _digits.hasMatch(s) && s.length > 1 && s.startsWith('0'),
    )) {
      return null;
    }
    return FirmwareVersion._([match[1]!, match[2]!, match[3]!], pre);
  }

  static int _part(String a, String b) {
    final an = _digits.hasMatch(a), bn = _digits.hasMatch(b);
    if (an != bn) return an ? -1 : 1;
    if (an && a.length != b.length) return a.length.compareTo(b.length);
    return a.compareTo(b);
  }

  @override
  int compareTo(FirmwareVersion other) {
    for (var i = 0; i < 3; i++) {
      final order = _part(core[i], other.core[i]);
      if (order != 0) return order;
    }
    if (pre.isEmpty != other.pre.isEmpty) return pre.isEmpty ? 1 : -1;
    for (var i = 0; i < pre.length && i < other.pre.length; i++) {
      final order = _part(pre[i], other.pre[i]);
      if (order != 0) return order;
    }
    return pre.length.compareTo(other.pre.length);
  }
}

abstract final class FirmwarePolicy {
  static const board = 'v004';
  static const partition = 'rlog64-v1';
  static const method = 'jl-rcsp-single-bank';
  static const identity = 'RCT1:$board:$partition';
  static final boundary = FirmwareVersion.parse('0.5.0')!;
  static const migration = '0.5.0 起日志分区已变更，请先导出数据，核对板型后通过有线方式迁移。';

  static String? onlineBlock(String? current, String? profile) {
    final version = FirmwareVersion.parse(current);
    if (version == null) return '未读到有效固件版本，请重新连接。';
    if (version.compareTo(boundary) < 0) return migration;
    if (version.pre.isNotEmpty) return '测试固件不支持在线升级，请联系维护者核对。';
    return switch (profile) {
      identity => null,
      'RCT1:factory' => '设备仍在登记模式，请联系维护者有线换回正式固件。',
      'RCT1:layout' => '日志分区异常，请联系维护者有线恢复。',
      'RCT1:legacy' => '旧板的供电与充电设计不同，不能使用 v004 固件。',
      _ => '无法确认板型，在线升级已关闭。请联系维护者核板并通过有线方式登记。',
    };
  }

  static String? packageBlock({
    required String? current,
    required String? profile,
    required String? target,
    required String? boardHint,
    String? onlineMinimum,
  }) {
    final before = FirmwareVersion.parse(current);
    final after = FirmwareVersion.parse(target);
    if (before == null) return '未读到有效固件版本，请重新连接。';
    if (after == null) return '无法确认目标版本，请保留官方升级包原文件名。';
    if (before.compareTo(boundary) < 0 && after.compareTo(boundary) >= 0) {
      return migration;
    }
    if (after.compareTo(before) <= 0) return '目标版本必须高于当前版本，无法重复安装或降级。';
    if (onlineMinimum != null) {
      final reason = onlineBlock(current, profile);
      if (reason != null) return reason;
      final minimum = FirmwareVersion.parse(onlineMinimum, stable: true);
      if (minimum == null ||
          before.compareTo(minimum) < 0 ||
          boardHint != board) {
        return '该版本与设备不兼容，请核对最低版本和板型。';
      }
    }
    // A named board is a restriction, never evidence of the connected board.
    if (profile == 'RCT1:layout' || profile == 'RCT1:factory') {
      return onlineBlock(current, profile);
    }
    if (boardHint != null && (boardHint != board || profile != identity)) {
      return '无法核实此包与板型匹配，请先联系维护者核板并有线登记。';
    }
    // Only historical packages before the layout change used unqualified
    // names. Dropping the board prefix must not bypass the v004 gate.
    if (boardHint == null &&
        (profile == identity || after.compareTo(boundary) >= 0)) {
      return '请选择保留板型标识的原始升级包，无法确认板型时请联系维护者。';
    }
    return null;
  }
}
