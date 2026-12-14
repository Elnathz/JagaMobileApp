import 'dart:async';
import 'dart:convert';

import '../models/road_report_models.dart';
import '../models/session_models.dart';
import 'device_key_store.dart';

/// Persists offline/retryable road condition drafts atomically inside protected
/// OS key/value storage ([SecretKeyStore], defaulting to
/// [FlutterSecureSecretStore]), strictly partitioned by validated namespace
/// (`<dataMode>:<appMode>:<accountId>:<communityId>`).
///
/// Drafts are never written alongside public caches and must only be loaded or
/// exposed after the caller verifies an authenticated, unlocked session scope.
class RoadReportDraftStore {
  RoadReportDraftStore([SecretKeyStore? store])
    : _store = store ?? FlutterSecureSecretStore();

  static const String storageKey = 'jaga.road_report_drafts.v1';

  final SecretKeyStore _store;
  Future<void> _queueTail = Future<void>.value();

  /// Computes the canonical storage namespace for an authenticated, unlocked
  /// session, or returns `null` when scope/auth is unverified or locked.
  static String? namespaceForSession(
    SessionState session, {
    required AppMode activeAppMode,
    bool mustChangePassword = false,
  }) {
    final accountId = session.accountId?.trim();
    if (!session.isAuthenticated ||
        accountId == null ||
        accountId.isEmpty ||
        session.isPrivateScopeLocked ||
        mustChangePassword) {
      return null;
    }
    final communityId = session.communityId?.trim() ?? '';
    return '${session.dataMode.wireName}:${activeAppMode.wireName}:$accountId:$communityId';
  }

  Future<T> _enqueueExclusive<T>(Future<T> Function() op) {
    final previous = _queueTail;
    final gate = Completer<void>();
    _queueTail = gate.future;
    return previous.then((_) => op(), onError: (_) => op()).whenComplete(() {
      if (!gate.isCompleted) {
        gate.complete();
      }
    });
  }

  Future<List<RoadReportView>> loadForNamespace(String namespaceKey) =>
      _enqueueExclusive(() async {
        final namespaces = await _readAllNamespacesLocked();
        return List<RoadReportView>.unmodifiable(
          namespaces[namespaceKey] ?? const <RoadReportView>[],
        );
      });

  Future<void> upsertDraft(String namespaceKey, RoadReportView draft) =>
      _enqueueExclusive(() async {
        final namespaces = await _readAllNamespacesLocked();
        final current = List<RoadReportView>.from(
          namespaces[namespaceKey] ?? const <RoadReportView>[],
        );
        final key = draft.pendingIdempotencyKey ?? draft.reportId;
        final exists = current.any(
          (item) => (item.pendingIdempotencyKey ?? item.reportId) == key,
        );
        if (exists) {
          return;
        }
        current.insert(0, draft);
        namespaces[namespaceKey] = current;
        await _writeAllNamespacesLocked(namespaces);
      });

  Future<void> removeDraft(String namespaceKey, String idempotencyOrReportId) =>
      _enqueueExclusive(() async {
        final namespaces = await _readAllNamespacesLocked();
        final current = namespaces[namespaceKey];
        if (current == null || current.isEmpty) {
          return;
        }
        final updated = current
            .where(
              (item) =>
                  (item.pendingIdempotencyKey ?? item.reportId) !=
                  idempotencyOrReportId,
            )
            .toList();
        if (updated.length == current.length) {
          return;
        }
        if (updated.isEmpty) {
          namespaces.remove(namespaceKey);
        } else {
          namespaces[namespaceKey] = updated;
        }
        await _writeAllNamespacesLocked(namespaces);
      });

  Future<Map<String, List<RoadReportView>>> _readAllNamespacesLocked() async {
    final raw = await _store.read(storageKey);
    if (raw == null || raw.isEmpty) {
      return <String, List<RoadReportView>>{};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const FormatException('draft store root is not a map');
      }
      final version = decoded['version'];
      final rawNamespaces = decoded['namespaces'];
      if (version != 1 || rawNamespaces is! Map) {
        throw const FormatException('invalid draft store schema');
      }
      final result = <String, List<RoadReportView>>{};
      for (final entry in rawNamespaces.entries) {
        final nsKey = entry.key;
        final rawList = entry.value;
        if (nsKey is! String || nsKey.isEmpty || rawList is! List) {
          throw const FormatException('invalid draft namespace entry');
        }
        final drafts = <RoadReportView>[];
        for (final item in rawList) {
          if (item is! Map) {
            throw const FormatException('invalid draft entry');
          }
          drafts.add(_draftFromJson(Map<String, dynamic>.from(item)));
        }
        if (drafts.isNotEmpty) {
          result[nsKey] = drafts;
        }
      }
      return result;
    } on FormatException {
      // Fail closed on corrupt blob rather than restoring malformed state.
      await _store.delete(storageKey);
      return <String, List<RoadReportView>>{};
    }
  }

  Future<void> _writeAllNamespacesLocked(
    Map<String, List<RoadReportView>> namespaces,
  ) async {
    if (namespaces.isEmpty) {
      await _store.delete(storageKey);
      return;
    }
    final encoded = jsonEncode(<String, Object?>{
      'version': 1,
      'namespaces': <String, Object?>{
        for (final entry in namespaces.entries)
          if (entry.value.isNotEmpty)
            entry.key: <Map<String, Object?>>[
              for (final draft in entry.value) _draftToJson(draft),
            ],
      },
    });
    await _store.write(storageKey, encoded);
  }

  static Map<String, Object?> _draftToJson(
    RoadReportView draft,
  ) => <String, Object?>{
    'report_id': draft.reportId,
    'graph_version': draft.graphVersion,
    'segment_id': draft.segmentId,
    'segment_label': draft.segmentLabel,
    'category': draft.category.wireName,
    'direction': draft.direction?.wireName,
    'profile': draft.profile?.wireName,
    'observed_at': draft.observedAtUtc.toUtc().toIso8601String(),
    'received_at': draft.receivedAtUtc.toUtc().toIso8601String(),
    'state': draft.state.wireName,
    'version': draft.version,
    'note': draft.note,
    'photo_base64': draft.draftPhotoBase64,
    'mode': draft.mode.wireName,
    'pending_idempotency_key': draft.pendingIdempotencyKey ?? draft.reportId,
  };

  static RoadReportView _draftFromJson(Map<String, dynamic> json) {
    final reportId = _requiredString(json, 'report_id');
    final segmentId = _requiredString(json, 'segment_id');
    final segmentLabel = _requiredString(json, 'segment_label');
    final graphVersion = json['graph_version'];
    if (graphVersion is! int || graphVersion <= 0) {
      throw const FormatException('invalid graph_version');
    }
    final category = _enumByWire(
      RoadReportCategory.values,
      _requiredString(json, 'category'),
      (v) => v.wireName,
    );
    final mode = _enumByWire(
      AppMode.values,
      _requiredString(json, 'mode'),
      (v) => v.wireName,
    );
    final stateWire = json['state'];
    final state = stateWire is String
        ? _enumByWire(RoadReportState.values, stateWire, (v) => v.wireName)
        : RoadReportState.pending;
    final rawDirection = json['direction'];
    final direction = rawDirection == null
        ? null
        : _enumByWire(
            RoadDirection.values,
            rawDirection is String
                ? rawDirection
                : throw const FormatException('invalid direction'),
            (v) => v.wireName,
          );
    final rawProfile = json['profile'];
    final profile = rawProfile == null
        ? null
        : _enumByWire(
            RoadTravelProfile.values,
            rawProfile is String
                ? rawProfile
                : throw const FormatException('invalid profile'),
            (v) => v.wireName,
          );
    final observedAtUtc = _requiredUtcDate(json, 'observed_at');
    final receivedAtUtc = _requiredUtcDate(json, 'received_at');
    final version = json['version'] is int ? json['version'] as int : 1;
    final note = json['note'] as String?;
    final idemKey = _requiredString(json, 'pending_idempotency_key');

    return RoadReportView(
      reportId: reportId,
      graphVersion: graphVersion,
      segmentId: segmentId,
      segmentLabel: segmentLabel,
      category: category,
      direction: direction,
      profile: profile,
      observedAtUtc: observedAtUtc,
      receivedAtUtc: receivedAtUtc,
      state: state,
      version: version,
      note: note,
      mode: mode,
      isOwnReport: true,
      isLocalDraft: true,
      pendingIdempotencyKey: idemKey,
      draftPhotoBase64: json['photo_base64'] as String?,
    );
  }

  static String _requiredString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('missing $key');
    }
    return value;
  }

  static DateTime _requiredUtcDate(Map<String, dynamic> json, String key) {
    final raw = _requiredString(json, key);
    final parsed = DateTime.tryParse(raw)?.toUtc();
    if (parsed == null) {
      throw FormatException('invalid $key');
    }
    return parsed;
  }

  static T _enumByWire<T>(
    List<T> values,
    String wire,
    String Function(T) getWire,
  ) {
    for (final value in values) {
      if (getWire(value) == wire) return value;
    }
    throw FormatException('unknown wire value: $wire');
  }
}
