import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/maps/geo_math.dart';
import '../../core/maps/position_source.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../governance/governance_screen.dart';
import '../maps/volcano_map_screen.dart';
import '../recovery/recovery_lifecycle_screen.dart';
import '../reports/report_detail_screen.dart';
import '../roads/road_report_screen.dart';
import '../shared_screens/shift_handover_screen.dart';
import '../shared_screens/sync_and_profile_screens.dart';
import 'coordinator_outreach_widgets.dart';
import 'reporting_csv_screen.dart';
import 'roster_accounts_screen.dart';

class KoordinatorShell extends StatefulWidget {
  const KoordinatorShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<KoordinatorShell> createState() => _KoordinatorShellState();
}

class _KoordinatorShellState extends State<KoordinatorShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      _CoordinatorSummaryTab(
        controller: widget.controller,
        onSwitchTab: (i) => setState(() => _tabIndex = i),
      ),
      _CoordinatorRosterTab(controller: widget.controller),
      _CoordinatorOperationTab(controller: widget.controller),
      VolcanoMapScreen(controller: widget.controller, isOperational: true),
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
          key: ValueKey('koordinator-tab-$_tabIndex'),
          child: pages[_tabIndex],
        ),
      ),
      bottomNavigationBar: JagaFloatingNavBar(
        currentIndex: _tabIndex,
        onTap: (i) => setState(() => _tabIndex = i),
        items: const [
          JagaNavItem(
            label: 'Beranda',
            icon: Icons.dashboard_outlined,
            activeIcon: Icons.dashboard,
          ),
          JagaNavItem(
            label: 'Warga',
            icon: Icons.people_outline,
            activeIcon: Icons.people,
          ),
          JagaNavItem(
            label: 'Operasi',
            icon: Icons.shield_outlined,
            activeIcon: Icons.shield,
          ),
          JagaNavItem(
            label: 'Peta',
            icon: Icons.map_outlined,
            activeIcon: Icons.map,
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

/// WBS 2.11: Coordinator summary dashboard, RT coverage breakdown, and
/// online-only cycle lifecycle management (open / supersede / close).
class _CoordinatorSummaryTab extends StatefulWidget {
  const _CoordinatorSummaryTab({
    required this.controller,
    required this.onSwitchTab,
  });

  final AppController controller;
  final ValueChanged<int> onSwitchTab;

  @override
  State<_CoordinatorSummaryTab> createState() => _CoordinatorSummaryTabState();
}

class _CoordinatorSummaryTabState extends State<_CoordinatorSummaryTab> {
  String? _cycleFeedback;
  String? _cycleError;
  bool _isLocatingNearest = false;
  GeoFixResult? _lastLocationFix;
  String? _locationNotice;

  Future<void> _detectNearestVolcano() async {
    if (_isLocatingNearest) return;
    setState(() {
      _isLocatingNearest = true;
      _locationNotice = null;
    });
    try {
      final result = await widget.controller.requestOneShotLocation();
      if (!mounted) return;
      if (!result.hasFix) {
        setState(() {
          _lastLocationFix = result;
          _locationNotice = switch (result.status) {
            GeoFixStatus.permissionDenied ||
            GeoFixStatus.permissionDeniedForever =>
              'Izin lokasi ditolak. Pilih gunung secara manual.',
            GeoFixStatus.serviceDisabled =>
              'GPS perangkat nonaktif. Aktifkan GPS atau pilih gunung manual.',
            _ => 'Lokasi sementara tidak tersedia. Pilih gunung manual.',
          };
        });
        return;
      }
      final fix = result.fix!;
      final nearest = widget.controller.selectNearestVolcano(result);
      setState(() {
        _lastLocationFix = result;
        if (nearest != null) {
          final nearestMeters = haversineMeters(
            fromLatitude: fix.latitude,
            fromLongitude: fix.longitude,
            toLatitude: nearest.latitude!,
            toLongitude: nearest.longitude!,
          );
          _locationNotice =
              '${nearest.name} paling dekat, sekitar ${(nearestMeters / 1000).toStringAsFixed(1)} km dalam garis lurus.';
        } else {
          _locationNotice =
              'Koordinat gunung terverifikasi belum tersedia untuk menghitung jarak.';
        }
      });
    } finally {
      if (mounted) setState(() => _isLocatingNearest = false);
    }
  }

  Future<void> _openVolcanoPicker() async {
    final volcanoes = widget.controller.publicVolcanoes;
    if (volcanoes.isEmpty) return;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final searchCtrl = TextEditingController();
    final picked = await showModalBottomSheet<String?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final matches = volcanoes
              .where((v) => q.isEmpty || v.name.toLowerCase().contains(q))
              .toList(growable: false);
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheetContext).size.height * 0.72,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Pilih Gunung Api (MAGMA)', style: tt.titleLarge),
                    const SizedBox(height: 8),
                    TextField(
                      controller: searchCtrl,
                      onChanged: (_) => setSheetState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'Cari nama gunung (mis. Merapi, Semeru)',
                        prefixIcon: Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: matches.length,
                        separatorBuilder: (_, _) =>
                            Divider(color: c.borderHairline, height: 1),
                        itemBuilder: (_, i) {
                          final v = matches[i];
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(v.name),
                            subtitle: v.coordsVerified
                                ? Text(
                                    'Koordinat terverifikasi PVMBG',
                                    style: tt.bodySmall,
                                  )
                                : null,
                            trailing:
                                v.id == widget.controller.preferredVolcanoId
                                ? Icon(Icons.check, color: c.primary)
                                : null,
                            onTap: () => Navigator.of(sheetContext).pop(v.id),
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    searchCtrl.dispose();
    if (picked != null && mounted) {
      widget.controller.selectVolcano(picked);
    }
  }

  Future<void> _handleOpenCycle() async {
    final report = widget.controller.latestReport;
    if (report == null) {
      setState(() {
        _cycleError = 'Belum ada versi laporan untuk membuka siklus informasi.';
        _cycleFeedback = null;
      });
      return;
    }
    final res = await widget.controller.openCycle(reportVersionId: report.id);
    if (!mounted) return;
    setState(() {
      if (res != null) {
        _cycleFeedback =
            'Siklus informasi baru berhasil dibuka (pembaruan ke-${res.version}).';
        _cycleError = null;
      } else {
        _cycleError =
            widget.controller.lastError ?? 'Gagal membuka siklus informasi.';
        _cycleFeedback = null;
      }
    });
  }

  Future<void> _handleSupersedeCycle(CycleView cycle) async {
    final reportId =
        widget.controller.latestReport?.id ?? cycle.reportVersionId;
    final res = await widget.controller.supersedeCycle(
      cycle: cycle,
      reportVersionId: reportId,
    );
    if (!mounted) return;
    setState(() {
      if (res != null) {
        _cycleFeedback =
            'Siklus informasi berhasil diperbarui (pembaruan ke-${res.version}).';
        _cycleError = null;
      } else {
        _cycleError =
            widget.controller.lastError ?? 'Gagal memperbarui siklus.';
        _cycleFeedback = null;
      }
    });
  }

  Future<void> _handleCloseCycle(CycleView cycle) async {
    final res = await widget.controller.closeCycle(
      cycle: cycle,
      reason: 'Ditutup oleh koordinator via aplikasi',
    );
    if (!mounted) return;
    setState(() {
      if (res != null) {
        _cycleFeedback = 'Siklus informasi berhasil ditutup.';
        _cycleError = null;
      } else {
        _cycleError = widget.controller.lastError ?? 'Gagal menutup siklus.';
        _cycleFeedback = null;
      }
    });
  }

  AnimationStyle _summaryMotion(BuildContext context) => AnimationStyle(
    duration: JagaMotionScope.duration(context, 160),
    reverseDuration: JagaMotionScope.duration(context, 160),
  );

  void _openHelpRequests() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) =>
            CoordinatorHelpAndTasksScreen(controller: widget.controller),
      ),
    );
  }

  Future<void> _openCycleManagement() async {
    final controller = widget.controller;
    if (!controller.canManageOperation || controller.isBusy) return;
    final viewed = controller.activeCycle;
    final viewedReportId = controller.latestReport?.id;
    final session = controller.session;
    final mode = controller.activeAppMode;
    bool canAct() {
      final current = controller.activeCycle;
      final active = controller.session;
      return mounted &&
          controller.canManageOperation &&
          !controller.isBusy &&
          active.accountId == session.accountId &&
          active.membershipId == session.membershipId &&
          active.communityId == session.communityId &&
          active.scopeEpoch == session.scopeEpoch &&
          active.dataMode == session.dataMode &&
          controller.activeAppMode == mode &&
          controller.latestReport?.id == viewedReportId &&
          viewed?.id == current?.id &&
          viewed?.version == current?.version &&
          viewed?.status == current?.status &&
          viewed?.reportVersionId == current?.reportVersionId;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      sheetAnimationStyle: _summaryMotion(context),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => AnimatedBuilder(
          animation: controller,
          builder: (context, _) {
            final tt = Theme.of(context).textTheme;
            final c = context.jaga;
            final available = canAct();
            Future<void> run(Future<void> Function() action) async {
              if (!sheetContext.mounted || !canAct()) return;
              await action();
              if (sheetContext.mounted) setSheetState(() {});
            }

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
                child: SizedBox(
                  width: double.infinity,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Kelola siklus', style: tt.headlineSmall),
                      const SizedBox(height: 8),
                      Text(
                        viewed == null
                            ? 'Belum ada siklus informasi aktif.'
                            : 'Siklus informasi aktif.',
                        style: tt.bodyMedium,
                      ),
                      Text(
                        controller.isFixtureMode
                            ? 'Perubahan di sini tidak dikirim ke server.'
                            : 'Pengelolaan siklus memerlukan koneksi internet.',
                        style: tt.bodySmall,
                      ),
                      if (!available && !controller.isBusy)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Data berubah atau akses tidak tersedia. Tutup dan buka kembali bagian ini.',
                          ),
                        ),
                      if (_cycleError != null)
                        _InlineNoticeBanner(
                          key: const ValueKey('coordinator-cycle-error'),
                          message: _cycleError!,
                          color: c.dangerText,
                          background: c.dangerTint,
                        ),
                      if (_cycleFeedback != null)
                        _InlineNoticeBanner(
                          key: const ValueKey('coordinator-cycle-receipt'),
                          message: _cycleFeedback!,
                          color: c.successText,
                          background: c.successTint,
                        ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (viewed == null)
                            FilledButton(
                              key: const ValueKey('cycle-open-button'),
                              onPressed: available && viewedReportId != null
                                  ? () => run(_handleOpenCycle)
                                  : null,
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 48),
                              ),
                              child: const Text('Buka siklus baru'),
                            )
                          else ...[
                            OutlinedButton(
                              key: const ValueKey('cycle-supersede-button'),
                              onPressed: available
                                  ? () =>
                                        run(() => _handleSupersedeCycle(viewed))
                                  : null,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              child: const Text('Perbarui siklus'),
                            ),
                            OutlinedButton(
                              key: const ValueKey('cycle-close-button'),
                              onPressed: !available
                                  ? null
                                  : () async {
                                      final confirm = await showDialog<bool>(
                                        context: sheetContext,
                                        animationStyle: _summaryMotion(
                                          sheetContext,
                                        ),
                                        builder: (dialogContext) => AlertDialog(
                                          scrollable: true,
                                          title: const Text(
                                            'Tutup siklus informasi?',
                                          ),
                                          content: const Text(
                                            'Konfirmasi baru tidak lagi diterima untuk siklus ini. Catatan yang sudah diterima tetap tersimpan.',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.of(
                                                dialogContext,
                                              ).pop(false),
                                              style: TextButton.styleFrom(
                                                minimumSize: const Size(48, 48),
                                              ),
                                              child: const Text('Batal'),
                                            ),
                                            FilledButton(
                                              key: const ValueKey(
                                                'cycle-close-confirm',
                                              ),
                                              onPressed: () => Navigator.of(
                                                dialogContext,
                                              ).pop(true),
                                              style: FilledButton.styleFrom(
                                                minimumSize: const Size(48, 48),
                                              ),
                                              child: const Text(
                                                'Ya, tutup siklus',
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirm == true) {
                                        await run(
                                          () => _handleCloseCycle(viewed),
                                        );
                                      }
                                    },
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 48),
                              ),
                              child: const Text('Tutup siklus'),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final dash = controller.dashboard;
    final cycle = controller.activeCycle;
    final op = controller.activeOperation;
    final preferredVolcanoId = controller.preferredVolcanoId ?? op?.volcanoId;
    final activeVolcano = controller.publicVolcanoes
        .where((v) => v.id == preferredVolcanoId)
        .firstOrNull;
    final report = activeVolcano == null
        ? controller.latestReport
        : controller.currentReports
              .where((r) => r.volcanoId == activeVolcano.id)
              .firstOrNull;
    double? volcanoDistanceKm;
    if (_lastLocationFix?.hasFix == true &&
        activeVolcano != null &&
        activeVolcano.coordsVerified &&
        activeVolcano.latitude != null &&
        activeVolcano.longitude != null) {
      final fix = _lastLocationFix!.fix!;
      volcanoDistanceKm =
          haversineMeters(
            fromLatitude: fix.latitude,
            fromLongitude: fix.longitude,
            toLatitude: activeVolcano.latitude!,
            toLongitude: activeVolcano.longitude!,
          ) /
          1000.0;
    }
    final residents = controller.scopedResidents;
    final hasDashboard =
        !controller.isPrivateScopeLocked &&
        dash.asOfUtc != null &&
        dash.dataMode == controller.session.dataMode &&
        dash.appMode == controller.activeAppMode;
    final communityLabel =
        controller.session.communityLabel ?? 'Komunitas terdaftar';

    final householdsByArea = <String, List<HouseholdView>>{};
    final namesByHousehold = <String, List<String>>{};
    var registeredHouseholds = 0;
    var confirmedHouseholds = 0;
    var pendingHouseholds = 0;
    if (hasDashboard && cycle != null) {
      for (final household in controller.households) {
        if (!household.active) continue;
        registeredHouseholds++;
        (householdsByArea[household.areaLabel] ??= []).add(household);
        if (household.acknowledgedCurrentCycle) {
          confirmedHouseholds++;
        }
        if (household.hasPendingLocalAck) {
          pendingHouseholds++;
        }
      }
      for (final resident in residents) {
        final name = resident.displayName.trim();
        if (resident.active && name.isNotEmpty) {
          (namesByHousehold[resident.householdId] ??= []).add(name);
        }
      }
    }
    final unconfirmedHouseholds = registeredHouseholds - confirmedHouseholds;

    final whereaboutsCounts = <WhereaboutsStatus, int>{};
    for (final resident in residents) {
      if (!resident.active) continue;
      whereaboutsCounts.update(
        resident.whereabouts,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
    }

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          if (controller.isFixtureMode) ...[
            const JagaSimulationBanner(compact: true),
            const SizedBox(height: 10),
          ],
          if (controller.isPrivateScopeLocked) ...[
            JagaPrivateScopeLockedBanner(
              leaseStatus: controller.session.leaseStatus,
              onReverify: () => controller.refreshBootstrap(),
            ),
            const SizedBox(height: 10),
          ],
          if (controller.isDrillMode) ...[
            const JagaDrillBanner(
              key: ValueKey('coordinator-summary-drill-banner'),
              compact: true,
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
                    Text(
                      controller.session.role == UserRole.koordinatorRt
                          ? 'Ringkasan RT'
                          : 'Ringkasan desa',
                      style: tt.headlineMedium,
                    ),
                    Text(controller.roleDisplayName, style: tt.bodySmall),
                  ],
                ),
              ),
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
          const SizedBox(height: 16),
          if (report == null) ...[
            JagaSectionCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    activeVolcano?.name ?? 'Informasi gunung api',
                    style: tt.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  JagaStatusDot(
                    label:
                        activeVolcano?.latestLevelRaw ??
                        'Status resmi belum tersedia',
                    color: volcanoLevelPalette(
                      c,
                      activeVolcano?.latestLevelRaw,
                    ).$2,
                  ),
                  const Text('Laporan PVMBG belum tersedia di JAGA.'),
                  if (activeVolcano != null &&
                      activeVolcano.activityCheckedAtUtc != null)
                    Text(
                      volcanoActivityTime(activeVolcano),
                      style: tt.bodySmall,
                    ),
                  JagaSourceFooter(
                    sourceText: activeVolcano?.dataMode == DataMode.live
                        ? 'MAGMA Indonesia, PVMBG'
                        : null,
                  ),
                ],
              ),
            ),
          ] else ...[
            JagaVolcanoCard(
              report: report,
              distanceKm:
                  volcanoDistanceKm ??
                  controller.volcanoDistancesKm[report.volcanoId],
              onOpenDetail: () => Navigator.of(context).push(
                jagaPageRoute<void>(
                  context,
                  ReportDetailScreen(controller: controller, report: report),
                ),
              ),
            ),
          ],
          if (controller.publicVolcanoes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('coordinator-detect-nearest-volcano'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 44),
                  ),
                  onPressed: _isLocatingNearest ? null : _detectNearestVolcano,
                  icon: Icon(
                    _isLocatingNearest
                        ? Icons.hourglass_top
                        : Icons.my_location_outlined,
                    size: 16,
                  ),
                  label: Text(
                    _isLocatingNearest
                        ? 'Mencari lokasi...'
                        : 'Deteksi gunung terdekat',
                  ),
                ),
                if (controller.publicVolcanoes.length > 1)
                  OutlinedButton.icon(
                    key: const ValueKey('coordinator-pick-volcano'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 44),
                    ),
                    onPressed: _openVolcanoPicker,
                    icon: const Icon(Icons.terrain_outlined, size: 16),
                    label: const Text('Ganti gunung'),
                  ),
              ],
            ),
            if (_locationNotice != null) ...[
              const SizedBox(height: 6),
              Text(
                _locationNotice!,
                style: tt.bodySmall?.copyWith(color: c.textSecondary),
              ),
            ],
          ],
          const SizedBox(height: 16),
          if (!hasDashboard)
            Text('Ringkasan belum tersedia.', style: tt.bodyMedium)
          else ...[
            JagaSectionCard(
              key: const ValueKey('coordinator-attention'),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Perlu ditangani', style: tt.titleLarge),
                  const SizedBox(height: 6),
                  Text(
                    dash.openHelpRequests == 0
                        ? 'Tidak ada permintaan bantuan yang terbuka.'
                        : '${dash.openHelpRequests} permintaan bantuan masih terbuka',
                    style: tt.titleMedium?.copyWith(
                      color: dash.openHelpRequests > 0 ? c.warningText : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  FilledButton(
                    key: const ValueKey('coordinator-help'),
                    onPressed: _openHelpRequests,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    child: const Text('Lihat bantuan'),
                  ),
                  if (dash.activeTasks > 0 || dash.localPendingEvents > 0) ...[
                    const SizedBox(height: 8),
                    Text(
                      [
                        if (dash.activeTasks > 0)
                          '${dash.activeTasks} tugas masih berjalan',
                        if (dash.localPendingEvents > 0)
                          '${dash.localPendingEvents} catatan belum terkirim',
                      ].join(' · '),
                      style: tt.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            JagaSectionCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Penerimaan informasi', style: tt.titleLarge),
                      if (registeredHouseholds > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: unconfirmedHouseholds == 0
                                ? c.successTint
                                : c.brandTint,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '$confirmedHouseholds/$registeredHouseholds (${((confirmedHouseholds / registeredHouseholds) * 100).round()}%)',
                            style: tt.labelSmall?.copyWith(
                              color: unconfirmedHouseholds == 0
                                  ? c.successText
                                  : c.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (cycle == null)
                    Text(
                      'Belum ada siklus informasi aktif.',
                      style: tt.bodyMedium,
                    )
                  else if (registeredHouseholds == 0)
                    Text(
                      'Daftar keluarga belum tersedia.',
                      style: tt.bodyMedium,
                    )
                  else ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: confirmedHouseholds / registeredHouseholds,
                        minHeight: 8,
                        backgroundColor: c.neutralTint,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          unconfirmedHouseholds == 0
                              ? c.successText
                              : c.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _MetricSummaryChip(
                          count: '$confirmedHouseholds',
                          label: 'Sudah konfirmasi',
                          foreground: c.successText,
                          background: c.successTint,
                        ),
                        _MetricSummaryChip(
                          count: '$unconfirmedHouseholds',
                          label: 'Belum konfirmasi',
                          foreground: unconfirmedHouseholds > 0
                              ? c.warningText
                              : c.textSecondary,
                          background: unconfirmedHouseholds > 0
                              ? c.warningTint
                              : c.neutralTint,
                        ),
                        if (pendingHouseholds > 0)
                          _MetricSummaryChip(
                            count: '$pendingHouseholds',
                            label: 'Menunggu terkirim',
                            foreground: c.warningText,
                            background: c.warningTint,
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '$confirmedHouseholds dari $registeredHouseholds keluarga terdaftar sudah mengonfirmasi',
                      style: tt.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                  if (householdsByArea.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Theme(
                      data: Theme.of(
                        context,
                      ).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        key: const ValueKey('coordinator-rt-details'),
                        title: Text('Rincian per RT', style: tt.titleSmall),
                        subtitle: Text(
                          '${householdsByArea.length} wilayah dalam cakupan',
                          style: tt.bodySmall?.copyWith(color: c.textSecondary),
                        ),
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(top: 6),
                        expansionAnimationStyle: _summaryMotion(context),
                        children: [
                          for (final entry in householdsByArea.entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _InformationArea(
                                label: entry.key,
                                households: entry.value,
                                namesByHousehold: namesByHousehold,
                                motion: _summaryMotion(context),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (controller.canManageOperation) ...[
                    const SizedBox(height: 6),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton(
                        key: const ValueKey('coordinator-manage-cycle'),
                        onPressed: controller.isBusy
                            ? null
                            : _openCycleManagement,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 48),
                        ),
                        child: const Text('Kelola siklus'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            JagaSectionCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Operasi evakuasi', style: tt.titleLarge),
                      if (op != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: op.status.toUpperCase() == 'OPEN'
                                ? c.brandTint
                                : c.neutralTint,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            switch (op.status.toUpperCase()) {
                              'DRAFT' => 'Draf',
                              'OPEN' => 'Sedang berjalan',
                              'CLOSED' => 'Sudah ditutup',
                              _ => 'Belum diketahui',
                            },
                            style: tt.labelSmall?.copyWith(
                              color: op.status.toUpperCase() == 'OPEN'
                                  ? c.primary
                                  : c.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (op == null)
                    Text(
                      'Belum ada operasi evakuasi aktif.',
                      style: tt.bodyMedium,
                    )
                  else ...[
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _MetricSummaryChip(
                          count: '${op.targetPersonCount}',
                          label: 'Warga sasaran',
                          foreground: c.textPrimary,
                          background: c.neutralTint,
                        ),
                        _MetricSummaryChip(
                          count:
                              '${whereaboutsCounts[WhereaboutsStatus.verifiedShelter] ?? 0}',
                          label: 'Di posko',
                          foreground: c.successText,
                          background: c.successTint,
                        ),
                        _MetricSummaryChip(
                          count:
                              '${whereaboutsCounts[WhereaboutsStatus.unknown] ?? 0}',
                          label: 'Belum diketahui',
                          foreground:
                              (whereaboutsCounts[WhereaboutsStatus.unknown] ??
                                      0) >
                                  0
                              ? c.warningText
                              : c.textSecondary,
                          background:
                              (whereaboutsCounts[WhereaboutsStatus.unknown] ??
                                      0) >
                                  0
                              ? c.warningTint
                              : c.neutralTint,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${op.targetPersonCount} warga dalam daftar operasi · ${whereaboutsCounts[WhereaboutsStatus.verifiedShelter] ?? 0} warga terverifikasi di posko',
                      style: tt.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                    Theme(
                      data: Theme.of(
                        context,
                      ).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        title: Text('Rincian operasi', style: tt.titleSmall),
                        tilePadding: EdgeInsets.zero,
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        expansionAnimationStyle: _summaryMotion(context),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  displayOperationTitle(op.authorityRef),
                                  style: tt.titleMedium,
                                ),
                                Text(
                                  displayOperationAuthorityLine(
                                    op.authorityRef,
                                    op.authoritySource,
                                  ),
                                  style: tt.bodySmall,
                                ),
                                if (whereaboutsCounts.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    'Keberadaan warga dalam cakupan akun',
                                    style: tt.bodySmall,
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 14,
                                    runSpacing: 12,
                                    children: [
                                      _BucketCount(
                                        label: 'Terverifikasi di posko',
                                        count:
                                            whereaboutsCounts[WhereaboutsStatus
                                                .verifiedShelter] ??
                                            0,
                                      ),
                                      _BucketCount(
                                        label: 'Titik kumpul',
                                        count:
                                            whereaboutsCounts[WhereaboutsStatus
                                                .verifiedAssembly] ??
                                            0,
                                      ),
                                      _BucketCount(
                                        label: 'Berangkat',
                                        count:
                                            whereaboutsCounts[WhereaboutsStatus
                                                .verifiedDeparted] ??
                                            0,
                                      ),
                                      _BucketCount(
                                        label: 'Dilaporkan dalam perjalanan',
                                        count:
                                            whereaboutsCounts[WhereaboutsStatus
                                                .reportedInTransit] ??
                                            0,
                                      ),
                                      _BucketCount(
                                        label: 'Belum diketahui',
                                        count:
                                            whereaboutsCounts[WhereaboutsStatus
                                                .unknown] ??
                                            0,
                                        highlightColor: c.warningText,
                                      ),
                                      _BucketCount(
                                        label: 'Perlu ditinjau',
                                        count: op.conflictCount,
                                      ),
                                    ],
                                  ),
                                ],
                                const SizedBox(height: 6),
                                Text(
                                  'Jumlah pengunjung luar daftar belum tersedia.',
                                  style: tt.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => widget.onSwitchTab(2),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(48, 44),
                        ),
                        icon: const Icon(Icons.shield_outlined, size: 16),
                        label: const Text('Lihat operasi'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => widget.onSwitchTab(3),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 44),
                        ),
                        icon: const Icon(Icons.map_outlined, size: 16),
                        label: const Text('Buka peta'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey('coordinator-open-road-reports'),
                        onPressed: () => Navigator.of(context).push(
                          jagaPageRoute<void>(
                            context,
                            RoadConditionsScreen(controller: controller),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 44),
                        ),
                        icon: const Icon(Icons.alt_route_outlined, size: 16),
                        label: const Text('Verifikasi akses jalan'),
                      ),
                      OutlinedButton.icon(
                        key: const ValueKey(
                          'coordinator-open-recovery-lifecycle',
                        ),
                        onPressed: () => Navigator.of(context).push(
                          jagaPageRoute<void>(
                            context,
                            RecoveryLifecycleScreen(
                              controller: controller,
                              initialTabIndex: 0,
                            ),
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(48, 44),
                        ),
                        icon: const Icon(Icons.assessment_outlined, size: 16),
                        label: const Text('Fase & pemulihan'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          if (hasDashboard) ...[
            const SizedBox(height: 14),
            Text(
              'Ringkasan per ${formatUtcTimestamp(dash.asOfUtc!)}',
              style: tt.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
        ],
      ),
    );
  }
}

class _InformationArea extends StatelessWidget {
  const _InformationArea({
    required this.label,
    required this.households,
    required this.namesByHousehold,
    required this.motion,
  });

  final String label;
  final List<HouseholdView> households;
  final Map<String, List<String>> namesByHousehold;
  final AnimationStyle motion;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final confirmed = households
        .where((household) => household.acknowledgedCurrentCycle)
        .length;
    final total = households.length;
    final allDone = total > 0 && confirmed == total;

    return Material(
      color: c.surfaceSecondary.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.borderHairline),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          expansionAnimationStyle: motion,
          title: Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(label, style: tt.titleSmall),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: allDone ? c.successTint : c.warningTint,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$confirmed/$total sudah',
                  style: tt.labelSmall?.copyWith(
                    color: allDone ? c.successText : c.warningText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          subtitle: Text(
            '$confirmed keluarga sudah mengonfirmasi',
            style: tt.bodySmall?.copyWith(color: c.textSecondary),
          ),
          children: [
            for (var i = 0; i < households.length; i++) ...[
              if (i > 0) Divider(color: c.borderHairline, height: 12),
              Builder(
                builder: (context) {
                  final household = households[i];
                  final names = namesByHousehold[household.id];
                  final houseNo = extractHouseNumber(household.localCode);
                  final statusLabel = household.acknowledgedCurrentCycle
                      ? 'Sudah'
                      : household.hasPendingLocalAck
                      ? 'Menunggu'
                      : 'Belum';
                  final statusColor = household.acknowledgedCurrentCycle
                      ? c.successText
                      : household.hasPendingLocalAck
                      ? c.warningText
                      : c.textSecondary;
                  final statusTint = household.acknowledgedCurrentCycle
                      ? c.successTint
                      : household.hasPendingLocalAck
                      ? c.warningTint
                      : c.neutralTint;

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                names != null && names.isNotEmpty
                                    ? names.join(', ')
                                    : 'Nama belum tercatat',
                                style: tt.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (houseNo != null)
                                Text(
                                  houseNo,
                                  style: tt.bodySmall?.copyWith(
                                    color: c.textSecondary,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: statusTint,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            statusLabel,
                            style: tt.labelSmall?.copyWith(
                              color: statusColor,
                              fontWeight: FontWeight.w700,
                            ),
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
      ),
    );
  }
}

class _MetricSummaryChip extends StatelessWidget {
  const _MetricSummaryChip({
    required this.count,
    required this.label,
    required this.foreground,
    required this.background,
  });

  final String count;
  final String label;
  final Color foreground;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            count,
            style: tt.titleMedium?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: tt.labelMedium?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}

class _BucketCount extends StatelessWidget {
  const _BucketCount({
    required this.label,
    required this.count,
    this.highlightColor,
  });

  final String label;
  final int count;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$count', style: tt.titleLarge?.copyWith(color: highlightColor)),
        Text(label, style: tt.bodySmall),
      ],
    );
  }
}

class _InlineNoticeBanner extends StatelessWidget {
  const _InlineNoticeBanner({
    super.key,
    required this.message,
    required this.color,
    required this.background,
  });

  final String message;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        message,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// WBS 2.14: Scoped individual resident roster & operational priority queue UI
/// (non-medical triage, UNASSESSED explicitly preserved, audited overrides).
class _CoordinatorRosterTab extends StatefulWidget {
  const _CoordinatorRosterTab({required this.controller});
  final AppController controller;

  @override
  State<_CoordinatorRosterTab> createState() => _CoordinatorRosterTabState();
}

class _CoordinatorRosterTabState extends State<_CoordinatorRosterTab> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _showHouseholds = false;
  PriorityBand? _selectedBand;
  String? _selectedArea;
  String? _rosterFeedback;
  String? _rosterError;

  static const _ageBands = <String>['INFANT', 'CHILD', 'ADULT', 'ELDERLY'];
  static const _needOptions = <(String, String)>[
    ('mobility_support', 'Dukungan mobilitas'),
    ('assistive_device', 'Alat bantu gerak'),
    ('transport', 'Butuh kendaraan jemput'),
    ('escort', 'Butuh pendamping evakuasi'),
    ('medication_continuity', 'Keberlanjutan obat rutin'),
    ('health_worker_support', 'Butuh bantuan petugas kesehatan'),
    ('pregnancy_support', 'Pendampingan ibu hamil'),
    ('communication_access', 'Dukungan komunikasi'),
    ('unaccompanied_child', 'Anak tanpa pendamping'),
    ('other_functional', 'Kebutuhan pendampingan lain'),
  ];

  int _priorityRank(PriorityBand band) => switch (band) {
    PriorityBand.urgentReview => 0,
    PriorityBand.assistancePriority => 1,
    PriorityBand.unassessed => 2,
    PriorityBand.followUp => 3,
    PriorityBand.routine => 4,
  };

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openManageResidentSheet(ResidentView person) async {
    final result = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _ManageResidentSheet(
        controller: widget.controller,
        person: person,
        ageBands: _ageBands,
        needOptions: _needOptions,
      ),
    );

    if (!mounted || result == null) return;
    setState(() {
      _rosterFeedback = 'Perubahan profil warga sudah disimpan.';
      _rosterError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final allResidents = controller.scopedResidents;

    final distinctAreas = allResidents.map((r) => r.areaLabel).toSet().toList()
      ..sort();
    if (_selectedArea != null && !distinctAreas.contains(_selectedArea)) {
      _selectedArea = null;
    }

    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered =
        allResidents.where((r) {
          if (_selectedBand != null && r.priorityBand != _selectedBand) {
            return false;
          }
          if (_selectedArea != null && r.areaLabel != _selectedArea) {
            return false;
          }
          if (query.isNotEmpty) {
            final hay =
                '${r.displayName} ${r.areaLabel} ${r.needCodes.join(" ")}'
                    .toLowerCase();
            if (!hay.contains(query)) return false;
          }
          return true;
        }).toList()..sort((a, b) {
          final rank = _priorityRank(
            a.priorityBand,
          ).compareTo(_priorityRank(b.priorityBand));
          if (rank != 0) return rank;
          return a.displayName.compareTo(b.displayName);
        });

    final unassessedCount = allResidents
        .where((r) => r.priorityBand == PriorityBand.unassessed)
        .length;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          if (controller.isFixtureMode) ...[
            const JagaSimulationBanner(compact: true),
            const SizedBox(height: 10),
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
          Text('Warga dan Prioritas', style: tt.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Antrean prioritas pendampingan operasional, bukan triase medis. Status Belum dinilai tidak pernah dianggap rutin.',
            style: tt.bodyMedium,
          ),
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('open-roster-accounts-button'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CoordinatorRosterAndAccountsScreen(
                    controller: controller,
                    onEditResident: _openManageResidentSheet,
                  ),
                ),
              ),
              icon: const Icon(Icons.manage_accounts_outlined, size: 18),
              label: const Text('Kelola Roster & Akun'),
            ),
          ),
          if (unassessedCount > 0) ...[
            const SizedBox(height: 10),
            JagaStatusDot(
              label: '$unassessedCount warga masih berstatus Belum dinilai',
              color: c.warningText,
            ),
          ],
          const SizedBox(height: 12),
          if (_rosterError != null) ...[
            _InlineNoticeBanner(
              key: const ValueKey('coordinator-roster-error'),
              message: _rosterError!,
              color: c.dangerText,
              background: c.dangerTint,
            ),
            const SizedBox(height: 12),
          ],
          if (_rosterFeedback != null) ...[
            _InlineNoticeBanner(
              key: const ValueKey('coordinator-roster-receipt'),
              message: _rosterFeedback!,
              color: c.successText,
              background: c.successTint,
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            key: const ValueKey('roster-search-field'),
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: _showHouseholds
                  ? 'Cari nama keluarga, anggota, nomor rumah, atau RT'
                  : 'Cari nama warga, RT, atau kebutuhan',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _searchCtrl.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Hapus pencarian',
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                      icon: const Icon(Icons.close),
                    ),
            ),
          ),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            key: const ValueKey('roster-view-toggle'),
            segments: const [
              ButtonSegment<bool>(value: false, label: Text('Individu')),
              ButtonSegment<bool>(value: true, label: Text('Keluarga')),
            ],
            selected: {_showHouseholds},
            onSelectionChanged: (set) =>
                setState(() => _showHouseholds = set.first),
          ),
          const SizedBox(height: 12),
          if (!_showHouseholds)
            Builder(
              builder: (context) {
                final areaScoped = _selectedArea == null
                    ? allResidents
                    : allResidents
                          .where((r) => r.areaLabel == _selectedArea)
                          .toList();
                int countBand(PriorityBand band) =>
                    areaScoped.where((r) => r.priorityBand == band).length;
                return _ScrollableFilterStrip(
                  key: const ValueKey('roster-filter-row'),
                  fadeColor: c.canvas,
                  children: [
                    _buildNeutralFilterChip(
                      context: context,
                      chipKey: const ValueKey('roster-filter-all'),
                      label: 'Semua (${areaScoped.length})',
                      selected: _selectedBand == null,
                      onSelected: () => setState(() => _selectedBand = null),
                    ),
                    _buildPriorityFilterChip(
                      context: context,
                      chipKey: const ValueKey('roster-filter-urgentReview'),
                      band: PriorityBand.urgentReview,
                      label:
                          'Tinjau segera (${countBand(PriorityBand.urgentReview)})',
                      selected: _selectedBand == PriorityBand.urgentReview,
                      onSelected: () => setState(
                        () => _selectedBand = PriorityBand.urgentReview,
                      ),
                    ),
                    _buildPriorityFilterChip(
                      context: context,
                      chipKey: const ValueKey('roster-filter-unassessed'),
                      band: PriorityBand.unassessed,
                      label:
                          'Belum dinilai (${countBand(PriorityBand.unassessed)})',
                      selected: _selectedBand == PriorityBand.unassessed,
                      onSelected: () => setState(
                        () => _selectedBand = PriorityBand.unassessed,
                      ),
                    ),
                    _buildPriorityFilterChip(
                      context: context,
                      chipKey: const ValueKey(
                        'roster-filter-assistancePriority',
                      ),
                      band: PriorityBand.assistancePriority,
                      label:
                          '${priorityLabel(PriorityBand.assistancePriority)} (${countBand(PriorityBand.assistancePriority)})',
                      selected:
                          _selectedBand == PriorityBand.assistancePriority,
                      onSelected: () => setState(
                        () => _selectedBand = PriorityBand.assistancePriority,
                      ),
                    ),
                    _buildPriorityFilterChip(
                      context: context,
                      chipKey: const ValueKey('roster-filter-followUp'),
                      band: PriorityBand.followUp,
                      label:
                          '${priorityLabel(PriorityBand.followUp)} (${countBand(PriorityBand.followUp)})',
                      selected: _selectedBand == PriorityBand.followUp,
                      onSelected: () =>
                          setState(() => _selectedBand = PriorityBand.followUp),
                    ),
                    _buildPriorityFilterChip(
                      context: context,
                      chipKey: const ValueKey('roster-filter-routine'),
                      band: PriorityBand.routine,
                      label:
                          '${priorityLabel(PriorityBand.routine)} (${countBand(PriorityBand.routine)})',
                      selected: _selectedBand == PriorityBand.routine,
                      onSelected: () =>
                          setState(() => _selectedBand = PriorityBand.routine),
                    ),
                  ],
                );
              },
            ),
          if (distinctAreas.length > 1) ...[
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: PopupMenuButton<String>(
                key: const ValueKey('roster-area-dropdown'),
                tooltip: 'Pilih wilayah RT',
                onSelected: (value) {
                  setState(() {
                    _selectedArea = value == '__ALL__' ? null : value;
                  });
                },
                itemBuilder: (context) => [
                  const PopupMenuItem<String>(
                    value: '__ALL__',
                    child: Text('Semua RT'),
                  ),
                  for (final area in distinctAreas)
                    PopupMenuItem<String>(value: area, child: Text(area)),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: _selectedArea != null
                        ? c.brandTint
                        : c.surfaceSecondary,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _selectedArea != null
                          ? c.primary
                          : c.borderControl,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        size: 16,
                        color: _selectedArea != null
                            ? c.primary
                            : c.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _selectedArea ?? 'Semua RT',
                        style: tt.labelMedium?.copyWith(
                          color: _selectedArea != null
                              ? c.primary
                              : c.textPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.keyboard_arrow_down,
                        size: 18,
                        color: _selectedArea != null
                            ? c.primary
                            : c.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          if (_showHouseholds)
            CoordinatorHouseholdsSection(
              controller: controller,
              households: controller.households.where((hh) {
                if (_selectedArea != null && hh.areaLabel != _selectedArea) {
                  return false;
                }
                if (query.isNotEmpty) {
                  final memberNames = allResidents
                      .where((r) => r.householdId == hh.id && r.active)
                      .map((r) => r.displayName)
                      .join(' ');
                  final houseNo = extractHouseNumber(hh.localCode) ?? '';
                  final hay =
                      '${displayHouseholdCode(hh.localCode)} ${hh.localCode} $houseNo $memberNames ${hh.areaLabel}'
                          .toLowerCase();
                  if (!hay.contains(query)) return false;
                }
                return true;
              }).toList(),
              onManageResident: _openManageResidentSheet,
              onFeedback: (msg) {
                if (!mounted) return;
                setState(() {
                  _rosterFeedback = msg;
                  _rosterError = null;
                });
              },
            )
          else if (filtered.isEmpty)
            JagaSectionCard(
              child: Text(
                controller.isPrivateScopeLocked
                    ? 'Daftar warga dikunci sampai sesi offline diverifikasi ulang.'
                    : allResidents.isEmpty
                    ? 'Belum ada data warga pada cakupan akun ini.'
                    : 'Tidak ada warga yang cocok dengan filter saat ini.',
                style: tt.bodyMedium,
              ),
            )
          else
            for (final person in filtered)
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
                              label: priorityLabel(person.priorityBand),
                              color: priorityColor(
                                context,
                                person.priorityBand,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            displayAgeBandLabel(person.ageBand),
                            style: tt.bodySmall,
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          JagaInitialAvatar(name: person.displayName, size: 38),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(person.displayName, style: tt.titleMedium),
                                Text(person.areaLabel, style: tt.bodySmall),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: _whereaboutsTint(context, person.whereabouts),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  _whereaboutsIcon(person.whereabouts),
                                  size: 15,
                                  color: _whereaboutsColor(
                                    context,
                                    person.whereabouts,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    whereaboutsLabel(person.whereabouts),
                                    style: tt.labelMedium?.copyWith(
                                      color: _whereaboutsColor(
                                        context,
                                        person.whereabouts,
                                      ),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Tindakan: ${_recommendedResidentAction(person)}',
                              style: tt.bodySmall?.copyWith(
                                color: c.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Builder(
                        builder: (context) {
                          final visibleNeeds = person.needCodes
                              .map(displayNeedReasonLabel)
                              .whereType<String>()
                              .toList();
                          if (visibleNeeds.isEmpty) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final label in visibleNeeds)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.neutralTint,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(label, style: tt.labelMedium),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                      if (controller.canManageRoster) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              key: ValueKey('roster-manage-${person.id}'),
                              onPressed: controller.isBusy
                                  ? null
                                  : () => _openManageResidentSheet(person),
                              child: const Text('Perbarui profil'),
                            ),
                            if (person.whereabouts == WhereaboutsStatus.unknown)
                              TextButton(
                                key: ValueKey('roster-outreach-${person.id}'),
                                onPressed: controller.isBusy
                                    ? null
                                    : () async {
                                        final res =
                                            await showCoordinatorAssignSheet(
                                              context,
                                              controller: controller,
                                              kind: 'OUTREACH',
                                              subjectKind: 'resident',
                                              subjectId: person.id,
                                              subjectLabel: person.displayName,
                                              purposeLabel:
                                                  'Pengecekan keberadaan warga',
                                              defaultReason:
                                                  'Keberadaan warga belum diverifikasi',
                                            );
                                        if (res != null && mounted) {
                                          setState(() {
                                            _rosterFeedback =
                                                'Penugasan kunjungan untuk ${person.displayName} tersimpan.';
                                            _rosterError = null;
                                          });
                                        }
                                      },
                                child: const Text('Tugaskan kunjungan'),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// WBS 2.15: Evacuation operation authority gate + individual rapid verification
/// / checkout UI via JagaRepository.
class _CoordinatorOperationTab extends StatefulWidget {
  const _CoordinatorOperationTab({required this.controller});
  final AppController controller;

  @override
  State<_CoordinatorOperationTab> createState() =>
      _CoordinatorOperationTabState();
}

class _CoordinatorOperationTabState extends State<_CoordinatorOperationTab> {
  String? _opFeedback;
  String? _opError;

  Future<void> _openAuthorityModal({required bool isClose}) async {
    final op = widget.controller.activeOperation;
    if (isClose && op == null) return;

    final result = await showModalBottomSheet<AdminResult?>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: context.jaga.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _OperationAuthoritySheet(
        controller: widget.controller,
        operation: op,
        isClose: isClose,
      ),
    );

    if (!mounted || result == null) return;
    setState(() {
      _opFeedback = isClose
          ? 'Penutupan operasi evakuasi berhasil dicatat.'
          : 'Operasi evakuasi baru berhasil dibuka.';
      _opError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final op = controller.activeOperation;
    final residents = controller.scopedResidents
        .where((r) => r.active)
        .toList();
    final verifiedShelterCount = residents
        .where((r) => r.whereabouts == WhereaboutsStatus.verifiedShelter)
        .length;
    final unknownCount = residents
        .where((r) => r.whereabouts == WhereaboutsStatus.unknown)
        .length;

    final opStatusUpper = (op?.status ?? 'NONE').toUpperCase();
    final opStatusLabel = switch (opStatusUpper) {
      'DRAFT' => 'Draf · Belum aktif',
      'OPEN' => 'Operasi sedang berjalan',
      'CLOSED' => 'Operasi sudah ditutup',
      _ => 'Belum ada operasi aktif',
    };
    final opStatusColor = switch (opStatusUpper) {
      'OPEN' => c.primary,
      'DRAFT' => c.warningText,
      'CLOSED' => c.successText,
      _ => c.textSecondary,
    };
    final opStatusTint = switch (opStatusUpper) {
      'OPEN' => c.brandTint,
      'DRAFT' => c.warningTint,
      'CLOSED' => c.successTint,
      _ => c.neutralTint,
    };

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          if (controller.isFixtureMode) ...[
            const JagaSimulationBanner(compact: true),
            const SizedBox(height: 10),
          ],
          if (controller.isDrillMode) ...[
            const JagaDrillBanner(
              key: ValueKey('coordinator-ops-drill-banner'),
              compact: true,
            ),
            const SizedBox(height: 10),
          ],
          if (controller.isPrivateScopeLocked) ...[
            JagaPrivateScopeLockedBanner(
              leaseStatus: controller.session.leaseStatus,
              onReverify: () => controller.refreshBootstrap(),
            ),
            const SizedBox(height: 10),
          ],
          Text('Operasi Evakuasi', style: tt.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Digunakan koordinator untuk mencatat aktivasi evakuasi berdasarkan arahan resmi (BPBD/desa), memantau daftar warga sasaran, dan mengaktifkan pencatatan keberadaan di posko.',
            style: tt.bodyMedium,
          ),
          const SizedBox(height: 14),
          JagaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: opStatusTint,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        opStatusUpper == 'OPEN'
                            ? Icons.shield
                            : opStatusUpper == 'CLOSED'
                            ? Icons.check_circle_outline
                            : Icons.info_outline,
                        size: 15,
                        color: opStatusColor,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          opStatusLabel,
                          style: tt.labelMedium?.copyWith(
                            color: opStatusColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _OperationLifecycleStepper(status: opStatusUpper),
                const SizedBox(height: 12),
                if (op == null)
                  Text(
                    'Belum ada operasi evakuasi aktif pada cakupan akun ini. Buka operasi baru hanya setelah ada arahan resmi, tidak otomatis saat status gunung berubah.',
                    style: tt.bodyMedium,
                  )
                else ...[
                  Text(
                    displayOperationTitle(op.authorityRef),
                    style: tt.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    displayOperationAuthorityLine(
                      op.authorityRef,
                      op.authoritySource,
                    ),
                    style: tt.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    opStatusUpper == 'OPEN'
                        ? 'Saat operasi berjalan, petugas posko dan koordinator dapat memverifikasi kedatangan tiap warga ke posko atau titik kumpul.'
                        : opStatusUpper == 'CLOSED'
                        ? 'Operasi telah ditutup. Kasus warga yang belum selesai tetap tersimpan di menu pemulihan.'
                        : 'Operasi masih berupa draf dan belum menerima pencatatan check-in warga.',
                    style: tt.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Sasaran ${op.targetPersonCount} warga aktif · Terverifikasi ${op.verifiedCount} individu.',
                    style: tt.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  JagaStatusDot(
                    label:
                        '${op.conflictCount} konflik kedatangan perlu tinjau',
                    color: op.conflictCount > 0 ? c.dangerText : c.successText,
                  ),
                ],
                if (controller.canManageOperation) ...[
                  if (_opError != null) ...[
                    const SizedBox(height: 12),
                    _InlineNoticeBanner(
                      key: const ValueKey('coordinator-operation-error'),
                      message: _opError!,
                      color: c.dangerText,
                      background: c.dangerTint,
                    ),
                  ],
                  if (_opFeedback != null) ...[
                    const SizedBox(height: 12),
                    _InlineNoticeBanner(
                      key: const ValueKey('coordinator-operation-receipt'),
                      message: _opFeedback!,
                      color: c.successText,
                      background: c.successTint,
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      ElevatedButton(
                        key: const ValueKey('operation-open-button'),
                        onPressed: controller.isBusy
                            ? null
                            : () => _openAuthorityModal(isClose: false),
                        child: Text(
                          op == null
                              ? 'Buka operasi baru'
                              : 'Buka operasi pengganti',
                        ),
                      ),
                      if (op != null && opStatusUpper != 'CLOSED')
                        OutlinedButton(
                          key: const ValueKey('operation-close-button'),
                          onPressed: controller.isBusy
                              ? null
                              : () => _openAuthorityModal(isClose: true),
                          child: const Text('Tutup operasi'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          if (op != null && controller.canVerifyWhereabouts) ...[
            const SizedBox(height: 16),
            JagaSectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Verifikasi Keberadaan Warga', style: tt.titleLarge),
                  const SizedBox(height: 4),
                  Text(
                    'Catat kedatangan di posko, titik kumpul, atau keberangkatan tiap individu secara terpisah di halaman khusus agar tidak tercampur dengan pengaturan operasi.',
                    style: tt.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      _BucketCount(
                        label: 'Di posko',
                        count: verifiedShelterCount,
                        highlightColor: c.successText,
                      ),
                      _BucketCount(
                        label: 'Belum diketahui',
                        count: unknownCount,
                        highlightColor: unknownCount > 0 ? c.warningText : null,
                      ),
                      _BucketCount(
                        label: 'Total warga cakupan',
                        count: residents.length,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const ValueKey('operation-open-whereabouts-button'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () {
                        Navigator.of(context).push(
                          jagaPageRoute<void>(
                            context,
                            CoordinatorWhereaboutsVerificationScreen(
                              controller: controller,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.how_to_reg_outlined, size: 18),
                      label: const Text('Buka halaman verifikasi keberadaan'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          JagaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SwitchListTile.adaptive(
                  key: const ValueKey('coordinator-drill-mode-switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Latihan evakuasi'),
                  subtitle: Text(
                    controller.isDrillMode
                        ? 'Latihan sedang berjalan. Catatan latihan disimpan terpisah dari kejadian nyata.'
                        : 'Nonaktif: aplikasi sedang bekerja pada data operasi nyata.',
                  ),
                  value: controller.isDrillMode,
                  onChanged: controller.isPrivateScopeLocked
                      ? null
                      : controller.setDrillMode,
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: controller.isDrillMode
                        ? c.warningTint
                        : c.neutralTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Kegunaan Mode Latihan:',
                        style: tt.labelLarge?.copyWith(
                          color: controller.isDrillMode
                              ? c.warningText
                              : c.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '• Melatih koordinator, relawan, dan posko menjalankan simulasi evakuasi.\n'
                        '• Semua catatan latihan dipisahkan total dari operasi nyata dan tidak mengirim siaran darurat ke warga.\n'
                        '• Matikan kembali setelah latihan selesai agar kembali memantau operasi utama.',
                        style: tt.bodySmall,
                      ),
                    ],
                  ),
                ),
                const Divider(height: 20),
                Text('Serah Terima Shift & Perangkat', style: tt.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Catatan lokal menunggu: ${controller.pendingCount} · Pekerjaan terbuka: ${controller.unresolvedHandoverWorkCount}',
                  style: tt.bodySmall,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('coordinator-open-handover-button'),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              ShiftHandoverScreen(controller: controller),
                        ),
                      );
                    },
                    icon: const Icon(Icons.swap_horiz, size: 18),
                    label: const Text('Kelola serah terima jaga'),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey(
                      'coordinator-op-open-recovery-lifecycle',
                    ),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        jagaPageRoute<void>(
                          context,
                          RecoveryLifecycleScreen(
                            controller: controller,
                            initialTabIndex: 2,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.assessment_outlined, size: 18),
                    label: const Text('Fase, pemulihan & evaluasi'),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('coordinator-open-governance-button'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        jagaPageRoute<void>(
                          context,
                          GovernanceScreen(controller: controller),
                        ),
                      );
                    },
                    icon: const Icon(Icons.fact_check_outlined, size: 18),
                    label: Text(
                      controller.openGovernanceActionCount > 0
                          ? 'Tinjauan konflik, tamu & darurat (${controller.openGovernanceActionCount})'
                          : 'Tinjauan konflik, tamu & darurat',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const ValueKey('coordinator-open-reporting-button'),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    onPressed: () {
                      Navigator.of(context).push(
                        jagaPageRoute<void>(
                          context,
                          ReportingCsvScreen(controller: controller),
                        ),
                      );
                    },
                    icon: const Icon(Icons.table_chart_outlined, size: 18),
                    label: const Text('Ringkasan wilayah & impor CSV'),
                  ),
                ),
              ],
            ),
          ),
          if (controller.isDrillMode) ...[
            const SizedBox(height: 16),
            JagaSectionCard(
              key: const ValueKey('coordinator-drill-evaluation-card'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  JagaStatusDot(
                    label: 'Evaluasi Mode Latihan Terisolasi',
                    color: c.warningText,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Angka latihan dicatat terpisah dari laporan operasi resmi dan tidak dikirim ke warga di luar latihan.',
                    style: tt.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${controller.scopedHandovers.length} serah terima latihan · ${controller.pendingCount} catatan menunggu dikirim',
                    style: tt.bodyMedium,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Siaran ke operasi nyata: 0 (diblokir saat latihan)',
                    style: tt.bodySmall?.copyWith(color: c.successText),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Dedicated screen for individual whereabouts verification inside Operations.
class CoordinatorWhereaboutsVerificationScreen extends StatefulWidget {
  const CoordinatorWhereaboutsVerificationScreen({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  State<CoordinatorWhereaboutsVerificationScreen> createState() =>
      _CoordinatorWhereaboutsVerificationScreenState();
}

enum _WhereaboutsFilter {
  all,
  unknown,
  inTransit,
  verifiedShelter,
  verifiedOther,
}

class _CoordinatorWhereaboutsVerificationScreenState
    extends State<CoordinatorWhereaboutsVerificationScreen> {
  final TextEditingController _residentSearchCtrl = TextEditingController();
  String? _selectedSiteId;
  _WhereaboutsFilter _statusFilter = _WhereaboutsFilter.all;
  String? _checkInFeedback;
  String? _checkInError;

  @override
  void dispose() {
    _residentSearchCtrl.dispose();
    super.dispose();
  }

  String _siteKindLabel(SiteKind kind) => switch (kind) {
    SiteKind.shelter => 'Posko pengungsian',
    SiteKind.assembly => 'Titik kumpul',
    SiteKind.health => 'Pos kesehatan',
    SiteKind.coordination => 'Pos koordinasi',
  };

  Future<void> _verifyPerson({
    required ResidentView person,
    required String verifiedKind,
    required String actionLabel,
    String? siteId,
  }) async {
    final selectedSite = siteId == null
        ? null
        : widget.controller.publicSites
              .where((s) => s.id == siteId)
              .firstOrNull;
    if (verifiedKind == 'VERIFIED_SHELTER' &&
        selectedSite?.kind != SiteKind.shelter) {
      setState(() {
        _checkInError =
            'Pilih lokasi posko pengungsian sebelum mencatat Check-in Posko.';
        _checkInFeedback = null;
      });
      return;
    }
    if (verifiedKind == 'VERIFIED_ASSEMBLY' &&
        selectedSite?.kind != SiteKind.assembly) {
      setState(() {
        _checkInError =
            'Pilih lokasi titik kumpul sebelum mencatat Titik kumpul.';
        _checkInFeedback = null;
      });
      return;
    }
    final receipt = await widget.controller.verifyResidentWhereabouts(
      resident: person,
      verifiedKind: verifiedKind,
      siteId: siteId,
    );
    if (!mounted) return;
    setState(() {
      if (receipt != null) {
        _checkInFeedback =
            '$actionLabel untuk ${person.displayName} tersimpan di HP, menunggu terkirim.';
        _checkInError = null;
      } else {
        _checkInError =
            widget.controller.lastError ??
            'Catatan verifikasi untuk ${person.displayName} gagal disimpan.';
        _checkInFeedback = null;
      }
    });
  }

  bool _matchesStatus(WhereaboutsStatus status) => switch (_statusFilter) {
    _WhereaboutsFilter.all => true,
    _WhereaboutsFilter.unknown => status == WhereaboutsStatus.unknown,
    _WhereaboutsFilter.inTransit =>
      status == WhereaboutsStatus.reportedInTransit ||
          status == WhereaboutsStatus.reportedHome ||
          status == WhereaboutsStatus.reportedElsewhere,
    _WhereaboutsFilter.verifiedShelter =>
      status == WhereaboutsStatus.verifiedShelter,
    _WhereaboutsFilter.verifiedOther =>
      status == WhereaboutsStatus.verifiedAssembly ||
          status == WhereaboutsStatus.verifiedDeparted ||
          status == WhereaboutsStatus.verifiedElsewhere ||
          status == WhereaboutsStatus.verifiedCheckedOut ||
          status == WhereaboutsStatus.verifiedReturned,
  };

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Verifikasi Keberadaan')),
      body: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final sites = controller.publicSites;
          final effectiveSiteId =
              _selectedSiteId ?? (sites.isNotEmpty ? sites.first.id : null);
          final selectedSite = effectiveSiteId == null
              ? null
              : sites.where((s) => s.id == effectiveSiteId).firstOrNull;
          final canCheckInShelter = selectedSite?.kind == SiteKind.shelter;
          final canCheckInAssembly = selectedSite?.kind == SiteKind.assembly;

          final query = _residentSearchCtrl.text.trim().toLowerCase();
          final activeResidents = controller.scopedResidents
              .where((r) => r.active)
              .toList(growable: false);
          final candidates = activeResidents
              .where((r) {
                if (!_matchesStatus(r.whereabouts)) return false;
                if (query.isEmpty) return true;
                return r.displayName.toLowerCase().contains(query) ||
                    r.areaLabel.toLowerCase().contains(query);
              })
              .toList(growable: false);

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
            children: [
              if (controller.isFixtureMode) ...[
                const JagaSimulationBanner(compact: true),
                const SizedBox(height: 10),
              ],
              if (controller.isDrillMode) ...[
                const JagaDrillBanner(compact: true),
                const SizedBox(height: 10),
              ],
              Text(
                'Verifikasi mencatat waktu, lokasi, dan petugas untuk tiap individu. Bukan sertifikasi aman.',
                style: tt.bodySmall?.copyWith(color: c.textSecondary),
              ),
              if (sites.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('1. Pilih lokasi verifikasi', style: tt.labelLarge),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final site in sites)
                      ChoiceChip(
                        key: ValueKey('op-site-${site.id}'),
                        label: Text(site.name),
                        selected: effectiveSiteId == site.id,
                        onSelected: (_) =>
                            setState(() => _selectedSiteId = site.id),
                      ),
                  ],
                ),
                if (selectedSite != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    'Lokasi aktif: ${selectedSite.name} · ${_siteKindLabel(selectedSite.kind)}.',
                    key: const ValueKey('op-selected-site-hint'),
                    style: tt.bodySmall,
                  ),
                ],
              ],
              const SizedBox(height: 14),
              Text('2. Filter status warga', style: tt.labelLarge),
              const SizedBox(height: 6),
              _ScrollableFilterStrip(
                fadeColor: c.canvas,
                children: [
                  ChoiceChip(
                    label: Text('Semua (${activeResidents.length})'),
                    selected: _statusFilter == _WhereaboutsFilter.all,
                    onSelected: (_) =>
                        setState(() => _statusFilter = _WhereaboutsFilter.all),
                  ),
                  ChoiceChip(
                    label: Text(
                      'Belum diketahui (${activeResidents.where((r) => r.whereabouts == WhereaboutsStatus.unknown).length})',
                    ),
                    selected: _statusFilter == _WhereaboutsFilter.unknown,
                    onSelected: (_) => setState(
                      () => _statusFilter = _WhereaboutsFilter.unknown,
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('Laporan mandiri'),
                    selected: _statusFilter == _WhereaboutsFilter.inTransit,
                    onSelected: (_) => setState(
                      () => _statusFilter = _WhereaboutsFilter.inTransit,
                    ),
                  ),
                  ChoiceChip(
                    label: Text(
                      'Di posko (${activeResidents.where((r) => r.whereabouts == WhereaboutsStatus.verifiedShelter).length})',
                    ),
                    selected:
                        _statusFilter == _WhereaboutsFilter.verifiedShelter,
                    onSelected: (_) => setState(
                      () => _statusFilter = _WhereaboutsFilter.verifiedShelter,
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('Titik kumpul / Berangkat'),
                    selected: _statusFilter == _WhereaboutsFilter.verifiedOther,
                    onSelected: (_) => setState(
                      () => _statusFilter = _WhereaboutsFilter.verifiedOther,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('operation-checkin-search'),
                controller: _residentSearchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Cari nama warga atau RT',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _residentSearchCtrl.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Hapus pencarian',
                          onPressed: () {
                            _residentSearchCtrl.clear();
                            setState(() {});
                          },
                          icon: const Icon(Icons.close),
                        ),
                ),
              ),
              if (_checkInError != null) ...[
                const SizedBox(height: 12),
                _InlineNoticeBanner(
                  key: const ValueKey('operation-checkin-error'),
                  message: _checkInError!,
                  color: c.dangerText,
                  background: c.dangerTint,
                ),
              ],
              if (_checkInFeedback != null) ...[
                const SizedBox(height: 12),
                _InlineNoticeBanner(
                  key: const ValueKey('operation-checkin-receipt'),
                  message: _checkInFeedback!,
                  color: c.warningText,
                  background: c.warningTint,
                ),
              ],
              const SizedBox(height: 12),
              if (candidates.isEmpty)
                JagaSectionCard(
                  child: Text(
                    'Tidak ada warga yang cocok dengan filter status saat ini.',
                    style: tt.bodyMedium,
                  ),
                )
              else
                for (final person in candidates)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: JagaSectionCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              JagaInitialAvatar(
                                name: person.displayName,
                                size: 34,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      person.displayName,
                                      style: tt.titleMedium,
                                    ),
                                    Text(
                                      '${person.areaLabel} · ${priorityLabel(person.priorityBand)}',
                                      style: tt.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: _whereaboutsTint(
                                context,
                                person.whereabouts,
                              ),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _whereaboutsIcon(person.whereabouts),
                                  size: 14,
                                  color: _whereaboutsColor(
                                    context,
                                    person.whereabouts,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    whereaboutsLabel(person.whereabouts),
                                    style: tt.labelSmall?.copyWith(
                                      color: _whereaboutsColor(
                                        context,
                                        person.whereabouts,
                                      ),
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                key: ValueKey('op-verify-shelter-${person.id}'),
                                onPressed:
                                    controller.isBusy || !canCheckInShelter
                                    ? null
                                    : () => _verifyPerson(
                                        person: person,
                                        verifiedKind: 'VERIFIED_SHELTER',
                                        actionLabel: 'Check-in Posko',
                                        siteId: effectiveSiteId,
                                      ),
                                child: const Text('Check-in Posko'),
                              ),
                              OutlinedButton(
                                key: ValueKey(
                                  'op-verify-assembly-${person.id}',
                                ),
                                onPressed:
                                    controller.isBusy || !canCheckInAssembly
                                    ? null
                                    : () => _verifyPerson(
                                        person: person,
                                        verifiedKind: 'VERIFIED_ASSEMBLY',
                                        actionLabel: 'Titik kumpul',
                                        siteId: effectiveSiteId,
                                      ),
                                child: const Text('Titik kumpul'),
                              ),
                              OutlinedButton(
                                key: ValueKey(
                                  'op-verify-departed-${person.id}',
                                ),
                                onPressed: controller.isBusy
                                    ? null
                                    : () => _verifyPerson(
                                        person: person,
                                        verifiedKind: 'VERIFIED_DEPARTED',
                                        actionLabel: 'Checkout / Berangkat',
                                        siteId: effectiveSiteId,
                                      ),
                                child: const Text('Checkout'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _OperationLifecycleStepper extends StatelessWidget {
  const _OperationLifecycleStepper({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final step = switch (status) {
      'DRAFT' => 1,
      'OPEN' => 2,
      'CLOSED' => 3,
      _ => 0,
    };
    const labels = <(int, String)>[
      (1, 'Draf'),
      (2, 'Berjalan'),
      (3, 'Ditutup'),
    ];
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (var i = 0; i < labels.length; i++)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: step == labels[i].$1
                  ? c.primary
                  : step > labels[i].$1
                  ? c.successTint
                  : c.neutralTint,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${i + 1}. ${labels[i].$2}',
              style: tt.labelSmall?.copyWith(
                color: step == labels[i].$1
                    ? c.primaryOnColor
                    : step > labels[i].$1
                    ? c.successText
                    : c.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
      ],
    );
  }
}

Color _whereaboutsColor(BuildContext context, WhereaboutsStatus status) {
  final c = context.jaga;
  return switch (status) {
    WhereaboutsStatus.verifiedShelter ||
    WhereaboutsStatus.verifiedAssembly ||
    WhereaboutsStatus.verifiedReturned => c.successText,
    WhereaboutsStatus.verifiedDeparted ||
    WhereaboutsStatus.verifiedElsewhere ||
    WhereaboutsStatus.verifiedCheckedOut => c.primary,
    WhereaboutsStatus.reportedInTransit ||
    WhereaboutsStatus.reportedHome ||
    WhereaboutsStatus.reportedElsewhere => c.warningText,
    WhereaboutsStatus.unknown => c.dangerText,
  };
}

Color _whereaboutsTint(BuildContext context, WhereaboutsStatus status) {
  final c = context.jaga;
  return switch (status) {
    WhereaboutsStatus.verifiedShelter ||
    WhereaboutsStatus.verifiedAssembly ||
    WhereaboutsStatus.verifiedReturned => c.successTint,
    WhereaboutsStatus.verifiedDeparted ||
    WhereaboutsStatus.verifiedElsewhere ||
    WhereaboutsStatus.verifiedCheckedOut => c.brandTint,
    WhereaboutsStatus.reportedInTransit ||
    WhereaboutsStatus.reportedHome ||
    WhereaboutsStatus.reportedElsewhere => c.warningTint,
    WhereaboutsStatus.unknown => c.dangerTint,
  };
}

IconData _whereaboutsIcon(WhereaboutsStatus status) => switch (status) {
  WhereaboutsStatus.verifiedShelter => Icons.verified_outlined,
  WhereaboutsStatus.verifiedAssembly => Icons.groups_outlined,
  WhereaboutsStatus.verifiedDeparted => Icons.directions_walk,
  WhereaboutsStatus.verifiedReturned => Icons.home_outlined,
  WhereaboutsStatus.verifiedElsewhere ||
  WhereaboutsStatus.verifiedCheckedOut => Icons.check_circle_outline,
  WhereaboutsStatus.reportedInTransit => Icons.commute_outlined,
  WhereaboutsStatus.reportedHome ||
  WhereaboutsStatus.reportedElsewhere => Icons.chat_bubble_outline,
  WhereaboutsStatus.unknown => Icons.help_outline,
};

String _recommendedResidentAction(ResidentView person) {
  if (person.priorityBand == PriorityBand.unassessed) {
    return 'Perlu penilaian kebutuhan awal pada profil warga.';
  }
  if (person.whereabouts == WhereaboutsStatus.unknown) {
    if (person.priorityBand == PriorityBand.urgentReview ||
        person.priorityBand == PriorityBand.assistancePriority) {
      return 'Segera tugaskan kunjungan untuk memastikan keberadaan dan pendampingan.';
    }
    return 'Cek keberadaan warga atau tugaskan kunjungan RT.';
  }
  if (person.whereabouts == WhereaboutsStatus.reportedInTransit) {
    return 'Pantau perjalanan dan verifikasi saat tiba di posko atau titik kumpul.';
  }
  if (person.whereabouts == WhereaboutsStatus.verifiedShelter ||
      person.whereabouts == WhereaboutsStatus.verifiedAssembly) {
    return 'Sudah terverifikasi di lokasi; pantau kebutuhan lanjutan bila ada.';
  }
  if (person.priorityBand == PriorityBand.urgentReview) {
    return 'Tinjau ulang kebutuhan pendampingan segera.';
  }
  return 'Pantau pembaruan status sesuai jadwal RT.';
}

class _ManageResidentSheet extends StatefulWidget {
  const _ManageResidentSheet({
    required this.controller,
    required this.person,
    required this.ageBands,
    required this.needOptions,
  });

  final AppController controller;
  final ResidentView person;
  final List<String> ageBands;
  final List<(String, String)> needOptions;

  @override
  State<_ManageResidentSheet> createState() => _ManageResidentSheetState();
}

class _ManageResidentSheetState extends State<_ManageResidentSheet> {
  late String _ageBand;
  late Set<String> _selectedNeeds;
  late final TextEditingController _nameCtrl;
  bool _markAssessed = false;
  bool _enableOverride = false;
  late PriorityBand _overrideBand;
  int _expiryHours = 12;
  final TextEditingController _reasonCtrl = TextEditingController();
  String? _modalError;

  String _normalizeAgeBandCode(String? raw) {
    final normalized = raw?.trim().toUpperCase() ?? '';
    return switch (normalized) {
      'INFANT' || '0-5' => 'INFANT',
      'CHILD' || '0-17' || '6-17' => 'CHILD',
      'ELDERLY' || '60+' => 'ELDERLY',
      'ADULT' || '18-59' => 'ADULT',
      _ => '',
    };
  }

  @override
  void initState() {
    super.initState();
    final initialCode = _normalizeAgeBandCode(widget.person.ageBand);
    _ageBand = initialCode;
    _nameCtrl = TextEditingController(text: widget.person.displayName);
    _selectedNeeds = widget.person.needCodes
        .map(extractCanonicalNeedCode)
        .whereType<String>()
        .toSet();
    _overrideBand = widget.person.priorityBand;
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final c = context.jaga;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Perbarui profil warga', style: tt.titleLarge),
            const SizedBox(height: 4),
            Text(
              '${widget.person.areaLabel} · Catatan ini membantu petugas menyiapkan pendampingan.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('resident-profile-name'),
              controller: _nameCtrl,
              decoration: const InputDecoration(labelText: 'Nama warga'),
              textCapitalization: TextCapitalization.words,
            ),
            const SizedBox(height: 14),
            Text('Kelompok usia', style: tt.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final band in widget.ageBands)
                  ChoiceChip(
                    label: Text(displayAgeBandLabel(band)),
                    selected: _ageBand == band,
                    onSelected: (_) => setState(() => _ageBand = band),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _markAssessed,
              onChanged: (value) => setState(() => _markAssessed = value),
              title: const Text('Simpan hasil penilaian kebutuhan'),
              subtitle: const Text(
                'Aktifkan setelah kamu meninjau kebutuhan warga ini.',
              ),
            ),
            Text('Kebutuhan pendampingan tercatat', style: tt.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (code, label) in widget.needOptions)
                  FilterChip(
                    label: Text(label),
                    selected: _selectedNeeds.contains(code),
                    onSelected: (checked) {
                      setState(() {
                        if (checked) {
                          _selectedNeeds.add(code);
                        } else {
                          _selectedNeeds.remove(code);
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SwitchListTile.adaptive(
              key: const ValueKey('roster-override-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Override prioritas operasional'),
              subtitle: const Text(
                'Wajib menyertakan alasan dan masa berlaku untuk audit.',
              ),
              value: _enableOverride,
              onChanged: (v) => setState(() {
                _enableOverride = v;
                _modalError = null;
              }),
            ),
            if (_enableOverride) ...[
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final band in PriorityBand.values)
                    ChoiceChip(
                      label: Text(priorityLabel(band)),
                      selected: _overrideBand == band,
                      onSelected: (_) => setState(() => _overrideBand = band),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                key: const ValueKey('roster-override-reason-field'),
                controller: _reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Alasan mengubah prioritas',
                  hintText:
                      'Mis. laporan keluarga membutuhkan kendaraan segera',
                ),
              ),
              const SizedBox(height: 10),
              Text('Perubahan berlaku selama', style: tt.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final hrs in const [6, 12, 24])
                    ChoiceChip(
                      label: Text('$hrs jam'),
                      selected: _expiryHours == hrs,
                      onSelected: (_) => setState(() => _expiryHours = hrs),
                    ),
                ],
              ),
            ],
            if (_modalError != null) ...[
              const SizedBox(height: 12),
              _InlineNoticeBanner(
                key: const ValueKey('roster-modal-error'),
                message: _modalError!,
                color: c.dangerText,
                background: c.dangerTint,
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('roster-manage-submit'),
                onPressed: () async {
                  final res = await widget.controller.manageRosterEntry(
                    resident: widget.person,
                    ageBand: _ageBand,
                    needCodes: _selectedNeeds.toList(),
                    displayName: _nameCtrl.text,
                    markAssessed:
                        _markAssessed ||
                        !_selectedNeeds.containsAll(
                          widget.person.needCodes
                              .map(extractCanonicalNeedCode)
                              .whereType<String>(),
                        ) ||
                        _selectedNeeds.length !=
                            widget.person.needCodes
                                .map(extractCanonicalNeedCode)
                                .whereType<String>()
                                .toSet()
                                .length,
                    overrideBand: _enableOverride ? _overrideBand : null,
                    overrideReason: _enableOverride ? _reasonCtrl.text : null,
                    overrideExpiryHours: _enableOverride ? _expiryHours : null,
                  );
                  if (!context.mounted) return;
                  if (res != null) {
                    Navigator.of(context).pop(res);
                  } else {
                    setState(() {
                      _modalError =
                          widget.controller.lastError ??
                          'Gagal memperbarui profil warga.';
                    });
                  }
                },
                child: const Text('Simpan perubahan online'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OperationAuthoritySheet extends StatefulWidget {
  const _OperationAuthoritySheet({
    required this.controller,
    required this.operation,
    required this.isClose,
  });

  final AppController controller;
  final OperationView? operation;
  final bool isClose;

  @override
  State<_OperationAuthoritySheet> createState() =>
      _OperationAuthoritySheetState();
}

class _OperationAuthoritySheetState extends State<_OperationAuthoritySheet> {
  final TextEditingController _refCtrl = TextEditingController();
  final TextEditingController _sourceCtrl = TextEditingController();
  String? _modalError;

  @override
  void dispose() {
    _refCtrl.dispose();
    _sourceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final c = context.jaga;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.isClose
                  ? 'Tutup Operasi Evakuasi'
                  : 'Buka Operasi Evakuasi',
              style: tt.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              'Keputusan operasi wajib merujuk arahan resmi pihak berwenang dan tidak pernah otomatis dari status MAGMA.',
              style: tt.bodySmall,
            ),
            const SizedBox(height: 16),
            TextField(
              key: const ValueKey('operation-authority-ref-field'),
              controller: _refCtrl,
              decoration: const InputDecoration(
                labelText: 'Nomor / referensi arahan resmi',
                hintText: 'Mis. BPBD-SK-2026-04',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('operation-authority-source-field'),
              controller: _sourceCtrl,
              decoration: const InputDecoration(
                labelText: 'Sumber otoritas',
                hintText: 'Mis. BPBD / Pemerintah Desa',
              ),
            ),
            if (_modalError != null) ...[
              const SizedBox(height: 12),
              _InlineNoticeBanner(
                key: const ValueKey('operation-modal-error'),
                message: _modalError!,
                color: c.dangerText,
                background: c.dangerTint,
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                key: const ValueKey('operation-authority-submit'),
                onPressed: () async {
                  final res = widget.isClose
                      ? await widget.controller.closeOperation(
                          operation: widget.operation!,
                          authorityRef: _refCtrl.text,
                          authoritySource: _sourceCtrl.text,
                        )
                      : await widget.controller.openOperation(
                          authorityRef: _refCtrl.text,
                          authoritySource: _sourceCtrl.text,
                        );
                  if (!context.mounted) return;
                  if (res != null) {
                    Navigator.of(context).pop(res);
                  } else {
                    setState(() {
                      _modalError =
                          widget.controller.lastError ??
                          'Gagal memproses perubahan operasi.';
                    });
                  }
                },
                child: Text(
                  widget.isClose
                      ? 'Konfirmasi penutupan operasi'
                      : 'Konfirmasi pembukaan operasi',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _buildNeutralFilterChip({
  required BuildContext context,
  Key? chipKey,
  required String label,
  required bool selected,
  required VoidCallback onSelected,
}) {
  final c = context.jaga;
  return ChoiceChip(
    key: chipKey,
    selected: selected,
    showCheckmark: true,
    checkmarkColor: c.primaryOnColor,
    backgroundColor: c.card,
    selectedColor: c.primary,
    side: BorderSide(color: selected ? c.primary : c.borderControl),
    label: Text(
      label,
      style: TextStyle(
        color: selected ? c.primaryOnColor : c.textPrimary,
        fontWeight: FontWeight.w600,
      ),
    ),
    onSelected: (_) => onSelected(),
  );
}

Widget _buildPriorityFilterChip({
  required BuildContext context,
  Key? chipKey,
  required PriorityBand band,
  required String label,
  required bool selected,
  required VoidCallback onSelected,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final fg = priorityColor(context, band);
  final tint = priorityTint(context, band);
  final onSolid = isDark ? const Color(0xFF0F172A) : Colors.white;

  return ChoiceChip(
    key: chipKey,
    selected: selected,
    showCheckmark: true,
    checkmarkColor: onSolid,
    backgroundColor: tint,
    selectedColor: fg,
    avatar: selected
        ? null
        : Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
          ),
    side: BorderSide(
      color: selected ? fg : fg.withValues(alpha: isDark ? 0.48 : 0.30),
      width: selected ? 1.2 : 1.0,
    ),
    label: Text(
      label,
      style: TextStyle(
        color: selected ? onSolid : fg,
        fontWeight: FontWeight.w600,
      ),
    ),
    onSelected: (_) => onSelected(),
  );
}

class _ScrollableFilterStrip extends StatefulWidget {
  const _ScrollableFilterStrip({
    super.key,
    required this.fadeColor,
    required this.children,
  });

  final Color fadeColor;
  final List<Widget> children;

  @override
  State<_ScrollableFilterStrip> createState() => _ScrollableFilterStripState();
}

class _ScrollableFilterStripState extends State<_ScrollableFilterStrip> {
  final ScrollController _scrollCtrl = ScrollController();
  bool _showLeftFade = false;
  bool _showRightFade = true;

  @override
  void initState() {
    super.initState();
    _scrollCtrl.addListener(_syncFade);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncFade());
  }

  void _syncFade() {
    if (!mounted || !_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final nextLeft = pos.pixels > 4;
    final nextRight = pos.pixels < pos.maxScrollExtent - 4;
    if (nextLeft != _showLeftFade || nextRight != _showRightFade) {
      setState(() {
        _showLeftFade = nextLeft;
        _showRightFade = nextRight;
      });
    }
  }

  @override
  void dispose() {
    _scrollCtrl.removeListener(_syncFade);
    _scrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final spaced = <Widget>[];
    for (var i = 0; i < widget.children.length; i++) {
      if (i > 0) spaced.add(const SizedBox(width: 8));
      spaced.add(widget.children[i]);
    }

    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) {
            _syncFade();
            return false;
          },
          child: SingleChildScrollView(
            controller: _scrollCtrl,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.only(right: 16),
            child: Row(children: spaced),
          ),
        ),
        if (_showLeftFade)
          Positioned(
            left: 0,
            top: 0,
            bottom: 0,
            width: 24,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: [
                      widget.fadeColor,
                      widget.fadeColor.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_showRightFade)
          Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: 28,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerRight,
                    end: Alignment.centerLeft,
                    colors: [
                      widget.fadeColor,
                      widget.fadeColor.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
