/// A missing charger report is distinct from an unplugged device.
enum ChargeState { unavailable, unplugged, charging, full, inputFault, blocked }

/// One parsed temperature sample from a 41-byte debug snapshot frame.
class TempSample {
  TempSample({
    required this.timestamp,
    this.protocolVersion,
    this.flags,
    this.sequence,
    this.sensorRaw,
    this.skinFiltered,
    this.core,
    this.heartRateBpm,
    this.heartRateUsed,
    this.quality,
    this.sensorStatus,
    this.temperatureState,
    this.coreState,
    this.chargeState = ChargeState.unavailable,
  });

  final DateTime timestamp;

  final int? protocolVersion;
  final int? flags;
  final int? sequence;

  /// °C, null when sentinel 0x7FFF.
  final double? sensorRaw;
  final double? skinFiltered;
  final double? core;

  final int? heartRateBpm;
  final bool? heartRateUsed;
  final int? quality;
  final int? sensorStatus;
  final int? temperatureState;
  final int? coreState;
  final ChargeState chargeState;

  bool get hasAnyTemp =>
      sensorRaw != null || skinFiltered != null || core != null;
}
