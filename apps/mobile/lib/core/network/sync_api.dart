import 'dart:convert';

import '../crypto/jaga2_codec.dart';
import '../crypto/jcs_canonicalizer.dart';
import '../errors/app_failure.dart';
import '../models/session_models.dart';
import '../security/session_store.dart';
import 'api_client.dart';

const int _maxSyncBatchEvents = 25;
const int _maxSyncRequestBytes = 64 * 1024;
const Set<String> _knownReceiptResults = <String>{
  'accepted',
  'conflict',
  'rejected',
  'review_required',
  'retryable',
};
const Set<String> _knownPullEntityKinds = <String>{
  'acknowledgement',
  'area',
  'contingency_journal',
  'cycle',
  'distribution_log',
  'handover',
  'help_request',
  'household',
  'inbox_item',
  'operation',
  'operation_target',
  'person_operation_state',
  'phase_change',
  'priority_assessment',
  'recovery_case',
  'resident',
  'review_case',
  'road_restriction',
  'site',
  'stay',
  'task',
  'visitor',
};
const Set<String> _knownPullOps = <String>{'upsert', 'delete'};

/// Immutable bytes from one durable outbox row. Retries must submit the same
/// event id, canonical body, signature, and hash; a timeout is not a rejection.
class SignedEventEnvelope {
  SignedEventEnvelope({
    required this.eventId,
    required this.bodySha256Hex,
    required List<int> canonicalBodyBytes,
    required List<int> signatureBytes,
  }) : canonicalBodyBytes = List<int>.unmodifiable(canonicalBodyBytes),
       signatureBytes = List<int>.unmodifiable(signatureBytes);

  final String eventId;
  final String bodySha256Hex;
  final List<int> canonicalBodyBytes;
  final List<int> signatureBytes;
}

class SyncEventReceipt {
  const SyncEventReceipt({
    required this.eventId,
    required this.bodySha256Hex,
    required this.result,
    required this.applied,
    required this.duplicate,
    required this.code,
    required this.serverReceivedAtUtc,
    this.changeSeq,
    this.resourceVersion,
  });

  final String eventId;
  final String bodySha256Hex;
  final String result;
  final bool applied;
  final bool duplicate;
  final String code;
  final DateTime serverReceivedAtUtc;
  final int? changeSeq;
  final int? resourceVersion;
}

class SyncSubmissionResult {
  const SyncSubmissionResult({
    required this.scopeEpoch,
    required this.receipts,
  });

  final int scopeEpoch;
  final List<SyncEventReceipt> receipts;
}

class SyncPullChange {
  const SyncPullChange({
    required this.sequence,
    required this.entityKind,
    required this.entityId,
    required this.operation,
    required this.createdAtUtc,
    this.entityVersion,
    this.scopeAreaId,
    this.scopeOperationId,
    this.scopeSiteId,
    this.entity,
  });

  final int sequence;
  final String entityKind;
  final String entityId;
  final String operation;
  final DateTime createdAtUtc;
  final int? entityVersion;
  final String? scopeAreaId;
  final String? scopeOperationId;
  final String? scopeSiteId;
  final Map<String, dynamic>? entity;
}

class SyncPullPage {
  const SyncPullPage({
    required this.mode,
    required this.epoch,
    required this.scopeEpoch,
    required this.lastSequence,
    required this.nextCursor,
    required this.hasMore,
    required this.changes,
  });

  final String mode;
  final int epoch;
  final int scopeEpoch;
  final int lastSequence;
  final String nextCursor;
  final bool hasMore;
  final List<SyncPullChange> changes;
}

/// Validated bootstrap payload. Projection keys are local and never sent
/// back to the server. The cursor remains opaque.
class SyncBootstrap {
  const SyncBootstrap({
    required this.snapshot,
    required this.epoch,
    required this.lastSequence,
    required this.projections,
  });

  final BootstrapSnapshot snapshot;
  final int epoch;
  final int lastSequence;
  final Map<String, Map<String, Object?>> projections;
}

const _bootstrapCollections = {
  'areas': 'area',
  'households': 'household',
  'cycles': 'cycle',
  'acknowledgements': 'acknowledgement',
  'operations': 'operation',
  'operation_targets': 'operation_target',
  'sites': 'site',
  'residents': 'resident',
  'priority_assessments': 'priority_assessment',
  'person_operation_state': 'person_operation_state',
  'visitors': 'visitor',
  'help_requests': 'help_request',
  'tasks': 'task',
  'stays': 'stay',
  'recovery_cases': 'recovery_case',
  'contingency_journals': 'contingency_journal',
  'review_cases': 'review_case',
  'inbox_items': 'inbox_item',
};

bool syncProjectionHasCompoundId(String kind) =>
    kind == 'operation_target' || kind == 'person_operation_state';

String syncProjectionIdField(String kind) => switch (kind) {
  'operation_target' || 'person_operation_state' => 'resident_id',
  'recovery_case' => 'case_id',
  _ => 'id',
};

String syncProjectionKey(String kind, String id, [String? operationId]) =>
    operationId == null ? '$kind/$id' : '$kind/$operationId/$id';

/// Typed boundary for authenticated JAGA event submission and opaque-cursor
/// projection pulls. It validates scope/mode before callers persist receipts or
/// advance their local cursor.
class SyncApi {
  const SyncApi(this._client);

  final ApiClient _client;

  Future<SyncBootstrap> bootstrap({
    required SessionState session,
    required StoredSession identity,
  }) async {
    final envelope = await _client.get(
      '/api/v1/bootstrap',
      query: {'mode': session.appMode.wireName},
      accessToken: identity.accessToken,
    );
    _validateResponseContext(
      envelope,
      expectedDataMode: session.dataMode,
      expectedScopeEpoch: session.scopeEpoch,
    );
    final requestId = envelope.requestId;
    final data = _asObjectMap(envelope.data, requestId: requestId);
    final serverSession = _asObjectMap(data['session'], requestId: requestId);
    for (final field in ['area_id', 'household_id']) {
      if (!serverSession.containsKey(field)) throw _malformed(requestId);
    }
    if (_requiredUuid(serverSession, 'account_id', requestId: requestId) !=
            identity.accountId ||
        _requiredUuid(serverSession, 'membership_id', requestId: requestId) !=
            identity.membershipId ||
        _requiredUuid(serverSession, 'community_id', requestId: requestId) !=
            identity.communityId ||
        _requiredString(serverSession, 'role', requestId: requestId) !=
            identity.role ||
        _optionalUuid(serverSession, 'area_id', requestId) != identity.areaId ||
        _optionalUuid(serverSession, 'household_id', requestId) !=
            identity.householdId ||
        _requiredPositiveInt(serverSession, 'scope_epoch', requestId) !=
            session.scopeEpoch) {
      throw _scopeMismatch(requestId);
    }
    if (data['data_mode'] != session.dataMode.wireName ||
        data['mode'] != session.appMode.wireName) {
      throw _malformed(requestId);
    }
    final counts = _asObjectMap(data['counts'], requestId: requestId);
    for (final field in [
      'open_help_requests',
      'unread_inbox_items',
      'open_reviews',
    ]) {
      if (_requiredInt(counts, field, requestId: requestId) < 0) {
        throw _malformed(requestId);
      }
    }
    final epoch = _requiredPositiveInt(data, 'epoch', requestId);
    final lastSequence = _requiredInt(data, 'last_seq', requestId: requestId);
    final cursor = _requiredString(data, 'cursor', requestId: requestId);
    if (lastSequence < 0 || cursor.trim().isEmpty || cursor == 'initial') {
      throw _malformed(requestId);
    }
    final rawSnapshot = _asObjectMap(data['snapshot'], requestId: requestId);
    final projections = <String, Map<String, Object?>>{};
    for (final collection in _bootstrapCollections.entries) {
      final kind = collection.value;
      for (final raw in _requiredList(
        rawSnapshot,
        collection.key,
        requestId: requestId,
      )) {
        final entity = _asObjectMap(raw, requestId: requestId);
        _validateProjectionScope(
          entity,
          session.appMode,
          identity.communityId,
          requestId,
        );
        final id = _requiredUuid(
          entity,
          syncProjectionIdField(kind),
          requestId: requestId,
        );
        final operationId = syncProjectionHasCompoundId(kind)
            ? _requiredUuid(entity, 'operation_id', requestId: requestId)
            : null;
        final key = syncProjectionKey(kind, id, operationId);
        if (projections.containsKey(key)) throw _malformed(requestId);
        projections[key] = entity;
      }
    }
    for (final kind in ['cycle', 'operation']) {
      final field = 'active_${kind}_id';
      if (!data.containsKey(field)) throw _malformed(requestId);
      final id = _optionalUuid(data, field, requestId);
      if (id != null && !projections.containsKey(syncProjectionKey(kind, id))) {
        throw _malformed(requestId);
      }
    }
    final rawCapabilities = serverSession['capabilities'];
    final capabilities = rawCapabilities is List
        ? rawCapabilities.whereType<String>().toSet()
        : session.capabilities;
    final effectiveRole =
        session.role == UserRole.relawan &&
            capabilities.contains('verify_whereabouts')
        ? UserRole.petugasPosko
        : session.role;
    final resolvedSession = SessionState(
      role: effectiveRole,
      dataMode: session.dataMode,
      appMode: session.appMode,
      accountId: session.accountId,
      membershipId: session.membershipId,
      communityId: session.communityId,
      communityLabel: session.communityLabel,
      areaId: session.areaId,
      deviceId: session.deviceId,
      keyId: session.keyId,
      leaseId: session.leaseId,
      scopeEpoch: session.scopeEpoch,
      mustChangePassword: session.mustChangePassword,
      leaseStatus: session.leaseStatus,
      leaseExpiresAtUtc: session.leaseExpiresAtUtc,
      capabilities: Set<String>.unmodifiable(capabilities),
    );
    return SyncBootstrap(
      snapshot: BootstrapSnapshot(
        session: resolvedSession,
        cursor: cursor,
        serverTimeUtc: _requiredDate(data, 'server_time_utc', requestId),
        dataMode: session.dataMode,
      ),
      epoch: epoch,
      lastSequence: lastSequence,
      projections: projections,
    );
  }

  void _validateProjectionScope(
    Map<String, Object?> entity,
    AppMode expectedMode,
    String? expectedCommunityId,
    String requestId,
  ) {
    if ((entity.containsKey('mode') &&
            entity['mode'] != expectedMode.wireName) ||
        (expectedCommunityId != null &&
            entity.containsKey('community_id') &&
            entity['community_id'] != expectedCommunityId)) {
      throw _malformed(requestId);
    }
  }

  Future<SyncSubmissionResult> submitEvents({
    required List<SignedEventEnvelope> events,
    required String accessToken,
    required DataMode expectedDataMode,
    required int expectedScopeEpoch,
  }) async {
    if (events.isEmpty || events.length > _maxSyncBatchEvents) {
      throw _invalidInput('Jumlah event sinkronisasi harus 1 sampai 25.');
    }
    if (accessToken.isEmpty || expectedScopeEpoch < 1) {
      throw _invalidInput('Sesi sinkronisasi tidak lengkap.');
    }

    final seenIds = <String>{};
    for (final event in events) {
      if (!_isUuid(event.eventId) || !seenIds.add(event.eventId)) {
        throw _invalidInput('ID event sinkronisasi tidak valid atau berulang.');
      }
      if (event.canonicalBodyBytes.isEmpty ||
          event.canonicalBodyBytes.length > Jaga2Codec.maxCanonicalBodyBytes ||
          event.signatureBytes.length != Jaga2Codec.ed25519SignatureBytes ||
          !_isSha256Hex(event.bodySha256Hex)) {
        throw _invalidInput('Envelope event sinkronisasi tidak valid.');
      }
      final body = JcsCanonicalizer.decodeStrictCanonicalObject(
        event.canonicalBodyBytes,
      );
      if (body['event_id'] != event.eventId ||
          Jaga2Codec.sha256Hex(event.canonicalBodyBytes) !=
              event.bodySha256Hex) {
        throw _invalidInput(
          'ID dan hash event tidak cocok dengan payload tersimpan.',
        );
      }
    }

    final body = <String, Object?>{
      'events': events
          .map(
            (event) => <String, String>{
              'body_b64': _base64UrlNoPadding(event.canonicalBodyBytes),
              'signature_b64': _base64UrlNoPadding(event.signatureBytes),
            },
          )
          .toList(growable: false),
    };
    if (utf8.encode(jsonEncode(body)).length > _maxSyncRequestBytes) {
      throw _invalidInput('Ukuran batch sinkronisasi melewati batas server.');
    }

    final envelope = await _client.post(
      '/api/v1/sync/events',
      body: body,
      accessToken: accessToken,
    );
    _validateResponseContext(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );

    final data = _asObjectMap(envelope.data);
    final rows = _requiredList(data, 'receipts');
    if (rows.length != events.length) throw _malformed(envelope.requestId);

    final receiptsById = <String, SyncEventReceipt>{};
    for (final row in rows) {
      final receipt = _parseReceipt(row, requestId: envelope.requestId);
      if (receiptsById.containsKey(receipt.eventId)) {
        throw _malformed(envelope.requestId);
      }
      receiptsById[receipt.eventId] = receipt;
    }

    final orderedReceipts = <SyncEventReceipt>[];
    for (final event in events) {
      final receipt = receiptsById.remove(event.eventId);
      if (receipt == null || receipt.bodySha256Hex != event.bodySha256Hex) {
        throw _malformed(envelope.requestId);
      }
      orderedReceipts.add(receipt);
    }
    if (receiptsById.isNotEmpty) throw _malformed(envelope.requestId);

    return SyncSubmissionResult(
      scopeEpoch: envelope.scopeEpoch!,
      receipts: List<SyncEventReceipt>.unmodifiable(orderedReceipts),
    );
  }

  Future<SyncPullPage> pullPage({
    required String cursor,
    required AppMode mode,
    required String accessToken,
    required DataMode expectedDataMode,
    required int expectedScopeEpoch,
    required int expectedEpoch,
    required int lastCommittedSequence,
    String? expectedCommunityId,
    int limit = 50,
  }) async {
    if (cursor.trim().isEmpty ||
        accessToken.isEmpty ||
        expectedScopeEpoch < 1 ||
        expectedEpoch < 1 ||
        lastCommittedSequence < 0 ||
        (expectedCommunityId != null && !_isUuid(expectedCommunityId)) ||
        limit < 1 ||
        limit > 100) {
      throw _invalidInput('Parameter sinkronisasi tidak valid.');
    }

    final envelope = await _client.get(
      '/api/v1/sync/pull',
      query: {'cursor': cursor, 'mode': mode.wireName, 'limit': limit},
      accessToken: accessToken,
    );
    _validateResponseContext(
      envelope,
      expectedDataMode: expectedDataMode,
      expectedScopeEpoch: expectedScopeEpoch,
    );

    final data = _asObjectMap(envelope.data);
    final dataMode = _requiredString(data, 'mode');
    if (dataMode != mode.wireName) throw _malformed(envelope.requestId);
    final epoch = _requiredInt(data, 'epoch');
    final scopeEpoch = _requiredInt(data, 'scope_epoch');
    final lastSequence = _requiredInt(data, 'last_seq');
    final nextCursor = _requiredString(data, 'next_cursor');
    final hasMore = _requiredBool(data, 'has_more');
    if (lastSequence < 0) throw _malformed(envelope.requestId);
    if (scopeEpoch != expectedScopeEpoch) {
      throw _scopeMismatch(envelope.requestId);
    }
    if (epoch != expectedEpoch || lastSequence < lastCommittedSequence) {
      throw _cursorReset(envelope.requestId);
    }

    final rawChanges = _requiredList(data, 'items');
    if (rawChanges.length > limit) throw _malformed(envelope.requestId);
    final changes = <SyncPullChange>[];
    var previousSequence = lastCommittedSequence;
    for (final raw in rawChanges) {
      final change = _parsePullChange(
        raw,
        expectedAppMode: mode,
        expectedCommunityId: expectedCommunityId,
        requestId: envelope.requestId,
      );
      if (change.sequence <= previousSequence) {
        throw _malformed(envelope.requestId);
      }
      previousSequence = change.sequence;
      changes.add(change);
    }
    if ((changes.isNotEmpty && lastSequence != changes.last.sequence) ||
        (changes.isEmpty && lastSequence != lastCommittedSequence) ||
        (hasMore && changes.isEmpty) ||
        (changes.isNotEmpty && nextCursor == cursor) ||
        nextCursor.trim().isEmpty ||
        nextCursor == 'initial') {
      throw _malformed(envelope.requestId);
    }

    return SyncPullPage(
      mode: dataMode,
      epoch: epoch,
      scopeEpoch: scopeEpoch,
      lastSequence: lastSequence,
      nextCursor: nextCursor,
      hasMore: hasMore,
      changes: List<SyncPullChange>.unmodifiable(changes),
    );
  }

  void _validateResponseContext(
    ApiEnvelope envelope, {
    required DataMode expectedDataMode,
    required int expectedScopeEpoch,
  }) {
    if (envelope.mode != expectedDataMode) {
      throw AppFailure.conflict(
        code: 'DATA_MODE_MISMATCH',
        userMessage:
            'Mode data server berubah. Sinkronisasi dihentikan sampai sesi diperbarui.',
        requestId: envelope.requestId,
      );
    }
    if (envelope.scopeEpoch != expectedScopeEpoch) {
      throw _scopeMismatch(envelope.requestId);
    }
  }

  SyncEventReceipt _parseReceipt(Object? raw, {required String requestId}) {
    final row = _asObjectMap(raw, requestId: requestId);
    final eventId = _requiredString(row, 'event_id', requestId: requestId);
    final bodyHash = _requiredString(
      row,
      'body_sha256_hex',
      requestId: requestId,
    );
    final result = _requiredString(row, 'result', requestId: requestId);
    final applied = _requiredBool(row, 'applied', requestId: requestId);
    final duplicate = _requiredBool(row, 'duplicate', requestId: requestId);
    final code = _requiredString(row, 'code', requestId: requestId);
    final receivedAt = _requiredDate(row, 'server_received_at', requestId);
    final changeSeq = _optionalInt(row, 'change_seq', requestId);
    final resourceVersion = _optionalInt(row, 'resource_version', requestId);

    if (!_isUuid(eventId) ||
        !_isSha256Hex(bodyHash) ||
        !_knownReceiptResults.contains(result) ||
        ((result == 'conflict' ||
                result == 'rejected' ||
                result == 'review_required' ||
                result == 'retryable') &&
            applied) ||
        (changeSeq != null && changeSeq < 0) ||
        (resourceVersion != null && resourceVersion < 0)) {
      throw _malformed(requestId);
    }

    return SyncEventReceipt(
      eventId: eventId,
      bodySha256Hex: bodyHash,
      result: result,
      applied: applied,
      duplicate: duplicate,
      code: code,
      serverReceivedAtUtc: receivedAt,
      changeSeq: changeSeq,
      resourceVersion: resourceVersion,
    );
  }

  SyncPullChange _parsePullChange(
    Object? raw, {
    required AppMode expectedAppMode,
    required String? expectedCommunityId,
    required String requestId,
  }) {
    final row = _asObjectMap(raw, requestId: requestId);
    final entityKind = _requiredEnumString(
      row,
      'entity_kind',
      _knownPullEntityKinds,
      requestId: requestId,
    );
    final entityId = _requiredUuid(row, 'entity_id', requestId: requestId);
    final operation = _requiredEnumString(
      row,
      'op',
      _knownPullOps,
      requestId: requestId,
    );
    for (final field in [
      'entity',
      'entity_version',
      'scope_area_id',
      'scope_operation_id',
      'scope_site_id',
    ]) {
      if (!row.containsKey(field)) throw _malformed(requestId);
    }
    final entityRaw = row['entity'];
    if (operation == 'delete' && entityRaw != null) {
      throw _malformed(requestId);
    }
    Map<String, dynamic>? entity;
    if (entityRaw != null) {
      entity = _asObjectMap(entityRaw, requestId: requestId);
      final entityMode = entity['mode'];
      if (entityMode != null && entityMode != expectedAppMode.wireName) {
        throw _malformed(requestId);
      }
      final entityCommunityId = entity['community_id'];
      if (expectedCommunityId != null &&
          entityCommunityId != null &&
          entityCommunityId != expectedCommunityId) {
        throw _malformed(requestId);
      }
    }
    return SyncPullChange(
      sequence: _requiredPositiveInt(row, 'seq', requestId),
      entityKind: entityKind,
      entityId: entityId,
      operation: operation,
      entityVersion: _optionalPositiveInt(row, 'entity_version', requestId),
      scopeAreaId: _optionalUuid(row, 'scope_area_id', requestId),
      scopeOperationId: _optionalUuid(row, 'scope_operation_id', requestId),
      scopeSiteId: _optionalUuid(row, 'scope_site_id', requestId),
      createdAtUtc: _requiredDate(row, 'created_at', requestId),
      entity: entity == null ? null : Map<String, dynamic>.unmodifiable(entity),
    );
  }

  Map<String, dynamic> _asObjectMap(Object? raw, {String? requestId}) {
    if (raw is! Map) throw _malformed(requestId);
    try {
      return Map<String, dynamic>.from(raw);
    } on TypeError {
      throw _malformed(requestId);
    }
  }

  List<Object?> _requiredList(
    Map<String, dynamic> map,
    String key, {
    String? requestId,
  }) {
    final value = map[key];
    if (value is! List) throw _malformed(requestId);
    return List<Object?>.from(value);
  }

  String _requiredString(
    Map<String, dynamic> map,
    String key, {
    String? requestId,
  }) {
    final value = map[key];
    if (value is! String || value.isEmpty) throw _malformed(requestId);
    return value;
  }

  String _requiredEnumString(
    Map<String, dynamic> map,
    String key,
    Set<String> allowed, {
    required String requestId,
  }) {
    final value = _requiredString(map, key, requestId: requestId);
    if (!allowed.contains(value)) throw _malformed(requestId);
    return value;
  }

  String _requiredUuid(
    Map<String, dynamic> map,
    String key, {
    required String requestId,
  }) {
    final value = _requiredString(map, key, requestId: requestId);
    if (!_isUuid(value)) throw _malformed(requestId);
    return value;
  }

  String? _optionalUuid(
    Map<String, dynamic> map,
    String key,
    String requestId,
  ) {
    final value = map[key];
    if (value == null) return null;
    if (value is! String || !_isUuid(value)) throw _malformed(requestId);
    return value;
  }

  int _requiredInt(Map<String, dynamic> map, String key, {String? requestId}) {
    final value = map[key];
    if (value is! int) throw _malformed(requestId);
    return value;
  }

  int _requiredPositiveInt(
    Map<String, dynamic> map,
    String key,
    String requestId,
  ) {
    final value = _requiredInt(map, key, requestId: requestId);
    if (value < 1) throw _malformed(requestId);
    return value;
  }

  int? _optionalPositiveInt(
    Map<String, dynamic> map,
    String key,
    String requestId,
  ) {
    final value = _optionalInt(map, key, requestId);
    if (value != null && value < 1) throw _malformed(requestId);
    return value;
  }

  int? _optionalInt(Map<String, dynamic> map, String key, String requestId) {
    final value = map[key];
    if (value == null) return null;
    if (value is! int) throw _malformed(requestId);
    return value;
  }

  bool _requiredBool(
    Map<String, dynamic> map,
    String key, {
    String? requestId,
  }) {
    final value = map[key];
    if (value is! bool) throw _malformed(requestId);
    return value;
  }

  DateTime _requiredDate(
    Map<String, dynamic> map,
    String key,
    String requestId,
  ) {
    final value = map[key];
    if (value is! String) throw _malformed(requestId);
    final match = _rfc3339WithZonePattern.firstMatch(value);
    if (match == null) throw _malformed(requestId);
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final hour = int.parse(match.group(4)!);
    final minute = int.parse(match.group(5)!);
    final second = int.parse(match.group(6)!);
    final offsetSign = match.group(7);
    if (offsetSign != null) {
      final offsetHour = int.parse(match.group(8)!);
      final offsetMinute = int.parse(match.group(9)!);
      if (offsetHour > 23 || offsetMinute > 59) throw _malformed(requestId);
    }
    if (month < 1 ||
        month > 12 ||
        day < 1 ||
        hour > 23 ||
        minute > 59 ||
        second > 59) {
      throw _malformed(requestId);
    }
    final calendarCheck = DateTime.utc(year, month, day);
    if (calendarCheck.year != year ||
        calendarCheck.month != month ||
        calendarCheck.day != day) {
      throw _malformed(requestId);
    }
    final parsed = DateTime.tryParse(value);
    if (parsed == null) throw _malformed(requestId);
    return parsed.toUtc();
  }

  static final RegExp _rfc3339WithZonePattern = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[Tt](\d{2}):(\d{2}):(\d{2})(?:\.\d{1,9})?(?:[Zz]|([+-])(\d{2}):(\d{2}))$',
  );

  String _base64UrlNoPadding(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');

  bool _isUuid(String value) => RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  ).hasMatch(value);

  bool _isSha256Hex(String value) => RegExp(r'^[0-9a-f]{64}$').hasMatch(value);

  AppFailure _invalidInput(String message) =>
      AppFailure.validation(code: 'INVALID_SYNC_REQUEST', userMessage: message);

  AppFailure _malformed(String? requestId) =>
      AppFailure.malformedPayload(requestId: requestId);

  AppFailure _cursorReset(String? requestId) => AppFailure.conflict(
    code: 'CURSOR_RESET_REQUIRED',
    userMessage:
        'Riwayat sinkronisasi berubah. Muat ulang data sebelum melanjutkan.',
    requestId: requestId,
  );

  AppFailure _scopeMismatch(String? requestId) => AppFailure.conflict(
    code: 'SCOPE_EPOCH_MISMATCH',
    userMessage:
        'Cakupan sinkronisasi berubah. Perbarui akses sebelum memproses data.',
    requestId: requestId,
  );
}
