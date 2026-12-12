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

GeoFix fixAt({
  double latitude = -7.54,
  double longitude = 110.44,
  double accuracyMeters = 12,
}) => GeoFix(
  latitude: latitude,
  longitude: longitude,
  accuracyMeters: accuracyMeters,
  capturedAtUtc: DateTime.utc(2026, 12, 10, 12),
);

void main() {
  group('WBS 2.16 LocationService one-shot', () {
    test('granted permission with a valid fix returns it', () async {
      final source = _FakeSource(fix: fixAt());
      final result = await LocationService(source: source).requestFix();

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
      final result = await LocationService(source: source).requestFix();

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
        final result = await LocationService(source: source).requestFix();

        expect(source.requestCalls, 1);
        expect(result.status, GeoFixStatus.available);
      },
    );

    test('permanent denial is reported distinctly', () async {
      final source = _FakeSource(
        checkResult: GeoPermission.deniedForever,
        requestResult: GeoPermission.deniedForever,
      );
      final result = await LocationService(source: source).requestFix();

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
        final result = await LocationService(source: source).requestFix();

        expect(result.status, GeoFixStatus.serviceDisabled);
        expect(result.fallbackToManualSelection, isTrue);
        expect(source.checkCalls, 0);
      },
    );

    test('timeout falls back without throwing', () async {
      final source = _FakeSource(throws: TimeoutException('slow'));
      final result = await LocationService(source: source).requestFix();

      expect(result.status, GeoFixStatus.timeout);
      expect(result.fallbackToManualSelection, isTrue);
    });

    test('platform error falls back without throwing', () async {
      final source = _FakeSource(throws: Exception('platform'));
      final result = await LocationService(source: source).requestFix();

      expect(result.status, GeoFixStatus.failed);
    });

    test(
      'out-of-bounds coordinate is rejected, not turned into a marker',
      () async {
        final source = _FakeSource(fix: fixAt(latitude: 91, longitude: 110));
        final result = await LocationService(source: source).requestFix();

        expect(result.status, GeoFixStatus.failed);
        expect(result.hasFix, isFalse);
      },
    );

    for (final accuracyMeters in [double.nan, double.infinity, -1.0]) {
      test('rejects invalid accuracy metadata: $accuracyMeters', () async {
        final source = _FakeSource(fix: fixAt(accuracyMeters: accuracyMeters));
        final result = await LocationService(source: source).requestFix();

        expect(result.status, GeoFixStatus.failed);
        expect(result.fallbackToManualSelection, isTrue);
      });
    }

    test(
      'concurrent calls share one attempt and one permission prompt',
      () async {
        final source = _FakeSource(fix: fixAt());
        final service = LocationService(source: source);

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
