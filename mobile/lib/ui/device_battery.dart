import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/models/temp_sample.dart' show ChargeState;
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/status_labels.dart';

/// The battery level and charging state arrive on independent BLE services.
class DeviceBattery extends StatelessWidget {
  const DeviceBattery({super.key, required this.status});

  final DeviceStatus status;

  @override
  Widget build(BuildContext context) {
    final level = status.batteryPercent;
    final charge = status.chargeState;
    final mark = switch (charge) {
      ChargeState.charging => Icons.bolt_rounded,
      ChargeState.full => Icons.check_rounded,
      ChargeState.inputFault => Icons.warning_amber_rounded,
      ChargeState.blocked => Icons.block_rounded,
      ChargeState.unavailable || ChargeState.unplugged => null,
    };
    final stacked =
        MediaQuery.sizeOf(context).width < 375 ||
        MediaQuery.textScalerOf(context).scale(17) > 23;
    final gauge = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 2,
      children: [
        if (mark != null) Icon(mark, size: 20, color: AppTokens.ink),
        CustomPaint(size: const Size(31, 16), painter: _BatteryPainter(level)),
      ],
    );
    final value = Text(
      level == null ? '—' : '$level%',
      style: AppTokens.body.copyWith(
        fontWeight: FontWeight.w600,
        fontFeatures: AppTokens.numbers,
        color: level != null && level < 20 ? AppTokens.pointer : AppTokens.ink,
      ),
    );
    return Tooltip(
      message: StatusLabels.battery(level, charge),
      triggerMode: TooltipTriggerMode.tap,
      decoration: const ShapeDecoration(
        color: AppTokens.ink,
        shape: StadiumBorder(),
      ),
      textStyle: AppTokens.caption.copyWith(color: AppTokens.mint),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Flex(
              direction: stacked ? Axis.vertical : Axis.horizontal,
              mainAxisSize: MainAxisSize.min,
              spacing: stacked ? 2 : 6,
              children: [gauge, value],
            ),
          ),
        ),
      ),
    );
  }
}

class _BatteryPainter extends CustomPainter {
  const _BatteryPainter(this.level);
  final int? level;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Paint()
      ..color = AppTokens.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final body = Rect.fromLTWH(0, 0, size.width - 4, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(body.deflate(1), const Radius.circular(3)),
      ink,
    );
    canvas.drawLine(
      Offset(size.width - 1, size.height / 2 - 2),
      Offset(size.width - 1, size.height / 2 + 2),
      ink,
    );
    final percent = level;
    if (percent == null || percent == 0) return;
    final cell = body.deflate(3.5);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          cell.left,
          cell.top,
          cell.width * percent / 100,
          cell.height,
        ),
        const Radius.circular(1.5),
      ),
      ink..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(_BatteryPainter oldDelegate) => level != oldDelegate.level;
}
