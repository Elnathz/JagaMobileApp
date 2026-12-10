import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../shared_screens/sync_and_profile_screens.dart';

class RelawanShell extends StatefulWidget {
  const RelawanShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<RelawanShell> createState() => _RelawanShellState();
}

class _RelawanShellState extends State<RelawanShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      _VolunteerTasksTab(controller: widget.controller),
      _ShelterRapidCheckInTab(controller: widget.controller),
      _QrOfflineTab(controller: widget.controller),
      ProfileScreen(controller: widget.controller),
    ];

    return Scaffold(
      extendBody: true,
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

class _VolunteerTasksTab extends StatelessWidget {
  const _VolunteerTasksTab({required this.controller});
  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final tasks = controller.volunteerTasks;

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
                    Text('Tugas Relawan', style: tt.headlineMedium),
                    Text(
                      'Relawan Rina Kusuma, Posko Balai Desa',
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
                        JagaStatusDot(
                          label: priorityLabel(task.priorityBand),
                          color: priorityColor(context, task.priorityBand),
                        ),
                        Text(task.statusLabel, style: tt.bodySmall),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(task.subjectName, style: tt.titleMedium),
                    Text(
                      '${task.dusunRt}, ${task.category}',
                      style: tt.bodySmall,
                    ),
                    const SizedBox(height: 6),
                    Text(task.reason, style: tt.bodyMedium),
                  ],
                ),
              ),
            ),
          JagaSourceFooter(
            sourceText:
                'Antrean kerja operasional Desa Umbulharjo (bukan triase medis)',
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

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final residents = widget.controller.scopedResidents
        .where((r) {
          if (_query.trim().isEmpty) return true;
          final q = _query.toLowerCase();
          return r.name.toLowerCase().contains(q) ||
              r.dusunRt.toLowerCase().contains(q) ||
              r.householdName.toLowerCase().contains(q);
        })
        .toList(growable: false);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Rapid Check-In', style: tt.headlineMedium),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.brandTint,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'Posko Balai Desa',
                    style: tt.labelMedium?.copyWith(color: c.primary),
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
                hintText: 'Cari nama warga atau dusun',
              ),
            ),
            if (_receiptMessage != null) ...[
              const SizedBox(height: 10),
              Container(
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
              child: ListView(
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
                                      if (_selectedIds.contains(person.id)) {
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
                                      Text(person.name, style: tt.titleMedium),
                                      Text(
                                        '${person.ageBand}, ${person.dusunRt}',
                                        style: tt.bodySmall,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        person.whereaboutsDetail,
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
                onPressed: _selectedIds.isEmpty || widget.controller.isBusy
                    ? null
                    : () async {
                        final count = await widget.controller
                            .recordRapidCheckIn(
                              siteName: 'Posko Balai Desa Umbulharjo',
                              residentIds: _selectedIds.toList(),
                            );
                        setState(() {
                          _selectedIds.clear();
                          _receiptMessage =
                              '$count individu tercatat di perangkat, menunggu sinkronisasi server.';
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
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 112),
        children: [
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
