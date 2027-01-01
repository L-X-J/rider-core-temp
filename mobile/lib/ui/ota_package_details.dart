import 'package:flutter/material.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';
import 'package:icxl_rtemp_companion/theme/app_theme.dart';
import 'package:icxl_rtemp_companion/ui/ota_progress.dart';

class OtaPackageDetails extends StatelessWidget {
  const OtaPackageDetails({
    super.key,
    required this.file,
    required this.deviceId,
  });
  final FirmwarePackage file;
  final String deviceId;

  @override
  Widget build(BuildContext context) {
    final online = file.onlineMinimum != null;
    return OtaDisclosure(
      title: Row(
        children: [
          Icon(
            online ? Icons.verified_outlined : Icons.insert_drive_file_outlined,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(online ? '已校验在线固件' : '本地升级包', style: AppTokens.status),
                const SizedBox(height: 4),
                Text(file.name, style: AppTokens.note),
                if (!online) const Text('展开核对 SHA-256', style: AppTokens.note),
              ],
            ),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText('设备  $deviceId', style: AppTokens.note),
            const SizedBox(height: 10),
            Text('${file.bytes.length} 字节 · SHA-256', style: AppTokens.note),
            if (!online) const Text('请与发布方提供的值核对。', style: AppTokens.note),
            SelectableText(
              file.sha256Hex,
              style: AppTokens.note.copyWith(fontFamily: 'monospace'),
            ),
          ],
        ),
      ),
    );
  }
}

class OtaPrecautions extends StatelessWidget {
  const OtaPrecautions({super.key});

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final (icon, verb, object) in const [
        (Icons.bluetooth_connected_rounded, '靠近', '胸带'),
        (Icons.power_rounded, '保持', '供电'),
        (Icons.phone_iphone_rounded, '留在', '本页'),
      ])
        Expanded(
          child: Semantics(
            label: '$verb$object',
            excludeSemantics: true,
            child: Column(
              children: [
                Icon(icon, size: 28),
                const SizedBox(height: 6),
                Wrap(
                  alignment: WrapAlignment.center,
                  children: [
                    Text(verb, style: AppTokens.note),
                    Text(object, style: AppTokens.note),
                  ],
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
