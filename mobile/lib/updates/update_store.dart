import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Cache failures must never disable BLE or local OTA. Only preferences
/// survive cache eviction. Neither file contains any device measurements.
class UpdateStore {
  final _memory = <String, Map<String, dynamic>>{};

  Future<File> _file(String key) async {
    final dir = key == 'reminders'
        ? await getApplicationSupportDirectory()
        : await getTemporaryDirectory();
    return File('${dir.path}/rider-updates/$key.json');
  }

  Future<Map<String, dynamic>> read(String key) async {
    if (_memory.containsKey(key)) return _memory[key]!;
    try {
      final file = await _file(key);
      if (await file.length() <= 8 * 1024 * 1024) {
        final data = jsonDecode(await file.readAsString());
        if (data is Map<String, dynamic>) return _memory[key] ??= data;
      }
    } catch (_) {
      // First run, eviction and interrupted writes are cache misses.
    }
    return _memory[key] ??= {};
  }

  Future<void> write(String key, Map<String, dynamic> data) async {
    _memory[key] = data;
    try {
      final file = await _file(key);
      await file.parent.create(recursive: true);
      final temp = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}',
      );
      await temp.writeAsString(jsonEncode(data), flush: key == 'reminders');
      await temp.rename(file.path);
    } catch (_) {
      // The in-memory value still applies for this session.
    }
  }
}
