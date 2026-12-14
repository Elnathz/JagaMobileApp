import 'session_models.dart';

/// Operational assistance workflow band (PRD v0.5 §6A).
/// Never medical triage and never a safety score.
enum PriorityBand {
  urgentReview('URGENT_REVIEW'),
  assistancePriority('ASSISTANCE_PRIORITY'),
  unassessed('UNASSESSED'),
  followUp('FOLLOW_UP'),
  routine('ROUTINE');

  const PriorityBand(this.wireName);
  final String wireName;
}

/// Independent person whereabouts state (PRD v0.5 §5.1).
enum WhereaboutsStatus {
  unknown('UNKNOWN'),
  reportedHome('REPORTED_HOME'),
  reportedElsewhere('REPORTED_ELSEWHERE'),
  reportedInTransit('REPORTED_IN_TRANSIT'),
  verifiedDeparted('VERIFIED_DEPARTED'),
  verifiedAssembly('VERIFIED_ASSEMBLY'),
  verifiedShelter('VERIFIED_SHELTER'),
  verifiedElsewhere('VERIFIED_ELSEWHERE'),
  verifiedCheckedOut('VERIFIED_CHECKED_OUT'),
  verifiedReturned('VERIFIED_RETURNED');

  const WhereaboutsStatus(this.wireName);
  final String wireName;
}

class CycleView {
  const CycleView({
    required this.id,
    required this.communityId,
    required this.mode,
    required this.reportVersionId,
    required this.status,
    required this.snapshotHouseholdCount,
    required this.confirmedHouseholdCount,
    required this.version,
    this.openedAtUtc,
  });

  final String id;
  final String communityId;
  final AppMode mode;
  final String reportVersionId;
  final String status;
  final int snapshotHouseholdCount;
  final int confirmedHouseholdCount;
  final int version;
  final DateTime? openedAtUtc;

  int get gapHouseholdCount =>
      (snapshotHouseholdCount - confirmedHouseholdCount).clamp(
        0,
        snapshotHouseholdCount,
      );
}

class HouseholdView {
  const HouseholdView({
    required this.id,
    required this.areaId,
    required this.areaLabel,
    required this.localCode,
    required this.memberCount,
    required this.acknowledgedCurrentCycle,
    required this.hasPendingLocalAck,
    required this.version,
    this.active = true,
    this.rosterSource,
    this.rosterVerifiedAtUtc,
  });

  final String id;
  final String areaId;
  final String areaLabel;
  final String localCode;
  final int memberCount;
  final bool acknowledgedCurrentCycle;
  final bool hasPendingLocalAck;
  final int version;
  final bool active;
  final String? rosterSource;
  final DateTime? rosterVerifiedAtUtc;
}

class ResidentView {
  const ResidentView({
    required this.id,
    required this.householdId,
    required this.areaId,
    required this.areaLabel,
    required this.displayName,
    required this.priorityBand,
    required this.whereabouts,
    required this.version,
    this.ageBand,
    this.needCodes = const <String>[],
    this.verifiedSiteId,
    this.hasConflict = false,
    this.hasPendingLocalEvent = false,
    this.active = true,
    this.assessedSource,
    this.assessedAtUtc,
    this.hasLinkedAccount = false,
  });

  final String id;
  final String householdId;
  final String areaId;
  final String areaLabel;
  final String displayName;
  final String? ageBand;
  final PriorityBand priorityBand;
  final List<String> needCodes;
  final WhereaboutsStatus whereabouts;
  final String? verifiedSiteId;
  final bool hasConflict;
  final bool hasPendingLocalEvent;
  final int version;
  final bool active;
  final String? assessedSource;
  final DateTime? assessedAtUtc;
  final bool hasLinkedAccount;
}

class OperationView {
  const OperationView({
    required this.id,
    required this.communityId,
    required this.mode,
    required this.volcanoId,
    required this.authorityRef,
    required this.authoritySource,
    required this.status,
    required this.targetPersonCount,
    required this.verifiedCount,
    required this.conflictCount,
    required this.version,
    this.issuedAtUtc,
  });

  final String id;
  final String communityId;
  final AppMode mode;
  final String volcanoId;
  final String authorityRef;
  final String authoritySource;
  final String status;
  final int targetPersonCount;
  final int verifiedCount;
  final int conflictCount;
  final int version;
  final DateTime? issuedAtUtc;
}

class TaskFilter {
  const TaskFilter({this.onlyAssignedToMe = true, this.status});

  final bool onlyAssignedToMe;
  final String? status;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TaskFilter &&
          runtimeType == other.runtimeType &&
          onlyAssignedToMe == other.onlyAssignedToMe &&
          status == other.status;

  @override
  int get hashCode => Object.hash(onlyAssignedToMe, status);
}

class TaskView {
  const TaskView({
    required this.id,
    required this.kind,
    required this.subjectKind,
    required this.subjectId,
    required this.subjectLabel,
    required this.status,
    required this.version,
    this.requestId,
    this.assigneeMembershipId,
    this.assigneeLabel,
    this.assignedToMe = true,
    this.hasPendingLocalUpdate = false,
  });

  final String id;
  final String kind;
  final String subjectKind;
  final String subjectId;
  final String subjectLabel;
  final String status;
  final int version;
  final String? requestId;
  final String? assigneeMembershipId;
  final String? assigneeLabel;
  final bool assignedToMe;
  final bool hasPendingLocalUpdate;
}

class VolunteerCandidateView {
  const VolunteerCandidateView({
    required this.membershipId,
    required this.displayLabel,
    required this.areaLabel,
    this.areaId,
  });

  final String membershipId;
  final String displayLabel;
  final String areaLabel;
  final String? areaId;
}

class HelpRequestView {
  const HelpRequestView({
    required this.id,
    required this.subjectKind,
    required this.subjectId,
    required this.subjectLabel,
    required this.category,
    required this.status,
    required this.version,
    required this.isLocalPending,
  });

  final String id;
  final String subjectKind;
  final String subjectId;
  final String subjectLabel;
  final String category;
  final String status;
  final int version;
  final bool isLocalPending;
}

/// Authoritative server metrics strictly separated from local pending overlays.
class DashboardView {
  const DashboardView({
    required this.dataMode,
    required this.appMode,
    required this.snapshotHouseholds,
    required this.confirmedHouseholds,
    required this.openHelpRequests,
    required this.activeTasks,
    required this.operationTargetPersons,
    required this.verifiedArrivals,
    required this.unresolvedConflicts,
    required this.localPendingEvents,
    this.asOfUtc,
  });

  final DataMode dataMode;
  final AppMode appMode;
  final int snapshotHouseholds;
  final int confirmedHouseholds;
  final int openHelpRequests;
  final int activeTasks;
  final int operationTargetPersons;
  final int verifiedArrivals;
  final int unresolvedConflicts;
  final int localPendingEvents;
  final DateTime? asOfUtc;
}
