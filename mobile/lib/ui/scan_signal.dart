import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';

/// A tap always targets the same peripheral, even while the bars are moving.
class ScanSignal extends StatelessWidget {
  const ScanSignal({
    super.key,
    required this.index,
    required this.rssi,
    required this.connecting,
    required this.onTap,
  });

  final int index;
  final int rssi;
  final bool connecting;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Each 5 dBm lights another segment. An unavailable RSSI (127) must
    // never be drawn as a nearby, full-strength transmitter.
    final available = rssi >= -127 && rssi <= 20;
    final level = available
        ? (1 + (rssi + 95) / 5).floor().clamp(1, _SignalPainter.bars)
        : 0;
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: connecting ? '正在连接胸带 $index' : '连接胸带 $index',
      value: available ? '信号强度 $rssi dBm' : '信号强度未知',
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 76,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 208),
                  child: RepaintBoundary(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: level.toDouble()),
                      curve: Curves.easeOutCubic,
                      duration: reduced
                          ? Duration.zero
                          : const Duration(milliseconds: 260),
                      builder: (context, value, _) => CustomPaint(
                        size: const Size(double.infinity, 36),
                        painter: _SignalPainter(value),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              DecoratedBox(
                decoration: const ShapeDecoration(
                  shape: CircleBorder(),
                  color: AppTokens.disc,
                ),
                child: SizedBox.square(
                  dimension: 48,
                  child: Center(
                    child: connecting
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(
                            Icons.chevron_right_rounded,
                            color: AppTokens.ink,
                          ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SignalPainter extends CustomPainter {
  const _SignalPainter(this.level);
  static const bars = 12;
  final double level;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / (bars - .4);
    final width = step * .6;
    final paint = Paint();
    for (var i = 0; i < bars; i++) {
      final height = 8 + (size.height - 8) * i / (bars - 1);
      final fill = (level - i).clamp(0.0, 1.0);
      paint.color = Color.lerp(AppTokens.ruleLive, AppTokens.ink, fill)!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * step, size.height - height, width, height),
          Radius.circular(width / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SignalPainter old) => old.level != level;
}
