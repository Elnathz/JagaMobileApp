import 'package:drift/drift.dart';

/// Public cached volcano catalog (accessible offline & in guest mode).
@DataClassName('PublicVolcanoRow')
class PublicVolcanoes extends Table {
  TextColumn get id => text()();
  TextColumn get sourceKey => text()();
  TextColumn get name => text()();
  TextColumn get dataMode => text()();
  BoolColumn get coordsVerified =>
      boolean().withDefault(const Constant(false))();
  RealColumn get latitude => real().nullable()();
  RealColumn get longitude => real().nullable()();
  TextColumn get latestLevelRaw => text().nullable()();
  DateTimeColumn get activitySinceUtc => dateTime().nullable()();
  DateTimeColumn get activityCheckedAtUtc => dateTime().nullable()();
  DateTimeColumn get activityValidUntilUtc => dateTime().nullable()();
  DateTimeColumn get cachedAtUtc => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Public cached report versions with mandatory MAGMA provenance & freshness.
class PublicReports extends Table {
  TextColumn get id => text()();
  TextColumn get volcanoId => text()();
  TextColumn get volcanoName => text()();
  IntColumn get versionSeq => integer()();
  TextColumn get title => text().nullable()();
  TextColumn get levelRaw => text().nullable()();
  TextColumn get recommendationRaw => text().nullable()();
  TextColumn get visualObservation => text().nullable()();
  TextColumn get seismicObservationsJson => text().nullable()();
  TextColumn get sourceLabel => text()();
  TextColumn get freshness => text()();
  BoolColumn get isCurrent => boolean().withDefault(const Constant(true))();
  TextColumn get dataMode => text()();
  DateTimeColumn get issuedAtUtc => dateTime().nullable()();
  DateTimeColumn get updatedAtUtc => dateTime().nullable()();
  DateTimeColumn get fetchedAtUtc => dateTime().nullable()();
  TextColumn get officialUrl => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class PublicGuides extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get summary => text()();
  TextColumn get body => text()();
  TextColumn get sourceLabel => text()();
  DateTimeColumn get verifiedAtUtc => dateTime()();
  TextColumn get dataMode => text()();
  TextColumn get publicContactPhone => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

class PublicSites extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get kind => text()();
  TextColumn get status => text()();
  TextColumn get sourceLabel => text()();
  TextColumn get dataMode => text()();
  RealColumn get latitude => real().nullable()();
  RealColumn get longitude => real().nullable()();
  BoolColumn get coordsVerified =>
      boolean().withDefault(const Constant(false))();
  IntColumn get capacity => integer().nullable()();
  IntColumn get observedOccupancy => integer().nullable()();
  DateTimeColumn get reviewedAtUtc => dateTime().nullable()();
  TextColumn get publicContactPhone => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Non-secret session & lease metadata (tokens and private keys live ONLY in OS secure storage).
class SessionMetas extends Table {
  TextColumn get accountId => text()();
  TextColumn get membershipId => text()();
  TextColumn get communityId => text()();
  TextColumn get communityLabel => text().nullable()();
  TextColumn get areaId => text().nullable()();
  TextColumn get role => text()();
  TextColumn get appMode => text().withDefault(const Constant('operational'))();
  TextColumn get dataMode => text().withDefault(const Constant('fixture'))();
  TextColumn get deviceId => text().nullable()();
  TextColumn get keyId => text().nullable()();
  TextColumn get leaseId => text().nullable()();
  IntColumn get scopeEpoch => integer().withDefault(const Constant(0))();
  BoolColumn get mustChangePassword =>
      boolean().withDefault(const Constant(false))();
  TextColumn get leaseStatus => text().withDefault(const Constant('none'))();
  DateTimeColumn get leaseIssuedAtUtc => dateTime().nullable()();
  DateTimeColumn get leaseExpiresAtUtc => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {accountId};
}

class ScopedCycles extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get reportVersionId => text()();
  TextColumn get status => text()();
  IntColumn get snapshotHouseholdCount => integer()();
  IntColumn get confirmedHouseholdCount => integer()();
  IntColumn get version => integer()();
  DateTimeColumn get openedAtUtc => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, mode, id};
}

class ScopedOperations extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get volcanoId => text()();
  TextColumn get authorityRef => text()();
  TextColumn get authoritySource => text()();
  TextColumn get status => text()();
  IntColumn get targetPersonCount => integer()();
  IntColumn get verifiedCount => integer()();
  IntColumn get conflictCount => integer()();
  IntColumn get version => integer()();
  DateTimeColumn get issuedAtUtc => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, mode, id};
}

class ScopedHouseholds extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get areaId => text()();
  TextColumn get areaLabel => text()();
  TextColumn get localCode => text()();
  IntColumn get memberCount => integer()();
  BoolColumn get acknowledgedCurrentCycle =>
      boolean().withDefault(const Constant(false))();
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, mode, id};
}

class ScopedResidents extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get householdId => text()();
  TextColumn get areaId => text()();
  TextColumn get areaLabel => text()();
  TextColumn get displayName => text()();
  TextColumn get ageBand => text().nullable()();
  TextColumn get priorityBand => text()();
  TextColumn get needCodesJson => text().withDefault(const Constant('[]'))();
  TextColumn get whereabouts => text()();
  TextColumn get verifiedSiteId => text().nullable()();
  BoolColumn get hasConflict => boolean().withDefault(const Constant(false))();
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, mode, id};
}

class ScopedTasks extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get kind => text()();
  TextColumn get subjectKind => text()();
  TextColumn get subjectId => text()();
  TextColumn get subjectLabel => text()();
  TextColumn get status => text()();
  TextColumn get requestId => text().nullable()();
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, mode, id};
}

class ScopedHelpRequests extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get subjectKind => text()();
  TextColumn get subjectId => text()();
  TextColumn get subjectLabel => text()();
  TextColumn get category => text()();
  TextColumn get status => text()();
  IntColumn get version => integer()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, mode, id};
}

/// Immutable durable outbox storing exact JAGA2 canonical bytes & Ed25519 signatures.
/// Never pruned while pending, relayed, or review_required.
class OutboxEvents extends Table {
  TextColumn get eventId => text()();
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get type => text()();
  TextColumn get subjectKind => text()();
  TextColumn get subjectId => text()();
  TextColumn get actorId => text()();
  TextColumn get deviceId => text()();
  TextColumn get keyId => text()();
  TextColumn get leaseId => text()();
  TextColumn get origin => text()(); // 'direct' or 'relay'
  TextColumn get originDataMode => text().nullable()();
  IntColumn get originScopeEpoch => integer().nullable()();
  BlobColumn get canonicalBodyBytes => blob()();
  BlobColumn get signatureBytes => blob()();
  TextColumn get bodySha256Hex => text()();
  TextColumn get status => text()(); // OutboxStatus.name
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  DateTimeColumn get nextRetryAtUtc => dateTime().nullable()();
  TextColumn get errorCode => text().nullable()();
  DateTimeColumn get lastAttemptAtUtc => dateTime().nullable()();
  TextColumn get dependencyEventId => text().nullable()();
  DateTimeColumn get localCreatedAtUtc => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {eventId};
}

/// Authoritative server receipts persisted per event_id + hash.
class EventReceipts extends Table {
  TextColumn get eventId => text()();
  TextColumn get bodySha256Hex => text()();
  TextColumn get result =>
      text()(); // accepted, conflict, rejected, review_required
  BoolColumn get applied => boolean()();
  TextColumn get code => text()();
  DateTimeColumn get serverReceivedAtUtc => dateTime()();
  IntColumn get changeSeq => integer().nullable()();
  IntColumn get resourceVersion => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {eventId};
}

/// Deterministic local pending overlays kept separate from authoritative projections.
class LocalOverlays extends Table {
  TextColumn get eventId => text()();
  TextColumn get accountId => text()();
  TextColumn get mode => text()();
  TextColumn get entityKind => text()();
  TextColumn get entityId => text()();
  TextColumn get projectedStatus => text()();
  BoolColumn get awaitingPull => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAtUtc => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {eventId};
}

/// Server-signed trust roster for offline JAGA2 QR verification, isolated per account.
class TrustRosters extends Table {
  TextColumn get accountId => text()();
  TextColumn get keyId => text()();
  TextColumn get communityId => text()();
  TextColumn get deviceId => text()();
  TextColumn get actorId => text()();
  TextColumn get role => text()();
  TextColumn get publicKeyB64 => text()();
  DateTimeColumn get leaseExpiresAtUtc => dateTime()();
  IntColumn get rosterVersion => integer()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, keyId};
}

/// Sync cursor & clock continuity anchor per account and mode.
class SyncMetas extends Table {
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text().withDefault(const Constant('operational'))();
  IntColumn get scopeEpoch => integer().withDefault(const Constant(0))();
  TextColumn get cursor => text().nullable()();
  DateTimeColumn get lastPushSuccessUtc => dateTime().nullable()();
  DateTimeColumn get lastPullSuccessUtc => dateTime().nullable()();
  DateTimeColumn get serverTimeAnchorUtc => dateTime().nullable()();
  IntColumn get monotonicAnchorMs => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, mode};
}

/// Scoped projections encrypted with a key kept in OS secure storage.
class ScopedSyncSnapshots extends Table {
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get dataMode => text()();
  IntColumn get scopeEpoch => integer()();
  IntColumn get epoch => integer()();
  IntColumn get lastSequence => integer()();
  TextColumn get cursor => text()();
  BlobColumn get encryptedProjections => blob()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, mode};
}

/// Durable inbox items with local read flag (reading never implies ACK).
class InboxItems extends Table {
  TextColumn get itemId => text()();
  TextColumn get accountId => text()();
  TextColumn get mode => text().withDefault(const Constant('operational'))();
  TextColumn get kind => text()();
  TextColumn get title => text()();
  TextColumn get body => text()();
  DateTimeColumn get createdAtUtc => dateTime()();
  DateTimeColumn get readAtUtc => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {accountId, mode, itemId};
}

/// Cached corridor road graph snapshot (WBS 3.17), isolated by AppMode & DataMode.
class PublicRoadGraphs extends Table {
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get dataMode => text()();
  IntColumn get graphVersion => integer()();
  IntColumn get routingRevision => integer()();
  TextColumn get sourceLabel => text()();
  DateTimeColumn get asOfUtc => dateTime()();
  TextColumn get payloadJson => text()();
  DateTimeColumn get cachedAtUtc => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {mode, dataMode};
}

/// Local offline road report drafts (WBS 3.17): never treated as server-accepted
/// or authoritative restriction until uploaded and verified.
class RoadReportDrafts extends Table {
  TextColumn get draftId => text()();
  TextColumn get accountId => text()();
  TextColumn get communityId => text()();
  TextColumn get mode => text()();
  TextColumn get dataMode => text()();
  TextColumn get segmentId => text()();
  TextColumn get segmentLabel => text()();
  TextColumn get category => text()();
  TextColumn get direction => text()();
  TextColumn get profile => text()();
  TextColumn get note => text().nullable()();
  TextColumn get photoBase64 => text().nullable()();
  IntColumn get graphVersion => integer().nullable()();
  DateTimeColumn get observedAtUtc => dateTime()();
  DateTimeColumn get createdAtUtc => dateTime()();
  TextColumn get lastErrorCode => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {draftId};
}
