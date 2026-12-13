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
      ProfileScreen(controller: widget.controller),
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
        onTap: (i) => setState(() => _tabIndex = i),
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

    const categories = <(String, String)>[
      ('mobility', 'Bantuan mobilitas dan kendaraan'),
      ('transport', 'Kendaraan evakuasi atau jemputan'),
      ('escort', 'Pendampingan lansia, disabilitas, atau anak'),
      ('information_access', 'Akses informasi titik kumpul'),
      ('other', 'Kebutuhan pendampingan lainnya'),
    ];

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
                20,
                24,
                MediaQuery.of(sheetContext).viewInsets.bottom + 28,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Ajukan Pendampingan', style: tt.titleLarge),
                    const SizedBox(height: 6),
                    Text(
                      'Formulir ini untuk koordinasi pendampingan lokal, bukan layanan gawat darurat 112.',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 16),
                    Text('Untuk siapa bantuan ini?', style: tt.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final member in members)
                          ChoiceChip(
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
                    const SizedBox(height: 14),
                    Text('Kebutuhan fungsional', style: tt.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final entry in categories)
                          ChoiceChip(
                            label: Text(entry.$2, softWrap: true, maxLines: 4),
                            selected: selectedCategory == entry.$1,
                            onSelected: (_) => setModalState(
                              () => selectedCategory = entry.$1,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 18),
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
                                          ? 'Permintaan tersimpan di perangkat, menunggu sinkronisasi server.'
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
                          ? '${ownHousehold.areaLabel} · ${displayHouseholdCode(ownHousehold.localCode)}'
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
          const SizedBox(height: 16),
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
                          Text(
                            ownHousehold != null
                                ? displayHouseholdCode(ownHousehold.localCode)
                                : 'Anggota Keluarga',
                            style: tt.titleMedium,
                          ),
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
                      'Koordinasi bantuan mobilitas dan relawan',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _openAssistanceSheet(context),
                  ),
                  Divider(color: c.borderHairline, height: 1),
                ],
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.menu_book_outlined, color: c.primary),
                  title: const Text('Panduan Kesiapsiagaan'),
                  subtitle: const Text('Langkah hujan abu dan tas siaga'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: const Text('Panduan')),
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
                    'Pantau akses koridor dan laporkan hambatan jalur',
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
                        displayHouseholdCode(req.subjectLabel),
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
        ],
      ),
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

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final members = controller.scopedResidents;
    final ownHousehold = controller.households.isNotEmpty
        ? controller.households.first
        : null;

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
                ? '${ownHousehold.areaLabel} · ${displayHouseholdCode(ownHousehold.localCode)}. Status kedatangan terpisah dari konfirmasi informasi.'
                : 'Status kedatangan terpisah dari konfirmasi informasi.',
            style: tt.bodyMedium,
          ),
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
                                  member.ageBand ??
                                      'Kelompok usia belum dicatat',
                                  style: tt.bodySmall,
                                ),
                              ],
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
        ],
      ),
    );
  }
}
