import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

/// WBS 2.16 — straight-line distance and WGS84 validation.
///
/// These values are geographic distance only; nothing here is a safety radius
/// or a claim that travel between the points is possible.
void main() {
  group('WBS 2.16 haversineMeters', () {
    test('same coordinate is zero distance', () {
      expect(
        haversineMeters(
          fromLatitude: -7.5407,
          fromLongitude: 110.4461,
          toLatitude: -7.5407,
          toLongitude: 110.4461,
        ),
        0,
      );
    });

    test('one degree of latitude is about 111.2 km', () {
      final meters = haversineMeters(
        fromLatitude: 0,
        fromLongitude: 110,
        toLatitude: 1,
        toLongitude: 110,
      );
      expect(meters, closeTo(111194.93, 5));
    });

    test('crossing the antimeridian stays a short hop, not a global trip', () {
      final meters = haversineMeters(
        fromLatitude: -1,
        fromLongitude: 179.9,
        toLatitude: -1,
        toLongitude: -179.9,
      );
      expect(meters, closeTo(22238.99, 5));
    });

    test('is symmetric', () {
      final forward = haversineMeters(
        fromLatitude: -7.54,
        fromLongitude: 110.44,
        toLatitude: -7.79,
        toLongitude: 110.36,
      );
      final backward = haversineMeters(
        fromLatitude: -7.79,
        fromLongitude: 110.36,
        toLatitude: -7.54,
        toLongitude: 110.44,
      );
      expect(forward, closeTo(backward, 0.001));
    });
  });

  group('WBS 2.16 isValidWgs84', () {
    test('accepts in-range coordinates', () {
      expect(isValidWgs84(latitude: -7.54, longitude: 110.44), isTrue);
      expect(isValidWgs84(latitude: 0, longitude: 0), isTrue);
      expect(isValidWgs84(latitude: 90, longitude: 180), isTrue);
      expect(isValidWgs84(latitude: -90, longitude: -180), isTrue);
    });

    test('rejects out-of-range and non-finite coordinates', () {
      expect(isValidWgs84(latitude: 90.1, longitude: 110), isFalse);
      expect(isValidWgs84(latitude: -90.1, longitude: 110), isFalse);
      expect(isValidWgs84(latitude: -7.54, longitude: 180.1), isFalse);
      expect(isValidWgs84(latitude: -7.54, longitude: -180.1), isFalse);
      expect(isValidWgs84(latitude: double.nan, longitude: 110), isFalse);
      expect(
        isValidWgs84(latitude: -7.54, longitude: double.infinity),
        isFalse,
      );
    });
  });

  group('WBS 2.16 formatDistanceMeters', () {
    test('uses meters below one kilometre', () {
      expect(formatDistanceMeters(0), '0 m');
      expect(formatDistanceMeters(500), '500 m');
      expect(formatDistanceMeters(999), '999 m');
    });

    test('uses a comma decimal separator for kilometres', () {
      expect(formatDistanceMeters(1000), '1,0 km');
      expect(formatDistanceMeters(1234), '1,2 km');
      expect(formatDistanceMeters(12345), '12,3 km');
    });

    test('drops decimals at a hundred kilometres and above', () {
      expect(formatDistanceMeters(123456), '123 km');
    });

    test('never fabricates a distance when the value is unknown', () {
      expect(formatDistanceMeters(null), 'Jarak tidak tersedia');
      expect(formatDistanceMeters(-1), 'Jarak tidak tersedia');
      expect(formatDistanceMeters(double.nan), 'Jarak tidak tersedia');
    });
  });
}
