import 'dart:async';

import 'geo_math.dart';
import 'geolocator_position_source.dart';
import 'position_source.dart';

/// One-shot location orchestration for map origin selection (WBS 2.16).
///
/// Contract:
/// - asks for location only when [requestFix] is called, never on start;
/// - never writes the fix to Drift, the outbox, or a log;
/// - any denial, timeout, disabled service, or out-of-bounds coordinate returns
///   [GeoFixResult.fallbackToManualSelection] so the UI falls back to verified
///   node selection instead of guessing a position.
class LocationService {
  LocationService({
    PositionSource? source,
    Duration timeout = const Duration(seconds: 8),
  }) : _source = source ?? const GeolocatorPositionSource(),
       _timeout = timeout;

  final PositionSource _source;
  final Duration _timeout;

  Future<GeoFixResult>? _inFlight;

  /// Runs at most one location attempt at a time; concurrent taps share it so
  /// the OS permission dialog cannot be triggered twice.
  Future<GeoFixResult> requestFix() {
    final pending = _inFlight;
    if (pending != null) return pending;
    final attempt = _attempt().whenComplete(() => _inFlight = null);
    _inFlight = attempt;
    return attempt;
  }

  Future<GeoFixResult> _attempt() async {
    try {
      if (!await _source.isServiceEnabled()) {
        return const GeoFixResult.serviceDisabled();
      }

      var permission = await _source.checkPermission();
      if (permission == GeoPermission.denied) {
        permission = await _source.requestPermission();
      }
      switch (permission) {
        case GeoPermission.denied:
          return const GeoFixResult.permissionDenied();
        case GeoPermission.deniedForever:
          return const GeoFixResult.permissionDeniedForever();
        case GeoPermission.serviceDisabled:
          return const GeoFixResult.serviceDisabled();
        case GeoPermission.unavailable:
          return const GeoFixResult.failed();
        case GeoPermission.granted:
          break;
      }

      final fix = await _source.currentFix(timeout: _timeout).timeout(_timeout);
      // An off-grid or non-finite coordinate is a failed fix, not a marker.
      if (!isValidWgs84(latitude: fix.latitude, longitude: fix.longitude) ||
          !fix.accuracyMeters.isFinite ||
          fix.accuracyMeters < 0) {
        return const GeoFixResult.failed();
      }
      return GeoFixResult.available(fix);
    } on TimeoutException {
      return const GeoFixResult.timeout();
    } on Exception {
      return const GeoFixResult.failed();
    }
  }
}
