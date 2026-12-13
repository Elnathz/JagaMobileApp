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
}

class AckHandoverCommand {
  const AckHandoverCommand({
    required this.idempotencyKey,
    required this.mode,
    required this.handoverId,
  });

  final String idempotencyKey;
  final AppMode mode;
  final String handoverId;
}
