import 'package:icxl_rtemp_companion/ota/ota_updater.dart';

extension OtaProgressLabel on OtaPhase {
  String get label => switch (this) {
    OtaPhase.connecting => '正在连接升级服务',
    OtaPhase.authenticating => '正在认证设备',
    OtaPhase.checking => '正在检查升级包',
    OtaPhase.preparing => '第 1 阶段 · 正在传输引导程序',
    OtaPhase.reconnecting => '正在重连升级设备',
    OtaPhase.writing => '正在传输固件',
    OtaPhase.restarting => '正在等待设备重启',
    OtaPhase.restoring => '正在重新连接原设备',
    OtaPhase.verifying => '正在读取并核对固件版本',
  };
}
