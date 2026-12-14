import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../guides/guides_screen.dart';
import '../inbox/inbox_screen.dart';
import '../maps/volcano_map_screen.dart';
import '../recovery/recovery_lifecycle_screen.dart';
import '../reports/report_detail_screen.dart';
import '../roads/road_report_screen.dart';
import '../shared_screens/sync_and_profile_screens.dart';

String _familyTitle(HouseholdView? household, List<ResidentView> members) {
  if (members.isNotEmpty) {
    final firstName = members.first.displayName.trim();
    if (firstName.isNotEmpty) {
      return 'Keluarga $firstName';
    }
  }
  if (household != null) {
    return 'Keluarga ${household.areaLabel}';
  }
  return 'Anggota Keluarga';
}

class WargaShell extends StatefulWidget {
  const WargaShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<WargaShell> createState() => _WargaShellState();
}

class _WargaShellState extends State<WargaShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      _WargaHomeTab(
        controller: widget.controller,
        onSwitchTab: (i) => setState(() => _tabIndex = i),
      ),
      VolcanoMapScreen(controller: widget.controller),
      _FamilyTab(controller: widget.controller),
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
          key: ValueKey('warga-tab-$_tabIndex'),
          child: pages[_tabIndex],
        ),
      ),
      bottomNavigationBar: JagaFloatingNavBar(
        currentIndex: _tabIndex,
        onTap: (i) {
          setState(() => _tabIndex = i);
          if (i == 2) widget.controller.loadFamilyNameRequests();
        },
        items: const [
          JagaNavItem(
            label: 'Beranda',
            icon: Icons.home_outlined,
            activeIcon: Icons.home,
          ),
          JagaNavItem(
            label: 'Peta',
            icon: Icons.map_outlined,
            activeIcon: Icons.map,
          ),
          JagaNavItem(
            label: 'Keluarga',
            icon: Icons.groups_outlined,
            activeIcon: Icons.groups,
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

class _WargaHomeTab extends StatelessWidget {
  const _WargaHomeTab({required this.controller, required this.onSwitchTab});

  final AppController controller;
  final ValueChanged<int> onSwitchTab;

  void _openAssistanceSheet(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final members = controller.scopedResidents;
    final ownHousehold = controller.households.isNotEmpty
        ? controller.households.first
        : null;
    if (members.isEmpty && ownHousehold == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Data rumah tangga terkunci atau belum tersedia pada sesi ini.',
          ),
        ),
      );
      return;
    }
    var selectedSubjectId = members.isNotEmpty
        ? members.first.id
        : ownHousehold!.id;
    var selectedSubjectKind = members.isNotEmpty
        ? SubjectKind.resident
        : SubjectKind.household;
    var selectedCategory = 'mobility';

    const categories = <(String, String, String, IconData)>[
      (
        'mobility',
        'Bantuan mobilitas dan kendaraan',
        'Kursi roda, alat bantu jalan, atau bantuan berpindah tempat',
        Icons.accessible_forward_outlined,
      ),
      (
        'transport',
        'Kendaraan evakuasi atau jemputan',
        'Butuh jemputan menuju titik kumpul atau posko',
        Icons.directions_car_outlined,
      ),
      (
        'escort',
        'Pendampingan lansia, disabilitas, atau anak',
        'Butuh relawan mendampingi selama perjalanan',
        Icons.elderly_outlined,
      ),
      (
        'information_access',
        'Akses informasi titik kumpul',
        'Butuh penjelasan arah posko atau kondisi jalur terkini',
        Icons.campaign_outlined,
      ),
      (
        'other',
        'Kebutuhan pendampingan lainnya',
        'Kebutuhan khusus lain untuk dikoordinasikan relawan',
        Icons.support_agent_outlined,
      ),
    ];

    String selectedSubjectName() {
      if (selectedSubjectKind == SubjectKind.household) {
        return 'Seluruh ${_familyTitle(ownHousehold, members)}';
      }
      for (final m in members) {
        if (m.id == selectedSubjectId) return m.displayName;
      }
      return 'Anggota keluarga';
    }

    String selectedCategoryTitle() {
      for (final item in categories) {
        if (item.$1 == selectedCategory) return item.$2;
      }
      return _helpCategoryLabel(selectedCategory);
    }

    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                MediaQuery.of(sheetContext).viewInsets.bottom + 28,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: c.borderControl,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Text('Ajukan Pendampingan', style: tt.titleLarge),
                    const SizedBox(height: 4),
                    Text(
                      'Ikuti 3 langkah singkat di bawah agar relawan dan koordinator cepat menindaklanjuti. Untuk gawat darurat jiwa, hubungi 112.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    _StepLabel(
                      step: '1',
                      title: 'Untuk siapa pendampingan ini?',
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final member in members)
                          ChoiceChip(
                            avatar: JagaInitialAvatar(
                              name: member.displayName,
                              size: 22,
                            ),
                            label: Text(member.displayName),
                            selected:
                                selectedSubjectKind == SubjectKind.resident &&
                                selectedSubjectId == member.id,
                            onSelected: (_) => setModalState(() {
                              selectedSubjectKind = SubjectKind.resident;
                              selectedSubjectId = member.id;
                            }),
                          ),
                        if (ownHousehold != null)
                          ChoiceChip(
                            label: Text(
                              'Seluruh ${displayHouseholdCode(ownHousehold.localCode)}',
                              softWrap: true,
                              maxLines: 4,
                            ),
                            selected:
                                selectedSubjectKind == SubjectKind.household &&
                                selectedSubjectId == ownHousehold.id,
                            onSelected: (_) => setModalState(() {
                              selectedSubjectKind = SubjectKind.household;
                              selectedSubjectId = ownHousehold.id;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _StepLabel(
                      step: '2',
                      title: 'Pilih jenis bantuan yang dibutuhkan',
                    ),
                    const SizedBox(height: 8),
                    for (final entry in categories)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: InkWell(
                          onTap: () =>
                              setModalState(() => selectedCategory = entry.$1),
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: selectedCategory == entry.$1
                                  ? c.brandTint
                                  : c.surfaceSecondary,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: selectedCategory == entry.$1
                                    ? c.primary
                                    : c.borderHairline,
                                width: selectedCategory == entry.$1 ? 1.5 : 1,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  entry.$4,
                                  color: selectedCategory == entry.$1
                                      ? c.primary
                                      : c.textSecondary,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        entry.$2,
                                        style: tt.titleSmall?.copyWith(
                                          color: selectedCategory == entry.$1
                                              ? c.primary
                                              : c.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(entry.$3, style: tt.bodySmall),
                                    ],
                                  ),
                                ),
                                Icon(
                                  selectedCategory == entry.$1
                                      ? Icons.check_circle
                                      : Icons.radio_button_unchecked,
                                  size: 20,
                                  color: selectedCategory == entry.$1
                                      ? c.primary
                                      : c.textMuted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    _StepLabel(step: '3', title: 'Ringkasan sebelum dikirim'),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c.neutralTint,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: c.borderHairline),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Penerima: ${selectedSubjectName()}',
                            style: tt.labelLarge,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Kebutuhan: ${selectedCategoryTitle()}',
                            style: tt.bodyMedium,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Alur setelah kirim: tersimpan aman di HP ini lalu dikirim ke relawan/koordinator saat tersambung.',
                            style: tt.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: controller.isBusy
                            ? null
                            : () async {
                                final ok = await controller
                                    .submitAssistanceRequest(
                                      subjectKind: selectedSubjectKind,
                                      subjectId: selectedSubjectId,
                                      category: selectedCategory,
                                    );
                                if (!sheetContext.mounted) return;
                                Navigator.of(sheetContext).pop();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      ok
                                          ? 'Permintaan pendampingan tersimpan, siap diteruskan ke relawan.'
                                          : (controller.lastError ??
                                                'Permintaan pendampingan gagal disimpan.'),
                                    ),
                                  ),
                                );
                              },
                        child: const Text('Kirim permintaan pendampingan'),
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
    final report = controller.latestReport;
    final ownHousehold = controller.households.isNotEmpty
        ? controller.households.first
        : null;
    final members = controller.scopedResidents;
    final helpRequests = controller.scopedHelpRequests;
    final communityLabel =
        controller.session.communityLabel ?? 'Komunitas terdaftar';
    final familyName = _familyTitle(ownHousehold, members);
    final needsUrgentAck =
        report != null &&
        ownHousehold != null &&
        !ownHousehold.acknowledgedCurrentCycle &&
        !ownHousehold.hasPendingLocalAck &&
        !controller.isPrivateScopeLocked;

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
                    Text('Beranda', style: tt.headlineMedium),
                    Text(
                      ownHousehold != null
                          ? '$familyName · ${ownHousehold.areaLabel}'
                          : controller.roleDisplayName,
                      style: tt.bodySmall,
                    ),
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
                key: const ValueKey('open-sync-center-button'),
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
          if (report != null)
            JagaVolcanoCard(
              report: report,
              onOpenDetail: () {
                Navigator.of(context).push(
                  jagaPageRoute<void>(
                    context,
                    ReportDetailScreen(controller: controller, report: report),
                  ),
                );
              },
            ),
          if (needsUrgentAck) ...[
            const SizedBox(height: 6),
            Container(
              key: const ValueKey('warga-urgent-ack-banner'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
              decoration: BoxDecoration(
                color: c.dangerTint,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: c.dangerText.withValues(alpha: 0.45),
                  width: 1.2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.notification_important_outlined,
                        color: c.dangerText,
                        size: 18,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'PERLU KONFIRMASI SEGERA · $familyName belum konfirmasi',
                          style: tt.labelMedium?.copyWith(
                            color: c.dangerText,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      key: const ValueKey('warga-urgent-ack-button'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.dangerText,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () {
                        Navigator.of(context).push(
                          jagaPageRoute<void>(
                            context,
                            ReportDetailScreen(
                              controller: controller,
                              report: report,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.check_circle_outline, size: 18),
                      label: const Text('Baca & Konfirmasi Sekarang'),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (!controller.isPrivateScopeLocked) ...[
            InkWell(
              onTap: () => onSwitchTab(2),
              borderRadius: BorderRadius.circular(20),
              child: JagaSectionCard(
                padding: const EdgeInsets.all(16),
                radius: 20,
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.brandTint,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(Icons.groups_outlined, color: c.primary),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(familyName, style: tt.titleMedium),
                          Text(
                            members.isEmpty
                                ? 'Belum ada anggota tercatat'
                                : members.map((m) => m.displayName).join(', '),
                            style: tt.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, color: c.textMuted),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
          ],
          JagaSectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            radius: 20,
            child: Column(
              children: [
                if (!controller.isPrivateScopeLocked) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      Icons.volunteer_activism_outlined,
                      color: c.primary,
                    ),
                    title: const Text('Ajukan Pendampingan'),
                    subtitle: const Text(
                      'Pilih anggota keluarga & kebutuhan bantuan dalam 3 langkah',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openAssistanceSheet(context),
                  ),
                  Divider(color: c.borderHairline, height: 1),
                ],
                ListTile(
                  key: const ValueKey('warga-open-safety-guides'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.health_and_safety_outlined,
                    color: c.primary,
                  ),
                  title: const Text('Panduan Keselamatan & Kesiapsiagaan'),
                  subtitle: const Text(
                    'Checklist tas siaga, perlindungan hujan abu, dan jalur evakuasi',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          appBar: AppBar(
                            title: const Text('Panduan Keselamatan'),
                          ),
                          body: GuidesScreen(controller: controller),
                        ),
                      ),
                    );
                  },
                ),
                Divider(color: c.borderHairline, height: 1),
                ListTile(
                  key: const ValueKey('warga-open-road-reports'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.add_road_outlined, color: c.primary),
                  title: const Text('Kondisi & Laporan Jalan'),
                  subtitle: const Text(
                    'Lihat peta akses jalan, unggah foto, dan bagikan ke warga',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      jagaPageRoute<void>(
                        context,
                        RoadConditionsScreen(controller: controller),
                      ),
                    );
                  },
                ),
                Divider(color: c.borderHairline, height: 1),
                ListTile(
                  key: const ValueKey('warga-open-recovery-lifecycle'),
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.home_work_outlined, color: c.primary),
                  title: const Text('Pemulihan & Kesiapsiagaan'),
                  subtitle: const Text(
                    'Pantau tahap desa dan status pemulihan keluarga',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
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
                ),
              ],
            ),
          ),
          if (!controller.isPrivateScopeLocked && helpRequests.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Permintaan Pendampingan', style: tt.titleMedium),
            const SizedBox(height: 8),
            for (final req in helpRequests)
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
                        color: req.isLocalPending ? c.warningText : c.primary,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _helpCategoryLabel(req.category),
                        style: tt.titleMedium,
                      ),
                      Text(
                        req.subjectLabel.startsWith('RT')
                            ? familyName
                            : req.subjectLabel,
                        style: tt.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
          ],
          const SizedBox(height: 14),
          JagaSectionCard(
            padding: const EdgeInsets.all(16),
            radius: 20,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                JagaStatusDot(
                  label: 'Kontak Darurat dan Kanal Resmi',
                  color: c.dangerText,
                ),
                const SizedBox(height: 6),
                Text('Panggilan Darurat Nasional: 112', style: tt.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Gunakan 112 atau kanal resmi PVMBG/BPBD untuk keadaan darurat jiwa. Nomor posko lokal hanya ditampilkan bila telah diverifikasi komunitas.',
                  style: tt.bodySmall,
                ),
              ],
            ),
          ),
          if (controller.publicVolcanoes.isNotEmpty) ...[
            const SizedBox(height: 14),
            JagaVolcanoConditionSection(
              volcanoes: controller.publicVolcanoes,
              reports: controller.currentReports,
              sortMode: VolcanoConditionSortMode.nearest,
              distancesKmByVolcanoId: controller.volcanoDistancesKm,
              preferredVolcanoId:
                  controller.preferredVolcanoId ??
                  controller.activeOperation?.volcanoId,
              onRequestNearestGps: () async {
                final result = await controller.requestOneShotLocation();
                if (!context.mounted) return;
                if (controller.selectNearestVolcano(result) == null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Lokasi belum tersedia. Pilih gunung dari daftar.',
                      ),
                    ),
                  );
                }
              },
              onOpenMap: () => onSwitchTab(1),
              onSelectVolcano: (volcano, selectedReport) {
                controller.selectVolcano(volcano.id);
                if (selectedReport != null) {
                  Navigator.of(context).push(
                    jagaPageRoute<void>(
                      context,
                      ReportDetailScreen(
                        controller: controller,
                        report: selectedReport,
                      ),
                    ),
                  );
                } else {
                  onSwitchTab(1);
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _StepLabel extends StatelessWidget {
  const _StepLabel({required this.step, required this.title});

  final String step;
  final String title;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Row(
      children: [
        Container(
          width: 24,
          height: 24,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c.primary,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            step,
            style: tt.labelSmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(title, style: tt.labelLarge)),
      ],
    );
  }
}

String _helpCategoryLabel(String code) => switch (code) {
  'mobility' => 'Bantuan mobilitas dan kendaraan',
  'transport' => 'Kendaraan evakuasi atau jemputan',
  'escort' => 'Pendampingan lansia, disabilitas, atau anak',
  'information_access' => 'Akses informasi titik kumpul',
  'other' => 'Kebutuhan pendampingan lainnya',
  _ => code,
};

class _FamilyTab extends StatelessWidget {
  const _FamilyTab({required this.controller});
  final AppController controller;

  void _openFamilyNameSheet(
    BuildContext context, {
    ResidentView? initialMember,
  }) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    var isAddNew = initialMember == null;
    ResidentView? selectedMember =
        initialMember ??
        (controller.scopedResidents.isNotEmpty
            ? controller.scopedResidents.first
            : null);
    final nameCtrl = TextEditingController(
      text: initialMember?.displayName ?? '',
    );
    final reasonCtrl = TextEditingController();
    String? ageBand;
    var submitting = false;
    String? formError;

    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                16,
                24,
                MediaQuery.of(sheetContext).viewInsets.bottom + 28,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 14),
                        decoration: BoxDecoration(
                          color: c.borderControl,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    Text(
                      isAddNew
                          ? 'Ajukan Tambah Anggota Keluarga'
                          : 'Ajukan Penggantian Nama',
                      style: tt.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Pengajuan akan diteruskan ke Koordinator RT agar daftar keluarga tetap akurat.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 14),
                    if (initialMember == null) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Tambah anggota baru'),
                            selected: isAddNew,
                            onSelected: (_) => setModalState(() {
                              isAddNew = true;
                              nameCtrl.clear();
                            }),
                          ),
                          if (controller.scopedResidents.isNotEmpty)
                            ChoiceChip(
                              label: const Text('Ubah nama anggota'),
                              selected: !isAddNew,
                              onSelected: (_) => setModalState(() {
                                isAddNew = false;
                                selectedMember ??=
                                    controller.scopedResidents.first;
                                nameCtrl.text = selectedMember!.displayName;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (!isAddNew && controller.scopedResidents.isNotEmpty) ...[
                      Text(
                        'Pilih anggota keluarga yang ingin diubah namanya',
                        style: tt.labelLarge,
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final member in controller.scopedResidents)
                            ChoiceChip(
                              key: ValueKey('family-rename-pick-${member.id}'),
                              label: Text(member.displayName),
                              selected: selectedMember?.id == member.id,
                              onSelected: (_) => setModalState(() {
                                selectedMember = member;
                                nameCtrl.text = member.displayName;
                              }),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      key: const ValueKey('family-name-input'),
                      controller: nameCtrl,
                      decoration: InputDecoration(
                        labelText: isAddNew
                            ? 'Nama lengkap anggota baru'
                            : 'Nama pengganti yang benar',
                        hintText: 'Siti Aminah',
                      ),
                    ),
                    if (isAddNew) ...[
                      const SizedBox(height: 12),
                      Text('Kelompok usia', style: tt.labelLarge),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (code, label) in const [
                            ('INFANT', 'Balita (0–5 tahun)'),
                            ('CHILD', 'Anak (6–17 tahun)'),
                            ('ADULT', 'Dewasa (18–59 tahun)'),
                            ('ELDERLY', 'Lansia (60 tahun ke atas)'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: ageBand == code,
                              onSelected: (_) =>
                                  setModalState(() => ageBand = code),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      key: const ValueKey('family-name-reason'),
                      controller: reasonCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Catatan (opsional)',
                        hintText: 'Tulis alasan pengajuan bila perlu',
                      ),
                    ),
                    if (formError != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        formError!,
                        style: tt.bodySmall?.copyWith(color: c.dangerText),
                      ),
                    ],
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        key: const ValueKey('family-name-submit'),
                        onPressed: submitting
                            ? null
                            : () async {
                                setModalState(() => submitting = true);
                                final targetMember = !isAddNew
                                    ? (selectedMember ??
                                          initialMember ??
                                          (controller.scopedResidents.isNotEmpty
                                              ? controller.scopedResidents.first
                                              : null))
                                    : null;
                                final ok = await controller
                                    .submitFamilyNameChange(
                                      residentId: targetMember?.id,
                                      currentName: targetMember?.displayName,
                                      proposedName: nameCtrl.text,
                                      ageBand: isAddNew ? ageBand : null,
                                      reason: reasonCtrl.text,
                                    );
                                if (!sheetContext.mounted) return;
                                if (!ok) {
                                  setModalState(() {
                                    submitting = false;
                                    formError =
                                        controller.lastError ??
                                        'Periksa kembali nama yang diajukan.';
                                  });
                                  return;
                                }
                                Navigator.of(sheetContext).pop();
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Pengajuan sudah dikirim. Pengurus RT akan memeriksanya.',
                                    ),
                                  ),
                                );
                              },
                        child: Text(
                          submitting ? 'Mengirim…' : 'Kirim pengajuan',
                        ),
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
    final members = controller.scopedResidents;
    final ownHousehold = controller.households.isNotEmpty
        ? controller.households.first
        : null;
    final familyName = _familyTitle(ownHousehold, members);
    final nameRequests = controller.familyNameRequests;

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
          Text('Status Keluarga', style: tt.headlineMedium),
          const SizedBox(height: 4),
          Text(
            ownHousehold != null
                ? '$familyName (${displayHouseholdCode(ownHousehold.localCode)}) · ${ownHousehold.areaLabel}. Status kedatangan terpisah dari konfirmasi informasi.'
                : 'Status kedatangan terpisah dari konfirmasi informasi.',
            style: tt.bodyMedium,
          ),
          if (!controller.isPrivateScopeLocked) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('family-add-or-rename-button'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(48, 48),
                ),
                onPressed: () => _openFamilyNameSheet(context),
                icon: const Icon(Icons.edit_note_outlined),
                label: const Text('Ajukan Tambah / Ubah Nama Keluarga'),
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (members.isEmpty)
            JagaSectionCard(
              child: Text(
                controller.isPrivateScopeLocked
                    ? 'Daftar anggota keluarga dikunci sampai sesi offline diverifikasi ulang.'
                    : 'Belum ada anggota keluarga pada cakupan akun ini.',
                style: tt.bodyMedium,
              ),
            )
          else
            for (final member in members)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  radius: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          JagaInitialAvatar(name: member.displayName, size: 38),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(member.displayName, style: tt.titleMedium),
                                Text(
                                  displayAgeBandLabel(member.ageBand),
                                  style: tt.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          if (!controller.isPrivateScopeLocked)
                            IconButton(
                              key: ValueKey('family-rename-${member.id}'),
                              tooltip: 'Ajukan ubah nama',
                              onPressed: () => _openFamilyNameSheet(
                                context,
                                initialMember: member,
                              ),
                              icon: Icon(
                                Icons.drive_file_rename_outline,
                                color: c.primary,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      JagaStatusDot(
                        label: whereaboutsLabel(member.whereabouts),
                        color: c.primary,
                      ),
                      const SizedBox(height: 6),
                      JagaStatusDot(
                        label:
                            '${priorityLabel(member.priorityBand)} (bukan triase medis)',
                        color: priorityColor(context, member.priorityBand),
                      ),
                    ],
                  ),
                ),
              ),
          if (nameRequests.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Pengajuan Perubahan Nama', style: tt.titleMedium),
            const SizedBox(height: 8),
            for (final req in nameRequests)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: JagaSectionCard(
                  padding: const EdgeInsets.all(14),
                  radius: 18,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      JagaStatusDot(
                        label: switch (req.status) {
                          'ACCEPTED' => 'Disetujui',
                          'REJECTED' => 'Ditolak',
                          _ => 'Menunggu diperiksa pengurus RT',
                        },
                        color: c.warningText,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        req.isAddNew
                            ? 'Tambah anggota: ${req.proposedName}'
                            : 'Ubah nama: ${req.currentName ?? ''} -> ${req.proposedName}',
                        style: tt.titleSmall,
                      ),
                      if (req.ageBand != null)
                        Text(
                          'Kelompok usia: ${req.ageBand}',
                          style: tt.bodySmall,
                        ),
                      if (req.reason != null)
                        Text('Catatan: ${req.reason}', style: tt.bodySmall),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
