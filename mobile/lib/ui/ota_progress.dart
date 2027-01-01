import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/ota/ota_checks.dart';
import 'package:icxl_rtemp_companion/ota/ota_updater.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';

extension OtaProgressLabel on OtaPhase {
  String label(double? fraction, {bool loader = false}) => switch (this) {
    OtaPhase.connecting => '正在连接升级服务',
    OtaPhase.authenticating => '正在认证设备',
    OtaPhase.checking when loader => '升级模式 · 检查升级包',
    OtaPhase.checking => '正在检查升级包',
    OtaPhase.preparing when fraction == 1 => '引导程序已传完，等待切换',
    OtaPhase.preparing => '第 1 阶段 · 正在传输引导程序',
    OtaPhase.reconnecting => '正在重连升级设备',
    OtaPhase.writing when fraction == 1 => '固件已传完，等待设备确认',
    OtaPhase.writing => '正在传输固件',
    OtaPhase.restarting => '正在等待设备重启',
    OtaPhase.restoring => '正在重新连接原设备',
    OtaPhase.verifying => '正在核对固件版本',
  };

  IconData get icon => switch (this) {
    OtaPhase.connecting ||
    OtaPhase.restoring => Icons.bluetooth_searching_rounded,
    OtaPhase.authenticating => Icons.lock_outline_rounded,
    OtaPhase.checking => Icons.manage_search_rounded,
    OtaPhase.reconnecting || OtaPhase.restarting => Icons.sync_rounded,
    OtaPhase.writing || OtaPhase.preparing => Icons.download_rounded,
    OtaPhase.verifying => Icons.fact_check_outlined,
  };
}

class OtaCheckSummary extends StatelessWidget {
  const OtaCheckSummary(
    this.checks, {
    super.key,
    this.transfer,
    this.verification,
  });

  final OtaStep? transfer;
  final OtaStep? verification;

  final OtaChecks checks;

  String _detail(OtaCheck? check) {
    if (check == null) return '未见请求';
    String code() =>
        '0x${check.code!.toRadixString(16).padLeft(2, '0').toUpperCase()}';
    return switch (check.state) {
      OtaCheckState.waiting => '等待设备应答',
      OtaCheckState.passed =>
        check.offset != null
            ? '已应答 · 偏移 ${check.offset} B，长度 ${check.length} B'
            : '允许升级',
      OtaCheckState.denied => '设备拒绝升级（${code()}）',
      OtaCheckState.error => '指令失败（${code()}）',
      OtaCheckState.invalid => '应答格式异常',
      OtaCheckState.timeout => '应答超时',
      OtaCheckState.unanswered => '未收到应答',
    };
  }

  Widget _line(String label, OtaCheck? check) {
    final failed =
        check != null &&
        check.state != OtaCheckState.passed &&
        check.state != OtaCheckState.waiting;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Wrap(
        spacing: 12,
        runSpacing: 2,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Text(label, style: AppTokens.note),
          Text(
            _detail(check),
            style: AppTokens.note.copyWith(
              fontWeight: failed ? FontWeight.w700 : FontWeight.w500,
              fontFeatures: AppTokens.numbers,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loader = checks.keys.any((key) => key.$1);
    final e1 = checks[(loader, 0xe1)];
    final e2 = checks[(loader, 0xe2)];
    final steps = [
      ('E1 文件', Icons.article_outlined, OtaStep.fromCheck(e1), _detail(e1)),
      ('E2 许可', Icons.lock_outline_rounded, OtaStep.fromCheck(e2), _detail(e2)),
      if (transfer case final step?)
        ('传输', Icons.download_rounded, step, step.label),
      if (verification case final step?)
        ('核对', Icons.fact_check_outlined, step, step.label),
    ];
    final strip = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, item) in steps.indexed)
          Expanded(
            child: Semantics(
              container: true,
              label: '${item.$1}，${item.$4}',
              excludeSemantics: true,
              child: Column(
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _connector(
                              i > 0,
                              i > 0 && steps[i - 1].$3 == OtaStep.done,
                            ),
                          ),
                          Expanded(
                            child: _connector(
                              i < steps.length - 1,
                              item.$3 == OtaStep.done,
                            ),
                          ),
                        ],
                      ),
                      item.$3.disc(item.$2),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 4,
                    children: [
                      for (final word in item.$1.split(' '))
                        Text(word, style: AppTokens.note),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        strip,
        OtaDisclosure(
          title: const Text('应答详情', style: AppTokens.note),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final second in [false, true])
                if (checks.isEmpty
                    ? !second
                    : checks.keys.any((key) => key.$1 == second)) ...[
                  if (loader) ...[
                    Text(second ? '升级模式' : '首次连接', style: AppTokens.status),
                    const SizedBox(height: 6),
                  ],
                  _line('E1 文件信息', checks[(second, 0xe1)]),
                  _line('E2 升级许可', checks[(second, 0xe2)]),
                  const SizedBox(height: 8),
                ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _connector(bool visible, bool completed) => Container(
    height: 3,
    color: !visible
        ? Colors.transparent
        : completed
        ? AppTokens.ink
        : AppTokens.disc,
  );
}

enum OtaStep {
  pending('未开始'),
  active('进行中'),
  done('已完成'),
  warning('未完成'),
  timeout('应答超时');

  const OtaStep(this.label);
  final String label;

  static OtaStep fromCheck(OtaCheck? check) => switch (check?.state) {
    null => pending,
    OtaCheckState.waiting => active,
    OtaCheckState.passed => done,
    OtaCheckState.timeout => timeout,
    _ => warning,
  };

  Widget disc(IconData icon) {
    final failed = this == warning || this == timeout;
    return SizedBox.square(
      dimension: 44,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: switch (this) {
            done => AppTokens.ink,
            warning || timeout => AppTokens.tan,
            _ => AppTokens.paper,
          },
          border: this == active || failed
              ? Border.all(color: AppTokens.ink, width: 3)
              : null,
        ),
        child: Icon(
          switch (this) {
            pending => icon,
            active => Icons.hourglass_top_rounded,
            done => Icons.check_rounded,
            warning => Icons.priority_high_rounded,
            timeout => Icons.timer_off_outlined,
          },
          size: 24,
          color: this == done ? AppTokens.mint : AppTokens.ink,
        ),
      ),
    );
  }
}

/// Keep diagnostic values reachable without displacing the live status.
class OtaDisclosure extends StatefulWidget {
  const OtaDisclosure({super.key, required this.title, required this.child});
  final Widget title;
  final Widget child;
  @override
  State<OtaDisclosure> createState() => _OtaDisclosureState();
}

class _OtaDisclosureState extends State<OtaDisclosure> {
  bool _open = false;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Semantics(
        expanded: _open,
        button: true,
        child: InkWell(
          onTap: () => setState(() => _open = !_open),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(
              children: [
                Expanded(child: widget.title),
                const SizedBox(width: 6),
                Icon(
                  _open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                ),
              ],
            ),
          ),
        ),
      ),
      if (_open) widget.child,
    ],
  );
}
