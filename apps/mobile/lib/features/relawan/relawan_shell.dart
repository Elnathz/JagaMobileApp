import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../governance/governance_screen.dart';
import '../inbox/inbox_screen.dart';
import '../maps/volcano_map_screen.dart';
import '../qr/qr_relay_screen.dart';
import '../recovery/recovery_lifecycle_screen.dart';
import '../reports/report_detail_screen.dart';
import '../roads/road_report_screen.dart';
import '../shared_screens/shift_handover_screen.dart';
import '../shared_screens/sync_and_profile_screens.dart';

enum _PoskoStatusFilter { all, notAtShelter, atShelter, checkedOut, needsCheck }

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

  void _switchTab(int index) {
    if (_tabIndex == index) return;
    setState(() => _tabIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _VolunteerTasksTab(
        controller: widget.controller,
        onOpenMapTab: () => _switchTab(2),
      ),
      _ShelterRapidCheckInTab(
        controller: widget.controller,
        onOpenMapTab: () => _switchTab(2),
      ),
      VolcanoMapScreen(
        controller: widget.controller,
        isOperational: true,
      ),
      _QrOfflineTab(controller: widget.controller),
      ProfileScreen(
        controller: widget.controller,
        onBack: () => setState(() => _tabIndex = 0),
      ),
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
        onTap: _switchTab,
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
            label: 'Peta',
            icon: Icons.map_outlined,
            activeIcon: Icons.map,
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
  const _VolunteerTasksTab({
    required this.controller,
    required this.onOpenMapTab,
  });

  final AppController controller;
  final VoidCallback onOpenMapTab;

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

  String _taskNextStepHint(TaskView task, bool assistedConfirmed) {
    final st = task.status.toUpperCase();
    if (task.hasPendingLocalUpdate) {
      return 'Langkah saat ini: Tersimpan di HP. Tekan tombol Sinkron agar tercatat di server.';
    }
    return switch (st) {
      'ASSIGNED' =>
        'Langkah 1/3: Tekan "Mulai tugas" saat Anda bergerak menuju lokasi warga.',
      'IN_PROGRESS' => assistedConfirmed
          ? 'Langkah 2/3: Konfirmasi terbantu sudah tercatat. Lanjutkan "Catat hasil" setelah kunjungan selesai.'
          : 'Langkah 2/3: Temui warga, pilih "Konfirmasi terbantu" jika info sudah disampaikan, lalu "Catat hasil".',
      'OUTCOME_RECORDED' =>
        'Langkah 3/3: Hasil lapangan sudah dicatat dan menunggu pemeriksaan Koordinator.',
      'REVIEWED' => 'Tugas selesai diperiksa koordinator.',
      'CANCELLED' => 'Tugas dibatalkan oleh koordinator.',
      _ => 'Pantau status tugas pada daftar.',
    };
  }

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
    if (widget.controller.isTaskAssistanceConfirmed(task)) {
      setState(() {
        _errorMessage = null;
        _receiptMessage =
            'Konfirmasi terbantu untuk tugas ini sudah tercatat dan tidak perlu dikirim berulang.';
      });
      return;
    }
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
    final openRequests = controller.scopedHelpRequests
        .where((r) => r.status != 'RESOLVED' && r.status != 'CANCELLED')
        .toList(growable: false);
    final assignedCases = controller.recoveryCases
        .where(
          (rc) =>
              rc.assignedToMe ||
              rc.status == RecoveryCaseStatus.open ||
              rc.status == RecoveryCaseStatus.inProgress,
        )
        .toList(growable: false);
    final communityLabel =
        controller.session.communityLabel ?? 'Komunitas terdaftar';
    final latestReport = controller.latestReport;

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
                key: const ValueKey('relawan-open-recovery-lifecycle'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () {
                  Navigator.of(context).push(
                    jagaPageRoute<void>(
                      context,
                      RecoveryLifecycleScreen(
                        controller: controller,
                        initialTabIndex: 1,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.assignment_turned_in_outlined, size: 18),
                label: const Text('Kasus & fase pemulihan'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (tasks.isEmpty)
            JagaSectionCard(
              child: Text(
                controller.isPrivateScopeLocked
                    ? 'Daftar tugas dikunci sampai sesi offline diverifikasi ulang.'
                    : 'Belum ada tugas penugasan langsung pada akun ini. Cek permintaan bantuan atau kasus pemulihan di bawah.',
                style: tt.bodyMedium,
              ),
            )
          else
            for (final task in tasks)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _buildTaskCard(context, controller, task),
              ),
          OutlinedButton.icon(
            key: const ValueKey('volunteer-open-governance-button'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(44),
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
          const SizedBox(height: 10),
          JagaNearestVolcanoSection(
            key: const ValueKey('volunteer-volcano-section'),
            report: latestReport,
            volcanoes: controller.publicVolcanoes,
            sites: controller.publicSites,
            onRequestLocation: controller.requestOneShotLocation,
            onOpenDetail: () {
              if (latestReport == null) {
                widget.onOpenMapTab();
                return;
              }
              Navigator.of(context).push(
                jagaPageRoute<void>(
                  context,
                  ReportDetailScreen(
                    controller: controller,
                    report: latestReport,
                  ),
                ),
              );
            },
            onOpenMap: widget.onOpenMapTab,
          ),
          if (openRequests.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Permintaan Bantuan Warga (${openRequests.length})',
              style: tt.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final req in openRequests)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: JagaSectionCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      JagaStatusDot(
                        label: helpRequestStatusLabel(
                          req.status,
                          isLocalPending: req.isLocalPending,
                        ),
                        color: c.warningText,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        displayHouseholdCode(req.subjectLabel),
                        style: tt.titleMedium,
                      ),
                      Text(
                        switch (req.category.toUpperCase()) {
                          'TRANSPORT' => 'Transportasi evakuasi',
                          'MOBILITY' => 'Bantuan mobilitas / difabel',
                          'MEDICAL' => 'Kebutuhan medis',
                          'FOOD_WATER' => 'Logistik & air bersih',
                          _ => req.category,
                        },
                        style: tt.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
          ],
          if (assignedCases.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              'Kasus Tindak Lanjut (${assignedCases.length})',
              style: tt.titleMedium,
            ),
            const SizedBox(height: 8),
            for (final rc in assignedCases)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: JagaSectionCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      JagaStatusDot(
                        label: rc.status.label,
                        color: c.infoText,
                      ),
                      const SizedBox(height: 6),
                      Text(rc.subjectLabel, style: tt.titleMedium),
                      Text(
                        rc.assignedToMe
                            ? 'Ditugaskan kepada Anda · ketuk untuk catat progres'
                            : (rc.assigneeLabel ?? 'Perlu tindak lanjut lapangan'),
                        style: tt.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(context).push(
                            jagaPageRoute<void>(
                              context,
                              RecoveryLifecycleScreen(
                                controller: controller,
                                initialTabIndex: 1,
                              ),
                            ),
                          );
                        },
                        icon: const Icon(Icons.open_in_new, size: 16),
                        label: const Text('Buka detail tindak lanjut'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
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

  Widget _buildTaskCard(
    BuildContext context,
    AppController controller,
    TaskView task,
  ) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final assistedConfirmed = controller.isTaskAssistanceConfirmed(task);
    final isClosed =
        task.status == 'OUTCOME_RECORDED' ||
        task.status == 'REVIEWED' ||
        task.status == 'CANCELLED';

    return JagaSectionCard(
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
          Text(displayHouseholdCode(task.subjectLabel), style: tt.titleMedium),
          Text(
            '${subjectKindLabel(task.subjectKind)} · Pembaruan ${task.version}',
            style: tt.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            _taskNextStepHint(task, assistedConfirmed),
            style: tt.bodySmall?.copyWith(
              color: isClosed ? c.successText : c.textSecondary,
            ),
          ),
          if (!controller.isPrivateScopeLocked) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (task.status == 'ASSIGNED' && !task.hasPendingLocalUpdate)
                  ElevatedButton(
                    key: ValueKey('task-start-${task.id}'),
                    onPressed: controller.isBusy
                        ? null
                        : () => _handleStartTask(task),
                    child: const Text('Mulai tugas'),
                  ),
                if (task.status == 'IN_PROGRESS' && !task.hasPendingLocalUpdate)
                  OutlinedButton(
                    key: ValueKey('task-outcome-${task.id}'),
                    onPressed: controller.isBusy
                        ? null
                        : () => _openOutcomeSheet(context, task),
                    child: const Text('Catat hasil'),
                  ),
                if (task.kind == 'OUTREACH' && task.subjectKind == 'household')
                  assistedConfirmed
                      ? Chip(
                          key: ValueKey('task-assisted-done-${task.id}'),
                          avatar: Icon(
                            Icons.check_circle,
                            size: 16,
                            color: c.successText,
                          ),
                          label: const Text('Sudah dikonfirmasi terbantu'),
                          backgroundColor: c.successTint,
                        )
                      : OutlinedButton(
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
    );
  }
}

class _ShelterRapidCheckInTab extends StatefulWidget {
  const _ShelterRapidCheckInTab({
    required this.controller,
    required this.onOpenMapTab,
  });

  final AppController controller;
  final VoidCallback onOpenMapTab;

  @override
  State<_ShelterRapidCheckInTab> createState() =>
      _ShelterRapidCheckInTabState();
}

class _ShelterRapidCheckInTabState extends State<_ShelterRapidCheckInTab> {
  final Set<String> _selectedIds = {};
  String _query = '';
  String? _selectedSiteId;
  _PoskoStatusFilter _statusFilter = _PoskoStatusFilter.all;
  String? _receiptMessage;
  String? _errorMessage;

  bool _matchesFilter(ResidentView person, _PoskoStatusFilter filter) {
    return switch (filter) {
      _PoskoStatusFilter.all => true,
      _PoskoStatusFilter.notAtShelter =>
        person.whereabouts == WhereaboutsStatus.unknown ||
            person.whereabouts == WhereaboutsStatus.reportedHome ||
            person.whereabouts == WhereaboutsStatus.reportedElsewhere ||
            person.whereabouts == WhereaboutsStatus.reportedInTransit,
      _PoskoStatusFilter.atShelter =>
        person.whereabouts == WhereaboutsStatus.verifiedShelter ||
            person.whereabouts == WhereaboutsStatus.verifiedAssembly ||
            person.whereabouts == WhereaboutsStatus.verifiedDeparted,
      _PoskoStatusFilter.checkedOut =>
        person.whereabouts == WhereaboutsStatus.verifiedCheckedOut ||
            person.whereabouts == WhereaboutsStatus.verifiedReturned ||
            person.whereabouts == WhereaboutsStatus.verifiedElsewhere,
      _PoskoStatusFilter.needsCheck =>
        person.hasConflict ||
            person.hasPendingLocalEvent ||
            person.priorityBand == PriorityBand.urgentReview,
    };
  }

  (String label, Color color, Color tint) _residentBadge(
    BuildContext context,
    ResidentView person,
  ) {
    final c = context.jaga;
    if (person.hasConflict) {
      return ('Perlu cek perbedaan catatan', c.dangerText, c.dangerTint);
    }
    if (person.hasPendingLocalEvent) {
      return ('Menunggu terkirim ke server', c.warningText, c.warningTint);
    }
    return switch (person.whereabouts) {
      WhereaboutsStatus.verifiedShelter => (
        'Sudah di posko',
        c.successText,
        c.successTint,
      ),
      WhereaboutsStatus.verifiedAssembly => (
        'Di titik kumpul',
        c.infoText,
        c.infoTint,
      ),
      WhereaboutsStatus.verifiedCheckedOut ||
      WhereaboutsStatus.verifiedReturned => (
        whereaboutsLabel(person.whereabouts),
        c.warningText,
        c.warningTint,
      ),
      WhereaboutsStatus.reportedInTransit ||
      WhereaboutsStatus.reportedHome ||
      WhereaboutsStatus.reportedElsewhere => (
        whereaboutsLabel(person.whereabouts),
        c.infoText,
        c.infoTint,
      ),
      _ => ('Belum di posko', c.neutralText, c.neutralTint),
    };
  }

  String _siteNameFor(List<SiteView> sites, String? siteId) {
    if (siteId == null || siteId.trim().isEmpty) {
      return 'Lokasi posko belum tercatat';
    }
    final found = sites.where((s) => s.id == siteId).firstOrNull;
    return found != null
        ? 'Lokasi: ${displaySiteName(found.name)}'
        : 'Lokasi: Posko terdaftar';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final controller = widget.controller;
    final shelterSites = controller.publicSites
        .where((s) => s.kind == SiteKind.shelter)
        .toList(growable: false);
    final activeShelter =
        shelterSites.where((s) => s.id == _selectedSiteId).firstOrNull ??
        shelterSites.firstOrNull;
    final allResidents = List<ResidentView>.from(controller.scopedResidents)
      ..sort((a, b) {
        final ownArea = controller.session.areaId;
        if (ownArea != null) {
          final aOwn = a.areaId == ownArea ? 0 : 1;
          final bOwn = b.areaId == ownArea ? 0 : 1;
          if (aOwn != bOwn) return aOwn.compareTo(bOwn);
        }
        return 0;
      });
    final filteredResidents = allResidents
        .where((r) {
          if (!_matchesFilter(r, _statusFilter)) return false;
          if (_query.trim().isEmpty) return true;
          final q = _query.toLowerCase();
          return r.displayName.toLowerCase().contains(q) ||
              r.areaLabel.toLowerCase().contains(q) ||
              _siteNameFor(controller.publicSites, r.verifiedSiteId)
                  .toLowerCase()
                  .contains(q);
        })
        .toList(growable: false);
    final latestReport = controller.latestReport;

    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              children: [
                if (controller.isFixtureMode) ...[
                  const JagaSimulationBanner(compact: true),
                  const SizedBox(height: 6),
                ],
                if (controller.isDrillMode) ...[
                  const JagaDrillBanner(compact: true),
                  const SizedBox(height: 10),
                ],
                if (controller.isPrivateScopeLocked) ...[
                  JagaPrivateScopeLockedBanner(
                    leaseStatus: controller.session.leaseStatus,
                    onReverify: () => controller.refreshBootstrap(),
                  ),
                  const SizedBox(height: 10),
                ],
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Rapid Check-In', style: tt.headlineMedium),
                          Text(
                            activeShelter != null
                                ? 'Titik aktif: ${displaySiteName(activeShelter.name)}'
                                : controller.roleDisplayName,
                            style: tt.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton.outlined(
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
                            builder: (_) =>
                                SyncCenterScreen(controller: controller),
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
                const SizedBox(height: 8),
                const SizedBox(height: 6),
                JagaStatusDot(
                  label: controller.canVerifyWhereabouts
                      ? 'Pilih hanya individu yang terlihat secara fisik di posko. Setiap orang direkam terpisah.'
                      : 'Pilih warga yang hadir di lokasi. Relawan dapat mengirim laporan kehadiran awal untuk ditinjau petugas posko.',
                  color: c.primary,
                  textStyle: tt.bodySmall?.copyWith(color: c.textSecondary),
                ),
                const SizedBox(height: 6),
                TextField(
                  key: const ValueKey('posko-resident-search'),
                  onChanged: (v) => setState(() => _query = v),
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Cari nama warga, wilayah RT, atau nama posko',
                  ),
                ),
                const SizedBox(height: 6),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final item in [
                        (
                          _PoskoStatusFilter.all,
                          'Semua (${allResidents.length})',
                        ),
                        (
                          _PoskoStatusFilter.notAtShelter,
                          'Belum di posko (${allResidents.where((r) => _matchesFilter(r, _PoskoStatusFilter.notAtShelter)).length})',
                        ),
                        (
                          _PoskoStatusFilter.atShelter,
                          'Sudah di posko (${allResidents.where((r) => _matchesFilter(r, _PoskoStatusFilter.atShelter)).length})',
                        ),
                        (
                          _PoskoStatusFilter.checkedOut,
                          'Keluar / Pulang (${allResidents.where((r) => _matchesFilter(r, _PoskoStatusFilter.checkedOut)).length})',
                        ),
                        (
                          _PoskoStatusFilter.needsCheck,
                          'Perlu cek (${allResidents.where((r) => _matchesFilter(r, _PoskoStatusFilter.needsCheck)).length})',
                        ),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            key: ValueKey('posko-filter-${item.$1.name}'),
                            label: Text(item.$2),
                            selected: _statusFilter == item.$1,
                            onSelected: (_) =>
                                setState(() => _statusFilter = item.$1),
                          ),
                        ),
                    ],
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
                if (filteredResidents.isEmpty)
                  JagaSectionCard(
                    child: Text(
                      controller.isPrivateScopeLocked
                          ? 'Daftar warga dikunci sampai sesi offline diverifikasi ulang.'
                          : 'Tidak ada warga pada saringan status atau pencarian ini.',
                      style: tt.bodyMedium,
                      textAlign: TextAlign.center,
                    ),
                  )
                else
                  for (final person in filteredResidents) ...[
                    Builder(
                      builder: (context) {
                        final badge = _residentBadge(context, person);
                        final isSelected = _selectedIds.contains(person.id);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Material(
                            color: isSelected
                                ? c.brandTint.withValues(alpha: 0.5)
                                : c.card,
                            borderRadius: BorderRadius.circular(18),
                            child: InkWell(
                              onTap: () {
                                setState(() {
                                  if (isSelected) {
                                    _selectedIds.remove(person.id);
                                  } else {
                                    _selectedIds.add(person.id);
                                  }
                                });
                              },
                              borderRadius: BorderRadius.circular(18),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(
                                    color: isSelected
                                        ? c.primary
                                        : c.borderHairline,
                                    width: isSelected ? 1.5 : 1,
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Checkbox(
                                      value: isSelected,
                                      visualDensity: VisualDensity.compact,
                                      onChanged: (_) {
                                        setState(() {
                                          if (isSelected) {
                                            _selectedIds.remove(person.id);
                                          } else {
                                            _selectedIds.add(person.id);
                                          }
                                        });
                                      },
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  person.displayName,
                                                  style: tt.titleMedium,
                                                ),
                                              ),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 3,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: badge.$3,
                                                  borderRadius:
                                                      BorderRadius.circular(8),
                                                ),
                                                child: Text(
                                                  badge.$1,
                                                  style: tt.labelSmall
                                                      ?.copyWith(
                                                        color: badge.$2,
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${person.ageBand ?? "Usia belum dicatat"} · ${person.areaLabel} · ${_siteNameFor(controller.publicSites, person.verifiedSiteId)}',
                                            style: tt.bodySmall?.copyWith(
                                              color:
                                                  person.verifiedSiteId != null
                                                  ? c.primary
                                                  : c.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                if (shelterSites.length > 1) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('posko-site-selector'),
                    initialValue: activeShelter?.id,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Pilih lokasi posko pencatatan',
                    ),
                    items: [
                      for (final s in shelterSites)
                        DropdownMenuItem(
                          value: s.id,
                          child: Text(displaySiteName(s.name)),
                        ),
                    ],
                    onChanged: (v) => setState(() => _selectedSiteId = v),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 44),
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
                      label: const Text('Laporan Jalan'),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(48, 44),
                      ),
                      onPressed: () {
                        Navigator.of(context).push(
                          jagaPageRoute<void>(
                            context,
                            RecoveryLifecycleScreen(
                              controller: controller,
                              initialTabIndex: 0,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(
                        Icons.assignment_turned_in_outlined,
                        size: 18,
                      ),
                      label: const Text('Kesiapsiagaan & Pemulihan'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                JagaNearestVolcanoSection(
                  key: const ValueKey('posko-volcano-section'),
                  report: latestReport,
                  volcanoes: controller.publicVolcanoes,
                  sites: controller.publicSites,
                  onRequestLocation: controller.requestOneShotLocation,
                  onOpenDetail: () {
                    if (latestReport == null) {
                      widget.onOpenMapTab();
                      return;
                    }
                    Navigator.of(context).push(
                      jagaPageRoute<void>(
                        context,
                        ReportDetailScreen(
                          controller: controller,
                          report: latestReport,
                        ),
                      ),
                    );
                  },
                  onOpenMap: widget.onOpenMapTab,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!controller.canVerifyWhereabouts &&
                    _selectedIds.isNotEmpty &&
                    activeShelter != null) ...[
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonal(
                      key: const ValueKey('posko-initial-report-submit'),
                      onPressed: controller.isBusy
                          ? null
                          : () async {
                              final selected = _selectedIds.toList(
                                growable: false,
                              );
                              final count = await controller.reportPoskoArrival(
                                siteId: activeShelter.id,
                                residentIds: selected,
                              );
                              if (!mounted) return;
                              final error = controller.lastError;
                              setState(() {
                                if (count > 0 && error == null) {
                                  _selectedIds.clear();
                                  _errorMessage = null;
                                  _receiptMessage =
                                      '$count laporan kehadiran awal tersimpan di perangkat untuk ditinjau petugas posko.';
                                } else {
                                  _receiptMessage = null;
                                  _errorMessage =
                                      error ??
                                      'Laporan kehadiran awal gagal disimpan.';
                                }
                              });
                            },
                      child: Text(
                        'Catat kehadiran awal (${_selectedIds.length} warga)',
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    key: const ValueKey('rapid-checkin-submit'),
                    onPressed:
                        _selectedIds.isEmpty ||
                            controller.isBusy ||
                            activeShelter == null
                        ? null
                        : () async {
                            final selected = _selectedIds.toList(
                              growable: false,
                            );
                            final count = await controller.recordRapidCheckIn(
                              siteId: activeShelter.id,
                              residentIds: selected,
                            );
                            if (!mounted) return;
                            final error = controller.lastError;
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
                                    error ??
                                    'Catatan kedatangan gagal disimpan.';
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
        ],
      ),
    );
  }
}

class _QrOfflineTab extends StatelessWidget {
  const _QrOfflineTab({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return QrRelayPanel(controller: controller);
  }
}
