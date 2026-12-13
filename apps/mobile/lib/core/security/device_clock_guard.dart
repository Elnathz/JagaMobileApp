import 'dart:convert';

import 'device_key_store.dart';

/// Result of checking local wall-clock progression against the highest
/// persisted UTC checkpoint.
enum ClockContinuityStatus { continuous, rolledBack }

/// Pure lease duration rule (TDD v0.5 §3/§7): offline leases cannot exceed
/// 72 hours from issuance.
bool isValid72hLease(DateTime issuedAtUtc, DateTime expiresAtUtc) {
  final issued = issuedAtUtc.toUtc();
  final expires = expiresAtUtc.toUtc();
  if (!expires.isAfter(issued)) return false;
  return expires.difference(issued) <= const Duration(hours: 72);
}

/// Checks whether [wallNowUtc] jumped backward beyond [tolerance] relative to
/// [maxObservedUtc].
bool isClockRollback(
  DateTime wallNowUtc,
  DateTime maxObservedUtc, {
  Duration tolerance = const Duration(minutes: 2),
}) {
  return wallNowUtc.toUtc().isBefore(
    maxObservedUtc.toUtc().subtract(tolerance),
  );
}

/// Persists a monotonic wall-clock high-water mark inside [SecretKeyStore] so
/// rolling the device clock backwards across restarts or while offline locks
/// private cached data (`LeaseStatus.clockUncertain`) instead of trusting a
/// falsified clock (WBS 3.04).
class DeviceClockGuard {
  DeviceClockGuard(
    this._store, {
    this.storageKey = 'jaga.clock.checkpoint.v1',
    this.rollbackTolerance = const Duration(minutes: 2),
  });

  final SecretKeyStore _store;
  final String storageKey;
  final Duration rollbackTolerance;

  Future<DateTime?> readCheckpointUtc() async {
    final raw = await _store.read(storageKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final ts = decoded['max_observed_utc'];
      if (ts is! String) return null;
      return DateTime.tryParse(ts)?.toUtc();
    } on FormatException {
      return null;
    }
  }

  /// Evaluates [wallNowUtc] against the stored checkpoint and updates the stored
  /// high-water mark when continuous or anchored by [fromServer].
  Future<ClockContinuityStatus> evaluateAndAdvance(
    DateTime wallNowUtc, {
    bool fromServer = false,
  }) async {
    final now = wallNowUtc.toUtc();
    final prior = await readCheckpointUtc();
    if (prior != null &&
        !fromServer &&
        isClockRollback(now, prior, tolerance: rollbackTolerance)) {
      return ClockContinuityStatus.rolledBack;
    }
    if (prior == null || fromServer || now.isAfter(prior)) {
      await _store.write(
        storageKey,
        jsonEncode(<String, Object?>{
          'max_observed_utc': now.toIso8601String(),
        }),
      );
    }
    return ClockContinuityStatus.continuous;
  }

  /// Clears checkpoint on explicit sign-out / wipe if requested.
  Future<void> clear() => _store.delete(storageKey);
}
