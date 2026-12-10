enum JagaRole { guest, warga, relawan, koordinator }

enum FailureKind {
  offline,
  timeout,
  unauthorized,
  forbidden,
  conflict,
  validation,
  rateLimited,
  unexpected,
}

class JagaFailure implements Exception {
  const JagaFailure({required this.kind, required this.userMessage});

  final FailureKind kind;
  final String userMessage;

  @override
  String toString() => 'JagaFailure($kind): $userMessage';
}

class AppSession {
  const AppSession({
    required this.role,
    required this.accountId,
    required this.displayName,
    required this.areaLabel,
    required this.scopeLabel,
    this.shelterGrant,
  });

  final JagaRole role;
  final String accountId;
  final String displayName;
  final String areaLabel;
  final String scopeLabel;
  final String? shelterGrant;

  static const guest = AppSession(
    role: JagaRole.guest,
    accountId: 'tamu',
    displayName: 'Akses Publik',
    areaLabel: 'Lereng Gunung Merapi',
    scopeLabel: 'Mode baca publik tanpa akun',
  );
}

class VolcanoReport {
  const VolcanoReport({
    required this.id,
    required this.volcanoName,
    required this.distanceLabel,
    required this.activityLevelText,
    required this.issuedAtLabel,
    required this.sourceLabel,
    required this.summaryText,
    required this.recommendations,
    required this.cycleVersionLabel,
    required this.asOfLabel,
  });

  final String id;
  final String volcanoName;
  final String distanceLabel;
  final String activityLevelText;
  final String issuedAtLabel;
  final String sourceLabel;
  final String summaryText;
  final List<String> recommendations;
  final String cycleVersionLabel;
  final String asOfLabel;
}

enum PriorityBand { urgentReview, assistance, unassessed, followUp, routine }

enum WhereaboutsStatus {
  verifiedShelter,
  verifiedAssembly,
  departed,
  reportedTransit,
  unknown,
  disputed,
}

class ResidentProfile {
  const ResidentProfile({
    required this.id,
    required this.name,
    required this.ageBand,
    required this.dusunRt,
    required this.householdName,
    required this.priorityBand,
    required this.priorityReason,
    required this.whereabouts,
    required this.whereaboutsDetail,
    required this.lastObservedLabel,
    this.isFamilyMember = false,
  });

  final String id;
  final String name;
  final String ageBand;
  final String dusunRt;
  final String householdName;
  final PriorityBand priorityBand;
  final String priorityReason;
  final WhereaboutsStatus whereabouts;
  final String whereaboutsDetail;
  final String lastObservedLabel;
  final bool isFamilyMember;

  ResidentProfile copyWith({
    WhereaboutsStatus? whereabouts,
    String? whereaboutsDetail,
    String? lastObservedLabel,
  }) {
    return ResidentProfile(
      id: id,
      name: name,
      ageBand: ageBand,
      dusunRt: dusunRt,
      householdName: householdName,
      priorityBand: priorityBand,
      priorityReason: priorityReason,
      whereabouts: whereabouts ?? this.whereabouts,
      whereaboutsDetail: whereaboutsDetail ?? this.whereaboutsDetail,
      lastObservedLabel: lastObservedLabel ?? this.lastObservedLabel,
      isFamilyMember: isFamilyMember,
    );
  }
}

class VolunteerTask {
  const VolunteerTask({
    required this.id,
    required this.subjectName,
    required this.dusunRt,
    required this.category,
    required this.priorityBand,
    required this.reason,
    required this.statusLabel,
  });

  final String id;
  final String subjectName;
  final String dusunRt;
  final String category;
  final PriorityBand priorityBand;
  final String reason;
  final String statusLabel;
}

class ShelterSite {
  const ShelterSite({
    required this.id,
    required this.name,
    required this.typeLabel,
    required this.statusLabel,
    required this.verifiedOccupancy,
    required this.capacityText,
    required this.sourceLabel,
    required this.asOfLabel,
    required this.areaLabel,
    required this.mapX,
    required this.mapY,
  });

  final String id;
  final String name;
  final String typeLabel;
  final String statusLabel;
  final int verifiedOccupancy;
  final String capacityText;
  final String sourceLabel;
  final String asOfLabel;
  final String areaLabel;
  final double mapX;
  final double mapY;
}

class GuideItem {
  const GuideItem({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.sourceLabel,
    required this.reviewedDate,
    required this.steps,
  });

  final String id;
  final String title;
  final String subtitle;
  final String sourceLabel;
  final String reviewedDate;
  final List<String> steps;
}

class SyncQueueItem {
  const SyncQueueItem({
    required this.id,
    required this.title,
    required this.detail,
    required this.statusLabel,
    required this.timestampLabel,
    required this.isPending,
  });

  final String id;
  final String title;
  final String detail;
  final String statusLabel;
  final String timestampLabel;
  final bool isPending;
}

class OperationSnapshot {
  const OperationSnapshot({
    required this.name,
    required this.authorityRef,
    required this.totalTargets,
    required this.cycleConfirmedHouseholds,
    required this.cycleTotalHouseholds,
    required this.verifiedShelter,
    required this.verifiedAssembly,
    required this.departed,
    required this.reportedTransit,
    required this.unknown,
    required this.openHelpRequests,
    required this.activeTasks,
    required this.openConflicts,
    required this.asOfLabel,
  });

  final String name;
  final String authorityRef;
  final int totalTargets;
  final int cycleConfirmedHouseholds;
  final int cycleTotalHouseholds;
  final int verifiedShelter;
  final int verifiedAssembly;
  final int departed;
  final int reportedTransit;
  final int unknown;
  final int openHelpRequests;
  final int activeTasks;
  final int openConflicts;
  final String asOfLabel;
}
