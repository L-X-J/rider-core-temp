import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/models/device_status.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/status_labels.dart';

class StatusPanel extends StatelessWidget {
  const StatusPanel({super.key, required this.status});
  final DeviceStatus status;

  @override
  Widget build(BuildContext context) {
    final mock = status.connection == ConnectionStateUi.mock;
    final live = mock || status.connection == ConnectionStateUi.connected;
    final hasHeart =
        live && status.heartRateValid == true && status.heartRateBpm != null;
    final rssi = live && !mock ? status.rssiDbm : null;
    final heartHint = !live
        ? '连接已断开'
        : status.heartRateValid == null
        ? '等待状态上报'
        : !hasHeart
        ? '未收到有效心率'
        : status.heartRateUsed == true
        ? '已用于估算'
        : status.heartRateUsed == false
        ? '尚未用于估算'
        : '估算状态未知';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final stack =
                box.maxWidth < 280 ||
                MediaQuery.textScalerOf(context).scale(16) > 22;
            final width = stack ? box.maxWidth : (box.maxWidth - 16) / 2;
            return Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                SizedBox(
                  width: width,
                  child: _Metric(
                    label: '转发心率',
                    unit: 'BPM',
                    value: hasHeart ? '${status.heartRateBpm}' : '—',
                    hint: heartHint,
                  ),
                ),
                SizedBox(
                  width: width,
                  child: _Metric(
                    label: '蓝牙信号',
                    unit: 'dBm',
                    value: rssi?.toString() ?? '—',
                    hint: mock
                        ? '模拟模式无无线信号'
                        : !live
                        ? '连接已断开'
                        : rssi == null
                        ? '暂无连接读数'
                        : rssi >= -60
                        ? '信号强'
                        : rssi >= -75
                        ? '信号中等'
                        : '信号弱',
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        _InfoRow(
          '固件版本',
          mock
              ? '模拟模式'
              : live
              ? (status.firmwareVersion ?? '未读取')
              : '—',
        ),
        ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: EdgeInsets.zero,
          title: const Text('传感器诊断', style: AppTokens.body),
          children: [
            _InfoRow(
              '传感器',
              StatusLabels.sensor(live ? status.sensorStatus : null),
            ),
            _InfoRow(
              '温度状态',
              StatusLabels.temperature(live ? status.temperatureState : null),
            ),
            _InfoRow('核心状态', StatusLabels.core(live ? status.coreState : null)),
            const _InfoRow('按键', DeviceStatus.keyPlaceholder),
          ],
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: AppTokens.row),
          child: Row(
            children: [
              Expanded(child: Text(label, style: AppTokens.body)),
              Expanded(
                flex: 2,
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: AppTokens.body.copyWith(
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTokens.numbers,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(color: AppTokens.ruleLive),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.unit,
    required this.value,
    required this.hint,
  });
  final String label, unit, value, hint;
  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTokens.body.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: value, style: AppTokens.rowValue),
                TextSpan(text: ' $unit', style: AppTokens.note),
              ],
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(hint, style: AppTokens.note),
      ],
    );
  }
}
