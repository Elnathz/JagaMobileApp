import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

/// WBS 3.15 / UI46: Shift and lost-device handover screen.
///
/// Surfaces outgoing pending sync items and unresolved work without sharing any
/// secrets or passwords, enforces mode isolation (operational vs drill),
/// enforces role hierarchy (e.g., RT/Posko/Relawan cannot grant Desa role),
/// and identifies explicit outgoing/incoming actors and lost-device owners.
class ShiftHandoverScreen extends StatefulWidget {
  const ShiftHandoverScreen({super.key, required this.controller});

  final AppController controller;

  @override
  State<ShiftHandoverScreen> createState() => _ShiftHandoverScreenState();
}

class _ShiftHandoverScreenState extends State<ShiftHandoverScreen> {
  HandoverKind _kind = HandoverKind.shiftChange;
  String? _selectedIncomingRole;
  String? _selectedIncomingActorId;
  String? _selectedLostDeviceOwnerId;
  String? _selectedSiteId;
  final TextEditingController _incomingNameCtrl = TextEditingController();
  final TextEditingController _siteCtrl = TextEditingController(
    text: 'Posko Balai Desa Tanjungreka',
  );
  final TextEditingController _noteCtrl = TextEditingController();
  String? _feedback;
  bool _feedbackIsError = false;

  @override
  void initState() {
    super.initState();
    widget.controller.refreshHandoverRecipients();
  }

  @override
  void dispose() {
    _incomingNameCtrl.dispose();
    _siteCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  String _roleCeilingHint(UserRole role) => switch (role) {
    UserRole.koordinatorDesa =>
      'Sebagai Koordinator Desa, Anda dapat menyerahkan jaga ke koordinator atau petugas aktif lain, serta mencatat pencabutan akses perangkat warga/petugas di komunitas.',
    UserRole.koordinatorRt =>
      'Sebagai Koordinator RT, Anda hanya dapat menyerahkan jaga kepada petugas RT yang sama atau relawan dalam cakupan RT. Akses Koordinator Desa tidak dapat dialihkan dari akun RT.',
    UserRole.petugasPosko || UserRole.relawan =>
      'Sebagai relawan atau petugas posko, Anda hanya dapat menyerahkan jaga kepada sesama relawan/petugas posko dan melaporkan perangkat milik Anda sendiri.',
    _ => '',
  };

  List<String> _allowedIncomingRoles(UserRole currentRole) => switch (currentRole) {
    UserRole.relawan => const <String>['Relawan Pengganti', 'Petugas Posko'],
    UserRole.petugasPosko => const <String>[
      'Petugas Posko',
      'Relawan Pengganti',
      'Koordinator RT',
    ],
    UserRole.koordinatorRt => const <String>[
      'Koordinator RT',
      'Petugas Posko',
      'Relawan Pengganti',
    ],
    UserRole.koordinatorDesa => const <String>[
      'Koordinator Desa',
      'Koordinator RT',
      'Petugas Posko',
      'Relawan Pengganti',
    ],
    _ => const <String>['Petugas Posko'],
  };

  bool _isAllowedCandidateRole(UserRole currentRole, UserRole candidateRole) {
    if (candidateRole == UserRole.warga || candidateRole == UserRole.guest) {
      return false;
    }
    return switch (currentRole) {
      UserRole.relawan =>
        candidateRole == UserRole.relawan ||
            candidateRole == UserRole.petugasPosko,
      UserRole.petugasPosko =>
        candidateRole == UserRole.petugasPosko ||
            candidateRole == UserRole.relawan ||
            candidateRole == UserRole.koordinatorRt,
      UserRole.koordinatorRt => candidateRole != UserRole.koordinatorDesa,
      UserRole.koordinatorDesa => true,
      _ => false,
    };
  }

  String _roleLabel(UserRole role) => switch (role) {
    UserRole.koordinatorDesa => 'Koordinator Desa',
    UserRole.koordinatorRt => 'Koordinator RT',
    UserRole.petugasPosko => 'Petugas Posko',
    UserRole.relawan => 'Relawan Pengganti',
    _ => 'Petugas',
  };

  String _currentActorDisplay(AppController controller) {
    final accId = controller.session.accountId;
    final fromRoster = controller.managedAccounts
        .where((a) => a.accountId == accId)
        .firstOrNull;
    if (fromRoster != null) {
      return '${displayHumanAccountName(fromRoster.username, roleHint: fromRoster.role)} (${fromRoster.areaLabel})';
    }
    return '${controller.roleDisplayName} (Akun aktif saat ini)';
  }

  List<({String id, String label, UserRole role, String roleLabel})>
  _buildRecipientCandidates(AppController controller) {
    final selfId = controller.session.accountId;
    final currentRole = controller.session.role;
    final currentArea = controller.session.areaId;
    final candidates =
        <({String id, String label, UserRole role, String roleLabel})>[];
    final seenIds = <String>{};

    for (final rec in controller.handoverRecipients) {
      if (rec.accountId == selfId) continue;
      if (!_isAllowedCandidateRole(currentRole, rec.role)) continue;
      if (currentRole == UserRole.koordinatorRt &&
          currentArea != null &&
          rec.areaId != null &&
          rec.areaId != currentArea) {
        continue;
      }
      if (seenIds.add(rec.accountId)) {
        candidates.add((
          id: rec.accountId,
          label:
              '${displayHumanAccountName(rec.username, roleHint: rec.role)} · ${rec.areaLabel}',
          role: rec.role,
          roleLabel: _roleLabel(rec.role),
        ));
      }
    }

    for (final acc in controller.managedAccounts) {
      if (acc.disabled || acc.accountId == selfId) continue;
      if (!_isAllowedCandidateRole(currentRole, acc.role)) continue;
      if (currentRole == UserRole.koordinatorRt &&
          currentArea != null &&
          acc.areaId != null &&
          acc.areaId != currentArea) {
        continue;
      }
      if (seenIds.add(acc.accountId)) {
        candidates.add((
          id: acc.accountId,
          label:
              '${displayHumanAccountName(acc.username, roleHint: acc.role)} · ${acc.areaLabel}',
          role: acc.role,
          roleLabel: _roleLabel(acc.role),
        ));
      }
    }

    for (final v in controller.volunteerCandidates) {
      if (v.membershipId == selfId || !seenIds.add(v.membershipId)) continue;
      candidates.add((
        id: v.membershipId,
        label: '${displayHumanAccountName(v.displayLabel)} · ${v.areaLabel}',
        role: UserRole.relawan,
        roleLabel: 'Relawan Pengganti',
      ));
    }

    return candidates;
  }

  String _resolveActorText(
    AppController controller, {
    required String? accountId,
    required String fallback,
  }) {
    if (accountId != null && accountId.isNotEmpty) {
      final rec = controller.handoverRecipients
          .where((r) => r.accountId == accountId)
          .firstOrNull;
      if (rec != null) {
        return displayHumanAccountName(rec.username, roleHint: rec.role);
      }
      final acc = controller.managedAccounts
          .where((a) => a.accountId == accountId)
          .firstOrNull;
      if (acc != null) {
        return displayHumanAccountName(acc.username, roleHint: acc.role);
      }
      final vol = controller.volunteerCandidates
          .where((v) => v.membershipId == accountId)
          .firstOrNull;
      if (vol != null) {
        return displayHumanAccountName(vol.displayLabel);
      }
    }
    return displayHumanAccountName(fallback);
  }

  Future<void> _submitHandover(
    AppController controller,
    String activeRole,
    List<({String id, String label, UserRole role, String roleLabel})>
    candidates,
  ) async {
    final chosenRecipient =
        candidates
            .where((c) => c.id == _selectedIncomingActorId)
            .firstOrNull ??
        candidates.where((c) => c.roleLabel == activeRole).firstOrNull ??
        candidates.firstOrNull;
    final typedName = _incomingNameCtrl.text.trim();
    final incomingLabel = chosenRecipient != null
        ? chosenRecipient.label
        : typedName.isNotEmpty
        ? '$typedName ($activeRole)'
        : activeRole;

    final lostOwnerLabel = _resolveActorText(
      controller,
      accountId: _selectedLostDeviceOwnerId ?? controller.session.accountId,
      fallback: _currentActorDisplay(controller),
    );
    final rawNote = _noteCtrl.text.trim();
    final effectiveNote = _kind == HandoverKind.lostDevice && rawNote.isNotEmpty
        ? 'Perangkat milik $lostOwnerLabel: $rawNote'
        : (rawNote.isEmpty ? null : rawNote);

    final fallbackSiteId =
        _selectedSiteId ??
        (controller.activeOperation == null
            ? controller.publicSites
                  .where((s) => s.kind == SiteKind.shelter)
                  .map((s) => s.id)
                  .firstOrNull
            : null);

    final created = await controller.createHandover(
      kind: _kind,
      incomingRoleLabel: incomingLabel,
      incomingActorId: chosenRecipient?.id,
      incomingActorLabel: chosenRecipient?.label,
      targetActorId: _kind == HandoverKind.lostDevice
          ? (_selectedLostDeviceOwnerId ?? controller.session.accountId)
          : null,
      targetActorLabel: _kind == HandoverKind.lostDevice
          ? lostOwnerLabel
          : null,
      siteOrAreaLabel: _siteCtrl.text,
      note: effectiveNote,
      siteId: fallbackSiteId,
    );
    if (!mounted) return;
    setState(() {
      if (created != null) {
        _feedbackIsError = false;
        _noteCtrl.clear();
        _incomingNameCtrl.clear();
        _feedback = _kind == HandoverKind.lostDevice
            ? 'Laporan perangkat hilang milik $lostOwnerLabel tercatat. Sinkronkan atau estafetkan QR sebelum mencabut akses perangkat.'
            : 'Catatan serah terima tersimpan, menunggu konfirmasi $incomingLabel.';
      } else {
        _feedbackIsError = true;
        _feedback = controller.lastError ?? 'Serah terima gagal diproses.';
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
            'Serah terima dari ${displayHumanAccountName(updated.outgoingActorLabel)} telah dikonfirmasi.';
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
        final allowedRoles = _allowedIncomingRoles(controller.session.role);
        final activeRole =
            (_selectedIncomingRole != null &&
                allowedRoles.contains(_selectedIncomingRole))
            ? _selectedIncomingRole!
            : allowedRoles.first;
        final candidates = _buildRecipientCandidates(controller);
        final shelters = controller.publicSites
            .where((s) => s.kind == SiteKind.shelter)
            .toList(growable: false);
        final outgoingDisplay = _currentActorDisplay(controller);

        final lostDeviceOwners =
            <({String id, String label})>[
              (
                id: controller.session.accountId ?? 'self',
                label: 'Perangkat saya ($outgoingDisplay)',
              ),
              for (final cand in candidates)
                (id: cand.id, label: 'Perangkat milik ${cand.label}'),
            ];
        final activeLostOwnerId =
            lostDeviceOwners.any((o) => o.id == _selectedLostDeviceOwnerId)
            ? _selectedLostDeviceOwnerId!
            : lostDeviceOwners.first.id;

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
                      'Sinkronkan atau estafetkan lewat QR sebelum mencabut akses perangkat. Batas serah terima mengikuti wewenang peran sehingga hanya Koordinator Desa yang dapat menunjuk pengganti Koordinator Desa.',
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
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: c.surfaceSecondary,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: c.borderHairline),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Petugas yang diganti (Pengirim)',
                              style: tt.labelMedium,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              outgoingDisplay,
                              key: const ValueKey('handover-outgoing-actor'),
                              style: tt.bodyMedium,
                            ),
                          ],
                        ),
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
                      DropdownButtonFormField<String>(
                        key: const ValueKey('handover-incoming-role'),
                        initialValue: activeRole,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Peran penerima jaga (sesuai wewenang)',
                        ),
                        items: [
                          for (final role in allowedRoles)
                            DropdownMenuItem(value: role, child: Text(role)),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _selectedIncomingRole = v);
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      if (candidates.isNotEmpty)
                        DropdownButtonFormField<String>(
                          key: const ValueKey('handover-incoming-actor'),
                          initialValue:
                              candidates.any(
                                (cand) => cand.id == _selectedIncomingActorId,
                              )
                              ? _selectedIncomingActorId
                              : (candidates
                                        .where(
                                          (cand) =>
                                              cand.roleLabel == activeRole,
                                        )
                                        .map((cand) => cand.id)
                                        .firstOrNull ??
                                    candidates.first.id),
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Nama petugas pengganti (spesifik)',
                            hintText: 'Pilih petugas pengganti di wilayah',
                          ),
                          items: [
                            for (final cand in candidates)
                              DropdownMenuItem(
                                value: cand.id,
                                child: Text(cand.label),
                              ),
                          ],
                          onChanged: (v) {
                            final picked = candidates
                                .where((cand) => cand.id == v)
                                .firstOrNull;
                            setState(() {
                              _selectedIncomingActorId = v;
                              if (picked != null &&
                                  allowedRoles.contains(picked.roleLabel)) {
                                _selectedIncomingRole = picked.roleLabel;
                              }
                            });
                          },
                        )
                      else
                        TextField(
                          key: const ValueKey('handover-incoming-name-field'),
                          controller: _incomingNameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Nama petugas pengganti (spesifik)',
                            hintText: 'Misalnya: Raka (Petugas Posko Siang)',
                          ),
                        ),
                      if (_kind == HandoverKind.lostDevice) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: const ValueKey('handover-lost-device-owner'),
                          initialValue: activeLostOwnerId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText:
                                'Pemilik perangkat hilang / dicabut aksesnya',
                          ),
                          items: [
                            for (final o in lostDeviceOwners)
                              DropdownMenuItem(
                                value: o.id,
                                child: Text(o.label),
                              ),
                          ],
                          onChanged: (v) {
                            if (v != null) {
                              setState(() => _selectedLostDeviceOwnerId = v);
                            }
                          },
                        ),
                      ],
                      if (shelters.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          initialValue: _selectedSiteId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Pilih posko terdaftar (opsional)',
                          ),
                          items: [
                            for (final s in shelters)
                              DropdownMenuItem(
                                value: s.id,
                                child: Text(displaySiteName(s.name)),
                              ),
                          ],
                          onChanged: (v) {
                            final site = shelters
                                .where((s) => s.id == v)
                                .firstOrNull;
                            setState(() {
                              _selectedSiteId = v;
                              if (site != null) {
                                _siteCtrl.text = displaySiteName(site.name);
                              }
                            });
                          },
                        ),
                      ],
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
                              ? 'Alasan perangkat hilang & langkah cabut akses'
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
                          onPressed: controller.isBusy
                              ? null
                              : () => _submitHandover(
                                  controller,
                                  activeRole,
                                  candidates,
                                ),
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
                          '${item.kind.label} · ${displaySiteName(item.siteOrAreaLabel)}',
                          style: tt.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Diganti: ${_resolveActorText(controller, accountId: item.outgoingAccountId, fallback: item.outgoingActorLabel)}',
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
                                'Perlu pencabutan akses perangkat dan verifikasi ulang sesi pemilik perangkat',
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
                            'Diterima oleh ${displayHumanAccountName(item.acknowledgedByLabel ?? "Petugas")} pada ${formatUtcTimestamp(item.acknowledgedAtUtc!)}',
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
