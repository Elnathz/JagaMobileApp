import 'session_models.dart';

class ReviewEvidenceView {
  const ReviewEvidenceView({
    required this.reviewId,
    required this.evidenceKind,
    required this.evidenceId,
    required this.selected,
  });

  final String reviewId;
  final String evidenceKind;
  final String evidenceId;
  final bool selected;
}

class ReviewCaseView {
  const ReviewCaseView({
    required this.id,
    required this.communityId,
    required this.mode,
    required this.kind,
    required this.subjectKind,
    required this.subjectId,
    required this.status,
    required this.version,
    required this.createdAtUtc,
    this.expectedVersion,
    this.assignedReviewerId,
    this.disposition,
    this.dispositionReason,
    this.correctionEventId,
    this.resolvedAtUtc,
    this.evidence = const <ReviewEvidenceView>[],
  });

  final String id;
  final String communityId;
  final AppMode mode;
  final String kind;
  final String subjectKind;
  final String subjectId;
  final int? expectedVersion;
  final String status;
  final String? assignedReviewerId;
  final String? disposition;
  final String? dispositionReason;
  final String? correctionEventId;
  final int version;
  final DateTime createdAtUtc;
  final DateTime? resolvedAtUtc;
  final List<ReviewEvidenceView> evidence;

  bool get isResolved => status == 'RESOLVED';
}

class ResolveReviewCommand {
  const ResolveReviewCommand({
    required this.reviewId,
    required this.disposition,
    required this.reason,
    this.mode = AppMode.operational,
    this.selectedEvidenceIds = const <String>[],
    this.operationId,
    this.version,
  });

  final String reviewId;
  final AppMode mode;
  final String disposition;
  final String reason;
  final List<String> selectedEvidenceIds;
  final String? operationId;
  final int? version;
}

class VisitorView {
  const VisitorView({
    required this.id,
    required this.communityId,
    required this.siteId,
    required this.minimalLabel,
    required this.observationCode,
    required this.observerId,
    required this.observedAtUtc,
    required this.status,
    this.operationId,
    this.journalId,
    this.eventId,
  });

  final String id;
  final String communityId;
  final String? operationId;
  final String? journalId;
  final String siteId;
  final String minimalLabel;
  final String observationCode;
  final String observerId;
  final String? eventId;
  final DateTime observedAtUtc;
  final String status;

  bool get isMatchedOrResolved => status == 'MATCHED' || status == 'NO_MATCH';
}

enum VisitorMatchDecision {
  match('MATCH'),
  noMatch('NO_MATCH');

  const VisitorMatchDecision(this.wireName);
  final String wireName;
}

class MatchVisitorCommand {
  const MatchVisitorCommand({
    required this.visitorId,
    required this.decision,
    required this.reason,
    this.mode = AppMode.operational,
    this.residentId,
    this.amendIntoOperation = false,
    this.expectedOperationVersion,
  });

  final String visitorId;
  final AppMode mode;
  final VisitorMatchDecision decision;
  final String? residentId;
  final String reason;
  final bool amendIntoOperation;
  final int? expectedOperationVersion;
}

class VisitorMatchResult {
  const VisitorMatchResult({
    required this.id,
    required this.visitorId,
    required this.status,
    required this.decision,
    required this.reason,
    required this.decidedAtUtc,
    this.residentId,
    this.targetAmendmentId,
  });

  final String id;
  final String visitorId;
  final String status;
  final VisitorMatchDecision decision;
  final String? residentId;
  final String? targetAmendmentId;
  final String reason;
  final DateTime decidedAtUtc;
}

class FollowupCaseView {
  const FollowupCaseView({
    required this.id,
    required this.communityId,
    required this.mode,
    required this.contextId,
    required this.subjectKind,
    required this.subjectId,
    required this.reasonKind,
    required this.status,
    required this.version,
    required this.createdAtUtc,
    this.picMembershipId,
    this.dueAtUtc,
    this.taskId,
    this.closeReason,
  });

  final String id;
  final String communityId;
  final AppMode mode;
  final String contextId;
  final String subjectKind;
  final String subjectId;
  final String reasonKind;
  final String status;
  final String? picMembershipId;
  final DateTime? dueAtUtc;
  final String? taskId;
  final String? closeReason;
  final int version;
  final DateTime createdAtUtc;
}

class JournalMappingView {
  const JournalMappingView({
    required this.id,
    required this.operationId,
    required this.approvedBy,
    required this.reason,
    required this.approvedAtUtc,
  });

  final String id;
  final String operationId;
  final String approvedBy;
  final String reason;
  final DateTime approvedAtUtc;
}

class ContingencyJournalView {
  const ContingencyJournalView({
    required this.id,
    required this.communityId,
    required this.mode,
    required this.authorityRef,
    required this.authoritySource,
    required this.authorityObservedAtUtc,
    required this.actorId,
    required this.status,
    required this.createdAtUtc,
    this.mapping,
  });

  final String id;
  final String communityId;
  final AppMode mode;
  final String authorityRef;
  final String authoritySource;
  final DateTime authorityObservedAtUtc;
  final String actorId;
  final String status;
  final DateTime createdAtUtc;
  final JournalMappingView? mapping;
}

class MapContingencyCommand {
  const MapContingencyCommand({
    required this.journalId,
    required this.operationId,
    required this.reason,
    this.mode = AppMode.operational,
  });

  final String journalId;
  final AppMode mode;
  final String operationId;
  final String reason;
}
