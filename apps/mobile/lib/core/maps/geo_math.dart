import 'dart:math' as math;

/// Mean Earth radius used for straight-line distance (WGS84 sphere approx).
const double earthRadiusMeters = 6371000.0;

bool isValidLatitude(double value) =>
    value.isFinite && value >= -90.0 && value <= 90.0;

bool isValidLongitude(double value) =>
    value.isFinite && value >= -180.0 && value <= 180.0;

/// WGS84 bounds check. A coordinate that fails this must never become a marker.
bool isValidWgs84({required double latitude, required double longitude}) =>
    isValidLatitude(latitude) && isValidLongitude(longitude);

/// Validates optional WGS84 coordinates while preserving list-only records.
/// Missing coordinates are valid only when they are not marked verified; a
/// partial pair or any supplied out-of-range coordinate is always invalid.
bool isValidOptionalWgs84({
  required bool coordsVerified,
  required double? latitude,
  required double? longitude,
}) {
  final hasLatitude = latitude != null;
  final hasLongitude = longitude != null;
  if (coordsVerified && (!hasLatitude || !hasLongitude)) return false;
  if (hasLatitude != hasLongitude) return false;
  if (!hasLatitude) return true;
  return isValidWgs84(latitude: latitude, longitude: longitude!);
}

/// Straight-line great-circle distance in meters.
///
/// This is geographic distance only. It is never a safety radius, a travel
/// estimate, or a claim that a route exists between the two points.
double haversineMeters({
  required double fromLatitude,
  required double fromLongitude,
  required double toLatitude,
  required double toLongitude,
}) {
  final deltaLat = _toRadians(toLatitude - fromLatitude);
  final deltaLon = _toRadians(toLongitude - fromLongitude);
  final sinLat = math.sin(deltaLat / 2);
  final sinLon = math.sin(deltaLon / 2);
  final a =
      sinLat * sinLat +
      math.cos(_toRadians(fromLatitude)) *
          math.cos(_toRadians(toLatitude)) *
          sinLon *
          sinLon;
  final clamped = a.clamp(0.0, 1.0);
  final c = 2 * math.atan2(math.sqrt(clamped), math.sqrt(1 - clamped));
  return earthRadiusMeters * c;
}

/// Formats a distance for display. Indonesian decimal comma, no grouping.
String formatDistanceMeters(double? meters) {
  if (meters == null || !meters.isFinite || meters < 0) {
    return 'Jarak tidak tersedia';
  }
  if (meters < 1000) {
    return '${meters.round()} m';
  }
  final km = meters / 1000;
  final digits = km < 100 ? 1 : 0;
  return '${km.toStringAsFixed(digits).replaceAll('.', ',')} km';
}

double _toRadians(double degrees) => degrees * math.pi / 180.0;
