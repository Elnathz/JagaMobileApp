import '../errors/app_failure.dart';
import 'session_models.dart';

/// Community disaster lifecycle phase managed exclusively with explicit official
/// authority reference (FR39 / WBS 3.20 / WBS 3.21 / UI56). Never inferred
/// automatically from MAGMA status or operation closure.
enum DisasterPhase {
  preparedness('PREPAREDNESS', 'Kesiapsiagaan'),
  response('RESPONSE', 'Tanggap darurat'),
  recovery('RECOVERY', 'Pemulihan');

  const DisasterPhase(this.wireName, this.label);

  final String wireName;
  final String label;

  static DisasterPhase fromWire(String value) => switch (value.toUpperCase()) {
    'PREPAREDNESS' => DisasterPhase.preparedness,
    'RESPONSE' => DisasterPhase.response,
    'RECOVERY' => DisasterPhase.recovery,
    _ => DisasterPhase.preparedness,
  };

  static DisasterPhase fromWireStrict(String raw) {
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    throw AppFailure.malformedPayload();
  }
}

enum RecoveryCaseStatus {
  open('OPEN', 'Terbuka'),
  inProgress('IN_PROGRESS', 'Sedang ditindaklanjuti'),
  waitingVerification('WAITING_VERIFICATION', 'Menunggu verifikasi'),
  resolved('RESOLVED', 'Selesai ditindaklanjuti'),
  closed('CLOSED', 'Ditutup');

  const RecoveryCaseStatus(this.wireName, this.label);

  final String wireName;
  final String label;

  static RecoveryCaseStatus fromWire(String value) =>
      switch (value.toUpperCase()) {
        'OPEN' => RecoveryCaseStatus.open,
        'IN_PROGRESS' => RecoveryCaseStatus.inProgress,
        'WAITING_VERIFICATION' => RecoveryCaseStatus.waitingVerification,
        'RESOLVED' => RecoveryCaseStatus.resolved,
        'CLOSED' => RecoveryCaseStatus.closed,
        _ => RecoveryCaseStatus.open,
      };

  static RecoveryCaseStatus fromWireStrict(String raw) {
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    throw AppFailure.malformedPayload();
  }
}

enum RecoveryCaseAction {
  assign('ASSIGN', 'Tugaskan petugas'),
  start('START', 'Mulai tangani'),
  submitVerification('SUBMIT_VERIFICATION', 'Ajukan verifikasi'),
  resolve('RESOLVE', 'Selesaikan kasus'),
  close('CLOSE', 'Tutup kasus'),
  reopen('REOPEN', 'Buka ulang kasus');

  const RecoveryCaseAction(this.wireName, this.label);

  final String wireName;
  final String label;
}

class LifecyclePhaseView {
  const LifecyclePhaseView({
    required this.communityId,
    required this.mode,
    this.dataMode = DataMode.fixture,
    required this.phase,
    required this.version,
    this.authorityRef,
    this.authoritySource,
    this.authorityIssuedAtUtc,
    this.operationId,
    this.updatedAtUtc,
    this.manualAuthorityOnly = true,
  });

  final String communityId;
  final AppMode mode;
  final DataMode dataMode;
  final DisasterPhase phase;
  final String? authorityRef;
  final String? authoritySource;
  final DateTime? authorityIssuedAtUtc;
  final String? operationId;
  final int version;
  final DateTime? updatedAtUtc;
  final bool manualAuthorityOnly;
}

class RecoveryCaseView {
  const RecoveryCaseView({
    required this.caseId,
    required this.mode,
    this.dataMode = DataMode.fixture,
    required this.sourceOperationId,
    required this.subjectKind,
    required this.subjectRef,
    this.subjectLabel = '',
    required this.category,
    required this.status,
    required this.version,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.areaId,
    this.originalHelpId,
    this.assigneeMembershipId,
    this.assigneeRef,
    this.assigneeLabel,
    this.assignedToMe = false,
    this.nextReviewAtUtc,
    this.evidenceRef,
    this.isLocalPending = false,
  });

  final String caseId;
  final AppMode mode;
  final DataMode dataMode;
  final String sourceOperationId;
  final String? originalHelpId;
  final String subjectKind;
  final String subjectRef;
  final String subjectLabel;
  final String? areaId;
  final String category;
  final RecoveryCaseStatus status;
  final String? assigneeMembershipId;
  final String? assigneeRef;
  final String? assigneeLabel;
  final bool assignedToMe;
  final DateTime? nextReviewAtUtc;
  final int version;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final String? evidenceRef;
  final bool isLocalPending;
}

class RecoveryCaseHistoryEntry {
  const RecoveryCaseHistoryEntry({
    required this.id,
    required this.caseId,
    required this.action,
    required this.newStatus,
    required this.newVersion,
    required this.reason,
    required this.actorLabel,
    required this.createdAtUtc,
    this.oldStatus,
    this.oldVersion,
    this.evidenceRef,
    this.isLocalPending = false,
  });

  final String id;
  final String caseId;
  final String action;
  final RecoveryCaseStatus? oldStatus;
  final RecoveryCaseStatus newStatus;
  final int? oldVersion;
  final int newVersion;
  final String reason;
  final String? evidenceRef;
  final String actorLabel;
  final DateTime createdAtUtc;
  final bool isLocalPending;
}

class AreaEvaluationCellView {
  const AreaEvaluationCellView({
    required this.areaLabel,
    this.totalTargets,
    this.verifiedShelter,
    this.verifiedOther,
    this.unknown,
    this.suppressed = false,
  });

  final String areaLabel;
  final int? totalTargets;
  final int? verifiedShelter;
  final int? verifiedOther;
  final int? unknown;
  final bool suppressed;
}

class OperationEvaluationView {
  const OperationEvaluationView({
    required this.operationId,
    required this.mode,
    this.dataMode = DataMode.fixture,
    required this.operationStatus,
    required this.smallCellSuppressed,
    required this.externalView,
    required this.asOfUtc,
    required this.initialTargetsCount,
    required this.activeTargetsCount,
    required this.verifiedShelter,
    required this.verifiedAssembly,
    required this.verifiedDeparted,
    required this.verifiedElsewhere,
    required this.verifiedCheckedOut,
    required this.verifiedReturned,
    required this.reportedUnverified,
    required this.unknown,
    required this.conflicts,
    required this.unmetNeedsOpen,
    required this.helpRequestsOpen,
    required this.recoveryCasesOpen,
    required this.recoveryCasesResolved,
    required this.recoveryCasesClosed,
    required this.areaBreakdown,
    required this.disclaimer,
    this.snapshotVersion,
    this.notes,
    this.unlistedVisitorsUnmatched,
  });

  final String operationId;
  final AppMode mode;
  final DataMode dataMode;
  final String operationStatus;
  final int? snapshotVersion;
  final bool smallCellSuppressed;
  final bool externalView;
  final String? notes;
  final DateTime asOfUtc;
  final int initialTargetsCount;
  final int activeTargetsCount;
  final int verifiedShelter;
  final int verifiedAssembly;
  final int verifiedDeparted;
  final int verifiedElsewhere;
  final int verifiedCheckedOut;
  final int verifiedReturned;
  final int reportedUnverified;
  final int unknown;
  final int conflicts;

  /// Null when caller is area-scoped (RT coordinator cannot infer village-wide unmatched visitors).
  final int? unlistedVisitorsUnmatched;
  final int unmetNeedsOpen;
  final int helpRequestsOpen;
  final int recoveryCasesOpen;
  final int recoveryCasesResolved;
  final int recoveryCasesClosed;
  final List<AreaEvaluationCellView> areaBreakdown;
  final String disclaimer;
}

class TransitionPhaseCommand {
  const TransitionPhaseCommand({
    this.idempotencyKey = '',
    required this.mode,
    required this.phase,
    required this.authorityRef,
    required this.authoritySource,
    required this.authorityIssuedAtUtc,
    required this.reason,
    this.expectedVersion,
    this.operationId,
  });

  final String idempotencyKey;
  final AppMode mode;
  final int? expectedVersion;
  final DisasterPhase phase;
  final String authorityRef;
  final String authoritySource;
  final DateTime authorityIssuedAtUtc;
  final String? operationId;
  final String reason;
}

class CreateRecoveryCaseCommand {
  const CreateRecoveryCaseCommand({
    this.idempotencyKey = '',
    required this.mode,
    required this.sourceOperationId,
    required this.subjectKind,
    required this.subjectId,
    required this.category,
    this.originalHelpId,
    this.authorityRef,
    this.nextReviewAtUtc,
    this.reason,
  });

  final String idempotencyKey;
  final AppMode mode;
  final String sourceOperationId;
  final String? originalHelpId;
  final String subjectKind;
  final String subjectId;
  final String category;
  final String? authorityRef;
  final DateTime? nextReviewAtUtc;
  final String? reason;
}

class RecoveryCaseActionCommand {
  const RecoveryCaseActionCommand({
    this.idempotencyKey = '',
    required this.caseId,
    required this.mode,
    required this.expectedVersion,
    required this.action,
    required this.reason,
    this.assigneeMembershipId,
    this.evidenceRef,
    this.nextReviewAtUtc,
  });

  final String caseId;
  final String idempotencyKey;
  final AppMode mode;
  final int expectedVersion;
  final RecoveryCaseAction action;
  final String? assigneeMembershipId;
  final String reason;
  final String? evidenceRef;
  final DateTime? nextReviewAtUtc;
}

class CreateOperationEvaluationCommand {
  const CreateOperationEvaluationCommand({
    required this.mode,
    required this.operationId,
    this.notes,
    this.externalSuppressed = false,
  });

  final AppMode mode;
  final String operationId;
  final String? notes;
  final bool externalSuppressed;
}
