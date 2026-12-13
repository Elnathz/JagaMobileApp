import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.16 / T10 — one-shot location: every failure path must fall back to
/// manual verified-node selection, and the fix must not leak into text.
class _FakeSource implements PositionSource {
  _FakeSource({
    this.serviceEnabled = true,
    this.checkResult = GeoPermission.granted,
    this.requestResult = GeoPermission.granted,
    this.fix,
    this.throws,
  });

  bool serviceEnabled;
  GeoPermission checkResult;
  GeoPermission requestResult;
  GeoFix? fix;
  Object? throws;

  int checkCalls = 0;
  int requestCalls = 0;
  int fixCalls = 0;

  @override
  Future<bool> isServiceEnabled() async => serviceEnabled;

  @override
  Future<GeoPermission> checkPermission() async {
    checkCalls++;
    return checkResult;
  }

  @override
  Future<GeoPermission> requestPermission() async {
    requestCalls++;
    return requestResult;
  }

  @override
  Future<GeoFix> currentFix({required Duration timeout}) async {
    fixCalls++;
    final error = throws;
    if (error != null) throw error;
    final value = fix;
    if (value == null) throw StateError('no fix configured');
    return value;
  }
}

final DateTime _fixedNowUtc = DateTime.utc(2026, 12, 10, 12);

GeoFix fixAt({
  double latitude = -7.54,
  double longitude = 110.44,
  double accuracyMeters = 12,
  DateTime? capturedAtUtc,
}) => GeoFix(
  latitude: latitude,
  longitude: longitude,
  accuracyMeters: accuracyMeters,
  capturedAtUtc: capturedAtUtc ?? _fixedNowUtc,
);

LocationService _service(_FakeSource source) =>
    LocationService(source: source, nowUtc: () => _fixedNowUtc);

void main() {
  group('WBS 2.16 LocationService one-shot', () {
    test('granted permission with a valid fix returns it', () async {
      final source = _FakeSource(fix: fixAt());
      final result = await _service(source).requestFix();

      expect(result.status, GeoFixStatus.available);
      expect(result.hasFix, isTrue);
      expect(result.fallbackToManualSelection, isFalse);
      expect(result.fix!.latitude, -7.54);
      expect(source.fixCalls, 1);
    });

    test('denied permission falls back to manual node selection', () async {
      final source = _FakeSource(
        checkResult: GeoPermission.denied,
        requestResult: GeoPermission.denied,
      );
      final result = await _service(source).requestFix();

      expect(result.status, GeoFixStatus.permissionDenied);
      expect(result.fallbackToManualSelection, isTrue);
      expect(result.fix, isNull);
      expect(source.fixCalls, 0, reason: 'no position read without permission');
    });

    test(
      'a first-time denial that is then granted proceeds to a fix',
      () async {
        final source = _FakeSource(
          checkResult: GeoPermission.denied,
          requestResult: GeoPermission.granted,
          fix: fixAt(),
        );
        final result = await _service(source).requestFix();

        expect(source.requestCalls, 1);
        expect(result.status, GeoFixStatus.available);
      },
    );

    test('permanent denial is reported distinctly', () async {
      final source = _FakeSource(
        checkResult: GeoPermission.deniedForever,
        requestResult: GeoPermission.deniedForever,
      );
      final result = await _service(source).requestFix();

      expect(result.status, GeoFixStatus.permissionDeniedForever);
      expect(
        source.requestCalls,
        0,
        reason: 'do not re-prompt a permanent denial',
      );
    });

    test(
      'disabled location service is not treated as a permission denial',
      () async {
        final source = _FakeSource(serviceEnabled: false);
        final result = await _service(source).requestFix();

        expect(result.status, GeoFixStatus.serviceDisabled);
        expect(result.fallbackToManualSelection, isTrue);
        expect(source.checkCalls, 0);
      },
    );

    test('timeout falls back without throwing', () async {
      final source = _FakeSource(throws: TimeoutException('slow'));
      final result = await _service(source).requestFix();

      expect(result.status, GeoFixStatus.timeout);
      expect(result.fallbackToManualSelection, isTrue);
    });

    test('platform error falls back without throwing', () async {
      final source = _FakeSource(throws: Exception('platform'));
      final result = await _service(source).requestFix();

      expect(result.status, GeoFixStatus.failed);
    });

    for (final coords in <({String label, double lat, double lon})>[
      (label: 'lat > 90', lat: 91, lon: 110),
      (label: 'lat < -90', lat: -91, lon: 110),
      (label: 'lon > 180', lat: -7.5, lon: 181),
      (label: 'lon < -180', lat: -7.5, lon: -181),
      (label: 'lat NaN', lat: double.nan, lon: 110),
      (label: 'lat Infinity', lat: double.infinity, lon: 110),
      (label: 'lon NaN', lat: -7.5, lon: double.nan),
      (label: 'lon -Infinity', lat: -7.5, lon: double.negativeInfinity),
    ]) {
      test(
        'out-of-bounds or non-finite coordinate (${coords.label}) is rejected',
        () async {
          final source = _FakeSource(
            fix: fixAt(latitude: coords.lat, longitude: coords.lon),
          );
          final result = await _service(source).requestFix();

          expect(result.status, GeoFixStatus.failed);
          expect(result.hasFix, isFalse);
          expect(result.fallbackToManualSelection, isTrue);
        },
      );
    }

    for (final accuracyMeters in [
      double.nan,
      double.infinity,
      -1.0,
      LocationService.defaultMaxAccuracyMeters + 0.01,
    ]) {
      test(
        'rejects invalid or imprecise accuracy metadata: $accuracyMeters',
        () async {
          final source = _FakeSource(
            fix: fixAt(accuracyMeters: accuracyMeters),
          );
          final result = await _service(source).requestFix();

          expect(result.status, GeoFixStatus.failed);
          expect(result.fallbackToManualSelection, isTrue);
        },
      );
    }

    test('accepts accuracy exactly at defaultMaxAccuracyMeters', () async {
      final source = _FakeSource(
        fix: fixAt(accuracyMeters: LocationService.defaultMaxAccuracyMeters),
      );
      final result = await _service(source).requestFix();

      expect(result.status, GeoFixStatus.available);
      expect(result.hasFix, isTrue);
    });

    test(
      'accepts timestamp exactly at stale and future-skew boundaries',
      () async {
        final atStaleBoundary = _FakeSource(
          fix: fixAt(
            capturedAtUtc: _fixedNowUtc.subtract(
              LocationService.defaultMaxFixAge,
            ),
          ),
        );
        final staleBoundaryResult = await _service(
          atStaleBoundary,
        ).requestFix();
        expect(staleBoundaryResult.status, GeoFixStatus.available);

        final atFutureBoundary = _FakeSource(
          fix: fixAt(
            capturedAtUtc: _fixedNowUtc.add(
              LocationService.defaultMaxFutureSkew,
            ),
          ),
        );
        final futureBoundaryResult = await _service(
          atFutureBoundary,
        ).requestFix();
        expect(futureBoundaryResult.status, GeoFixStatus.available);
      },
    );

    test(
      'rejects stale and future timestamps outside allowed tolerances',
      () async {
        final staleSource = _FakeSource(
          fix: fixAt(
            capturedAtUtc: _fixedNowUtc
                .subtract(LocationService.defaultMaxFixAge)
                .subtract(const Duration(seconds: 1)),
          ),
        );
        final staleResult = await _service(staleSource).requestFix();
        expect(staleResult.status, GeoFixStatus.failed);
        expect(staleResult.fallbackToManualSelection, isTrue);

        final futureSource = _FakeSource(
          fix: fixAt(
            capturedAtUtc: _fixedNowUtc
                .add(LocationService.defaultMaxFutureSkew)
                .add(const Duration(seconds: 1)),
          ),
        );
        final futureResult = await _service(futureSource).requestFix();
        expect(futureResult.status, GeoFixStatus.failed);
        expect(futureResult.fallbackToManualSelection, isTrue);
      },
    );

    test('never caches a previous fix when a subsequent read fails', () async {
      final source = _FakeSource(fix: fixAt());
      final service = _service(source);

      final first = await service.requestFix();
      expect(first.status, GeoFixStatus.available);

      source.fix = fixAt(
        capturedAtUtc: _fixedNowUtc.subtract(const Duration(minutes: 10)),
      );
      final second = await service.requestFix();
      expect(second.status, GeoFixStatus.failed);
      expect(second.fix, isNull);
    });

    test(
      'concurrent calls share one attempt and one permission prompt',
      () async {
        final source = _FakeSource(fix: fixAt());
        final service = _service(source);

        final results = await Future.wait([
          service.requestFix(),
          service.requestFix(),
        ]);

        expect(
          results.every((r) => r.status == GeoFixStatus.available),
          isTrue,
        );
        expect(source.fixCalls, 1);
      },
    );

    test('result and fix never expose coordinates through toString', () {
      final geoFix = fixAt(latitude: -7.123456, longitude: 110.654321);
      final result = GeoFixResult.available(geoFix);

      expect(result.toString(), isNot(contains('-7.123456')));
      expect(result.toString(), isNot(contains('110.654321')));
      expect(geoFix.toString(), isNot(contains('-7.123456')));
      expect(geoFix.toString(), isNot(contains('110.654321')));
    });
  });
}
