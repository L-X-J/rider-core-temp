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
}
