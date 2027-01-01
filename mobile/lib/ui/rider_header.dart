import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';

/// A section through the strap and sensor. Only an active scan emits waves.
class RiderHeader extends StatefulWidget {
  const RiderHeader({
    super.key,
    this.scanning = false,
    this.detail = false,
    this.display,
    this.progress,
  }) : assert(display == null || detail);

  final bool scanning;
  final bool detail;
  final Widget? display;
  final double? progress;

  @override
  State<RiderHeader> createState() => _RiderHeaderState();
}

class _RiderHeaderState extends State<RiderHeader>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(RiderHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scanning != widget.scanning ||
        oldWidget.detail != widget.detail) {
      _syncPulse();
    }
  }

  void _syncPulse() {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (widget.scanning && !widget.detail && !reduceMotion) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else {
      _pulse.reset();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final display = widget.display;
    final painter = _SensorPainter(
      _pulse,
      scanning: widget.scanning,
      detail: widget.detail,
      hasDisplay: display != null,
      progress: widget.progress,
    );
    return RepaintBoundary(
      child: SizedBox(
        height: display != null
            ? 178
            : widget.detail
            ? 138
            : 214,
        width: double.infinity,
        child: CustomPaint(
          painter: painter,
          child: display == null
              ? null
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final scale = painter.scaleFor(constraints.maxWidth);
                    return Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.only(
                          bottom: 24 * scale + AppTokens.groundDetail / 2,
                        ),
                        child: SizedBox(
                          width: 126 * scale,
                          height: 58 * scale,
                          child: FittedBox(child: display),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _SensorPainter extends CustomPainter {
  _SensorPainter(
    this.pulse, {
    required this.scanning,
    required this.detail,
    required this.hasDisplay,
    required this.progress,
  }) : super(repaint: pulse);
  final Animation<double> pulse;
  final bool scanning;
  final bool detail;
  final bool hasDisplay;
  final double? progress;

  double scaleFor(double width) => math.min(
    width / 295,
    hasDisplay
        ? 1.32
        : detail
        ? 1.0
        : 1.22,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final ground = detail ? AppTokens.groundDetail : AppTokens.ground;
    final scale = scaleFor(size.width);
    // The strap extends past both edges, including in a constrained viewport.
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, size.height - ground / 2);
    canvas.scale(scale);
    final half = size.width / scale / 2;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void line(Path path, Color color, double width) {
      canvas.drawPath(
        path,
        stroke
          ..color = color
          ..strokeWidth = width,
      );
    }

    // The strap runs off both edges. A rubber contact sits on the ground.
    for (final side in [-1.0, 1.0]) {
      canvas.save();
      canvas.scale(side, 1);
      final strap = Path()
        ..moveTo(74, -46)
        ..cubicTo(108, -46, 121, -22, half + 16, -22);
      line(strap, AppTokens.rubber, 30);
      line(strap, progress == null ? AppTokens.slate : AppTokens.paper, 18);
      if (progress case final double value) {
        // Both paths start under the sensor. Fill the left strap inward,
        // then the right strap outward, following the measured stage only.
        final path = strap.computeMetrics().first;
        final start = side < 0 ? (1 - value * 2).clamp(0.0, 1.0) : 0.0;
        final end = side < 0 ? 1.0 : (value * 2 - 1).clamp(0.0, 1.0);
        if (end > start) {
          line(
            path.extractPath(start * path.length, end * path.length),
            AppTokens.tan,
            18,
          );
        }
      }
      for (var d = 0.0; d < 1; d += .16) {
        final x = 104 + (half - 102) * d;
        final y = -41 + 18 * d;
        line(
          Path()
            ..moveTo(x, y - 4)
            ..relativeLineTo(-3, 8),
          AppTokens.rubber,
          2,
        );
      }
      canvas.restore();
    }
    final shell = Path()
      ..moveTo(-40, -9)
      ..cubicTo(-78, -9, -83, -20, -83, -46)
      ..cubicTo(-83, -79, -68, -95, -39, -95)
      ..lineTo(39, -95)
      ..cubicTo(68, -95, 83, -79, 83, -46)
      ..cubicTo(83, -20, 78, -9, 40, -9)
      ..close();
    canvas.drawPath(shell, Paint()..color = AppTokens.paper);
    line(shell, AppTokens.tan, 12);
    line(
      Path()
        ..moveTo(-43, -9)
        ..lineTo(43, -9),
      AppTokens.rubber,
      18,
    );
    line(
      Path()
        ..moveTo(-16, -102)
        ..lineTo(16, -102),
      AppTokens.slate,
      9,
    );
    line(
      Path()
        ..moveTo(-half, 0)
        ..lineTo(half, 0),
      AppTokens.ink,
      ground / scale,
    );
    if (hasDisplay) return;
    final trace = Path()
      ..moveTo(-52, -51)
      ..lineTo(-31, -51)
      ..lineTo(-22, -65)
      ..lineTo(-10, -34)
      ..lineTo(2, -72)
      ..lineTo(12, -51)
      ..lineTo(24, -51);
    line(trace, AppTokens.ink, 5);
    // Echo the board's 500 ms on / 500 ms off advertising and warm-up
    // cadence. The scan has no telemetry about a particular strap's LEDs.
    final phase = pulse.value;
    final lit = scanning && phase < .5;
    void indicator(double y, Color color) {
      final center = Offset(48, y);
      final paint = Paint();
      if (lit) {
        canvas.drawCircle(
          center,
          8,
          paint..color = color.withValues(alpha: .16),
        );
      }
      canvas.drawCircle(
        center,
        5,
        paint..color = lit ? color : AppTokens.slate,
      );
    }

    indicator(-59, AppTokens.ledRed);
    indicator(-43, AppTokens.ledBlue);

    if (!detail) {
      for (var i = 0; i < 3; i++) {
        // Overlap consecutive waves and fade both ends of the loop.
        final progress = ((i + .5 + 2 * phase) % 3) / 3;
        final radius = scanning ? 12 + progress * 45 : 19 + i * 13.0;
        final strength = math.sin(math.pi * progress);
        canvas.drawArc(
          Rect.fromCircle(center: const Offset(0, -98), radius: radius),
          -math.pi / 2 - .63,
          1.26,
          false,
          stroke
            ..color = scanning
                ? AppTokens.ink.withValues(alpha: strength)
                : AppTokens.rimEdge
            ..strokeWidth = 4,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_SensorPainter old) =>
      old.scanning != scanning ||
      old.detail != detail ||
      old.pulse != pulse ||
      old.hasDisplay != hasDisplay ||
      old.progress != progress;
}
