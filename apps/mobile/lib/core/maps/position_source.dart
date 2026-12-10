/// One-shot location fix captured on the device.
///
/// Deliberately not serialisable and never written to Drift, logs, or the
/// outbox: PRD §3 forbids storing a resident's precise location. The object only
/// lives in memory long enough to pick a map origin.
class GeoFix {
  const GeoFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.capturedAtUtc,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime capturedAtUtc;

  /// Never includes coordinates, so this is safe to log or show in diagnostics.
  @override
  String toString() =>
      'GeoFix(accuracy: ${accuracyMeters.toStringAsFixed(0)}m, '
      'capturedAt: ${capturedAtUtc.toIso8601String()})';
}

enum GeoPermission {
  granted,
  denied,
  deniedForever,
  serviceDisabled,
  unavailable,
}

enum GeoFixStatus {
  available,
  permissionDenied,
  permissionDeniedForever,
  serviceDisabled,
  timeout,
  failed,
}

/// Outcome of one location attempt.
///
/// [fallbackToManualSelection] is the flag the UI binds to: whenever it is true
/// the user must pick a verified map node themselves. There is no implicit
/// "nearest node" and no invented connector between the fix and the graph.
class GeoFixResult {
  const GeoFixResult({required this.status, this.fix});

  const GeoFixResult.available(GeoFix this.fix)
    : status = GeoFixStatus.available;

  const GeoFixResult.permissionDenied()
    : this(status: GeoFixStatus.permissionDenied);

  const GeoFixResult.permissionDeniedForever()
    : this(status: GeoFixStatus.permissionDeniedForever);

  const GeoFixResult.serviceDisabled()
    : this(status: GeoFixStatus.serviceDisabled);

  const GeoFixResult.timeout() : this(status: GeoFixStatus.timeout);

  const GeoFixResult.failed() : this(status: GeoFixStatus.failed);

  final GeoFixStatus status;
  final GeoFix? fix;

  bool get hasFix => status == GeoFixStatus.available && fix != null;

  bool get fallbackToManualSelection => !hasFix;

  @override
  String toString() => 'GeoFixResult(status: $status)';
}

/// Platform-free seam so the service can be tested without location channels.
abstract interface class PositionSource {
  Future<bool> isServiceEnabled();
  Future<GeoPermission> checkPermission();
  Future<GeoPermission> requestPermission();
  Future<GeoFix> currentFix({required Duration timeout});
}
