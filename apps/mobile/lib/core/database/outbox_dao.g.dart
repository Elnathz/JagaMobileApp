// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'outbox_dao.dart';

// ignore_for_file: type=lint
mixin _$OutboxDaoMixin on DatabaseAccessor<JagaDatabase> {
  $SessionMetasTable get sessionMetas => attachedDatabase.sessionMetas;
  $OutboxEventsTable get outboxEvents => attachedDatabase.outboxEvents;
  $EventReceiptsTable get eventReceipts => attachedDatabase.eventReceipts;
  $LocalOverlaysTable get localOverlays => attachedDatabase.localOverlays;
  $ScopedCyclesTable get scopedCycles => attachedDatabase.scopedCycles;
  $ScopedOperationsTable get scopedOperations =>
      attachedDatabase.scopedOperations;
  $ScopedHouseholdsTable get scopedHouseholds =>
      attachedDatabase.scopedHouseholds;
  $ScopedResidentsTable get scopedResidents => attachedDatabase.scopedResidents;
  $ScopedTasksTable get scopedTasks => attachedDatabase.scopedTasks;
  $ScopedHelpRequestsTable get scopedHelpRequests =>
      attachedDatabase.scopedHelpRequests;
  $TrustRostersTable get trustRosters => attachedDatabase.trustRosters;
  $SyncMetasTable get syncMetas => attachedDatabase.syncMetas;
  $ScopedSyncSnapshotsTable get scopedSyncSnapshots =>
      attachedDatabase.scopedSyncSnapshots;
  $InboxItemsTable get inboxItems => attachedDatabase.inboxItems;
  OutboxDaoManager get managers => OutboxDaoManager(this);
}

class OutboxDaoManager {
  final _$OutboxDaoMixin _db;
  OutboxDaoManager(this._db);
  $$SessionMetasTableTableManager get sessionMetas =>
      $$SessionMetasTableTableManager(_db.attachedDatabase, _db.sessionMetas);
  $$OutboxEventsTableTableManager get outboxEvents =>
      $$OutboxEventsTableTableManager(_db.attachedDatabase, _db.outboxEvents);
  $$EventReceiptsTableTableManager get eventReceipts =>
      $$EventReceiptsTableTableManager(_db.attachedDatabase, _db.eventReceipts);
  $$LocalOverlaysTableTableManager get localOverlays =>
      $$LocalOverlaysTableTableManager(_db.attachedDatabase, _db.localOverlays);
  $$ScopedCyclesTableTableManager get scopedCycles =>
      $$ScopedCyclesTableTableManager(_db.attachedDatabase, _db.scopedCycles);
  $$ScopedOperationsTableTableManager get scopedOperations =>
      $$ScopedOperationsTableTableManager(
        _db.attachedDatabase,
        _db.scopedOperations,
      );
  $$ScopedHouseholdsTableTableManager get scopedHouseholds =>
      $$ScopedHouseholdsTableTableManager(
        _db.attachedDatabase,
        _db.scopedHouseholds,
      );
  $$ScopedResidentsTableTableManager get scopedResidents =>
      $$ScopedResidentsTableTableManager(
        _db.attachedDatabase,
        _db.scopedResidents,
      );
  $$ScopedTasksTableTableManager get scopedTasks =>
      $$ScopedTasksTableTableManager(_db.attachedDatabase, _db.scopedTasks);
  $$ScopedHelpRequestsTableTableManager get scopedHelpRequests =>
      $$ScopedHelpRequestsTableTableManager(
        _db.attachedDatabase,
        _db.scopedHelpRequests,
      );
  $$TrustRostersTableTableManager get trustRosters =>
      $$TrustRostersTableTableManager(_db.attachedDatabase, _db.trustRosters);
  $$SyncMetasTableTableManager get syncMetas =>
      $$SyncMetasTableTableManager(_db.attachedDatabase, _db.syncMetas);
  $$ScopedSyncSnapshotsTableTableManager get scopedSyncSnapshots =>
      $$ScopedSyncSnapshotsTableTableManager(
        _db.attachedDatabase,
        _db.scopedSyncSnapshots,
      );
  $$InboxItemsTableTableManager get inboxItems =>
      $$InboxItemsTableTableManager(_db.attachedDatabase, _db.inboxItems);
}
