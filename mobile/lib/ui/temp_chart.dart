import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/ble/ble_controller.dart';
import 'package:icxl_rtemp_companion/models/temp_sample.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';

/// Rolling last-5-minutes temperature chart.
/// Null / 0x7FFF → gap (FlSpot.nullSpot, no line through) + reading 「—」.
class TempChart extends StatelessWidget {
  const TempChart({super.key, required this.samples});

  final List<TempSample> samples;

  @override
  Widget build(BuildContext context) {
    final window = BleController.chartWindow;
    final now = samples.isEmpty ? DateTime.now() : samples.last.timestamp;
    final origin = now.subtract(window);
    final maxX = window.inMilliseconds.toDouble();

    /// Include null spots so fl_chart breaks the stroke across gaps.
    List<FlSpot> spots(double? Function(TempSample) pick) {
      final out = <FlSpot>[];
      for (final s in samples) {
        final x = s.timestamp.difference(origin).inMilliseconds.toDouble();
        if (x < 0) continue;
        final v = pick(s);
        if (v == null) {
          out.add(FlSpot.nullSpot);
        } else {
          out.add(FlSpot(x, v));
        }
      }
      return out;
    }

    final raw = spots((s) => s.sensorRaw);
    final skin = spots((s) => s.skinFiltered);
    final core = spots((s) => s.core);

    var minY = 35.0;
    var maxY = 38.0;
    var haveY = false;
    void consider(List<FlSpot> list) {
      for (final p in list) {
        if (p.isNull()) continue;
        if (!haveY) {
          minY = p.y;
          maxY = p.y;
          haveY = true;
        } else {
          if (p.y < minY) minY = p.y;
          if (p.y > maxY) maxY = p.y;
        }
      }
    }

    consider(raw);
    consider(skin);
    consider(core);
    final pad = ((maxY - minY) * 0.15).clamp(0.2, 1.0);
    minY -= pad;
    maxY += pad;
    final range = maxY - minY;
    final step = range < 2
        ? 0.5
        : range < 6
        ? 1.0
        : range < 20
        ? 4.0
        : 10.0;

    final hasData = samples.any((s) => s.hasAnyTemp);

    final latest = samples.lastOrNull;
    const names = ['原始传感器', '滤波皮温', '核心估算'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('温度趋势', style: AppTokens.headline),
        const SizedBox(height: 5),
        const Text('最近 5 分钟  ·  °C', style: AppTokens.body),
        const SizedBox(height: 22),
        SizedBox(
          height: AppTokens.chartHeight,
          child: !hasData
              ? const Center(child: Text('暂无数据', style: AppTokens.body))
              : LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: maxX,
                    minY: minY,
                    maxY: maxY,
                    clipData: const FlClipData.all(),
                    gridData: FlGridData(
                      drawVerticalLine: false,
                      horizontalInterval: step,
                      getDrawingHorizontalLine: (_) =>
                          const FlLine(color: AppTokens.grid, strokeWidth: 1),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 44,
                          interval: step,
                          minIncluded: false,
                          maxIncluded: false,
                          getTitlesWidget: (v, _) =>
                              Text(v.toStringAsFixed(1), style: AppTokens.axis),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 30,
                          interval: maxX / 5,
                          getTitlesWidget: (v, _) {
                            final minutes = ((maxX - v) / 60000).round();
                            return Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                minutes == 0 ? '末次' : '−${minutes}m',
                                style: AppTokens.axis,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineTouchData: LineTouchData(
                      touchTooltipData: LineTouchTooltipData(
                        fitInsideHorizontally: true,
                        fitInsideVertically: true,
                        getTooltipColor: (_) => AppTokens.ink,
                        getTooltipItems: (touched) => touched
                            .map(
                              (s) => LineTooltipItem(
                                '${names[s.barIndex]}  ${s.y.toStringAsFixed(2)} °C',
                                AppTokens.caption.copyWith(
                                  color: AppTokens.mint,
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                    lineBarsData: [
                      _bar(raw, AppTokens.slate, 1.5),
                      _bar(skin, AppTokens.deepTan, 3),
                      _bar(core, AppTokens.ink, 4),
                    ],
                  ),
                  duration: Duration.zero,
                ),
        ),
        const SizedBox(height: 22),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _Stat(names[2], latest?.core, AppTokens.ink)),
            const SizedBox(width: 12),
            Expanded(
              child: _Stat(names[1], latest?.skinFiltered, AppTokens.deepTan),
            ),
          ],
        ),
        const SizedBox(height: 14),
        const Divider(),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTokens.logRow),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            runAlignment: WrapAlignment.center,
            spacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _Swatch(AppTokens.slate),
                  const SizedBox(width: 8),
                  Flexible(child: Text(names[0], style: AppTokens.body)),
                ],
              ),
              Text(
                '${latest?.sensorRaw?.toStringAsFixed(2) ?? '—'} °C',
                style: AppTokens.body.copyWith(
                  color: AppTokens.slate,
                  fontFeatures: AppTokens.numbers,
                ),
              ),
            ],
          ),
        ),
        const Divider(),
      ],
    );
  }

  LineChartBarData _bar(List<FlSpot> spots, Color color, double width) =>
      LineChartBarData(
        spots: spots,
        color: color,
        barWidth: width,
        isStrokeCapRound: true,
        isStrokeJoinRound: true,
        dotData: const FlDotData(show: false),
        belowBarData: BarAreaData(show: false),
      );
}

class _Swatch extends StatelessWidget {
  const _Swatch(this.color);
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 20,
    height: 5,
    decoration: ShapeDecoration(shape: const StadiumBorder(), color: color),
  );
}

class _Stat extends StatelessWidget {
  const _Stat(this.name, this.value, this.color);
  final String name;
  final double? value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          _Swatch(color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              style: AppTokens.body.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(value?.toStringAsFixed(2) ?? '—', style: AppTokens.stat),
      ),
      const Text('末次记录（°C）', style: AppTokens.caption),
    ],
  );
}
