import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/services.dart';
import 'package:icxl_rtemp_companion/ota/firmware.dart';

/// Cold and warm document opens share a single subscription for the lifetime
/// of the scan route. The platform supplies bytes, never a path to reopen.
abstract final class FirmwareImport {
  static const _channel = EventChannel('com.icxl.rtemp/firmware');

  static Stream<FirmwarePackage> get files =>
      _channel.receiveBroadcastStream().map(decode);

  static FirmwarePackage decode(Object? event) {
    if (event case {'error': final String message}) {
      throw OtaException(message);
    }
    if (event case {
      'name': final String name,
      'bytes': final Uint8List bytes,
    }) {
      return FirmwarePackage.fromBytes(name, bytes);
    }
    throw const OtaException('无法读取升级包，请重新选择。');
  }
}

/// A rejected replacement is an event too. Clear a previously reviewed file
/// on invalid input, while leaving an already confirmed transfer untouched.
class FirmwareInbox
    extends ValueNotifier<({FirmwarePackage? file, String? error})?> {
  FirmwareInbox() : super(null);

  void receive(FirmwarePackage file) => value = (file: file, error: null);

  void reject(Object error) => value = (
    file: null,
    error: error is OtaException ? error.message : '无法打开升级包，请重新选择。',
  );

  void clear() => value = null;
}
