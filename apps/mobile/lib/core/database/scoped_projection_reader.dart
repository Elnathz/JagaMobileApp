import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';

import '../models/models.dart';
import 'jaga_database.dart';
import 'scoped_sync_cache.dart';

/// Immutable decoded snapshot of all private scoped projections for the active
/// `(account, community, dataMode, appMode, scopeEpoch)`.
class ScopedProjectionBundle {
  const ScopedProjectionBundle({
    required this.asOfUtc,
    required this.activeCycle,
    required this.activeOperation,
    required this.areas,
    required this.households,
    required this.residents,
    required this.tasks,
    required this.helpRequests,
    required this.dashboard,
    this.rawProjections = const <String, Object?>{},
  });

  final DateTime? asOfUtc;
  final CycleView? activeCycle;
  final OperationView? activeOperation;
  final List<AreaView> areas;
  final List<HouseholdView> households;
  final List<ResidentView> residents;
  final List<TaskView> tasks;
  final List<HelpRequestView> helpRequests;
  final DashboardView dashboard;
  final Map<String, Object?> rawProjections;

  List<TaskView> tasksFor(TaskFilter filter) {
    return List<TaskView>.unmodifiable(
      tasks.where((task) {
        if (filter.onlyAssignedToMe && !task.assignedToMe) return false;
        if (filter.status != null && task.status != filter.status) return false;
        return true;
      }),
    );
  }

  static ScopedProjectionBundle empty(SessionState session) =>
      ScopedProjectionBundle(
        asOfUtc: null,
        activeCycle: null,
        activeOperation: null,
        areas: const <AreaView>[],
        households: const <HouseholdView>[],
        residents: const <ResidentView>[],
        tasks: const <TaskView>[],
        helpRequests: const <HelpRequestView>[],
        dashboard: DashboardView(
          dataMode: session.dataMode,
          appMode: session.appMode,
          snapshotHouseholds: 0,
          confirmedHouseholds: 0,
          openHelpRequests: 0,
          activeTasks: 0,
          operationTargetPersons: 0,
          verifiedArrivals: 0,
          unresolvedConflicts: 0,
          localPendingEvents: 0,
        ),
      );

  static ScopedProjectionBundle build({
    required SessionState session,
    required ({DateTime? asOfUtc, Map<String, Object?> projections})? snapshot,
    required List<LocalOverlay> overlays,
    required List<OutboxEvent> outboxRows,
  }) {
    final pendingOutboxCount = outboxRows
        .where(
          (e) =>
              e.status == OutboxStatus.pending.name ||
              e.status == OutboxStatus.relayed.name ||
              e.status == OutboxStatus.syncing.name,
        )
        .length;

    if (snapshot == null) {
      return ScopedProjectionBundle(
        asOfUtc: null,
        activeCycle: null,
        activeOperation: null,
        areas: const <AreaView>[],
        households: const <HouseholdView>[],
        residents: const <ResidentView>[],
        tasks: const <TaskView>[],
        helpRequests: const <HelpRequestView>[],
        dashboard: DashboardView(
          dataMode: session.dataMode,
          appMode: session.appMode,
          snapshotHouseholds: 0,
          confirmedHouseholds: 0,
          openHelpRequests: 0,
          activeTasks: 0,
          operationTargetPersons: 0,
          verifiedArrivals: 0,
          unresolvedConflicts: 0,
          localPendingEvents: pendingOutboxCount,
        ),
      );
    }

    final projections = snapshot.projections;
    final asOfUtc = snapshot.asOfUtc;

    Map<String, Object?>? asMap(Object? v) =>
        v is Map ? v.cast<String, Object?>() : null;
    String? asStr(Object? v) => v is String ? v : null;
    int? asInt(Object? v) => v is int ? v : (v is num ? v.toInt() : null);
    bool asBool(Object? v, {bool fallback = false}) => v is bool ? v : fallback;
    DateTime? asDate(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toUtc() : null;

    Iterable<Map<String, Object?>> byPrefix(String prefix) => projections
        .entries
        .where((e) => e.key.startsWith(prefix))
        .map((e) => asMap(e.value))
        .whereType<Map<String, Object?>>();

    // 1. Areas
    final areaList = <AreaView>[];
    final areaNameById = <String, String>{};
    for (final raw in byPrefix('area/')) {
      final id = asStr(raw['id']);
      final label = asStr(raw['label']);
      if (id == null || label == null) continue;
      final area = AreaView(
        id: id,
        name: label,
        code: asStr(raw['code']) ?? asStr(raw['kind']) ?? label,
        active: asBool(raw['active'], fallback: true),
        version: asInt(raw['version']) ?? 1,
      );
      areaList.add(area);
      areaNameById[id] = area.name;
    }
    areaList.sort((a, b) {
      final byName = a.name.compareTo(b.name);
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });

    // 2. Local overlays lookup by (entityKind, entityId)
    final householdOverlayIds = <String>{};
    final residentOverlayIds = <String>{};
    final taskOverlayIds = <String>{};
    final requestOverlayIds = <String>{};
    final activeOverlayEventIds = <String>{};
    for (final o in overlays) {
      activeOverlayEventIds.add(o.eventId);
      switch (o.entityKind) {
        case 'household':
          householdOverlayIds.add(o.entityId);
        case 'resident':
          residentOverlayIds.add(o.entityId);
        case 'task':
          taskOverlayIds.add(o.entityId);
        case 'request':
          requestOverlayIds.add(o.entityId);
      }
    }

    // 3. Household member counts from residents
    final memberCountByHousehold = <String, int>{};
    final householdRawList = byPrefix('household/').toList();
    final residentRawList = byPrefix('resident/').toList();
    for (final r in residentRawList) {
      if (!asBool(r['active'], fallback: true)) continue;
      final hhId = asStr(r['household_id']);
      if (hhId != null) {
        memberCountByHousehold[hhId] = (memberCountByHousehold[hhId] ?? 0) + 1;
      }
    }

    // 4. Active Cycle + confirmed households
    final rawCycles = byPrefix('cycle/').toList()
      ..sort((a, b) {
        final aOpen = asStr(a['opened_at']) ?? '';
        final bOpen = asStr(b['opened_at']) ?? '';
        return bOpen.compareTo(aOpen);
      });
    final rawOpenCycle = rawCycles
        .where((c) => asStr(c['status']) == 'OPEN')
        .firstOrNull;

    final activeHouseholdCount = householdRawList
        .where((h) => asBool(h['active'], fallback: true))
        .length;
    final confirmedHouseholdIds = <String>{};
    if (rawOpenCycle != null) {
      final cycleId = asStr(rawOpenCycle['id']);
      if (cycleId != null) {
        for (final ack in byPrefix('acknowledgement/')) {
          if (asStr(ack['cycle_id']) == cycleId) {
            final hhId = asStr(ack['household_id']);
            if (hhId != null) confirmedHouseholdIds.add(hhId);
          }
        }
      }
    }
    final activeCycle = rawOpenCycle == null
        ? null
        : CycleView(
            id: asStr(rawOpenCycle['id']) ?? '',
            communityId:
                asStr(rawOpenCycle['community_id']) ?? session.communityId!,
            mode: session.appMode,
            reportVersionId: asStr(rawOpenCycle['report_version_id']) ?? '',
            status: asStr(rawOpenCycle['status']) ?? 'OPEN',
            snapshotHouseholdCount: activeHouseholdCount,
            confirmedHouseholdCount: confirmedHouseholdIds.length,
            version: asInt(rawOpenCycle['version']) ?? 1,
            openedAtUtc: asDate(rawOpenCycle['opened_at']),
          );

    // 5. Active Operation + operation_target + person_operation_state
    final rawOperations = byPrefix('operation/').toList()
      ..sort((a, b) {
        final aOpen = asStr(a['opened_at']) ?? '';
        final bOpen = asStr(b['opened_at']) ?? '';
        return bOpen.compareTo(aOpen);
      });
    final rawOpenOp = rawOperations
        .where((o) => asStr(o['status']) == 'OPEN')
        .firstOrNull;
    final opId = rawOpenOp == null ? null : asStr(rawOpenOp['id']);

    final activeTargetResidentIds = <String>{};
    final posByResidentId = <String, Map<String, Object?>>{};
    var verifiedCount = 0;
    var conflictCount = 0;
    if (opId != null) {
      for (final target in byPrefix('operation_target/$opId/')) {
        if (target['excluded_at'] != null) continue;
        final resId = asStr(target['resident_id']);
        if (resId != null) activeTargetResidentIds.add(resId);
      }
      for (final pos in byPrefix('person_operation_state/$opId/')) {
        final resId = asStr(pos['resident_id']);
        if (resId == null) continue;
        posByResidentId[resId] = pos;
        if (activeTargetResidentIds.isEmpty ||
            activeTargetResidentIds.contains(resId)) {
          final status = asStr(pos['status']) ?? '';
          if (status.startsWith('VERIFIED_')) verifiedCount++;
          if (asBool(pos['conflict'])) conflictCount++;
        }
      }
    }
    final activeOperation = rawOpenOp == null || opId == null
        ? null
        : OperationView(
            id: opId,
            communityId:
                asStr(rawOpenOp['community_id']) ?? session.communityId!,
            mode: session.appMode,
            volcanoId: asStr(rawOpenOp['volcano_id']) ?? '',
            authorityRef: asStr(rawOpenOp['authority_ref']) ?? '',
            authoritySource:
                asStr(rawOpenOp['authority_source']) ?? 'Otoritas setempat',
            status: asStr(rawOpenOp['status']) ?? 'OPEN',
            targetPersonCount: activeTargetResidentIds.length,
            verifiedCount: verifiedCount,
            conflictCount: conflictCount,
            version: asInt(rawOpenOp['version']) ?? 1,
            issuedAtUtc: asDate(rawOpenOp['opened_at']),
          );

    // 6. Households
    final householdList = <HouseholdView>[];
    final householdLabelById = <String, String>{};
    for (final raw in householdRawList) {
      final id = asStr(raw['id']);
      final areaId = asStr(raw['area_id']);
      final localCode = asStr(raw['local_code']);
      if (id == null || areaId == null || localCode == null) continue;
      householdLabelById[id] = localCode;
      householdList.add(
        HouseholdView(
          id: id,
          areaId: areaId,
          areaLabel: areaNameById[areaId] ?? 'Wilayah',
          localCode: localCode,
          memberCount: memberCountByHousehold[id] ?? 0,
          acknowledgedCurrentCycle: confirmedHouseholdIds.contains(id),
          hasPendingLocalAck: householdOverlayIds.contains(id),
          version: asInt(raw['version']) ?? 1,
          active: asBool(raw['active'], fallback: true),
          rosterSource: asStr(raw['roster_source']),
          rosterVerifiedAtUtc: asDate(raw['updated_at']),
        ),
      );
    }
    householdList.sort((a, b) {
      final byCode = a.localCode.compareTo(b.localCode);
      return byCode != 0 ? byCode : a.id.compareTo(b.id);
    });

    // 7. Priority assessments & active stays keyed by resident_id
    final assessmentByResidentId = <String, Map<String, Object?>>{};
    for (final pa in byPrefix('priority_assessment/')) {
      final resId = asStr(pa['resident_id']);
      if (resId == null) continue;
      final existing = assessmentByResidentId[resId];
      if (existing == null ||
          (asStr(pa['assessed_at']) ?? '').compareTo(
                asStr(existing['assessed_at']) ?? '',
              ) >=
              0) {
        assessmentByResidentId[resId] = pa;
      }
    }
    final activeStaySiteByResidentId = <String, String>{};
    for (final stay in byPrefix('stay/')) {
      if (stay['checked_out_at'] != null) continue;
      if (opId != null && asStr(stay['operation_id']) != opId) continue;
      final resId = asStr(stay['resident_id']);
      final siteId = asStr(stay['site_id']);
      if (resId != null && siteId != null) {
        activeStaySiteByResidentId[resId] = siteId;
      }
    }

    // 8. Residents
    final residentList = <ResidentView>[];
    final residentNameById = <String, String>{};
    for (final raw in residentRawList) {
      final id = asStr(raw['id']);
      final householdId = asStr(raw['household_id']);
      final areaId = asStr(raw['area_id']);
      final displayName = asStr(raw['display_name']);
      if (id == null ||
          householdId == null ||
          areaId == null ||
          displayName == null) {
        continue;
      }
      residentNameById[id] = displayName;
      final pa = assessmentByResidentId[id];
      final bandWire = asStr(pa?['band']) ?? asStr(raw['priority_band']);
      final priorityBand =
          PriorityBand.values
              .where((b) => b.wireName == bandWire)
              .firstOrNull ??
          PriorityBand.unassessed;
      final rawReasons = pa?['reason_codes'];
      final needCodes = rawReasons is List
          ? rawReasons.whereType<String>().toList(growable: false)
          : const <String>[];
      final pos = posByResidentId[id];
      final statusWire = asStr(pos?['status']);
      final whereabouts =
          WhereaboutsStatus.values
              .where((w) => w.wireName == statusWire)
              .firstOrNull ??
          WhereaboutsStatus.unknown;
      residentList.add(
        ResidentView(
          id: id,
          householdId: householdId,
          areaId: areaId,
          areaLabel: areaNameById[areaId] ?? 'Wilayah',
          displayName: displayName,
          ageBand: asStr(raw['age_band']),
          priorityBand: priorityBand,
          needCodes: needCodes,
          whereabouts: whereabouts,
          verifiedSiteId: activeStaySiteByResidentId[id],
          hasConflict: asBool(pos?['conflict']),
          hasPendingLocalEvent: residentOverlayIds.contains(id),
          version: asInt(raw['version']) ?? 1,
          active: asBool(raw['active'], fallback: true),
          assessedSource: asStr(pa?['rule_version']),
          assessedAtUtc:
              asDate(pa?['assessed_at']) ?? asDate(raw['assessed_at']),
        ),
      );
    }
    residentList.sort((a, b) {
      final byName = a.displayName.compareTo(b.displayName);
      return byName != 0 ? byName : a.id.compareTo(b.id);
    });

    String subjectLabelFor(String kind, String subjectId) {
      if (kind == 'resident') {
        return residentNameById[subjectId] ?? 'Warga';
      }
      if (kind == 'household') {
        return householdLabelById[subjectId] ?? 'Keluarga';
      }
      return 'Warga / Keluarga';
    }

    // 9. Tasks
    final taskList = <TaskView>[];
    for (final raw in byPrefix('task/')) {
      final id = asStr(raw['id']);
      final kind = asStr(raw['kind']);
      final subjectKind = asStr(raw['subject_kind']) ?? 'household';
      final subjectId = subjectKind == 'resident'
          ? (asStr(raw['resident_id']) ?? asStr(raw['household_id']) ?? id)
          : (asStr(raw['household_id']) ?? asStr(raw['resident_id']) ?? id);
      final status = asStr(raw['status']);
      if (id == null || kind == null || subjectId == null || status == null) {
        continue;
      }
      final assigneeId = asStr(raw['assignee_membership_id']);
      taskList.add(
        TaskView(
          id: id,
          kind: kind,
          subjectKind: subjectKind,
          subjectId: subjectId,
          subjectLabel: subjectLabelFor(subjectKind, subjectId),
          status: status,
          version: asInt(raw['version']) ?? 1,
          requestId: asStr(raw['request_id']),
          assigneeMembershipId: assigneeId,
          assignedToMe:
              session.membershipId != null &&
              assigneeId == session.membershipId,
          hasPendingLocalUpdate: taskOverlayIds.contains(id),
        ),
      );
    }

    // 10. Help requests (server projections + local pending HELP_REQUESTED overlays)
    final helpRequestList = <HelpRequestView>[];
    for (final raw in byPrefix('help_request/')) {
      final id = asStr(raw['id']);
      final subjectKind = asStr(raw['subject_kind']) ?? 'household';
      final subjectId = subjectKind == 'resident'
          ? (asStr(raw['resident_id']) ?? asStr(raw['household_id']) ?? id)
          : (asStr(raw['household_id']) ?? asStr(raw['resident_id']) ?? id);
      final category = asStr(raw['category']);
      final status = asStr(raw['status']);
      if (id == null ||
          subjectId == null ||
          category == null ||
          status == null) {
        continue;
      }
      helpRequestList.add(
        HelpRequestView(
          id: id,
          subjectKind: subjectKind,
          subjectId: subjectId,
          subjectLabel: subjectLabelFor(subjectKind, subjectId),
          category: category,
          status: status,
          version: asInt(raw['version']) ?? 1,
          isLocalPending: requestOverlayIds.contains(id),
        ),
      );
    }
    for (final event in outboxRows) {
      if (event.type != Jaga2EventType.helpRequested.wireName) continue;
      final isPending =
          event.status == OutboxStatus.pending.name ||
          event.status == OutboxStatus.relayed.name ||
          event.status == OutboxStatus.syncing.name ||
          activeOverlayEventIds.contains(event.eventId);
      if (!isPending) continue;
      final category = _extractPayloadCategory(event.canonicalBodyBytes);
      helpRequestList.insert(
        0,
        HelpRequestView(
          id: event.eventId,
          subjectKind: event.subjectKind,
          subjectId: event.subjectId,
          subjectLabel: subjectLabelFor(event.subjectKind, event.subjectId),
          category: category,
          status: 'PENDING_LOCAL',
          version: 0,
          isLocalPending: true,
        ),
      );
    }

    // 11. Dashboard
    final openHelpRequests = helpRequestList
        .where(
          (r) =>
              !r.isLocalPending &&
              r.status != 'RESOLVED' &&
              r.status != 'CANCELLED',
        )
        .length;
    final activeTasks = taskList
        .where(
          (t) =>
              t.status == 'ASSIGNED' ||
              t.status == 'IN_PROGRESS' ||
              t.status == 'OPEN',
        )
        .length;

    final dashboard = DashboardView(
      dataMode: session.dataMode,
      appMode: session.appMode,
      snapshotHouseholds:
          activeCycle?.snapshotHouseholdCount ??
          householdList.where((h) => h.active).length,
      confirmedHouseholds: activeCycle?.confirmedHouseholdCount ?? 0,
      openHelpRequests: openHelpRequests,
      activeTasks: activeTasks,
      operationTargetPersons: activeOperation?.targetPersonCount ?? 0,
      verifiedArrivals: activeOperation?.verifiedCount ?? 0,
      unresolvedConflicts: activeOperation?.conflictCount ?? 0,
      localPendingEvents: pendingOutboxCount,
      asOfUtc: asOfUtc,
    );

    return ScopedProjectionBundle(
      asOfUtc: asOfUtc,
      activeCycle: activeCycle,
      activeOperation: activeOperation,
      areas: List<AreaView>.unmodifiable(areaList),
      households: List<HouseholdView>.unmodifiable(householdList),
      residents: List<ResidentView>.unmodifiable(residentList),
      tasks: List<TaskView>.unmodifiable(taskList),
      helpRequests: List<HelpRequestView>.unmodifiable(helpRequestList),
      dashboard: dashboard,
      rawProjections: Map<String, Object?>.unmodifiable(projections),
    );
  }

  static String _extractPayloadCategory(List<int> bodyBytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bodyBytes));
      if (decoded is Map &&
          decoded['payload'] is Map &&
          decoded['payload']['category'] is String) {
        return decoded['payload']['category'] as String;
      }
    } catch (_) {}
    return 'other';
  }
}

/// Watches encrypted [ScopedSyncCache] snapshots, [LocalOverlays], and
/// [OutboxEvents] for the active session and yields consistent projections.
class ScopedProjectionReader {
  ScopedProjectionReader(this._db, this._cache);

  final JagaDatabase _db;
  final ScopedSyncCache _cache;

  Stream<ScopedProjectionBundle> watchBundle(SessionState session) {
    final accountId = session.accountId;
    final communityId = session.communityId;
    if (!session.isAuthenticated ||
        session.isPrivateScopeLocked ||
        accountId == null ||
        communityId == null) {
      return Stream<ScopedProjectionBundle>.value(
        ScopedProjectionBundle.empty(session),
      );
    }

    return Stream<ScopedProjectionBundle>.multi((controller) {
      ({DateTime? asOfUtc, Map<String, Object?> projections})? latestSnapshot;
      var hasSnapshot = false;
      var latestOverlays = const <LocalOverlay>[];
      var latestOutbox = const <OutboxEvent>[];
      var hasOverlays = false;
      var hasOutbox = false;

      void emitIfReady() {
        if (controller.isClosed || !hasSnapshot || !hasOverlays || !hasOutbox) {
          return;
        }
        controller.add(
          ScopedProjectionBundle.build(
            session: session,
            snapshot: latestSnapshot,
            overlays: latestOverlays,
            outboxRows: latestOutbox,
          ),
        );
      }

      final snapshotSub = _cache
          .watchProjections(session)
          .listen(
            (snap) {
              latestSnapshot = snap;
              hasSnapshot = true;
              emitIfReady();
            },
            onError: (Object err, StackTrace st) {
              if (!controller.isClosed) controller.addError(err, st);
            },
          );

      final overlaySub =
          (_db.select(_db.localOverlays)..where(
                (t) =>
                    t.accountId.equals(accountId) &
                    t.mode.equals(session.appMode.wireName),
              ))
              .watch()
              .listen(
                (rows) {
                  latestOverlays = rows;
                  hasOverlays = true;
                  emitIfReady();
                },
                onError: (Object err, StackTrace st) {
                  if (!controller.isClosed) controller.addError(err, st);
                },
              );

      final outboxSub =
          (_db.select(_db.outboxEvents)..where(
                (t) =>
                    t.accountId.equals(accountId) &
                    t.communityId.equals(communityId) &
                    t.mode.equals(session.appMode.wireName) &
                    t.originDataMode.equals(session.dataMode.wireName),
              ))
              .watch()
              .listen(
                (rows) {
                  latestOutbox = rows;
                  hasOutbox = true;
                  emitIfReady();
                },
                onError: (Object err, StackTrace st) {
                  if (!controller.isClosed) controller.addError(err, st);
                },
              );

      controller.onCancel = () {
        unawaited(snapshotSub.cancel());
        unawaited(overlaySub.cancel());
        unawaited(outboxSub.cancel());
      };
    });
  }
}
