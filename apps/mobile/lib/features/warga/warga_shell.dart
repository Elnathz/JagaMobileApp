import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../guides/guides_screen.dart';
import '../maps/volcano_map_screen.dart';
import '../reports/report_detail_screen.dart';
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
      extendBody: true,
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
    final noteCtrl = TextEditingController();
    var selectedMember = 'Mbah Supardi';
    var selectedCategory = 'Bantuan mobilitas dan kendaraan';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                24,
                20,
                24,
                MediaQuery.of(context).viewInsets.bottom + 28,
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
                    Text('Anggota keluarga', style: tt.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final name in [
                          'Mbah Supardi',
                          'Ani Wijaya',
                          'Budi Santoso',
                        ])
                          ChoiceChip(
                            label: Text(name),
                            selected: selectedMember == name,
                            onSelected: (_) =>
                                setModalState(() => selectedMember = name),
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
                        for (final cat in [
                          'Bantuan mobilitas dan kendaraan',
                          'Pendampingan lansia atau balita',
                          'Informasi rute titik kumpul',
                        ])
                          ChoiceChip(
                            label: Text(cat),
                            selected: selectedCategory == cat,
                            onSelected: (_) =>
                                setModalState(() => selectedCategory = cat),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: noteCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        hintText: 'Catatan tambahan singkat (opsional)',
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () async {
                          await controller.submitAssistanceRequest(
                            memberName: selectedMember,
                            category: selectedCategory,
                            note: noteCtrl.text.trim(),
                          );
                          if (context.mounted) {
                            Navigator.of(context).pop();
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Permintaan tersimpan di perangkat, menunggu sinkronisasi server.',
                                ),
                              ),
                            );
                          }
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
    final report = controller.primaryReport;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 112),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Desa Umbulharjo, Cangkringan', style: tt.bodySmall),
                    Text('Beranda', style: tt.headlineMedium),
                    Text(
                      'Dusun Kinahrejo RT 01, Keluarga Budi Santoso',
                      style: tt.bodySmall,
                    ),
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
          JagaVolcanoCard(
            report: report,
            onOpenDetail: () {
              Navigator.of(context).push(
                jagaPageRoute<void>(
                  context,
                  ReportDetailScreen(controller: controller),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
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
                        Text('Keluarga Budi Santoso', style: tt.titleMedium),
                        Text(
                          'Budi Santoso, Ani Wijaya, Mbah Supardi',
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
          JagaSectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            radius: 20,
            child: Column(
              children: [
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FamilyTab extends StatelessWidget {
  const _FamilyTab({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final members = controller.scopedResidents;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 112),
        children: [
          Text('Status Keluarga', style: tt.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Keluarga Budi Santoso, Dusun Kinahrejo RT 01. Status kedatangan terpisah dari konfirmasi informasi.',
            style: tt.bodyMedium,
          ),
          const SizedBox(height: 16),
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
                        JagaInitialAvatar(name: member.name, size: 38),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(member.name, style: tt.titleMedium),
                              Text(member.ageBand, style: tt.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    JagaStatusDot(
                      label: member.whereaboutsDetail,
                      color: c.primary,
                    ),
                    const SizedBox(height: 6),
                    Text(member.priorityReason, style: tt.bodySmall),
                    const SizedBox(height: 4),
                    Text(
                      'Pembaruan terakhir ${member.lastObservedLabel}',
                      style: tt.bodySmall,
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
