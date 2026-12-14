import 'session_models.dart';

enum HandoverKind {
  shiftChange('Pergantian jaga'),
  lostDevice('Perangkat hilang atau cabut akses');

  const HandoverKind(this.label);
  final String label;
}

enum HandoverStatus {
  waitingAck('Menunggu serah terima'),
  acknowledged('Sudah diterima');

  const HandoverStatus(this.label);
  final String label;
}

enum LocalNotificationPermission {
  notRequested('Belum diminta'),
  granted('Diizinkan'),
  denied('Ditolak');

  const LocalNotificationPermission(this.label);
  final String label;
}

class HandoverRecipientView {
  const HandoverRecipientView({
    required this.accountId,
    required this.username,
    required this.role,
    this.areaId,
    required this.areaLabel,
  });

  final String accountId;
  final String username;
  final UserRole role;
  final String? areaId;
  final String areaLabel;
}

class HandoverManifestItem {
  const HandoverManifestItem({required this.kind, required this.id, this.note});

  final String kind;
  final String id;
  final String? note;
}

class HandoverRecordView {
  const HandoverRecordView({
    required this.id,
    required this.mode,
    required this.kind,
    required this.outgoingAccountId,
    required this.outgoingActorLabel,
    required this.incomingRoleLabel,
    required this.siteOrAreaLabel,
    required this.outgoingPendingCount,
    required this.unresolvedCaseCount,
    required this.requiresDeviceRevoke,
    required this.createdAtUtc,
    required this.status,
    this.note,
    this.acknowledgedAtUtc,
    this.acknowledgedByLabel,
    this.operationId,
    this.siteId,
    this.incomingActorId,
    this.incomingActorLabel,
    this.targetActorLabel,
    this.targetDeviceLabel,
    this.manifestItems = const <HandoverManifestItem>[],
    this.unresolvedCaseIds = const <String>[],
  });

  final String id;
  final AppMode mode;
  final HandoverKind kind;
  final String outgoingAccountId;
  final String outgoingActorLabel;
  final String incomingRoleLabel;
  final String siteOrAreaLabel;
  final int outgoingPendingCount;
  final int unresolvedCaseCount;
  final bool requiresDeviceRevoke;
  final DateTime createdAtUtc;
  final HandoverStatus status;
  final String? note;
  final DateTime? acknowledgedAtUtc;
  final String? acknowledgedByLabel;
  final String? operationId;
  final String? siteId;
  final String? incomingActorId;
  final String? incomingActorLabel;
  final String? targetActorLabel;
  final String? targetDeviceLabel;
  final List<HandoverManifestItem> manifestItems;
  final List<String> unresolvedCaseIds;
}

class CreateHandoverCommand {
  const CreateHandoverCommand({
    required this.idempotencyKey,
    required this.mode,
    required this.kind,
    required this.incomingRoleLabel,
    required this.siteOrAreaLabel,
    required this.outgoingPendingCount,
    required this.unresolvedCaseCount,
    required this.requiresDeviceRevoke,
    this.note,
    this.operationId,
    this.siteId,
    this.incomingActorId,
    this.incomingActorLabel,
    this.targetActorId,
    this.targetActorLabel,
    this.targetDeviceId,
    this.targetDeviceLabel,
    this.pendingManifestItems = const <HandoverManifestItem>[],
    this.unresolvedCaseIds = const <String>[],
  });

  final String idempotencyKey;
  final AppMode mode;
  final HandoverKind kind;
  final String incomingRoleLabel;
  final String siteOrAreaLabel;
  final int outgoingPendingCount;
  final int unresolvedCaseCount;
  final bool requiresDeviceRevoke;
  final String? note;
  final String? operationId;
  final String? siteId;
  final String? incomingActorId;
  final String? incomingActorLabel;
  final String? targetActorId;
  final String? targetActorLabel;
  final String? targetDeviceId;
  final String? targetDeviceLabel;
  final List<HandoverManifestItem> pendingManifestItems;
  final List<String> unresolvedCaseIds;
}

class AckHandoverCommand {
  const AckHandoverCommand({
    required this.idempotencyKey,
    required this.mode,
    required this.handoverId,
    this.status,
    this.reason,
  });

  final String idempotencyKey;
  final AppMode mode;
  final String handoverId;
  final String? status;
  final String? reason;
}
