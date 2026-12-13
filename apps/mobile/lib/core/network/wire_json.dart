import '../errors/app_failure.dart';
import '../models/models.dart';
import 'api_client.dart';

/// Shared strict wire-payload parsing utilities so network clients never coerce
/// malformed JSON fields or mismatched security scopes into valid defaults.
abstract final class WireJson {
  static final RegExp uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static final RegExp rfc3339OffsetPattern = RegExp(
    r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?(?:Z|[+-]\d{2}:\d{2})$',
  );

  static Map<String, dynamic> asMap(Object? data, {String? requestId}) {
    if (data is! Map) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return Map<String, dynamic>.from(data);
  }

  static List<Map<String, dynamic>> asMapList(
    Object? data, {
    String? requestId,
  }) {
    if (data is! List) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return data
        .map((row) {
          if (row is! Map) {
            throw AppFailure.malformedPayload(requestId: requestId);
          }
          return Map<String, dynamic>.from(row);
        })
        .toList(growable: false);
  }

  static void assertEnvelopeScope(
    ApiEnvelope envelope, {
    required DataMode expectedDataMode,
    int? expectedScopeEpoch,
  }) {
    if (envelope.mode != expectedDataMode) {
      throw AppFailure.malformedPayload(requestId: envelope.requestId);
    }
    if (expectedScopeEpoch != null &&
        envelope.scopeEpoch != null &&
        envelope.scopeEpoch != expectedScopeEpoch) {
      throw AppFailure.forbidden(
        code: 'SCOPE_EPOCH_MISMATCH',
        userMessage: 'Izin akun atau sesi telah berubah. Muat ulang sesi.',
        requestId: envelope.requestId,
      );
    }
  }

  static String requiredString(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final raw = row[key];
    if (raw is! String || raw.trim().isEmpty) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return raw;
  }

  static String? optionalString(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final raw = row[key];
    if (raw == null) return null;
    if (raw is! String) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return raw;
  }

  static String requiredUuid(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final value = requiredString(row, key, requestId: requestId);
    if (!uuidPattern.hasMatch(value)) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return value;
  }

  static String? optionalUuid(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final value = optionalString(row, key, requestId: requestId);
    if (value == null) return null;
    if (value.isEmpty || !uuidPattern.hasMatch(value)) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return value;
  }

  static int requiredInt(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final raw = row[key];
    if (raw is! int) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return raw;
  }

  static int? optionalInt(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final raw = row[key];
    if (raw == null) return null;
    if (raw is! int) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return raw;
  }

  static bool requiredBool(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final raw = row[key];
    if (raw is! bool) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return raw;
  }

  static double? optionalDouble(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final raw = row[key];
    if (raw == null) return null;
    if (raw is num) {
      final d = raw.toDouble();
      if (!d.isFinite) {
        throw AppFailure.malformedPayload(requestId: requestId);
      }
      return d;
    }
    throw AppFailure.malformedPayload(requestId: requestId);
  }

  static DateTime requiredRfc3339(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final raw = requiredString(row, key, requestId: requestId).trim();
    if (!rfc3339OffsetPattern.hasMatch(raw)) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return parsed.toUtc();
  }

  static DateTime? optionalRfc3339(
    Map<String, dynamic> row,
    String key, {
    String? requestId,
  }) {
    final raw = row[key];
    if (raw == null) return null;
    if (raw is! String || !rfc3339OffsetPattern.hasMatch(raw.trim())) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    final parsed = DateTime.tryParse(raw.trim());
    if (parsed == null) {
      throw AppFailure.malformedPayload(requestId: requestId);
    }
    return parsed.toUtc();
  }

  static DataMode parseDataMode(String wire, {String? requestId}) {
    switch (wire) {
      case 'live':
        return DataMode.live;
      case 'fixture':
        return DataMode.fixture;
      default:
        throw AppFailure.malformedPayload(requestId: requestId);
    }
  }

  static AppMode parseAppMode(String wire, {String? requestId}) {
    switch (wire) {
      case 'operational':
        return AppMode.operational;
      case 'drill':
        return AppMode.drill;
      default:
        throw AppFailure.malformedPayload(requestId: requestId);
    }
  }
}
