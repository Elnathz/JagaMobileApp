import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'outbox_dao.dart';
import 'tables.dart';

part 'jaga_database.g.dart';

/// App-private Drift SQLite database separating public cache, account-scoped
/// projections, and the durable JAGA2 transactional outbox (WBS 1.07).
@DriftDatabase(
  tables: [
    PublicVolcanoes,
    PublicReports,
    PublicGuides,
    PublicSites,
    SessionMetas,
    ScopedCycles,
    ScopedOperations,
    ScopedHouseholds,
    ScopedResidents,
    ScopedTasks,
    ScopedHelpRequests,
    OutboxEvents,
    EventReceipts,
    LocalOverlays,
    TrustRosters,
    SyncMetas,
    ScopedSyncSnapshots,
    InboxItems,
    PublicRoadGraphs,
    RoadReportDrafts,
  ],
  daos: [OutboxDao],
)
class JagaDatabase extends _$JagaDatabase {
  JagaDatabase([QueryExecutor? executor])
    : super(executor ?? _openDefaultConnection());

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    onUpgrade: (m, from, to) async {
      // Expand-only migrations: never drop outbox_events or event_receipts.
      if (from < 2) {
        await m.addColumn(publicReports, publicReports.isCurrent);
        // Legacy rows predate snapshot validation, so none of them can be
        // trusted as a current head. Fail closed instead of inheriting the
        // column default of true; the outbox and receipts stay untouched.
        await customStatement('UPDATE public_reports SET is_current = 0');
      }
      if (from < 3) {
        await m.createTable(scopedSyncSnapshots);
      }
      if (from < 4) {
        await m.addColumn(outboxEvents, outboxEvents.originDataMode);
        await m.addColumn(outboxEvents, outboxEvents.originScopeEpoch);
      }
      if (from < 5) {
        await m.createTable(publicRoadGraphs);
        await m.createTable(roadReportDrafts);
      } else if (from < 6) {
        await m.addColumn(roadReportDrafts, roadReportDrafts.photoBase64);
        await m.addColumn(roadReportDrafts, roadReportDrafts.graphVersion);
      }
      if (from < 6) {
        await m.addColumn(publicVolcanoes, publicVolcanoes.activitySinceUtc);
        await m.addColumn(
          publicVolcanoes,
          publicVolcanoes.activityCheckedAtUtc,
        );
        await m.addColumn(
          publicVolcanoes,
          publicVolcanoes.activityValidUntilUtc,
        );
        await m.addColumn(publicReports, publicReports.visualObservation);
        await m.addColumn(publicReports, publicReports.seismicObservationsJson);
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  static QueryExecutor _openDefaultConnection() {
    return driftDatabase(
      name: 'jaga_v05_local',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );
  }
}
