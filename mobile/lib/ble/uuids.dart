/// BLE UUID map for the OCBT companion protocol.
/// Always match by UUID — never by characteristic handle ordinals.
library;

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:icxl_rtemp_companion/app_info.dart';

/// Case-sensitive prefix of the local name in the current advertisement.
const kDeviceNamePrefix = 'OCBT-';

bool matchesDeviceName(String name) =>
    name.startsWith(kDeviceNamePrefix) || name == legacyDeviceName;

/// Primary temperature notify characteristic (41-byte debug snapshot).
final Guid kNotifyCharacteristicUuid = Guid(
  '00002111-5B1E-4347-B07C-97B514DAE121',
);

/// Device Information Service / Model Number and Firmware Revision (UTF-8).
final Guid kDeviceInformationServiceUuid = Guid('180a');
final Guid kDeviceModelUuid = Guid('2a24');
final Guid kFirmwareRevisionUuid = Guid('2a26');

/// Optional, read-only factory registration and checked layout.
final Guid kUpdateIdentityService = Guid(
  '00002130-5B1E-4347-B07C-97B514DAE121',
);
final Guid kUpdateIdentity = Guid('00002131-5B1E-4347-B07C-97B514DAE121');

/// Standard Battery Service.
final Guid kBatteryServiceUuid = Guid('0000180F-0000-1000-8000-00805F9B34FB');

/// Standard Battery Level characteristic.
final Guid kBatteryLevelUuid = Guid('00002A19-0000-1000-8000-00805F9B34FB');

/// Fixed notify payload length.
const int kFrameLength = 41;

/// Invalid temperature sentinel (int16 LE). Treat as null / do not plot.
const int kInvalidTempSentinel = 0x7FFF;

/// Optional, physically confirmed history snapshot (firmware 0.5.0+).
final Guid kHistoryServiceUuid = Guid('00002120-5B1E-4347-B07C-97B514DAE121');
final Guid kHistoryCharacteristicUuid = Guid(
  '00002121-5B1E-4347-B07C-97B514DAE121',
);

/// JieLi RCSP. Subscribing to AE02 claims the only OTA session.
final Guid kOtaServiceUuid = Guid('ae00');
final Guid kOtaWriteUuid = Guid('ae01');
final Guid kOtaNotifyUuid = Guid('ae02');
