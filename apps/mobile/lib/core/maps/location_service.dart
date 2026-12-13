import 'dart:async';

import 'geo_math.dart';
import 'geolocator_position_source.dart';
import 'position_source.dart';

/// One-shot location orchestration for map origin selection (WBS 2.16).
///
/// Contract:
/// - asks for location only when [requestFix] is called, never on start;
/// - never writes the fix to Drift, the outbox, or a log;
/// - rejects off-grid/non-finite coordinates, stale or future timestamps
///   beyond allowed clock skew, and fixes worse than [defaultMaxAccuracyMeters];
/// - any denial, timeout, disabled service, or rejected fix returns
///   [GeoFixResult.fallbackToManualSelection] so the UI falls back to verified
///   node selection instead of guessing a position.
class LocationService {
  static const Duration defaultMaxFixAge = Duration(minutes: 5);
  static const Duration defaultMaxFutureSkew = Duration(minutes: 1);
  static const double defaultMaxAccuracyMeters = 250.0;

  LocationService({
    PositionSource? source,
    Duration timeout = const Duration(seconds: 8),
    DateTime Function()? nowUtc,
    Duration maxFixAge = defaultMaxFixAge,
    Duration maxFutureSkew = defaultMaxFutureSkew,
    double maxAccuracyMeters = defaultMaxAccuracyMeters,
  }) : _source = source ?? const GeolocatorPositionSource(),
       _timeout = timeout,
       _nowUtc = nowUtc ?? _defaultNowUtc,
       _maxFixAge = maxFixAge,
       _maxFutureSkew = maxFutureSkew,
       _maxAccuracyMeters = maxAccuracyMeters {
    if (!maxAccuracyMeters.isFinite || maxAccuracyMeters < 0) {
      throw ArgumentError.value(
        maxAccuracyMeters,
        'maxAccuracyMeters',
        'must be finite and >= 0',
      );
    }
    if (maxFixAge.isNegative) {
      throw ArgumentError.value(maxFixAge, 'maxFixAge', 'must be >= 0');
    }
    if (maxFutureSkew.isNegative) {
      throw ArgumentError.value(maxFutureSkew, 'maxFutureSkew', 'must be >= 0');
    }
  }

  static DateTime _defaultNowUtc() => DateTime.now().toUtc();

  final PositionSource _source;
  final Duration _timeout;
  final DateTime Function() _nowUtc;
  final Duration _maxFixAge;
  final Duration _maxFutureSkew;
  final double _maxAccuracyMeters;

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
      // An off-grid, inaccurate, stale, or future-skewed fix must fall back
      // to manual verified-node selection instead of masquerading as current.
      if (!isValidWgs84(latitude: fix.latitude, longitude: fix.longitude) ||
          !fix.accuracyMeters.isFinite ||
          fix.accuracyMeters < 0 ||
          fix.accuracyMeters > _maxAccuracyMeters) {
        return const GeoFixResult.failed();
      }
      final now = _nowUtc().toUtc();
      final captured = fix.capturedAtUtc.toUtc();
      if (now.difference(captured) > _maxFixAge ||
          captured.difference(now) > _maxFutureSkew) {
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
