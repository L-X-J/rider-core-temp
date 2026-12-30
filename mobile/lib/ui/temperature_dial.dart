import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/models/temp_sample.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';

/// The arrows change which measurement drives the scale. No target or
/// reference temperature is implied when the device withholds a reading.
class TemperatureDial extends StatefulWidget {
  const TemperatureDial({super.key, required this.sample, required this.live});
  final TempSample? sample;
  final bool live;

  @override
  State<TemperatureDial> createState() => _TemperatureDialState();
}

class _TemperatureDialState extends State<TemperatureDial> {
  int _index = 0;

  // Keep the printed scale steady across gaps. The parked positions never
  // feed the pointer, numeric reading, accessibility label or export.
  final _parked = List.filled(3, 37.0);

  @override
  void didUpdateWidget(TemperatureDial oldWidget) {
    super.didUpdateWidget(oldWidget);
    final previous = oldWidget.sample;
    if (previous == null) return;
    _parked[0] = previous.core ?? _parked[0];
    _parked[1] = previous.skinFiltered ?? _parked[1];
    _parked[2] = previous.sensorRaw ?? _parked[2];
  }

  @override
  Widget build(BuildContext context) {
    final sample = widget.sample;
    final width = Theme.of(context).platform == TargetPlatform.android
        ? AppTokens.androidReadingScale
        : 1.0;
    final readings = [
      ('核心温度', sample?.core),
      ('贴肤温度', sample?.skinFiltered),
      ('原始温度', sample?.sensorRaw),
    ];
    final (label, value) = readings[_index];
    final (other, secondary) = readings[_index == 0 ? 1 : 0];
    final text = value?.toStringAsFixed(2) ?? '—';
    Widget step(int delta, IconData icon) => IconButton.filled(
      tooltip: '切换到${readings[(_index + delta) % readings.length].$1}',
      onPressed: () =>
          setState(() => _index = (_index + delta) % readings.length),
      style: IconButton.styleFrom(
        minimumSize: const Size.square(AppTokens.step),
        backgroundColor: AppTokens.disc,
        foregroundColor: AppTokens.ink,
      ),
      icon: Icon(icon, size: 28),
    );
    return Column(
      children: [
        RepaintBoundary(
          child: ExcludeSemantics(
            child: TweenAnimationBuilder<double>(
              // Never animate from a fake zero or retain a stale pointer.
              key: ValueKey((_index, value != null)),
              tween: Tween(end: value ?? _parked[_index]),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              builder: (context, position, _) => CustomPaint(
                size: const Size(double.infinity, 253),
                painter: _DialPainter(position, showPointer: value != null),
              ),
            ),
          ),
        ),
        Padding(
          padding: AppTokens.inset,
          child: Column(
            children: [
              Semantics(
                label: '$label${value == null ? '暂无数据' : '$text 摄氏度'}',
                excludeSemantics: true,
                child: FractionallySizedBox(
                  widthFactor: 1 / width,
                  child: Transform.scale(
                    scaleX: width,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(text, style: AppTokens.reading),
                    ),
                  ),
                ),
              ),
              Text(
                '$label  °C',
                style: AppTokens.unit,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  step(-1, Icons.chevron_left_rounded),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          widget.live ? other : '连接已断开',
                          style: AppTokens.note,
                        ),
                        if (widget.live)
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${secondary?.toStringAsFixed(2) ?? '—'} °C',
                              style: AppTokens.target.copyWith(
                                fontFeatures: AppTokens.numbers,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  step(1, Icons.chevron_right_rounded),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DialPainter extends CustomPainter {
  const _DialPainter(this.position, {required this.showPointer});
  final double position;
  final bool showPointer;

  @override
  void paint(Canvas canvas, Size size) {
    const deg = math.pi / 180;
    const r = AppTokens.dialRadius;
    const outer = r - AppTokens.tread;
    const scale = outer - AppTokens.band;
    const inner = scale - AppTokens.rim;
    const top = 28.0;
    canvas.clipRect(Offset.zero & size);
    canvas.translate(size.width / 2, r + top);
    final stroke = Paint()..style = PaintingStyle.stroke;
    void ring(double radius, double width, Color color) => canvas.drawCircle(
      Offset.zero,
      radius,
      stroke
        ..color = color
        ..strokeWidth = width,
    );

    ring(r - AppTokens.tread / 2, AppTokens.tread, AppTokens.rubber);
    ring(outer - AppTokens.band / 2, AppTokens.band, AppTokens.tan);
    ring(outer - 1, 2, AppTokens.deepTan.withValues(alpha: .7));
    ring(inner + AppTokens.rim / 2, AppTokens.rim, AppTokens.paper);
    ring(scale, 1.5, AppTokens.rimEdge);

    // Each 0.1 °C interval occupies 2.5 degrees on the thermal scale.
    final offset = position * 25;
    void marks(double spacing, void Function(int index) draw) {
      final center = (offset / spacing).round();
      final count =
          (math.asin(math.min(1.0, size.width / 2 / inner)) / deg / spacing)
              .ceil() +
          2;
      for (var i = center - count; i <= center + count; ++i) {
        canvas.save();
        canvas.rotate((i * spacing - offset) * deg);
        draw(i);
        canvas.restore();
      }
    }

    marks(
      1.5,
      (_) => canvas.drawLine(
        const Offset(-3, -r),
        const Offset(3, -r + 10),
        stroke
          ..color = AppTokens.live
          ..strokeWidth = 2,
      ),
    );
    marks(7.5, (index) {
      const from = Offset(0, -inner);
      final to = Offset(index.isEven ? 27 : -27, -inner + 84);
      final spoke = Paint()
        ..strokeWidth = 1.5
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AppTokens.spoke, AppTokens.spokeEnd],
        ).createShader(Rect.fromPoints(from, to));
      canvas.drawLine(from, to, spoke);
    });
    marks(2.5, (index) {
      final major = index % 5 == 0;
      canvas.drawLine(
        const Offset(0, -scale - 4),
        Offset(0, -scale - (major ? 18 : 11)),
        stroke
          ..color = AppTokens.ink
          ..strokeWidth = major ? 3 : 1.5,
      );
      if (major) {
        final label = TextPainter(
          text: TextSpan(
            text: (index / 10).toStringAsFixed(index % 10 == 0 ? 0 : 1),
            style: AppTokens.dialNumber,
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        label.paint(
          canvas,
          Offset(-label.width / 2, -scale - 35 - label.height / 2),
        );
        label.dispose();
      }
    });
    if (showPointer) {
      canvas.drawLine(
        const Offset(0, -r - 16),
        const Offset(0, -scale - 4),
        stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = AppTokens.pointer,
      );
    }
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.position != position || old.showPointer != showPointer;
}
