import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../maps/volcano_map_screen.dart';
import '../shared_screens/sync_and_profile_screens.dart';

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
      ProfileScreen(controller: widget.controller),
    ];

    return Scaffold(
      extendBody: true,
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
            label: 'Ringkasan',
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
            label: 'Profil',
            icon: Icons.person_outline,
            activeIcon: Icons.person,
          ),
        ],
      ),
    );
  }
}

class _CoordinatorSummaryTab extends StatelessWidget {
  const _CoordinatorSummaryTab({
    required this.controller,
    required this.onSwitchTab,
  });

  final AppController controller;
  final ValueChanged<int> onSwitchTab;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final op = controller.operationSnapshot;
    final report = controller.primaryReport;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 112),
        children: [
          if (controller.isDrillMode)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: c.warningTint,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.warningText.withValues(alpha: 0.4)),
              ),
              child: JagaStatusDot(
                label: 'Mode Latihan aktif, terisolasi dari operasi nyata',
                color: c.warningText,
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Desa Umbulharjo, Cangkringan', style: tt.bodySmall),
                    Text('Ringkasan', style: tt.headlineMedium),
                    Text(
                      'Koordinator Hendra Wijaya, Kinahrejo dan Kaliadem',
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
          JagaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(report.volcanoName, style: tt.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Status aktivitas resmi ${report.activityLevelText}',
                  style: tt.bodyMedium,
                ),
                Divider(color: c.borderHairline, height: 22),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Cakupan konfirmasi informasi',
                          style: tt.bodySmall,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${op.cycleConfirmedHouseholds}/${op.cycleTotalHouseholds}',
                          style: tt.displaySmall?.copyWith(color: c.primary),
                        ),
                      ],
                    ),
                    Text('rumah tangga', style: tt.bodySmall),
                  ],
                ),
                JagaSourceFooter(
                  sourceText: report.sourceLabel,
                  asOfText: op.asOfLabel,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          JagaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                JagaStatusDot(label: 'Operasi aktif', color: c.primary),
                const SizedBox(height: 8),
                Text(op.name, style: tt.titleLarge),
                Text(op.authorityRef, style: tt.bodySmall),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 14,
                  runSpacing: 12,
                  children: [
                    _BucketCount(label: 'Posko', count: op.verifiedShelter),
                    _BucketCount(
                      label: 'Titik kumpul',
                      count: op.verifiedAssembly,
                    ),
                    _BucketCount(label: 'Berangkat', count: op.departed),
                    _BucketCount(
                      label: 'Perjalanan',
                      count: op.reportedTransit,
                    ),
                    _BucketCount(
                      label: 'Belum diketahui',
                      count: op.unknown,
                      highlightColor: c.warningText,
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () => onSwitchTab(2),
                        child: const Text('Kelola operasi'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => Scaffold(
                                appBar: AppBar(
                                  title: const Text('Peta Operasional'),
                                ),
                                body: VolcanoMapScreen(
                                  controller: controller,
                                  isOperational: true,
                                ),
                              ),
                            ),
                          );
                        },
                        child: const Text('Buka peta'),
                      ),
                    ),
                  ],
                ),
              ],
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

class _CoordinatorRosterTab extends StatelessWidget {
  const _CoordinatorRosterTab({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final residents = controller.scopedResidents;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 112),
        children: [
          Text('Warga dan Prioritas', style: tt.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Antrean prioritas pendampingan operasional Desa Umbulharjo, bukan triase medis.',
            style: tt.bodyMedium,
          ),
          const SizedBox(height: 16),
          for (final person in residents)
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
                        JagaStatusDot(
                          label: priorityLabel(person.priorityBand),
                          color: priorityColor(context, person.priorityBand),
                        ),
                        Text(person.ageBand, style: tt.bodySmall),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        JagaInitialAvatar(name: person.name, size: 38),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(person.name, style: tt.titleMedium),
                              Text(
                                '${person.dusunRt}, ${person.householdName}',
                                style: tt.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(person.whereaboutsDetail, style: tt.bodyMedium),
                    const SizedBox(height: 4),
                    Text(person.priorityReason, style: tt.bodySmall),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CoordinatorOperationTab extends StatelessWidget {
  const _CoordinatorOperationTab({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final op = controller.operationSnapshot;

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 112),
        children: [
          Text('Operasi Evakuasi', style: tt.headlineMedium),
          const SizedBox(height: 4),
          Text(
            'Pembukaan dan penutupan operasi selalu memerlukan referensi arahan resmi.',
            style: tt.bodyMedium,
          ),
          const SizedBox(height: 16),
          JagaSectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(op.name, style: tt.titleLarge),
                const SizedBox(height: 4),
                Text(op.authorityRef, style: tt.bodySmall),
                const SizedBox(height: 12),
                Text(
                  'Sasaran ${op.totalTargets} warga aktif di Dusun Kinahrejo RT 01 dan Dusun Kaliadem RT 02.',
                  style: tt.bodyMedium,
                ),
                const SizedBox(height: 12),
                JagaStatusDot(
                  label: '${op.openConflicts} konflik kedatangan perlu tinjau',
                  color: c.dangerText,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          JagaSectionCard(
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mode Latihan Terisolasi'),
              subtitle: const Text(
                'Uji alur evakuasi tanpa mengirim notifikasi ke operasi nyata',
              ),
              value: controller.isDrillMode,
              onChanged: controller.setDrillMode,
            ),
          ),
        ],
      ),
    );
  }
}
