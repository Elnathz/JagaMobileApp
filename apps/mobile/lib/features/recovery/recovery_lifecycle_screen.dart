import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';

String _recoveryCategoryLabel(String category) => switch (category) {
  'information_access' => 'Akses informasi resmi',
  'mobility' => 'Bantuan mobilitas dan kendaraan',
  'medical_support' || 'medical' => 'Kebutuhan kesehatan dasar',
  'shelter_supply' || 'basic_needs' => 'Perlengkapan posko dan dasar',
  'evacuation_transport' => 'Kendaraan evakuasi atau jemputan',
  'vulnerable_support' => 'Pendampingan lansia, disabilitas, atau anak',
  'document_recovery' => 'Pemulihan dokumen dan administrasi',
  _ => 'Tindak lanjut pemulihan warga',
};

String _historyActionLabel(String action) => switch (action.toUpperCase()) {
  'CREATE' => 'Kasus dibuka',
  'CARRYOVER' => 'Dibawa dari penutupan operasi',
  'ASSIGN' => 'Penugasan petugas',
  'PROGRESS' => 'Penanganan dimulai',
  'SUBMIT_VERIFICATION' => 'Diajukan untuk verifikasi',
  'RESOLVE' => 'Kasus diselesaikan',
  'CLOSE' => 'Kasus ditutup',
  'REOPEN' => 'Kasus dibuka ulang',
  _ => 'Pembaruan kasus',
};

String _operationStatusLabel(String status) => switch (status.toUpperCase()) {
  'OPEN' => 'Operasi berjalan',
  'CLOSED' => 'Operasi sudah ditutup',
  _ => 'Status operasi belum diketahui',
};

Color _phaseColor(BuildContext context, DisasterPhase phase) {
  final c = context.jaga;
  return switch (phase) {
    DisasterPhase.preparedness => c.infoText,
    DisasterPhase.response => c.warningText,
    DisasterPhase.recovery => c.primary,
  };
}

Color _caseStatusColor(BuildContext context, RecoveryCaseStatus status) {
  final c = context.jaga;
  return switch (status) {
    RecoveryCaseStatus.open => c.warningText,
    RecoveryCaseStatus.inProgress => c.primary,
    RecoveryCaseStatus.waitingVerification => c.infoText,
    RecoveryCaseStatus.resolved => c.successText,
    RecoveryCaseStatus.closed => c.textMuted,
  };
}

/// Lifecycle phases, family recovery, follow-up case queue & operation
/// evaluation summary (WBS 3.20 / UI56-UI60 / FR39-41).
class RecoveryLifecycleScreen extends StatefulWidget {
  const RecoveryLifecycleScreen({
    super.key,
    required this.controller,
    this.initialTabIndex = 0,
  });

  final AppController controller;
  final int initialTabIndex;

  @override
  State<RecoveryLifecycleScreen> createState() =>
      _RecoveryLifecycleScreenState();
}

class _RecoveryLifecycleScreenState extends State<RecoveryLifecycleScreen> {
  late int _selectedTab;
  RecoveryCaseStatus? _statusFilter;

  @override
  void initState() {
    super.initState();
    _selectedTab = widget.initialTabIndex;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final isResident = ctrl.session.role == UserRole.warga;
        final tabs = isResident
            ? const <_RecoveryTabDef>[
                _RecoveryTabDef(
                  key: ValueKey('recovery-tab-preparedness'),
                  label: 'Kesiapsiagaan',
                ),
                _RecoveryTabDef(
                  key: ValueKey('recovery-tab-family'),
                  label: 'Pemulihan keluarga',
                ),
              ]
            : const <_RecoveryTabDef>[
                _RecoveryTabDef(
                  key: ValueKey('recovery-tab-preparedness'),
                  label: 'Fase & siap',
                ),
                _RecoveryTabDef(
                  key: ValueKey('recovery-tab-cases'),
                  label: 'Kasus',
                ),
                _RecoveryTabDef(
                  key: ValueKey('recovery-tab-evaluation'),
                  label: 'Evaluasi',
                ),
              ];
        final activeTab = _selectedTab.clamp(0, tabs.length - 1);

        return Scaffold(
          appBar: AppBar(title: const Text('Kesiapsiagaan & Pemulihan')),
          body: Column(
            children: [
              if (ctrl.isDrillMode)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: JagaDrillBanner(),
                )
              else if (ctrl.isFixtureMode)
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: JagaSimulationBanner(compact: true),
                  ),
                ),
              if (ctrl.isPrivateScopeLocked)
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: _RecoveryEmptyCard(
                      icon: Icons.lock_outline,
                      title: 'Data pemulihan dikunci sementara',
                      message:
                          'Hubungkan ulang ke server atau perbarui sesi agar riwayat tindak lanjut keluarga dan evaluasi dapat dimuat aman.',
                    ),
                  ),
                )
              else ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: context.jaga.surfaceSecondary,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: context.jaga.borderHairline),
                    ),
                    child: Row(
                      children: [
                        for (var i = 0; i < tabs.length; i++)
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                right: i < tabs.length - 1 ? 4 : 0,
                              ),
                              child: Material(
                                color: activeTab == i
                                    ? context.jaga.primary
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(12),
                                child: InkWell(
                                  key: tabs[i].key,
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => setState(() => _selectedTab = i),
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minHeight: 42,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      tabs[i].label,
                                      maxLines: 2,
                                      textAlign: TextAlign.center,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            color: activeTab == i
                                                ? context.jaga.primaryOnColor
                                                : context.jaga.textSecondary,
                                            fontWeight: activeTab == i
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: JagaAnimatedSwitcher(
                    child: KeyedSubtree(
                      key: ValueKey('recovery-body-$activeTab-$isResident'),
                      child: switch ((isResident, activeTab)) {
                        (true, 0) => _PreparednessPhaseTab(controller: ctrl),
                        (true, _) => _FamilyRecoveryTab(
                          controller: ctrl,
                          onOpenCase: (item) =>
                              _openCaseDetail(context, ctrl, item),
                        ),
                        (false, 0) => _PreparednessPhaseTab(controller: ctrl),
                        (false, 1) => _RecoveryCasesTab(
                          controller: ctrl,
                          statusFilter: _statusFilter,
                          onFilterChanged: (next) =>
                              setState(() => _statusFilter = next),
                          onOpenCase: (item) =>
                              _openCaseDetail(context, ctrl, item),
                          onOpenCreate: () => _openCreateCase(context, ctrl),
                        ),
                        _ => _OperationEvaluationTab(controller: ctrl),
                      },
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _openCaseDetail(
    BuildContext context,
    AppController ctrl,
    RecoveryCaseView item,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) =>
          _RecoveryCaseDetailSheet(controller: ctrl, caseId: item.caseId),
    );
  }

  Future<void> _openCreateCase(BuildContext context, AppController ctrl) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _CreateRecoveryCaseSheet(controller: ctrl),
    );
  }
}

class _RecoveryTabDef {
  const _RecoveryTabDef({required this.key, required this.label});

  final Key key;
  final String label;
}

class _PreparednessPhaseTab extends StatelessWidget {
  const _PreparednessPhaseTab({required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final phaseView = controller.lifecyclePhase;
    final currentPhase = phaseView?.phase ?? DisasterPhase.preparedness;
    final openSites = controller.publicSites
        .where((s) => s.status == SiteStatus.open)
        .length;
    final limitedSites = controller.publicSites
        .where((s) => s.status == SiteStatus.limited)
        .length;
    final unknownOrClosed = controller.publicSites
        .where(
          (s) =>
              s.status == SiteStatus.unknown || s.status == SiteStatus.closed,
        )
        .length;
    final roadSegments = controller.roadGraph?.segments.length ?? 0;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        36 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        JagaSectionCard(
          key: const ValueKey('ui56-phase-card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Fase Penanganan Komunitas', style: tt.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _RecoveryBadgePill(
                    key: const ValueKey('ui56-phase-pill'),
                    label: currentPhase.label,
                    color: _phaseColor(context, currentPhase),
                    tint: c.infoTint,
                  ),
                  if (phaseView != null && phaseView.version > 0)
                    Text(
                      'Pembaruan ke-${phaseView.version}',
                      style: tt.bodySmall,
                    )
                  else
                    Text('Fase awal standar komunitas', style: tt.bodySmall),
                ],
              ),
              const SizedBox(height: 10),
              if (phaseView?.authorityRef != null) ...[
                Text(
                  'Rujukan resmi: ${phaseView!.authorityRef}',
                  style: tt.bodyMedium,
                ),
                if (phaseView.authoritySource != null)
                  Text(
                    'Penerbit: ${phaseView.authoritySource}',
                    style: tt.bodySmall,
                  ),
                if (phaseView.authorityIssuedAtUtc != null)
                  Text(
                    'Ditetapkan: ${formatUtcTimestamp(phaseView.authorityIssuedAtUtc!)}',
                    style: tt.bodySmall,
                  ),
              ] else
                Text(
                  'Belum ada ketetapan transisi fase pada mode ini.',
                  style: tt.bodyMedium,
                ),
              const SizedBox(height: 10),
              JagaStatusDot(
                label:
                    'Perubahan fase memerlukan rujukan resmi koordinator desa dan tidak otomatis berubah dari status gunung atau penutupan operasi.',
                color: c.textMuted,
              ),
              if (controller.canTransitionLifecyclePhase) ...[
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('ui56-transition-phase-button'),
                    onPressed:
                        !controller.supportsRecoveryLifecycle ||
                            controller.isBusy
                        ? null
                        : () => _openTransitionSheet(context, currentPhase),
                    icon: const Icon(Icons.edit_calendar_outlined, size: 18),
                    label: const Text('Perbarui fase dengan rujukan resmi'),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        JagaSectionCard(
          key: const ValueKey('ui56-readiness-card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Kesiapan Posko dan Koridor Resmi', style: tt.titleMedium),
              const SizedBox(height: 6),
              Text(
                'Ringkasan kondisi fasilitas tercatat saat ini. Bukan jaminan keamanan wilayah.',
                style: tt.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _CompactMetricTile(
                    label: 'Posko siap buka',
                    value: '$openSites lokasi',
                    accent: c.successText,
                  ),
                  _CompactMetricTile(
                    label: 'Kapasitas terbatas',
                    value: '$limitedSites lokasi',
                    accent: c.warningText,
                  ),
                  _CompactMetricTile(
                    label: 'Tutup / belum terverifikasi',
                    value: '$unknownOrClosed lokasi',
                    accent: c.textMuted,
                  ),
                  _CompactMetricTile(
                    label: 'Segmen koridor dipantau',
                    value: '$roadSegments segmen',
                    accent: c.primary,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _openTransitionSheet(
    BuildContext context,
    DisasterPhase currentPhase,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _TransitionPhaseSheet(
        controller: controller,
        initialPhase: currentPhase,
      ),
    );
  }
}

class _FamilyRecoveryTab extends StatelessWidget {
  const _FamilyRecoveryTab({
    required this.controller,
    required this.onOpenCase,
  });

  final AppController controller;
  final ValueChanged<RecoveryCaseView> onOpenCase;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final familyMembers = controller.scopedResidents;
    final returnedCount = familyMembers
        .where((r) => r.whereabouts == WhereaboutsStatus.verifiedReturned)
        .length;
    final checkedOutCount = familyMembers
        .where((r) => r.whereabouts == WhereaboutsStatus.verifiedCheckedOut)
        .length;
    final openRequests = controller.scopedHelpRequests
        .where((r) => !const {'RESOLVED', 'CANCELLED'}.contains(r.status))
        .toList(growable: false);
    final cases = controller.recoveryCases;
    final op = controller.activeOperation;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        36 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        JagaSectionCard(
          key: const ValueKey('ui57-return-status-card'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Status Kepulangan Keluarga', style: tt.titleMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _CompactMetricTile(
                    label: 'Sudah pulang terverifikasi',
                    value: '${familyMembers.isEmpty ? 0 : returnedCount} orang',
                    accent: c.successText,
                  ),
                  _CompactMetricTile(
                    label: 'Keluar posko sementara',
                    value:
                        '${familyMembers.isEmpty ? 0 : checkedOutCount} orang',
                    accent: c.warningText,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              JagaStatusDot(
                label:
                    'Keluar dari posko atau penutupan operasi bukan konfirmasi kepulangan aman. Kebutuhan yang belum selesai tetap dipantau.',
                color: c.textMuted,
              ),
              if (op != null) ...[
                const SizedBox(height: 8),
                Text(_operationStatusLabel(op.status), style: tt.bodySmall),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Permintaan Bantuan Masih Berjalan (${openRequests.length})',
          style: tt.titleMedium,
        ),
        const SizedBox(height: 8),
        if (openRequests.isEmpty)
          JagaSectionCard(
            child: Text(
              'Tidak ada permintaan bantuan keluarga yang masih menunggu.',
              style: tt.bodyMedium,
            ),
          )
        else
          for (final req in openRequests)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: JagaSectionCard(
                key: ValueKey('ui57-help-req-${req.id}'),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    JagaStatusDot(
                      label: helpRequestStatusLabel(
                        req.status,
                        isLocalPending: req.isLocalPending,
                      ),
                      color: req.isLocalPending ? c.warningText : c.primary,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _recoveryCategoryLabel(req.category),
                      style: tt.titleSmall,
                    ),
                    Text(
                      'Tetap terpantau meskipun status operasi berubah.',
                      style: tt.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 16),
        Text(
          'Tindak Lanjut Pemulihan Keluarga (${cases.length})',
          style: tt.titleMedium,
        ),
        const SizedBox(height: 8),
        if (cases.isEmpty)
          JagaSectionCard(
            child: Text(
              'Belum ada catatan kasus pemulihan terhubung untuk keluarga Anda.',
              style: tt.bodyMedium,
            ),
          )
        else
          for (final item in cases)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _RecoveryCaseCard(
                item: item,
                isOperationClosed: op?.status == 'CLOSED',
                onTap: () => onOpenCase(item),
              ),
            ),
      ],
    );
  }
}

class _RecoveryCasesTab extends StatelessWidget {
  const _RecoveryCasesTab({
    required this.controller,
    required this.statusFilter,
    required this.onFilterChanged,
    required this.onOpenCase,
    required this.onOpenCreate,
  });

  final AppController controller;
  final RecoveryCaseStatus? statusFilter;
  final ValueChanged<RecoveryCaseStatus?> onFilterChanged;
  final ValueChanged<RecoveryCaseView> onOpenCase;
  final VoidCallback onOpenCreate;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final c = context.jaga;
    final allCases = controller.recoveryCases;
    final filtered = statusFilter == null
        ? allCases
        : allCases.where((e) => e.status == statusFilter).toList();
    final opClosed = controller.activeOperation?.status == 'CLOSED';

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        36 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (opClosed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: JagaSectionCard(
              padding: const EdgeInsets.all(14),
              child: JagaStatusDot(
                label:
                    'Operasi sumber sudah ditutup, tetapi kasus pemulihan tetap aktif sampai ditindaklanjuti.',
                color: c.infoText,
              ),
            ),
          ),
        if (controller.canManageRecoveryCases) ...[
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const ValueKey('recovery-open-create-case-button'),
              onPressed:
                  !controller.supportsRecoveryLifecycle || controller.isBusy
                  ? null
                  : onOpenCreate,
              icon: const Icon(Icons.playlist_add_outlined, size: 18),
              label: const Text('Buka kasus tindak lanjut baru'),
            ),
          ),
          const SizedBox(height: 12),
        ],
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: c.surfaceSecondary,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.borderHairline),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Saring status kasus', style: tt.labelMedium),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  FilterChip(
                    key: const ValueKey('recovery-filter-all'),
                    label: Text('Semua (${allCases.length})'),
                    selected: statusFilter == null,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => onFilterChanged(null),
                  ),
                  for (final st in RecoveryCaseStatus.values)
                    FilterChip(
                      key: ValueKey('recovery-filter-${st.wireName}'),
                      label: Text(
                        '${st.label} (${allCases.where((e) => e.status == st).length})',
                      ),
                      selected: statusFilter == st,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => onFilterChanged(st),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (filtered.isEmpty)
          _RecoveryEmptyCard(
            icon: Icons.assignment_turned_in_outlined,
            title: 'Tidak ada kasus pemulihan',
            message: controller.isDrillMode
                ? 'Mode latihan terpisah dari kasus operasi nyata. Buka kasus latihan jika perlu menguji alur.'
                : 'Belum ada kasus pemulihan yang sesuai dengan saringan status ini.',
          )
        else ...[
          Text('Daftar Kasus (${filtered.length})', style: tt.titleMedium),
          const SizedBox(height: 8),
          for (final item in filtered)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _RecoveryCaseCard(
                item: item,
                isOperationClosed: opClosed,
                onTap: () => onOpenCase(item),
              ),
            ),
        ],
      ],
    );
  }
}

class _RecoveryCaseCard extends StatelessWidget {
  const _RecoveryCaseCard({
    required this.item,
    required this.isOperationClosed,
    required this.onTap,
  });

  final RecoveryCaseView item;
  final bool isOperationClosed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final statusColor = item.isLocalPending
        ? c.warningText
        : _caseStatusColor(context, item.status);
    final statusText = item.isLocalPending
        ? 'Menunggu terkirim ke server'
        : item.status.label;
    final subjectTypeText = item.subjectKind == 'household'
        ? 'Keluarga'
        : 'Warga';

    return JagaSectionCard(
      key: ValueKey('recovery-case-card-${item.caseId}'),
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: JagaStatusDot(label: statusText, color: statusColor),
                  ),
                  const SizedBox(width: 8),
                  Text('Pembaruan ke-${item.version}', style: tt.bodySmall),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _recoveryCategoryLabel(item.category),
                style: tt.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                item.subjectLabel.toLowerCase().startsWith(
                      subjectTypeText.toLowerCase(),
                    )
                    ? item.subjectLabel
                    : '$subjectTypeText · ${item.subjectLabel}',
                style: tt.bodyMedium,
              ),
              const SizedBox(height: 4),
              Text(
                item.assignedToMe
                    ? 'Ditugaskan kepada Anda'
                    : (item.assigneeLabel ?? 'Belum ditugaskan'),
                style: tt.bodySmall,
              ),
              if (item.originalHelpId != null || isOperationClosed) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (item.originalHelpId != null)
                      _RecoveryBadgePill(
                        label: 'Terhubung permintaan awal',
                        color: c.infoText,
                        tint: c.infoTint,
                      ),
                    if (isOperationClosed)
                      _RecoveryBadgePill(
                        label: 'Operasi asal ditutup',
                        color: c.textSecondary,
                        tint: c.neutralTint,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RecoveryCaseDetailSheet extends StatefulWidget {
  const _RecoveryCaseDetailSheet({
    required this.controller,
    required this.caseId,
  });

  final AppController controller;
  final String caseId;

  @override
  State<_RecoveryCaseDetailSheet> createState() =>
      _RecoveryCaseDetailSheetState();
}

class _RecoveryCaseDetailSheetState extends State<_RecoveryCaseDetailSheet> {
  static const _uuid = Uuid();
  final _reasonCtrl = TextEditingController();
  final _evidenceCtrl = TextEditingController();
  String? _selectedAssigneeId;
  String? _localMessage;

  @override
  void dispose() {
    _reasonCtrl.dispose();
    _evidenceCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitAction(
    RecoveryCaseView item,
    RecoveryCaseAction action,
  ) async {
    final updated = await widget.controller.actOnRecoveryCase(
      item: item,
      action: action,
      reason: _reasonCtrl.text,
      assigneeMembershipId: action == RecoveryCaseAction.assign
          ? _selectedAssigneeId
          : null,
      evidenceRef: _evidenceCtrl.text,
    );
    if (!mounted) return;
    if (updated != null) {
      _reasonCtrl.clear();
      if (action == RecoveryCaseAction.resolve) {
        _evidenceCtrl.clear();
      }
      setState(
        () => _localMessage =
            'Pembaruan tercatat di server (pembaruan ke-${updated.version}).',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final item = ctrl.recoveryCases
            .where((e) => e.caseId == widget.caseId)
            .firstOrNull;
        if (item == null) {
          return const SafeArea(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Kasus pemulihan tidak lagi tersedia di cakupan ini.',
              ),
            ),
          );
        }
        final isCoordinator = ctrl.canManageRecoveryCases;
        final isVolunteer = ctrl.session.role == UserRole.relawan;
        final canStart =
            item.status == RecoveryCaseStatus.open &&
            (isCoordinator || (isVolunteer && item.assignedToMe));
        final canSubmitVerify =
            (item.status == RecoveryCaseStatus.open ||
                item.status == RecoveryCaseStatus.inProgress) &&
            (isCoordinator || (isVolunteer && item.assignedToMe));
        final canAssign =
            isCoordinator &&
            (item.status == RecoveryCaseStatus.open ||
                item.status == RecoveryCaseStatus.inProgress);
        final canResolve =
            isCoordinator &&
            item.status != RecoveryCaseStatus.resolved &&
            item.status != RecoveryCaseStatus.closed;
        final canClose =
            isCoordinator && item.status != RecoveryCaseStatus.closed;
        final canReopen =
            isCoordinator &&
            (item.status == RecoveryCaseStatus.resolved ||
                item.status == RecoveryCaseStatus.closed);
        final canTakeAnyAction =
            canStart ||
            canSubmitVerify ||
            canAssign ||
            canResolve ||
            canClose ||
            canReopen;
        final volunteers = ctrl.volunteerCandidates;

        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Detail Tindak Lanjut', style: tt.titleLarge),
                  const SizedBox(height: 6),
                  JagaStatusDot(
                    label: item.isLocalPending
                        ? 'Menunggu terkirim ke server'
                        : '${item.status.label} · Tercatat di server',
                    color: _caseStatusColor(context, item.status),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _recoveryCategoryLabel(item.category),
                    style: tt.titleMedium,
                  ),
                  Text(
                    'Subjek: ${item.subjectLabel} · Pembaruan ke-${item.version}',
                    style: tt.bodyMedium,
                  ),
                  if (item.assigneeLabel != null)
                    Text('Petugas: ${item.assigneeLabel}', style: tt.bodySmall),
                  if (item.evidenceRef != null)
                    Text(
                      'Kode bukti terakhir: ${item.evidenceRef}',
                      style: tt.bodySmall,
                    ),
                  if (_localMessage != null) ...[
                    const SizedBox(height: 10),
                    JagaStatusDot(label: _localMessage!, color: c.successText),
                  ],
                  if (ctrl.lastError != null) ...[
                    const SizedBox(height: 10),
                    JagaStatusDot(label: ctrl.lastError!, color: c.dangerText),
                  ],
                  if (canTakeAnyAction) ...[
                    const Divider(height: 24),
                    Text('Catat Tindak Lanjut', style: tt.titleMedium),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('ui59-reason-input'),
                      controller: _reasonCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Catatan tindak lanjut',
                        hintText:
                            'Ringkasan kunjungan atau tindakan yang dilakukan',
                      ),
                    ),
                    if (canAssign && volunteers.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        key: const ValueKey('ui59-assignee-dropdown'),
                        isExpanded: true,
                        initialValue:
                            volunteers.any(
                              (v) => v.membershipId == _selectedAssigneeId,
                            )
                            ? _selectedAssigneeId
                            : null,
                        decoration: const InputDecoration(
                          labelText: 'Petugas lapangan',
                        ),
                        items: [
                          for (final v in volunteers)
                            DropdownMenuItem<String>(
                              value: v.membershipId,
                              child: Text('${v.displayLabel} · ${v.areaLabel}'),
                            ),
                        ],
                        onChanged: (val) =>
                            setState(() => _selectedAssigneeId = val),
                      ),
                    ],
                    if (canResolve || canSubmitVerify) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              key: const ValueKey('ui59-evidence-input'),
                              controller: _evidenceCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Kode bukti',
                                hintText: 'UUID v4',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            key: const ValueKey('ui59-generate-evidence-btn'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(48, 48),
                            ),
                            onPressed: () {
                              setState(() {
                                _evidenceCtrl.text = _uuid.v4().toLowerCase();
                              });
                            },
                            child: const Text('Buat kode'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (canAssign)
                          OutlinedButton(
                            key: const ValueKey('ui59-action-assign'),
                            onPressed: ctrl.isBusy
                                ? null
                                : () => _submitAction(
                                    item,
                                    RecoveryCaseAction.assign,
                                  ),
                            child: const Text('Tugaskan'),
                          ),
                        if (canStart)
                          FilledButton(
                            key: const ValueKey('ui59-action-start'),
                            onPressed: ctrl.isBusy
                                ? null
                                : () => _submitAction(
                                    item,
                                    RecoveryCaseAction.start,
                                  ),
                            child: const Text('Mulai tangani'),
                          ),
                        if (canSubmitVerify)
                          OutlinedButton(
                            key: const ValueKey('ui59-action-submit-verify'),
                            onPressed: ctrl.isBusy
                                ? null
                                : () => _submitAction(
                                    item,
                                    RecoveryCaseAction.submitVerification,
                                  ),
                            child: const Text('Ajukan verifikasi'),
                          ),
                        if (canResolve)
                          FilledButton(
                            key: const ValueKey('ui59-action-resolve'),
                            onPressed: ctrl.isBusy
                                ? null
                                : () => _submitAction(
                                    item,
                                    RecoveryCaseAction.resolve,
                                  ),
                            child: const Text('Selesaikan'),
                          ),
                        if (canClose)
                          OutlinedButton(
                            key: const ValueKey('ui59-action-close'),
                            onPressed: ctrl.isBusy
                                ? null
                                : () => _submitAction(
                                    item,
                                    RecoveryCaseAction.close,
                                  ),
                            child: const Text('Tutup kasus'),
                          ),
                        if (canReopen)
                          FilledButton.tonal(
                            key: const ValueKey('ui59-action-reopen'),
                            onPressed: ctrl.isBusy
                                ? null
                                : () => _submitAction(
                                    item,
                                    RecoveryCaseAction.reopen,
                                  ),
                            child: const Text('Buka ulang'),
                          ),
                      ],
                    ),
                  ],
                  const Divider(height: 24),
                  _CaseFlowStepper(status: item.status),
                  const SizedBox(height: 14),
                  Text('Riwayat Tindak Lanjut', style: tt.titleMedium),
                  const SizedBox(height: 8),
                  StreamBuilder<List<RecoveryCaseHistoryEntry>>(
                    stream: ctrl.watchRecoveryCaseHistory(item.caseId),
                    builder: (context, snap) {
                      final history =
                          snap.data ?? const <RecoveryCaseHistoryEntry>[];
                      if (history.isEmpty) {
                        return Text(
                          'Belum ada riwayat perubahan pada kasus ini.',
                          style: tt.bodySmall,
                        );
                      }
                      return Column(
                        children: [
                          for (final h in history)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: JagaSectionCard(
                                padding: const EdgeInsets.all(12),
                                radius: 14,
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            _historyActionLabel(h.action),
                                            style: tt.titleSmall,
                                          ),
                                        ),
                                        Text(
                                          h.isLocalPending
                                              ? 'Menunggu server'
                                              : 'Tercatat ke-${h.newVersion}',
                                          style: tt.bodySmall,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(h.reason, style: tt.bodyMedium),
                                    const SizedBox(height: 4),
                                    Text(
                                      '${h.actorLabel} · ${formatUtcTimestamp(h.createdAtUtc)}',
                                      style: tt.bodySmall,
                                    ),
                                    if (h.evidenceRef != null)
                                      Text(
                                        'Rujukan bukti: ${h.evidenceRef}',
                                        style: tt.bodySmall,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _OperationEvaluationTab extends StatefulWidget {
  const _OperationEvaluationTab({required this.controller});

  final AppController controller;

  @override
  State<_OperationEvaluationTab> createState() =>
      _OperationEvaluationTabState();
}

class _OperationEvaluationTabState extends State<_OperationEvaluationTab> {
  final _notesCtrl = TextEditingController();

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  String _pct(int num, int den) {
    if (den <= 0) return 'Belum ada sasaran';
    return '$num dari $den (${((num * 100) / den).round()}%)';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final ctrl = widget.controller;
    final eval = ctrl.operationEvaluation;

    if (eval == null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: _RecoveryEmptyCard(
          icon: Icons.assessment_outlined,
          title: 'Ringkasan evaluasi belum tersedia',
          message:
              'Ringkasan evaluasi operasi akan muncul setelah operasi dimulai atau snapshot server dimuat pada peran berwenang.',
        ),
      );
    }

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        12,
        16,
        36 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        JagaSectionCard(
          key: const ValueKey('ui60-evaluation-header'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _RecoveryBadgePill(
                    label: _operationStatusLabel(eval.operationStatus),
                    color: c.primary,
                    tint: c.infoTint,
                  ),
                  if (eval.snapshotVersion != null)
                    _RecoveryBadgePill(
                      key: const ValueKey('ui60-snapshot-version-pill'),
                      label: 'Snapshot evaluasi ke-${eval.snapshotVersion}',
                      color: c.successText,
                      tint: c.successTint,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Data per ${formatUtcTimestamp(eval.asOfUtc)}',
                style: tt.bodySmall,
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                key: const ValueKey('eval-external-toggle'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Pratinjau publik'),
                subtitle: const Text(
                  'Samarkan angka sel wilayah kecil (< 5 orang) untuk ekspor publik',
                ),
                value: ctrl.externalEvaluationPreview,
                onChanged: ctrl.setExternalEvaluationPreview,
              ),
              if (eval.smallCellSuppressed)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: JagaStatusDot(
                    key: const ValueKey('ui60-small-cell-notice'),
                    label:
                        'Sebagian angka RT disamarkan karena jumlah sasaran kurang dari 5 orang.',
                    color: c.warningText,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        JagaSectionCard(
          key: const ValueKey('ui60-whereabouts-metrics'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Keberadaan Sasaran Operasi', style: tt.titleMedium),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _CompactMetricTile(
                    label: 'Sasaran awal / aktif',
                    value:
                        '${eval.initialTargetsCount} / ${eval.activeTargetsCount}',
                    accent: c.primary,
                  ),
                  _CompactMetricTile(
                    label: 'Di posko terverifikasi',
                    value: _pct(eval.verifiedShelter, eval.activeTargetsCount),
                    accent: c.successText,
                  ),
                  _CompactMetricTile(
                    label: 'Keluar posko sementara',
                    value: '${eval.verifiedCheckedOut} orang',
                    accent: c.warningText,
                  ),
                  _CompactMetricTile(
                    label: 'Pulang terverifikasi',
                    value: '${eval.verifiedReturned} orang',
                    accent: c.infoText,
                  ),
                  _CompactMetricTile(
                    label: 'Belum terverifikasi / konflik',
                    value:
                        '${eval.reportedUnverified} lapor · ${eval.conflicts} konflik',
                    accent: c.warningText,
                  ),
                  _CompactMetricTile(
                    label: 'Belum diketahui',
                    value: _pct(eval.unknown, eval.activeTargetsCount),
                    accent: c.dangerText,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        JagaSectionCard(
          key: const ValueKey('ui60-followup-metrics'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Kebutuhan, Bantuan & Tindak Lanjut', style: tt.titleMedium),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _CompactMetricTile(
                    label: 'Kebutuhan masih terbuka',
                    value: '${eval.unmetNeedsOpen} warga',
                    accent: c.warningText,
                  ),
                  _CompactMetricTile(
                    label: 'Permintaan bantuan terbuka',
                    value: '${eval.helpRequestsOpen} permintaan',
                    accent: c.warningText,
                  ),
                  _CompactMetricTile(
                    label: 'Kasus pemulihan berjalan',
                    value: '${eval.recoveryCasesOpen} kasus',
                    accent: c.primary,
                  ),
                  _CompactMetricTile(
                    label: 'Kasus selesai / ditutup',
                    value:
                        '${eval.recoveryCasesResolved} selesai · ${eval.recoveryCasesClosed} ditutup',
                    accent: c.successText,
                  ),
                  _CompactMetricTile(
                    label: 'Pengunjung belum dipadankan',
                    value: eval.unlistedVisitorsUnmatched == null
                        ? 'Tidak tersedia per RT'
                        : '${eval.unlistedVisitorsUnmatched} catatan',
                    accent: c.textSecondary,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (eval.areaBreakdown.isNotEmpty) ...[
          const SizedBox(height: 14),
          Text('Rincian Per Wilayah RT', style: tt.titleMedium),
          const SizedBox(height: 8),
          for (final cell in eval.areaBreakdown)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: JagaSectionCard(
                key: ValueKey('ui60-area-cell-${cell.areaLabel}'),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(cell.areaLabel, style: tt.titleSmall),
                        ),
                        if (cell.suppressed)
                          Text('Disamarkan (< 5)', style: tt.bodySmall),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Total: ${cell.totalTargets ?? 'Disamarkan'} · '
                      'Di posko: ${cell.verifiedShelter ?? 'Disamarkan'} · '
                      'Terverifikasi lain: ${cell.verifiedOther ?? 'Disamarkan'} · '
                      'Belum diketahui: ${cell.unknown ?? 'Disamarkan'}',
                      style: tt.bodySmall,
                    ),
                  ],
                ),
              ),
            ),
        ],
        if (ctrl.canCreateEvaluationSnapshot) ...[
          const SizedBox(height: 12),
          JagaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Simpan Snapshot Evaluasi', style: tt.titleMedium),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey('ui60-eval-notes-input'),
                  controller: _notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Catatan evaluasi (opsional)',
                    hintText: 'Ringkasan evaluasi setelah verifikasi selesai',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    key: const ValueKey('eval-save-snapshot-button'),
                    onPressed: !ctrl.supportsRecoveryLifecycle || ctrl.isBusy
                        ? null
                        : () async {
                            final messenger = ScaffoldMessenger.of(context);
                            final saved = await ctrl.createEvaluationSnapshot(
                              notes: _notesCtrl.text,
                            );
                            if (!mounted || saved == null) return;
                            _notesCtrl.clear();
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Snapshot evaluasi ke-${saved.snapshotVersion} berhasil disimpan.',
                                ),
                              ),
                            );
                          },
                    icon: const Icon(Icons.bookmark_added_outlined, size: 18),
                    label: const Text('Simpan snapshot evaluasi'),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        JagaStatusDot(label: eval.disclaimer, color: c.textMuted),
      ],
    );
  }
}

class _TransitionPhaseSheet extends StatefulWidget {
  const _TransitionPhaseSheet({
    required this.controller,
    required this.initialPhase,
  });

  final AppController controller;
  final DisasterPhase initialPhase;

  @override
  State<_TransitionPhaseSheet> createState() => _TransitionPhaseSheetState();
}

class _TransitionPhaseSheetState extends State<_TransitionPhaseSheet> {
  late DisasterPhase _phase;
  final _refCtrl = TextEditingController();
  final _sourceCtrl = TextEditingController();
  final _reasonCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _phase = widget.initialPhase;
  }

  @override
  void dispose() {
    _refCtrl.dispose();
    _sourceCtrl.dispose();
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Perbarui Fase Penanganan', style: tt.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    'Hanya Koordinator Desa yang dapat memindahkan fase berdasarkan surat atau arahan resmi otoritas.',
                    style: tt.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final p in DisasterPhase.values)
                        ChoiceChip(
                          key: ValueKey('phase-choice-${p.wireName}'),
                          label: Text(p.label),
                          selected: _phase == p,
                          onSelected: (_) => setState(() => _phase = p),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const ValueKey('phase-authority-ref-input'),
                    controller: _refCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nomor rujukan resmi',
                      hintText: 'Nomor surat atau keputusan resmi',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey('phase-authority-source-input'),
                    controller: _sourceCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Lembaga penerbit rujukan',
                      hintText: 'BPBD Kabupaten atau pemerintah daerah',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey('phase-reason-input'),
                    controller: _reasonCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Alasan peralihan fase',
                      hintText: 'Alasan peralihan fase dan pemantauan lanjutan',
                    ),
                  ),
                  if (ctrl.lastError != null) ...[
                    const SizedBox(height: 10),
                    JagaStatusDot(
                      label: ctrl.lastError!,
                      color: context.jaga.dangerText,
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const ValueKey('phase-submit-button'),
                      onPressed: ctrl.isBusy
                          ? null
                          : () async {
                              final saved = await ctrl.transitionLifecyclePhase(
                                phase: _phase,
                                authorityRef: _refCtrl.text,
                                authoritySource: _sourceCtrl.text,
                                reason: _reasonCtrl.text,
                              );
                              if (!context.mounted || saved == null) return;
                              Navigator.of(context).pop();
                            },
                      child: const Text('Simpan pembaruan fase'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CreateRecoveryCaseSheet extends StatefulWidget {
  const _CreateRecoveryCaseSheet({required this.controller});

  final AppController controller;

  @override
  State<_CreateRecoveryCaseSheet> createState() =>
      _CreateRecoveryCaseSheetState();
}

class _CreateRecoveryCaseSheetState extends State<_CreateRecoveryCaseSheet> {
  final _reasonCtrl = TextEditingController();
  String? _selectedHouseholdId;
  String _category = 'information_access';

  @override
  void initState() {
    super.initState();
    final households = widget.controller.households
        .where((h) => h.active)
        .toList();
    if (households.isNotEmpty) {
      _selectedHouseholdId = households.first.id;
    }
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final households = ctrl.households.where((h) => h.active).toList();
        final op = ctrl.activeOperation;

        return SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Buka Kasus Pemulihan', style: tt.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    'Catat tindak lanjut pemulihan terhubung ke operasi asal tanpa menyalin permintaan bantuan sebagai kebutuhan baru.',
                    style: tt.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('create-recovery-household-dropdown'),
                    isExpanded: true,
                    initialValue:
                        households.any((h) => h.id == _selectedHouseholdId)
                        ? _selectedHouseholdId
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Pilih keluarga dalam cakupan',
                    ),
                    items: [
                      for (final h in households)
                        DropdownMenuItem<String>(
                          value: h.id,
                          child: Text(
                            h.areaLabel.isNotEmpty
                                ? h.areaLabel
                                : 'Keluarga terdaftar',
                          ),
                        ),
                    ],
                    onChanged: (val) =>
                        setState(() => _selectedHouseholdId = val),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('create-recovery-category-dropdown'),
                    isExpanded: true,
                    initialValue: _category,
                    decoration: const InputDecoration(
                      labelText: 'Kategori tindak lanjut',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'information_access',
                        child: Text('Akses informasi resmi'),
                      ),
                      DropdownMenuItem(
                        value: 'mobility',
                        child: Text('Bantuan mobilitas dan kendaraan'),
                      ),
                      DropdownMenuItem(
                        value: 'document_recovery',
                        child: Text('Pemulihan dokumen dan administrasi'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setState(() => _category = val);
                    },
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const ValueKey('create-recovery-reason-input'),
                    controller: _reasonCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Catatan awal pembukaan kasus',
                      hintText:
                          'Catatan awal tindak lanjut dan kebutuhan keluarga',
                    ),
                  ),
                  if (ctrl.lastError != null) ...[
                    const SizedBox(height: 10),
                    JagaStatusDot(
                      label: ctrl.lastError!,
                      color: context.jaga.dangerText,
                    ),
                  ],
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      key: const ValueKey('create-recovery-submit-button'),
                      onPressed:
                          ctrl.isBusy ||
                              _selectedHouseholdId == null ||
                              op == null
                          ? null
                          : () async {
                              final created = await ctrl.createRecoveryCase(
                                sourceOperationId: op.id,
                                subjectKind: 'household',
                                subjectId: _selectedHouseholdId!,
                                category: _category,
                                reason: _reasonCtrl.text,
                              );
                              if (!context.mounted || created == null) return;
                              Navigator.of(context).pop();
                            },
                      child: const Text('Buka kasus pemulihan'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CompactMetricTile extends StatelessWidget {
  const _CompactMetricTile({
    required this.label,
    required this.value,
    required this.accent,
  });

  final String label;
  final String value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Container(
      constraints: const BoxConstraints(minWidth: 132),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.surfaceSecondary,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: c.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: tt.titleSmall?.copyWith(color: accent)),
          const SizedBox(height: 2),
          Text(label, style: tt.bodySmall),
        ],
      ),
    );
  }
}

class _RecoveryBadgePill extends StatelessWidget {
  const _RecoveryBadgePill({
    super.key,
    required this.label,
    required this.color,
    required this.tint,
  });

  final String label;
  final Color color;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      ),
      child: Text(label, style: tt.labelMedium?.copyWith(color: color)),
    );
  }
}

class _CaseFlowStepper extends StatelessWidget {
  const _CaseFlowStepper({required this.status});

  final RecoveryCaseStatus status;

  int get _activeStep => switch (status) {
    RecoveryCaseStatus.open => 0,
    RecoveryCaseStatus.inProgress => 1,
    RecoveryCaseStatus.waitingVerification => 2,
    RecoveryCaseStatus.resolved => 3,
    RecoveryCaseStatus.closed => 4,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    const steps = <(String title, String subtitle)>[
      ('1. Kasus dibuka', 'Kebutuhan atau tindak lanjut dicatat'),
      ('2. Ditangani di lapangan', 'Relawan mengunjungi & membantu warga'),
      ('3. Menunggu verifikasi', 'Koordinator memeriksa hasil kunjungan'),
      ('4. Selesai ditangani', 'Tindak lanjut dinyatakan tuntas'),
      ('5. Kasus ditutup', 'Diarsipkan setelah operasi selesai'),
    ];
    final current = _activeStep;

    return Container(
      key: const ValueKey('ui59-case-flow-stepper'),
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.surfaceSecondary,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Alur Langkah Tindak Lanjut', style: tt.titleSmall),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++) ...[
            Builder(
              builder: (context) {
                final isDone = i < current || (current == 4 && i == 4);
                final isRunning = i == current && current < 4;
                final dotColor = isRunning
                    ? c.primary
                    : isDone
                    ? c.successText
                    : c.textMuted;
                return Padding(
                  padding: EdgeInsets.only(bottom: i < steps.length - 1 ? 10 : 0),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        isDone
                            ? Icons.check_circle
                            : isRunning
                            ? Icons.play_circle_filled
                            : Icons.radio_button_unchecked,
                        size: 20,
                        color: dotColor,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  steps[i].$1,
                                  style: tt.labelLarge?.copyWith(
                                    color: isRunning
                                        ? c.primary
                                        : isDone
                                        ? c.textPrimary
                                        : c.textMuted,
                                  ),
                                ),
                                if (isRunning)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.brandTint,
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      'Sedang berjalan',
                                      style: tt.labelSmall?.copyWith(
                                        color: c.primary,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            Text(
                              steps[i].$2,
                              style: tt.bodySmall?.copyWith(
                                color: isRunning || isDone
                                    ? c.textSecondary
                                    : c.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _RecoveryEmptyCard extends StatelessWidget {
  const _RecoveryEmptyCard({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return JagaSectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 24, color: c.textMuted),
          const SizedBox(height: 10),
          Text(title, style: tt.titleMedium),
          const SizedBox(height: 6),
          Text(message, style: tt.bodyMedium),
        ],
      ),
    );
  }
}
