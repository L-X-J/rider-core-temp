import 'dart:io';
import 'dart:ui' show Rect;

import 'package:icxl_rtemp_companion/models/history_sample.dart';
import 'package:icxl_rtemp_companion/models/temp_sample.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Both exports share a single UTF-8 attachment, including on iPad.
class CsvExporter {
  static final DateFormat _fileStamp = DateFormat('yyyyMMdd_HHmmss');

  /// Writes CSV under app documents and opens the platform share sheet.
  Future<String> exportAndShare(List<TempSample> samples, {Rect? origin}) =>
      _share(buildCsv(samples), 'icxl_rtemp', origin);

  Future<String> exportHistory(List<HistorySample> samples, {Rect? origin}) =>
      _share(buildHistoryCsv(samples), 'icxl_rtemp_history', origin);

  Future<String> _share(String csv, String prefix, Rect? origin) async {
    final dir = await getApplicationDocumentsDirectory();
    final name = '${prefix}_${_fileStamp.format(DateTime.now())}.csv';
    final path = '${dir.path}/$name';
    final file = File(path);
    // A BOM keeps Chinese headers readable in spreadsheet apps. Some share
    // targets prefer EXTRA_TEXT over EXTRA_STREAM, so send only the file.
    await file.writeAsString('\uFEFF$csv', flush: true);

    await SharePlus.instance.share(
      ShareParams(
        sharePositionOrigin: origin,
        files: [XFile(path, mimeType: 'text/csv', name: name)],
      ),
    );
    return path;
  }

  /// Pure CSV builder (testable offline).
  String buildCsv(List<TempSample> samples) {
    final buf = StringBuffer('采样时间（UTC）,传感器原始温度（℃）,滤波皮温（℃）,核心温度（℃）\n');
    for (final s in samples) {
      buf.writeln(
        '${s.timestamp.toUtc().toIso8601String()},'
        '${_fmt(s.sensorRaw)},'
        '${_fmt(s.skinFiltered)},'
        '${_fmt(s.core)}',
      );
    }
    return buf.toString();
  }

  String buildHistoryCsv(List<HistorySample> samples) {
    const diagnostics = [
      'M601采样序号',
      'M601原始温度（℃）',
      '原始有效',
      '驱动状态',
      '接触温度（℃）',
      '接触有效',
      '滤波状态',
      '佩戴状态',
      '数据新鲜度',
      '皮温有效',
      '核心有效',
      '模型状态',
      '连续有效观测（秒）',
      '短断流恢复预热',
      '最近中断原因',
      '心率状态',
      '已完成心率分钟观测',
      '核心估值采用心率',
      '区间采样失败次数',
      '区间CRC重试次数',
      '区间最近错误阶段',
    ];
    final buf = StringBuffer(
      '记录序号,连续段,段内时间（秒）,开机时间（秒）,皮温（℃）,核心温度（℃）,心率（次/分）,电量（%）,充电状态,按键,日志版本,',
    )..writeln(diagnostics.join(','));
    for (final s in samples) {
      final d = s.diagnostics;
      final fields = d == null
          ? List.filled(diagnostics.length, '')
          : [
              d.sequence,
              _centi(d.rawCenti),
              d.rawCenti == null ? 0 : 1,
              d.driver,
              _centi(d.contactCenti),
              d.contactCenti == null ? 0 : 1,
              d.filter,
              d.wear,
              d.freshness,
              s.skinCenti == null ? 0 : 1,
              s.coreCenti == null ? 0 : 1,
              d.model,
              d.historySeconds,
              d.resume ? 1 : 0,
              d.reset,
              d.hrState,
              d.hrObserved ? 1 : 0,
              d.hrUsed ? 1 : 0,
              d.failures,
              d.crcRetries,
              d.lastError,
            ];
      buf.writeln(
        '${s.sequence},${s.segment},${s.elapsedSeconds},${s.uptimeSeconds ?? ''},'
        '${_centi(s.skinCenti)},${_centi(s.coreCenti)},${s.bpm ?? ''},'
        '${s.batteryPercent},${s.chargeState},${s.keyPressed ? 1 : 0},'
        '${d == null ? 'LOG1' : 'LOG2'},${fields.join(',')}',
      );
    }
    return buf.toString();
  }

  String _centi(int? value) =>
      value == null ? '' : (value / 100).toStringAsFixed(2);

  String _fmt(double? v) => v == null ? '' : v.toStringAsFixed(2);
}
