import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';
import '../guides/guides_screen.dart';
import '../maps/volcano_map_screen.dart';
import '../reports/report_detail_screen.dart';

class GuestShell extends StatefulWidget {
  const GuestShell({
    super.key,
    required this.controller,
    required this.onRequestLogin,
  });

  final AppController controller;
  final VoidCallback onRequestLogin;

  @override
  State<GuestShell> createState() => _GuestShellState();
}

class _GuestShellState extends State<GuestShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final pages = [
      _GuestHomeTab(
        controller: widget.controller,
        onRequestLogin: widget.onRequestLogin,
        onSwitchTab: (i) => setState(() => _tabIndex = i),
      ),
      VolcanoMapScreen(controller: widget.controller),
      GuidesScreen(controller: widget.controller),
    ];

    return Scaffold(
      extendBody: false,
      body: JagaAnimatedSwitcher(
        durationMs: 170,
        child: KeyedSubtree(
          key: ValueKey('guest-tab-$_tabIndex'),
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
            label: 'Panduan',
            icon: Icons.menu_book_outlined,
            activeIcon: Icons.menu_book,
          ),
        ],
      ),
    );
  }
}

class _GuestHomeTab extends StatefulWidget {
  const _GuestHomeTab({
    required this.controller,
    required this.onRequestLogin,
    required this.onSwitchTab,
  });

  final AppController controller;
  final VoidCallback onRequestLogin;
  final ValueChanged<int> onSwitchTab;

  @override
  State<_GuestHomeTab> createState() => _GuestHomeTabState();
}

class _GuestHomeTabState extends State<_GuestHomeTab> {
  int _filter = 0;
  static const _filters = ['Terdekat', 'Relevan', 'Terbaru'];
  bool _isLocating = false;
  String? _gpsNotice;

  static int _levelRank(String? raw) {
    final lower = (raw ?? '').toLowerCase();
    if (lower.contains('awas') || lower.contains('level iv')) return 4;
    if (lower.contains('siaga') || lower.contains('level iii')) return 3;
    if (lower.contains('waspada') || lower.contains('level ii')) return 2;
    if (lower.contains('normal') || lower.contains('level i')) return 1;
    return 0;
  }

  Future<void> _detectNearestVolcanoes() async {
    if (_isLocating) return;
    setState(() {
      _isLocating = true;
      _gpsNotice = null;
    });
    try {
      final result = await widget.controller.requestOneShotLocation();
      if (!mounted) return;
      if (widget.controller.selectNearestVolcano(result) == null) {
        setState(() {
          _gpsNotice =
              'Lokasi perangkat belum tersedia. Menampilkan gunung berdasarkan status resmi.';
        });
        return;
      }
      setState(() {
        _gpsNotice =
            'Jarak garis lurus dihitung sekali dari lokasi Anda (tidak disimpan dan bukan radius aman).';
      });
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  ReportVersionView? _featuredReportForFilter({
    required List<VolcanoView> volcanoes,
    required List<ReportVersionView> currentReports,
    required Map<String, double> distances,
  }) {
    if (currentReports.isEmpty) return widget.controller.latestReport;
    if (_filter == 0) {
      if (distances.isNotEmpty) {
        String? nearestId;
        double bestKm = double.infinity;
        for (final entry in distances.entries) {
          if (entry.value < bestKm) {
            bestKm = entry.value;
            nearestId = entry.key;
          }
        }
        if (nearestId != null) {
          for (final r in currentReports) {
            if (r.volcanoId == nearestId) return r;
          }
        }
      }
    } else if (_filter == 1) {
      final sorted = List<ReportVersionView>.of(currentReports)
        ..sort((a, b) {
          final cmp = _levelRank(b.levelRaw).compareTo(_levelRank(a.levelRaw));
          if (cmp != 0) return cmp;
          return a.volcanoName.compareTo(b.volcanoName);
        });
      return sorted.first;
    } else if (_filter == 2) {
      final sorted = List<ReportVersionView>.of(currentReports)
        ..sort((a, b) {
          final ta = a.issuedAtUtc ?? a.fetchedAtUtc;
          final tb = b.issuedAtUtc ?? b.fetchedAtUtc;
          if (ta != null && tb != null) return tb.compareTo(ta);
          if (tb != null) return 1;
          if (ta != null) return -1;
          return b.versionSeq.compareTo(a.versionSeq);
        });
      return sorted.first;
    }
    return widget.controller.latestReport ?? currentReports.first;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final volcanoes = widget.controller.publicVolcanoes;
    final currentReports = widget.controller.currentReports;
    final distances = widget.controller.volcanoDistancesKm;
    final report = _featuredReportForFilter(
      volcanoes: volcanoes,
      currentReports: currentReports,
      distances: distances,
    );
    final featuredDistance = report != null
        ? distances[report.volcanoId]
        : null;
    final sortMode = switch (_filter) {
      0 => VolcanoConditionSortMode.nearest,
      1 => VolcanoConditionSortMode.relevant,
      _ => VolcanoConditionSortMode.latest,
    };

    return SafeArea(
      bottom: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
        children: [
          if (widget.controller.isFixtureMode) ...[
            const JagaSimulationBanner(compact: true),
            const SizedBox(height: 12),
          ],
          Row(
            children: [
              const JagaLogoMark(size: 38, borderRadius: 11),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'JAGA',
                      style: tt.titleLarge?.copyWith(
                        color: c.primary,
                        letterSpacing: -0.4,
                      ),
                    ),
                    Text('Akses Publik', style: tt.bodySmall),
                  ],
                ),
              ),
              OutlinedButton(
                onPressed: widget.onRequestLogin,
                style: OutlinedButton.styleFrom(
                  backgroundColor: c.card,
                  foregroundColor: c.textPrimary,
                  side: BorderSide(color: c.borderControl),
                  minimumSize: const Size(76, 40),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Masuk'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              for (var i = 0; i < _filters.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 22),
                  child: InkWell(
                    onTap: () => setState(() => _filter = i),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.only(bottom: 10, top: 2),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: _filter == i
                                ? c.primary
                                : Colors.transparent,
                            width: 2.2,
                          ),
                        ),
                      ),
                      child: Text(
                        _filters[i],
                        style: tt.labelLarge?.copyWith(
                          color: _filter == i ? c.primary : c.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          Divider(color: c.borderHairline, height: 1),
          const SizedBox(height: 18),
          if (report != null)
            JagaAnimatedSwitcher(
              durationMs: 180,
              child: JagaVolcanoCard(
                key: ValueKey('${report.id}-$_filter'),
                report: report,
                distanceKm: featuredDistance,
                onOpenDetail: () {
                  Navigator.of(context).push(
                    jagaPageRoute<void>(
                      context,
                      ReportDetailScreen(
                        controller: widget.controller,
                        report: report,
                      ),
                    ),
                  );
                },
              ),
            )
          else
            JagaSectionCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Belum ada laporan tersedia', style: tt.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                    'Laporan gunung api resmi belum tersedia saat ini. Tarik untuk menyegarkan atau baca panduan di bawah.',
                    style: tt.bodyMedium,
                  ),
                ],
              ),
            ),
          if (_gpsNotice != null) ...[
            const SizedBox(height: 8),
            Text(
              _gpsNotice!,
              style: tt.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ],
          const SizedBox(height: 16),
          if (volcanoes.isNotEmpty) ...[
            JagaVolcanoConditionSection(
              volcanoes: volcanoes,
              reports: currentReports,
              sortMode: sortMode,
              distancesKmByVolcanoId: distances,
              onRequestNearestGps: _detectNearestVolcanoes,
              isLocatingNearest: _isLocating,
              preferredVolcanoId:
                  widget.controller.preferredVolcanoId ?? report?.volcanoId,
              onOpenMap: () => widget.onSwitchTab(1),
              onSelectVolcano: (volcano, selectedReport) {
                widget.controller.selectVolcano(volcano.id);
                if (selectedReport != null) {
                  Navigator.of(context).push(
                    jagaPageRoute<void>(
                      context,
                      ReportDetailScreen(
                        controller: widget.controller,
                        report: selectedReport,
                      ),
                    ),
                  );
                } else {
                  widget.onSwitchTab(1);
                }
              },
            ),
            const SizedBox(height: 16),
          ],
          JagaSectionCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            radius: 22,
            child: Column(
              children: [
                _ActionRow(
                  icon: Icons.map_outlined,
                  title: 'Peta gunung api dan posko publik',
                  subtitle: 'Tampilan peta atau daftar tanpa akun',
                  onTap: () => widget.onSwitchTab(1),
                ),
                Divider(color: c.borderHairline, height: 1),
                _ActionRow(
                  icon: Icons.menu_book_outlined,
                  title: 'Panduan dan kontak kesiapsiagaan',
                  subtitle: 'Tersimpan offline untuk dibaca kapan saja',
                  onTap: () => widget.onSwitchTab(2),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: c.brandTint,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: c.primary),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: tt.titleMedium),
                  const SizedBox(height: 2),
                  Text(subtitle, style: tt.bodySmall),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: c.textMuted),
          ],
        ),
      ),
    );
  }
}
