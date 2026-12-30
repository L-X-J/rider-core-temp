import 'package:icxl_rtemp_companion/app_info.dart';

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
  // Retained only for the existing 2131 protocol and historical packages.
  static const legacyBoard = 'v004';
  static const partition = 'rlog64-v1';
  static const method = 'jl-rcsp-single-bank';
  static const identity = 'RCT1:$legacyBoard:$partition';
  static final boundary = FirmwareVersion.parse('0.5.0')!;
  static const migration = '0.5.0 起日志分区已变更，请先导出数据，核对设备型号后通过有线方式迁移。';

  // Firmware before the rename reported CoreTemp-Rider over DIS. A failed
  // read of an existing 2A24 must never fall back to the advertised name.
  static String? updateTarget({
    required String? advertisedName,
    required bool hasModel,
    required String? reportedModel,
  }) {
    if (advertisedName == legacyDeviceName &&
        (!hasModel || reportedModel == legacyDeviceModel)) {
      return deviceModel;
    }
    return hasModel ? reportedModel : advertisedName;
  }

  static String? modelBlock(String? model) {
    if (model == null || model.isEmpty) return '暂未读取设备型号，请稍后重试。';
    return model == deviceModel ? null : '该设备不适用 $deviceModel 固件。';
  }

  // During development all builds accept devices without a registration
  // record, including firmware predating 2131. Keep explicit faults blocking.
  static String? profileBlock(String? profile) => switch (profile) {
    null || 'RCT1:unverified' || identity => null,
    'RCT1:factory' => '设备仍在登记模式，请联系维护者有线换回正式固件。',
    'RCT1:layout' => '日志分区异常，请联系维护者有线恢复。',
    'RCT1:legacy' => '旧板的供电与充电设计不同，不能使用 $deviceModel 固件。',
    _ => '设备返回了未知的升级兼容信息，请核对固件。',
  };

  static String? onlineBlock(String? current, String? profile) {
    final version = FirmwareVersion.parse(current);
    if (version == null) return '未读到有效固件版本，请重新连接。';
    if (version.compareTo(boundary) < 0) return migration;
    if (version.pre.isNotEmpty) return '测试固件不支持在线升级，请联系维护者核对。';
    return profileBlock(profile);
  }

  static String? packageBlock({
    required String? current,
    required String? profile,
    required String? target,
    required String? modelHint,
    String? onlineMinimum,
  }) {
    final before = FirmwareVersion.parse(current);
    final after = FirmwareVersion.parse(target);
    if (before == null) return '未读到有效固件版本，请重新连接。';
    if (after == null) return '请选择 $deviceModel 升级包，并保留原文件名。';
    if (before.compareTo(boundary) < 0 && after.compareTo(boundary) >= 0) {
      return migration;
    }
    if (after.compareTo(before) <= 0) return '目标版本必须高于当前版本，无法重复安装或降级。';
    final reason = onlineMinimum == null
        ? profileBlock(profile)
        : onlineBlock(current, profile);
    if (reason != null) return reason;
    if (onlineMinimum != null) {
      final minimum = FirmwareVersion.parse(onlineMinimum, stable: true);
      if (minimum == null || before.compareTo(minimum) < 0) {
        return '该版本与设备不兼容，请核对最低版本。';
      }
    }
    // Only pre-layout releases used names without a hardware target.
    final historical =
        modelHint == null &&
        profile != identity &&
        after.compareTo(boundary) < 0;
    if (modelHint != deviceModel && !historical) {
      return '请选择 $deviceModel 固件升级包。';
    }
    return null;
  }
}
