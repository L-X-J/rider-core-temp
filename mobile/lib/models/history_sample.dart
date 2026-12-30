/// A decoded device sample. Sequence numbers include non-sample anchor slots.
/// Elapsed time starts at the first retained sample of each continuous segment.
class HistorySample {
  const HistorySample({
    required this.sequence,
    required this.segment,
    required this.elapsedSeconds,
    required this.uptimeSeconds,
    required this.skinCenti,
    required this.coreCenti,
    required this.bpm,
    required this.batteryPercent,
    required this.chargeState,
    required this.keyPressed,
    this.diagnostics,
  });

  final int sequence;
  final int segment;
  final int elapsedSeconds;
  final int? uptimeSeconds;
  final int? skinCenti;
  final int? coreCenti;
  final int? bpm;
  final int batteryPercent;
  final int chargeState;
  final bool keyPressed;

  /// LOG1 contains no evidence about sensor acquisition or model readiness.
  final HistoryDiagnostics? diagnostics;
}

class HistoryDiagnostics {
  const HistoryDiagnostics({
    required this.sequence,
    required this.rawCenti,
    required this.contactCenti,
    required this.driver,
    required this.filter,
    required this.wear,
    required this.freshness,
    required this.model,
    required this.historySeconds,
    required this.resume,
    required this.reset,
    required this.hrState,
    required this.hrObserved,
    required this.hrUsed,
    required this.failures,
    required this.crcRetries,
    required this.lastError,
  });

  final int sequence;
  final int? rawCenti;
  final int? contactCenti;
  final String driver;
  final String filter;
  final String wear;
  final String freshness;
  final String model;
  final int historySeconds;
  final bool resume;
  final String reset;
  final String hrState;
  final bool hrObserved;
  final bool hrUsed;
  final int failures;
  final int crcRetries;
  final String lastError;
}
