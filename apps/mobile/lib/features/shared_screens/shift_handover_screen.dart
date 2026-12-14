import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

/// WBS 3.15 / UI46: Shift and lost-device handover screen.
///
/// Surfaces outgoing pending sync items and unresolved work without sharing any
/// secrets or passwords, enforces mode isolation (operational vs drill), and
/// gates incoming acknowledgement by authorized coordinator/posko roles.
class ShiftHandoverScreen extends StatefulWidget {
  const ShiftHandoverScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<ShiftHandoverScreen> createState() => _ShiftHandoverScreenState();
}

class _ShiftHandoverScreenState extends State<ShiftHandoverScreen> {
  HandoverKind _kind = HandoverKind.shiftChange;
  String? _selectedRecipientAccountId;
  String? _selectedTargetAccountId;
  String? _fallbackRoleLabel;
  final TextEditingController _siteCtrl = TextEditingController(
    text: 'Posko Balai Desa',
  );
  final TextEditingController _noteCtrl = TextEditingController();
  String? _feedback;
  bool _feedbackIsError = false;

  @override
  void dispose() {
    _siteCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  List<String> _fallbackRoleOptionsFor(UserRole role) => switch (role) {
    UserRole.koordinatorDesa => const <String>[
      'Koordinator Desa',
      'Koordinator RT',
      'Petugas Posko',
      'Relawan Lapangan',
    ],
    UserRole.koordinatorRt => const <String>[
      'Koordinator RT',
      'Petugas Posko',
      'Relawan Lapangan',
    ],
    UserRole.petugasPosko ||
    UserRole.relawan => const <String>['Petugas Posko', 'Relawan Lapangan'],
    _ => const <String>['Petugas Posko'],
  };

  String _roleCeilingHint(UserRole role) => switch (role) {
    UserRole.koordinatorDesa =>
      'Sebagai Koordinator Desa, Anda dapat menyerahkan jaga ke koordinator atau petugas aktif lain, serta mencatat pencabutan akses perangkat warga/petugas di komunitas.',
    UserRole.koordinatorRt =>
      'Sebagai Koordinator RT, Anda hanya dapat menyerahkan jaga kepada petugas RT yang sama atau relawan dalam cakupan RT. Akses Koordinator Desa tidak dapat dialihkan dari akun RT.',
    UserRole.petugasPosko || UserRole.relawan =>
      'Sebagai relawan atau petugas posko, Anda hanya dapat menyerahkan jaga kepada sesama relawan/petugas posko dan melaporkan perangkat milik Anda sendiri.',
    _ => '',
  };

  Future<void> _submitHandover() async {
    final controller = widget.controller;
    final recipients = controller.allowedHandoverRecipients;
    final selectedRecipient =
        recipients
            .where((r) => r.accountId == _selectedRecipientAccountId)
            .firstOrNull ??
        (recipients.isNotEmpty ? recipients.first : null);

    final fallbackOptions = _fallbackRoleOptionsFor(controller.session.role);
    final roleLabel = selectedRecipient != null
        ? controller.roleLabelFor(selectedRecipient.role)
        : (_fallbackRoleLabel != null &&
                  fallbackOptions.contains(_fallbackRoleLabel)
              ? _fallbackRoleLabel!
              : fallbackOptions.first);

    final revocableTargets = controller.revocableAccessTargets;
    final selectedTarget =
        revocableTargets
            .where((t) => t.accountId == _selectedTargetAccountId)
            .firstOrNull ??
        (revocableTargets.isNotEmpty ? revocableTargets.first : null);

    final targetActorLabel =
        _kind == HandoverKind.lostDevice && selectedTarget != null
        ? '${controller.accountDisplayLabel(selectedTarget)} (${controller.roleLabelFor(selectedTarget.role)})'
        : null;

    final created = await controller.createHandover(
      kind: _kind,
      incomingRoleLabel: roleLabel,
      incomingActorId: selectedRecipient?.accountId,
      incomingActorLabel: selectedRecipient != null
          ? '${controller.accountDisplayLabel(selectedRecipient)} (${controller.roleLabelFor(selectedRecipient.role)})'
          : null,
      targetActorId: _kind == HandoverKind.lostDevice
          ? selectedTarget?.accountId
          : null,
      targetActorLabel: targetActorLabel,
      siteOrAreaLabel: _siteCtrl.text,
      note: _noteCtrl.text,
    );
    if (!mounted) return;
    setState(() {
      if (created != null) {
        _feedbackIsError = false;
        _noteCtrl.clear();
        _feedback = _kind == HandoverKind.lostDevice
            ? 'Laporan perangkat hilang untuk ${targetActorLabel ?? "perangkat terkait"} tercatat. Sinkronkan atau estafetkan QR sebelum mencabut akses perangkat.'
            : 'Catatan serah terima ke ${created.incomingActorLabel ?? created.incomingRoleLabel} tersimpan, menunggu konfirmasi penerima jaga.';
      } else {
        _feedbackIsError = true;
        _feedback =
            widget.controller.lastError ?? 'Serah terima gagal diproses.';
      }
    });
  }

  Future<void> _ackHandover(HandoverRecordView item) async {
    final updated = await widget.controller.acknowledgeHandover(item);
    if (!mounted) return;
    setState(() {
      if (updated != null) {
        _feedbackIsError = false;
        _feedback =
            'Serah terima dari ${updated.outgoingActorLabel} telah dikonfirmasi.';
      } else {
        _feedbackIsError = true;
        _feedback =
            widget.controller.lastError ??
            'Konfirmasi serah terima gagal diproses.';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final controller = widget.controller;
        final handovers = controller.scopedHandovers;
        final unresolvedCount = controller.unresolvedHandoverWorkCount;

        return Scaffold(
          appBar: AppBar(title: const Text('Serah Terima Jaga & Perangkat')),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (controller.isFixtureMode) ...[
                const JagaSimulationBanner(compact: true),
                const SizedBox(height: 10),
              ],
              if (controller.isDrillMode) ...[
                const JagaDrillBanner(key: ValueKey('handover-drill-banner')),
                const SizedBox(height: 10),
              ],
              if (controller.isPrivateScopeLocked) ...[
                JagaPrivateScopeLockedBanner(
                  leaseStatus: controller.session.leaseStatus,
                  onReverify: () => controller.refreshBootstrap(),
                ),
                const SizedBox(height: 10),
              ],
              if (!controller.supportsHandovers) ...[
                Container(
                  key: const ValueKey('handover-unsupported-banner'),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.warningTint,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: c.warningText.withValues(alpha: 0.4),
                    ),
                  ),
                  child: JagaStatusDot(
                    label:
                        'Serah terima belum bisa dibuka. Coba lagi saat terhubung.',
                    color: c.warningText,
                  ),
                ),
                const SizedBox(height: 14),
              ],
              JagaSectionCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ringkasan Sebelum Berganti Jaga',
                      style: tt.titleLarge,
                    ),
                    const SizedBox(height: 8),
                    JagaStatusDot(
                      key: const ValueKey('handover-pending-count'),
                      label:
                          'Catatan lokal menunggu terkirim: ${controller.pendingCount}',
                      color: controller.pendingCount > 0
                          ? c.warningText
                          : c.successText,
                    ),
                    const SizedBox(height: 6),
                    JagaStatusDot(
                      key: const ValueKey('handover-unresolved-count'),
                      label:
                          'Permintaan dan tugas belum selesai: $unresolvedCount',
                      color: unresolvedCount > 0
                          ? c.warningText
                          : c.successText,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Sinkronkan atau estafetkan lewat QR sebelum mencabut akses perangkat. Pemulihan catatan yang belum tersinkron dari perangkat hilang tidak dijamin.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Jangan pernah membagikan kata sandi akun atau kunci perangkat kepada petugas pengganti.',
                      style: tt.bodySmall?.copyWith(color: c.dangerText),
                    ),
                  ],
                ),
              ),
              if (controller.supportsHandovers &&
                  controller.canManageHandover) ...[
                const SizedBox(height: 16),
                JagaSectionCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Buat Catatan Serah Terima', style: tt.titleMedium),
                      const SizedBox(height: 6),
                      Text(
                        _roleCeilingHint(controller.session.role),
                        key: const ValueKey('handover-role-ceiling-hint'),
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final item in HandoverKind.values)
                            ChoiceChip(
                              key: ValueKey('handover-kind-${item.name}'),
                              label: Text(item.label),
                              selected: _kind == item,
                              onSelected: (_) => setState(() => _kind = item),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: _kind == HandoverKind.lostDevice
                              ? c.dangerTint
                              : c.neutralTint,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _kind == HandoverKind.lostDevice
                              ? 'Fungsi perangkat hilang atau cabut akses: mencatat orang dan perangkat yang aksesnya perlu dicabut agar sesi lama diblokir dan tugas yang belum selesai diteruskan ke pengganti.'
                              : 'Fungsi pergantian jaga: memindahkan tanggung jawab pemantauan dari petugas yang selesai shift ke petugas pengganti tanpa membagikan kata sandi.',
                          style: tt.bodySmall?.copyWith(
                            color: _kind == HandoverKind.lostDevice
                                ? c.dangerText
                                : c.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Builder(
                        builder: (context) {
                          final outgoingText =
                              controller.accountNameForId(
                                controller.session.accountId,
                              ) ??
                              controller.roleDisplayName;
                          final recipients =
                              controller.allowedHandoverRecipients;
                          final effectiveRecipientId =
                              recipients.any(
                                (r) =>
                                    r.accountId == _selectedRecipientAccountId,
                              )
                              ? _selectedRecipientAccountId
                              : (recipients.isNotEmpty
                                    ? recipients.first.accountId
                                    : null);
                          final fallbackOptions = _fallbackRoleOptionsFor(
                            controller.session.role,
                          );
                          final effectiveFallbackRole =
                              fallbackOptions.contains(_fallbackRoleLabel)
                              ? _fallbackRoleLabel!
                              : fallbackOptions.first;
                          final revocableTargets =
                              controller.revocableAccessTargets;
                          final effectiveTargetId =
                              revocableTargets.any(
                                (t) => t.accountId == _selectedTargetAccountId,
                              )
                              ? _selectedTargetAccountId
                              : (revocableTargets.isNotEmpty
                                    ? revocableTargets.first.accountId
                                    : null);

                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: c.surfaceSecondary,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: c.borderControl),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Petugas yang diganti (keluar)',
                                      style: tt.labelSmall?.copyWith(
                                        color: c.textSecondary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      outgoingText,
                                      key: const ValueKey(
                                        'handover-outgoing-actor',
                                      ),
                                      style: tt.titleSmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              if (recipients.isNotEmpty)
                                DropdownButtonFormField<String>(
                                  key: const ValueKey(
                                    'handover-incoming-actor',
                                  ),
                                  initialValue: effectiveRecipientId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Petugas pengganti (penerima)',
                                  ),
                                  items: [
                                    for (final acc in recipients)
                                      DropdownMenuItem(
                                        value: acc.accountId,
                                        child: Text(
                                          '${controller.accountDisplayLabel(acc)} · ${controller.roleLabelFor(acc.role)}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(
                                        () => _selectedRecipientAccountId = v,
                                      );
                                    }
                                  },
                                )
                              else
                                DropdownButtonFormField<String>(
                                  key: const ValueKey('handover-incoming-role'),
                                  initialValue: effectiveFallbackRole,
                                  decoration: const InputDecoration(
                                    labelText: 'Peran penerima jaga',
                                  ),
                                  items: [
                                    for (final role in fallbackOptions)
                                      DropdownMenuItem(
                                        value: role,
                                        child: Text(role),
                                      ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(() => _fallbackRoleLabel = v);
                                    }
                                  },
                                ),
                              if (_kind == HandoverKind.lostDevice &&
                                  revocableTargets.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                DropdownButtonFormField<String>(
                                  key: const ValueKey(
                                    'handover-revoke-target-actor',
                                  ),
                                  initialValue: effectiveTargetId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText:
                                        'Pemilik perangkat yang hilang / dicabut aksesnya',
                                  ),
                                  items: [
                                    for (final acc in revocableTargets)
                                      DropdownMenuItem(
                                        value: acc.accountId,
                                        child: Text(
                                          '${controller.accountDisplayLabel(acc)} · ${controller.roleLabelFor(acc.role)}'
                                          '${acc.accountId == controller.session.accountId ? " (Anda)" : ""}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                  onChanged: (v) {
                                    if (v != null) {
                                      setState(
                                        () => _selectedTargetAccountId = v,
                                      );
                                    }
                                  },
                                ),
                              ],
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('handover-site-field'),
                        controller: _siteCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Lokasi posko atau wilayah',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('handover-note-field'),
                        controller: _noteCtrl,
                        maxLines: 3,
                        decoration: InputDecoration(
                          labelText: _kind == HandoverKind.lostDevice
                              ? 'Catatan perangkat hilang & langkah cabut akses'
                              : 'Catatan serah terima tugas dan warga',
                          hintText:
                              'Misalnya: 2 permintaan belum selesai, lanjutkan cek posko timur.',
                        ),
                      ),
                      if (_feedback != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          key: const ValueKey('handover-feedback-banner'),
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _feedbackIsError
                                ? c.dangerTint
                                : c.successTint,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color:
                                  (_feedbackIsError
                                          ? c.dangerText
                                          : c.successText)
                                      .withValues(alpha: 0.4),
                            ),
                          ),
                          child: Text(
                            _feedback!,
                            style: tt.bodySmall?.copyWith(
                              color: _feedbackIsError
                                  ? c.dangerText
                                  : c.successText,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          key: const ValueKey('handover-submit-button'),
                          onPressed: controller.isBusy ? null : _submitHandover,
                          icon: Icon(
                            _kind == HandoverKind.lostDevice
                                ? Icons.phonelink_erase_outlined
                                : Icons.swap_horiz,
                            size: 18,
                          ),
                          label: Text(
                            controller.isBusy
                                ? 'Menyimpan...'
                                : _kind == HandoverKind.lostDevice
                                ? 'Catat perangkat hilang & cabut akses'
                                : 'Kirim catatan serah terima',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Text(
                controller.isDrillMode
                    ? 'Daftar Serah Terima (Mode Latihan)'
                    : 'Daftar Serah Terima Shift',
                style: tt.titleMedium,
              ),
              const SizedBox(height: 10),
              if (handovers.isEmpty)
                JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    controller.isDrillMode
                        ? 'Belum ada catatan serah terima pada mode latihan ini.'
                        : 'Belum ada catatan serah terima pada cakupan ini.',
                    style: tt.bodyMedium,
                  ),
                )
              else
                for (final item in handovers) ...[
                  JagaSectionCard(
                    key: ValueKey('handover-card-${item.id}'),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: JagaStatusDot(
                                label: item.status.label,
                                color:
                                    item.status == HandoverStatus.acknowledged
                                    ? c.successText
                                    : c.warningText,
                              ),
                            ),
                            Text(
                              formatUtcTimestamp(item.createdAtUtc),
                              style: tt.bodySmall,
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${item.kind.label} · ${item.siteOrAreaLabel}',
                          style: tt.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Diganti: ${controller.accountNameForId(item.outgoingAccountId) ?? item.outgoingActorLabel}',
                          style: tt.bodyMedium,
                        ),
                        Text(
                          'Pengganti: ${item.incomingActorLabel ?? controller.accountNameForId(item.incomingActorId) ?? item.incomingRoleLabel}',
                          style: tt.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (item.targetActorLabel != null) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Perangkat / akses dicabut: ${item.targetActorLabel}',
                            style: tt.bodySmall?.copyWith(color: c.dangerText),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          'Pending perangkat ${item.outgoingPendingCount} · Belum selesai ${item.unresolvedCaseCount}',
                          style: tt.bodySmall,
                        ),
                        if (item.requiresDeviceRevoke) ...[
                          const SizedBox(height: 6),
                          JagaStatusDot(
                            label:
                                'Perlu pencabutan akses perangkat dan verifikasi ulang sesi',
                            color: c.dangerText,
                          ),
                        ],
                        if (item.note != null && item.note!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(item.note!, style: tt.bodyMedium),
                        ],
                        if (item.acknowledgedAtUtc != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Diterima oleh ${item.acknowledgedByLabel ?? "Petugas"} pada ${formatUtcTimestamp(item.acknowledgedAtUtc!)}',
                            style: tt.bodySmall?.copyWith(color: c.successText),
                          ),
                        ],
                        if (controller.supportsHandovers &&
                            controller.canAcknowledgeHandover &&
                            item.status == HandoverStatus.waitingAck) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: OutlinedButton(
                              key: ValueKey('handover-ack-${item.id}'),
                              onPressed: controller.isBusy
                                  ? null
                                  : () => _ackHandover(item),
                              child: const Text('Terima serah terima'),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        );
      },
    );
  }
}
