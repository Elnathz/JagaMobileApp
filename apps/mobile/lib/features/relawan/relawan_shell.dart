import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../governance/governance_screen.dart';
import '../inbox/inbox_screen.dart';
import '../roads/road_report_screen.dart';
import '../shared_screens/shift_handover_screen.dart';
import '../shared_screens/sync_and_profile_screens.dart';

class RelawanShell extends StatefulWidget {
  const RelawanShell({
    super.key,
    required this.controller,
    this.initialTab = 0,
  });

  final AppController controller;
  final int initialTab;

  @override
  State<RelawanShell> createState() => _RelawanShellState();
}

class _RelawanShellState extends State<RelawanShell> {
  late int _tabIndex;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab;
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _VolunteerTasksTab(controller: widget.controller),
      _ShelterRapidCheckInTab(controller: widget.controller),
      _QrOfflineTab(controller: widget.controller),
      ProfileScreen(controller: widget.controller),
    ];

    return Scaffold(
      extendBody: false,
      body: JagaAnimatedSwitcher(
        durationMs: 170,
        child: KeyedSubtree(
          key: ValueKey('relawan-tab-$_tabIndex'),
          child: pages[_tabIndex],
        ),
      ),
      bottomNavigationBar: JagaFloatingNavBar(
        currentIndex: _tabIndex,
        onTap: (i) => setState(() => _tabIndex = i),
        items: const [
          JagaNavItem(
            label: 'Tugas',
            icon: Icons.assignment_outlined,
            activeIcon: Icons.assignment,
          ),
          JagaNavItem(
            label: 'Posko',
            icon: Icons.fact_check_outlined,
            activeIcon: Icons.fact_check,
          ),
          JagaNavItem(
            label: 'QR',
            icon: Icons.qr_code_2_outlined,
            activeIcon: Icons.qr_code_2,
          ),
          JagaNavItem(
            label: 'Profil',
            icon: Icons.person_outline,
            activeIcon: Icons.person,
          ),
        ],
      ),
    );
  }
}

class _VolunteerTasksTab extends StatefulWidget {
  const _VolunteerTasksTab({required this.controller});
  final AppController controller;

  @override
  State<_VolunteerTasksTab> createState() => _VolunteerTasksTabState();
}

class _VolunteerTasksTabState extends State<_VolunteerTasksTab> {
  String? _receiptMessage;
  String? _errorMessage;

  static const _outcomeOptions = <(String, String)>[
    ('DELIVERED', 'Informasi tersampaikan ke warga'),
    ('ASSISTED', 'Pendampingan lapangan terlaksana'),
    ('FOLLOW_UP_REQUIRED', 'Memerlukan tindak lanjut koordinator'),
    ('UNREACHABLE', 'Belum dapat ditemui di lokasi'),
  ];

  Future<void> _handleStartTask(TaskView task) async {
    final ok = await widget.controller.startTask(task);
    if (!mounted) return;
    setState(() {
      if (ok) {
        final target = displayHouseholdCode(task.subjectLabel);
        _errorMessage = null;
        _receiptMessage =
            'Tugas untuk $target dimulai dan tersimpan di HP, menunggu terkirim.';
      } else {
        _receiptMessage = null;
        _errorMessage =
            widget.controller.lastError ?? 'Gagal mencatat mulai tugas.';
      }
    });
  }

  Future<void> _handleAssistedAck(TaskView task) async {
    final ok = await widget.controller.confirmInformationReceipt(
      channel: 'visit',
      confirmationMethod: 'assisted',
      householdId: task.subjectId,
      taskId: task.id,
    );
    if (!mounted) return;
    setState(() {
      if (ok) {
        final target = displayHouseholdCode(task.subjectLabel);
        _errorMessage = null;
        _receiptMessage =
            'Konfirmasi terbantu untuk $target tersimpan di HP (bukan tanda kedatangan di posko).';
      } else {
        _receiptMessage = null;
        _errorMessage =
            widget.controller.lastError ??
            'Gagal menyimpan konfirmasi terbantu.';
      }
    });
  }

  void _openOutcomeSheet(BuildContext context, TaskView task) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    var selectedOutcome = _outcomeOptions.first.$1;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Catat Hasil Lapangan', style: tt.titleLarge),
                    const SizedBox(height: 6),
                    Text(
                      'Hasil lapangan bukan penutupan otomatis permintaan dan bukan jaminan keselamatan warga.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    for (final item in _outcomeOptions)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ChoiceChip(
                          key: ValueKey('outcome-choice-${item.$1}'),
                          label: Text(item.$2),
                          selected: selectedOutcome == item.$1,
                          onSelected: (_) =>
                              setModalState(() => selectedOutcome = item.$1),
                        ),
                      ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        key: const ValueKey('task-outcome-submit'),
                        onPressed: widget.controller.isBusy
                            ? null
                            : () async {
                                final ok = await widget.controller
                                    .recordTaskOutcome(
                                      task: task,
                                      outcomeCode: selectedOutcome,
                                    );
                                if (!sheetContext.mounted) return;
                                Navigator.of(sheetContext).pop();
                                if (!mounted) return;
                                setState(() {
                                  if (ok) {
                                    _errorMessage = null;
                                    _receiptMessage =
                                        'Hasil lapangan (${taskOutcomeLabel(selectedOutcome)}) tersimpan di HP, menunggu terkirim.';
                                  } else {
                                    _receiptMessage = null;
                                    _errorMessage =
                                        widget.controller.lastError ??
                                        'Gagal mencatat hasil lapangan.';
                                  }
                                });
                              },
                        child: const Text('Simpan hasil lapangan'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final controller = widget.controller;
    final tasks = controller.scopedTasks;
    final communityLabel =
        controller.session.communityLabel ?? 'Komunitas terdaftar';

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          if (controller.isFixtureMode) ...[
            const JagaSimulationBanner(compact: true),
            const SizedBox(height: 12),
          ],
          if (controller.isDrillMode) ...[
            const JagaDrillBanner(compact: true),
            const SizedBox(height: 12),
          ],
          if (controller.isPrivateScopeLocked) ...[
            JagaPrivateScopeLockedBanner(
              leaseStatus: controller.session.leaseStatus,
              onReverify: () => controller.refreshBootstrap(),
            ),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(communityLabel, style: tt.bodySmall),
                    Text('Tugas Lapangan', style: tt.headlineMedium),
                    Text(controller.roleDisplayName, style: tt.bodySmall),
                  ],
                ),
              ),
              JagaInboxHeaderButton(
                unreadCount: controller.unreadInboxCount,
                onPressed: () {
                  Navigator.of(context).push(
                    jagaPageRoute<void>(
                      context,
                      InboxScreen(controller: controller),
                    ),
                  );
                },
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                key: const ValueKey('volunteer-open-handover-button'),
                tooltip: 'Serah terima jaga',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          ShiftHandoverScreen(controller: controller),
                    ),
                  );
                },
                icon: const Icon(Icons.swap_horiz),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: 'Pusat Sinkronisasi',
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SyncCenterScreen(controller: controller),
                    ),
                  );
                },
                icon: Badge(
                  isLabelVisible: controller.pendingCount > 0,
                  label: Text('${controller.pendingCount}'),
                  child: const Icon(Icons.sync),
                ),
              ),
            ],
          ),
          if (_errorMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('volunteer-task-error'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.dangerTint,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.dangerText.withValues(alpha: 0.4)),
              ),
              child: JagaStatusDot(label: _errorMessage!, color: c.dangerText),
            ),
          ],
          if (_receiptMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('volunteer-task-receipt'),
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.warningTint,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: c.warningText.withValues(alpha: 0.35),
                ),
              ),
              child: JagaStatusDot(
                label: _receiptMessage!,
                color: c.warningText,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('relawan-open-road-reports'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () {
                  Navigator.of(context).push(
                    jagaPageRoute<void>(
                      context,
                      RoadConditionsScreen(controller: controller),
                    ),
                  );
                },
                icon: const Icon(Icons.add_road_outlined, size: 18),
                label: const Text('Kondisi & laporan akses jalan'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('volunteer-open-governance-button'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () {
                  Navigator.of(context).push(
                    jagaPageRoute<void>(
                      context,
                      GovernanceScreen(
                        controller: controller,
                        initialSection: controller.canMatchVisitors
                            ? GovernanceSection.reconciliation
                            : GovernanceSection.contingency,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.assignment_late_outlined, size: 18),
                label: const Text('Tamu, tindak lanjut & darurat'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (tasks.isEmpty)
            JagaSectionCard(
              child: Text(
                controller.isPrivateScopeLocked
                    ? 'Daftar tugas dikunci sampai sesi offline diverifikasi ulang.'
                    : 'Tidak ada tugas penugasan pada cakupan peran ini.',
                style: tt.bodyMedium,
              ),
            )
          else
            for (final task in tasks)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  radius: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: JagaStatusDot(
                              label: taskKindLabel(task.kind),
                              color: c.primary,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              taskStatusLabel(
                                task.status,
                                hasPendingLocal: task.hasPendingLocalUpdate,
                              ),
                              style: tt.bodySmall,
                              textAlign: TextAlign.end,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        displayHouseholdCode(task.subjectLabel),
                        style: tt.titleMedium,
                      ),
                      Text(
                        '${subjectKindLabel(task.subjectKind)} · Pembaruan ${task.version}',
                        style: tt.bodySmall,
                      ),
                      if (!controller.isPrivateScopeLocked) ...[
                        const SizedBox(height: 12),
                        if (task.status == 'ASSIGNED' &&
                            task.hasPendingLocalUpdate)
                          Text(
                            'Sinkronkan dulu sebelum mencatat hasil tugas.',
                            style: tt.bodySmall,
                          ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (task.status == 'ASSIGNED' &&
                                !task.hasPendingLocalUpdate)
                              ElevatedButton(
                                key: ValueKey('task-start-${task.id}'),
                                onPressed: controller.isBusy
                                    ? null
                                    : () => _handleStartTask(task),
                                child: const Text('Mulai tugas'),
                              ),
                            if (task.status == 'IN_PROGRESS' &&
                                !task.hasPendingLocalUpdate)
                              OutlinedButton(
                                key: ValueKey('task-outcome-${task.id}'),
                                onPressed: controller.isBusy
                                    ? null
                                    : () => _openOutcomeSheet(context, task),
                                child: const Text('Catat hasil'),
                              ),
                            if (task.kind == 'OUTREACH' &&
                                task.subjectKind == 'household')
                              OutlinedButton(
                                key: ValueKey('task-assisted-ack-${task.id}'),
                                onPressed: controller.isBusy
                                    ? null
                                    : () => _handleAssistedAck(task),
                                child: const Text('Konfirmasi terbantu'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
          JagaSourceFooter(
            sourceText:
                'Antrean kerja operasional $communityLabel (bukan triase medis)',
            asOfText:
                'Tersimpan di perangkat ${controller.pendingCount} catatan',
          ),
        ],
      ),
    );
  }
}

class _ShelterRapidCheckInTab extends StatefulWidget {
  const _ShelterRapidCheckInTab({required this.controller});
  final AppController controller;

  @override
  State<_ShelterRapidCheckInTab> createState() =>
      _ShelterRapidCheckInTabState();
}

class _ShelterRapidCheckInTabState extends State<_ShelterRapidCheckInTab> {
  final Set<String> _selectedIds = {};
  String _query = '';
  String? _receiptMessage;
  String? _errorMessage;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final shelterSite = widget.controller.publicSites
        .where((s) => s.kind == SiteKind.shelter)
        .firstOrNull;
    final residents = widget.controller.scopedResidents
        .where((r) {
          if (_query.trim().isEmpty) return true;
          final q = _query.toLowerCase();
          return r.displayName.toLowerCase().contains(q) ||
              r.areaLabel.toLowerCase().contains(q);
        })
        .toList(growable: false);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.controller.isFixtureMode) ...[
              const JagaSimulationBanner(compact: true),
              const SizedBox(height: 10),
            ],
            if (widget.controller.isDrillMode) ...[
              const JagaDrillBanner(compact: true),
              const SizedBox(height: 10),
            ],
            if (widget.controller.isPrivateScopeLocked) ...[
              JagaPrivateScopeLockedBanner(
                leaseStatus: widget.controller.session.leaseStatus,
                onReverify: () => widget.controller.refreshBootstrap(),
              ),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: Text('Rapid Check-In', style: tt.headlineMedium),
                ),
                if (shelterSite != null)
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: c.brandTint,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        shelterSite.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.labelMedium?.copyWith(color: c.primary),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            JagaStatusDot(
              label:
                  'Pilih hanya individu yang Anda lihat secara fisik di lokasi. Setiap orang direkam terpisah.',
              color: c.primary,
              textStyle: tt.bodySmall?.copyWith(color: c.textSecondary),
            ),
            const SizedBox(height: 12),
            TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Cari nama warga atau wilayah RT',
              ),
            ),
            if (_errorMessage != null) ...[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey('rapid-checkin-error'),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.dangerTint,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: c.dangerText.withValues(alpha: 0.4),
                  ),
                ),
                child: JagaStatusDot(
                  label: _errorMessage!,
                  color: c.dangerText,
                ),
              ),
            ],
            if (_receiptMessage != null) ...[
              const SizedBox(height: 10),
              Container(
                key: const ValueKey('rapid-checkin-receipt'),
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.warningTint,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: c.warningText.withValues(alpha: 0.35),
                  ),
                ),
                child: JagaStatusDot(
                  label: _receiptMessage!,
                  color: c.warningText,
                ),
              ),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: residents.isEmpty
                  ? Center(
                      child: Text(
                        widget.controller.isPrivateScopeLocked
                            ? 'Daftar warga dikunci sampai sesi offline diverifikasi ulang.'
                            : 'Tidak ada warga pada daftar cakupan.',
                        style: tt.bodyMedium,
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView(
                      children: [
                        for (final person in residents)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Material(
                              color: _selectedIds.contains(person.id)
                                  ? c.brandTint.withValues(alpha: 0.5)
                                  : c.card,
                              borderRadius: BorderRadius.circular(18),
                              child: InkWell(
                                onTap: () {
                                  setState(() {
                                    if (_selectedIds.contains(person.id)) {
                                      _selectedIds.remove(person.id);
                                    } else {
                                      _selectedIds.add(person.id);
                                    }
                                  });
                                },
                                borderRadius: BorderRadius.circular(18),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(
                                      color: _selectedIds.contains(person.id)
                                          ? c.primary
                                          : c.borderHairline,
                                      width: _selectedIds.contains(person.id)
                                          ? 1.5
                                          : 1,
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Checkbox(
                                        value: _selectedIds.contains(person.id),
                                        onChanged: (_) {
                                          setState(() {
                                            if (_selectedIds.contains(
                                              person.id,
                                            )) {
                                              _selectedIds.remove(person.id);
                                            } else {
                                              _selectedIds.add(person.id);
                                            }
                                          });
                                        },
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              person.displayName,
                                              style: tt.titleMedium,
                                            ),
                                            Text(
                                              '${person.ageBand ?? "Usia belum dicatat"}, ${person.areaLabel}',
                                              style: tt.bodySmall,
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              whereaboutsLabel(
                                                person.whereabouts,
                                              ),
                                              style: tt.bodySmall,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('rapid-checkin-submit'),
                onPressed:
                    _selectedIds.isEmpty ||
                        widget.controller.isBusy ||
                        shelterSite == null
                    ? null
                    : () async {
                        final selected = _selectedIds.toList(growable: false);
                        final count = await widget.controller
                            .recordRapidCheckIn(
                              siteId: shelterSite.id,
                              residentIds: selected,
                            );
                        if (!mounted) return;
                        final error = widget.controller.lastError;
                        setState(() {
                          if (count > 0 && error == null) {
                            _selectedIds.clear();
                            _errorMessage = null;
                            _receiptMessage =
                                '$count individu tercatat di perangkat, menunggu sinkronisasi server.';
                          } else if (count > 0 && error != null) {
                            _receiptMessage =
                                '$count dari ${selected.length} individu tercatat di perangkat.';
                            _errorMessage = error;
                          } else {
                            _receiptMessage = null;
                            _errorMessage =
                                error ?? 'Catatan kedatangan gagal disimpan.';
                          }
                        });
                      },
                child: Text(
                  _selectedIds.isEmpty
                      ? 'Pilih individu yang terlihat fisik'
                      : 'Verifikasi kedatangan ${_selectedIds.length} individu',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QrOfflineTab extends StatelessWidget {
  const _QrOfflineTab({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          if (controller.isFixtureMode) ...[
            const JagaSimulationBanner(compact: true),
            const SizedBox(height: 12),
          ],
          if (controller.isDrillMode) ...[
            const JagaDrillBanner(compact: true),
            const SizedBox(height: 12),
          ],
          if (controller.isPrivateScopeLocked) ...[
            JagaPrivateScopeLockedBanner(
              leaseStatus: controller.session.leaseStatus,
              onReverify: () => controller.refreshBootstrap(),
            ),
            const SizedBox(height: 12),
          ],
          Text('Ekspor QR Offline', style: tt.headlineMedium),
          const SizedBox(height: 6),
          Text(
            'Gunakan estafet QR hanya saat internet terputus. Ekspor tidak menghapus antrean sebelum server mengirim tanda terima.',
            style: tt.bodyMedium,
          ),
          const SizedBox(height: 16),
          JagaSectionCard(
            child: Column(
              children: [
                Container(
                  width: 180,
                  height: 180,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.surfaceSecondary,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.borderControl),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.qr_code_2, size: 72, color: c.primary),
                      const SizedBox(height: 8),
                      Text(
                        'Pratinjau QR bertanda tangan',
                        style: tt.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                JagaStatusDot(
                  label:
                      '${controller.pendingCount} catatan lokal siap diestafetkan',
                  color: c.warningText,
                ),
                const SizedBox(height: 8),
                Text(
                  'QR nyata dibentuk dari payload Ed25519 tanpa data medis maupun NIK warga.',
                  style: tt.bodySmall,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
