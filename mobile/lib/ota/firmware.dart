import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:icxl_rtemp_companion/app_info.dart';
import 'package:icxl_rtemp_companion/ota/compatibility.dart';

class OtaException implements Exception {
  const OtaException(this.message);
  final String message;
}

/// Every source hands the updater the exact bytes reviewed by the user.
class FirmwarePackage {
  FirmwarePackage._(this.name, this.bytes, this.sha256Hex, this.onlineMinimum);

  final String name;
  final Uint8List bytes;
  final String sha256Hex;
  final String? onlineMinimum;
  // Both historical v004 filename prefixes refer to the T1 hardware.
  static final _fileName = RegExp(
    '^($deviceModel|rider-core-temp)-(?:(${FirmwarePolicy.legacyBoard})-)?'
    r'([0-9]+\.[0-9]+\.[0-9]+(?:[-+][0-9A-Za-z.+-]+)?)\.ufw$',
    caseSensitive: false,
  );

  late final _match = _fileName.firstMatch(name);
  String? get modelHint =>
      _match?[1]?.toLowerCase() == deviceModel.toLowerCase() ||
          _match?[2] != null
      ? deviceModel
      : null;

  /// A filename is a hint for the post-reboot check, never a device reading.
  static String? versionFromName(String name) => _fileName.firstMatch(name)?[3];
  String? get versionHint => versionFromName(name);

  // The 512 KiB Rider currently ships ~394 KiB UFWs, including the loader.
  // Bound allocations independently of package versions and flash layout.
  static const maxBytes = 2 * 1024 * 1024;

  static void checkFile(String name, int length) {
    // Provider names are untrusted. Keep the reviewed extension visible.
    if (name.length > 255 ||
        RegExp(
          r'[\\/\x00-\x1F\x7F\u202A-\u202E\u2066-\u2069]',
        ).hasMatch(name) ||
        !name.toLowerCase().endsWith('.ufw')) {
      throw const OtaException('请选择 .ufw 格式的固件升级包。');
    }
    if (length < 192 || length > maxBytes) {
      throw const OtaException('升级包为空、过小或超过 2 MiB，请检查文件。');
    }
  }

  factory FirmwarePackage.fromBytes(
    String name,
    Uint8List data, {
    String? onlineMinimum,
  }) {
    checkFile(name, data.length);
    // ufw_maker appends this fixed 16-byte trailer. This format check
    // cannot establish the board revision or the publisher's identity.
    final trailer = data.length - 16;
    if (String.fromCharCodes(data, trailer, trailer + 5) != 'JLUFW' ||
        data.skip(trailer + 5).any((b) => b != 0)) {
      throw const OtaException('升级包缺少完整的 JLUFW 文件尾，请重新选择。');
    }
    final bytes = Uint8List.fromList(data).asUnmodifiableView();
    return FirmwarePackage._(
      name,
      bytes,
      sha256.convert(bytes).toString(),
      onlineMinimum,
    );
  }
}

abstract interface class FirmwareSource {
  Future<FirmwarePackage?> select();
}

class LocalFirmwareSource implements FirmwareSource {
  const LocalFirmwareSource();

  @override
  Future<FirmwarePackage?> select() async {
    // Unknown extensions have no reliable system MIME/UTI on either OS.
    final selection = await FilePicker.platform.pickFiles(withData: false);
    if (selection == null) return null;
    final file = selection.files.single;
    FirmwarePackage.checkFile(file.name, file.size);
    final path = file.path;
    if (path == null) throw const OtaException('无法读取这个文件，请先存到手机。');
    final input = await File(path).open();
    try {
      final data = await input.read(file.size + 1);
      if (data.length != file.size) {
        throw const OtaException('读取过程中升级包大小发生变化，请重新选取。');
      }
      return FirmwarePackage.fromBytes(file.name, data);
    } finally {
      await input.close();
    }
  }
}
