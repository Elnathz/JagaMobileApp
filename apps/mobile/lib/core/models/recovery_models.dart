import '../errors/app_failure.dart';
import 'session_models.dart';

enum RecoveryCaseStatus {
  open('OPEN'),
  inProgress('IN_PROGRESS'),
  waitingVerification('WAITING_VERIFICATION'),
  resolved('RESOLVED'),
  closed('CLOSED');

  const RecoveryCaseStatus(this.wireName);
  final String wireName;

  static RecoveryCaseStatus fromWire(String raw) {
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    throw AppFailure.malformedPayload();
  }
}

enum RecoveryCaseAction {
  assign('ASSIGN'),
  start('START'),
  submitVerification('SUBMIT_VERIFICATION'),
  resolve('RESOLVE'),
  close('CLOSE'),
  reopen('REOPEN');

  const RecoveryCaseAction(this.wireName);
  final String wireName;
}

enum DisasterLifecyclePhase {
  preparedness('PREPAREDNESS'),
  response('RESPONSE'),
  recovery('RECOVERY');

  const DisasterLifecyclePhase(this.wireName);
  final String wireName;

  static DisasterLifecyclePhase fromWire(String raw) {
    for (final value in values) {
      if (value.wireName == raw) return value;
    }
    throw AppFailure.malformedPayload();
  }
}

class RecoveryCaseView {
  const RecoveryCaseView({
    required this.caseId,
    required this.mode,
    required this.sourceOperationId,
    this.originalHelpId,
    required this.subjectKind,
    required this.subjectRef,
    required this.category,
    required this.status,
    this.assigneeRef,
    this.nextReviewAtUtc,
    required this.version,
    required this.createdAtUtc,
    required this.updatedAtUtc,
    this.hasPendingLocalAction = false,
  });

  final String caseId;
  final AppMode mode;
  final String sourceOperationId;
  final String? originalHelpId;
  final String subjectKind;
  final String subjectRef;
  final String category;
  final RecoveryCaseStatus status;
  final String? assigneeRef;
  final DateTime? nextReviewAtUtc;
  final int version;
  final DateTime createdAtUtc;
  final DateTime updatedAtUtc;
  final bool hasPendingLocalAction;
}

class RecoveryCaseHistoryView {
  const RecoveryCaseHistoryView({
    required this.id,
    required this.caseId,
    required this.action,
    this.oldStatus,
    required this.newStatus,
    this.oldVersion,
    required this.newVersion,
    required this.reason,
    this.evidenceRef,
    required this.actorId,
    required this.createdAtUtc,
  });

  final String id;
  final String caseId;
  final String action;
  final String? oldStatus;
  final String newStatus;
  final int? oldVersion;
  final int newVersion;
  final String reason;
  final String? evidenceRef;
  final String actorId;
  final DateTime createdAtUtc;
}

class LifecyclePhaseView {
  const LifecyclePhaseView({
    required this.communityId,
    required this.mode,
    required this.phase,
    this.authorityRef,
    this.authoritySource,
    this.authorityIssuedAtUtc,
    this.operationId,
    required this.version,
    this.updatedAtUtc,
    required this.manualAuthorityOnly,
  });

  final String communityId;
  final AppMode mode;
  final DisasterLifecyclePhase phase;
  final String? authorityRef;
  final String? authoritySource;
  final DateTime? authorityIssuedAtUtc;
  final String? operationId;
  final int version;
  final DateTime? updatedAtUtc;
  final bool manualAuthorityOnly;
}

class AreaEvaluationCellView {
  const AreaEvaluationCellView({
    required this.areaLabel,
    this.totalTargets,
    this.verifiedShelter,
    this.verifiedOther,
    this.unknown,
    required this.suppressed,
  });

  final String areaLabel;
  final int? totalTargets;
  final int? verifiedShelter;
  final int? verifiedOther;
  final int? unknown;
  final bool suppressed;
}

class EvaluationMetricsView {
  const EvaluationMetricsView({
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
    this.unlistedVisitorsUnmatched,
    required this.unmetNeedsOpen,
    required this.helpRequestsOpen,
    required this.recoveryCasesOpen,
    required this.recoveryCasesResolved,
    required this.recoveryCasesClosed,
    required this.areaBreakdown,
  });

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
  final int? unlistedVisitorsUnmatched;
  final int unmetNeedsOpen;
  final int helpRequestsOpen;
  final int recoveryCasesOpen;
  final int recoveryCasesResolved;
  final int recoveryCasesClosed;
  final List<AreaEvaluationCellView> areaBreakdown;
}

class OperationEvaluationView {
  const OperationEvaluationView({
    required this.operationId,
    required this.mode,
    required this.operationStatus,
    this.snapshotVersion,
    required this.smallCellSuppressed,
    required this.externalView,
    this.notes,
    required this.asOfUtc,
    required this.metrics,
    required this.disclaimer,
  });

  final String operationId;
  final AppMode mode;
  final String operationStatus;
  final int? snapshotVersion;
  final bool smallCellSuppressed;
  final bool externalView;
  final String? notes;
  final DateTime asOfUtc;
  final EvaluationMetricsView metrics;
  final String disclaimer;
}

class CreateRecoveryCaseCommand {
  const CreateRecoveryCaseCommand({
    required this.mode,
    required this.sourceOperationId,
    this.originalHelpId,
    required this.subjectKind,
    required this.subjectId,
    required this.category,
    this.authorityRef,
    this.nextReviewAtUtc,
    this.reason,
  });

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
    required this.mode,
    required this.caseId,
    required this.expectedVersion,
    required this.action,
    this.assigneeMembershipId,
    required this.reason,
    this.evidenceRef,
    this.nextReviewAtUtc,
  });

  final AppMode mode;
  final String caseId;
  final int expectedVersion;
  final RecoveryCaseAction action;
  final String? assigneeMembershipId;
  final String reason;
  final String? evidenceRef;
  final DateTime? nextReviewAtUtc;
}

class TransitionLifecyclePhaseCommand {
  const TransitionLifecyclePhaseCommand({
    required this.mode,
    this.expectedVersion,
    required this.phase,
    required this.authorityRef,
    required this.authoritySource,
    required this.authorityIssuedAtUtc,
    this.operationId,
    required this.reason,
  });

  final AppMode mode;
  final int? expectedVersion;
  final DisasterLifecyclePhase phase;
  final String authorityRef;
  final String authoritySource;
  final DateTime authorityIssuedAtUtc;
  final String? operationId;
  final String reason;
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
