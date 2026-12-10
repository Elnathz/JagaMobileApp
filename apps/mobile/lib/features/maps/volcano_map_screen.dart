import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../core/models/models.dart';
import '../../shared/widgets/jaga_widgets.dart';

class VolcanoMapScreen extends StatefulWidget {
  const VolcanoMapScreen({
    super.key,
    required this.controller,
    this.isOperational = false,
  });

  final AppController controller;
  final bool isOperational;

  @override
  State<VolcanoMapScreen> createState() => _VolcanoMapScreenState();
}

class _VolcanoMapScreenState extends State<VolcanoMapScreen> {
  bool _showListFallback = false;
  String? _selectedSiteId;

  String _capacityText(SiteView site) {
    if (site.capacity == null) return 'Kapasitas belum diketahui';
    return 'Kapasitas ${site.capacity} orang';
  }

  String _asOfText(SiteView site) {
    if (site.reviewedAtUtc == null) return 'Waktu tinjau belum tersedia';
    return 'Tinjau ${formatUtcTimestamp(site.reviewedAtUtc!)}';
  }

  void _openLegend(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Legenda Peta', style: tt.titleLarge),
              const SizedBox(height: 14),
              _LegendRow(
                icon: Icons.landscape_outlined,
                color: c.primary,
                title: 'Gunung api',
                detail:
                    'Menampilkan status verbatim bila tersedia. Jarak bukan radius aman.',
              ),
              _LegendRow(
                icon: Icons.home_outlined,
                color: c.primary,
                title: 'Posko pengungsian',
                detail: 'Fasilitas terverifikasi petugas komunitas.',
              ),
              _LegendRow(
                icon: Icons.groups_outlined,
                color: c.infoText,
                title: 'Titik kumpul',
                detail: 'Lokasi berkumpul wilayah, bukan arahan rute otomatis.',
              ),
              _LegendRow(
                icon: Icons.monitor_heart_outlined,
                color: c.textSecondary,
                title: 'Fasilitas kesehatan',
                detail: 'Puskesmas dan rujukan kesehatan wilayah.',
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final sites = widget.controller.publicSites;
    final volcanoes = widget.controller.publicVolcanoes;
    final primaryVolcano = volcanoes.isNotEmpty ? volcanoes.first : null;
    final selectedSite =
        sites.where((s) => s.id == _selectedSiteId).firstOrNull ??
        (sites.isNotEmpty ? sites.first : null);

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 104),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.controller.isFixtureMode) ...[
              const JagaSimulationBanner(compact: true),
              const SizedBox(height: 10),
            ],
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.isOperational
                            ? 'Peta Operasional'
                            : 'Peta Gunung Api',
                        style: tt.headlineMedium,
                      ),
                      Text(
                        primaryVolcano?.name ?? 'Lokasi gunung api dan posko',
                        style: tt.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton.outlined(
                  tooltip: 'Legenda peta',
                  onPressed: () => _openLegend(context),
                  icon: const Icon(Icons.layers_outlined),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  key: const ValueKey('map-view-toggle'),
                  tooltip: _showListFallback
                      ? 'Tampilkan peta skematik'
                      : 'Tampilkan daftar lokasi',
                  onPressed: () =>
                      setState(() => _showListFallback = !_showListFallback),
                  icon: Icon(
                    _showListFallback
                        ? Icons.map_outlined
                        : Icons.format_list_bulleted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_showListFallback)
              Expanded(
                child: ListView.separated(
                  itemCount: sites.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    final site = sites[index];
                    return JagaSectionCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              JagaStatusDot(
                                label: siteStatusLabel(site.status),
                                color: c.primary,
                              ),
                              Text(_asOfText(site), style: tt.bodySmall),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(site.name, style: tt.titleMedium),
                          const SizedBox(height: 2),
                          Text(siteKindLabel(site.kind), style: tt.bodyMedium),
                          const SizedBox(height: 8),
                          Text(
                            '${_capacityText(site)}. ${site.sourceLabel}.',
                            style: tt.bodySmall,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              )
            else ...[
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: c.surfaceSecondary,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: c.borderHairline),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _SchematicMapPainter(c.borderControl),
                            ),
                          ),
                          if (primaryVolcano != null)
                            Positioned(
                              left: (box.maxWidth * 0.5 - 88).clamp(
                                12.0,
                                box.maxWidth - 180,
                              ),
                              top: 18,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: c.card,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: c.primary),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.landscape_outlined,
                                      size: 18,
                                      color: c.primary,
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      primaryVolcano.name,
                                      style: tt.labelLarge,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          for (var i = 0; i < sites.length; i++)
                            Positioned(
                              left:
                                  (box.maxWidth * (i.isEven ? 0.25 : 0.65) - 68)
                                      .clamp(8.0, box.maxWidth - 170),
                              top: (box.maxHeight * (0.45 + i * 0.18)).clamp(
                                74.0,
                                box.maxHeight - 56,
                              ),
                              child: GestureDetector(
                                onTap: () => setState(
                                  () => _selectedSiteId = sites[i].id,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selectedSite?.id == sites[i].id
                                        ? c.primary
                                        : c.card,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: selectedSite?.id == sites[i].id
                                          ? c.primary
                                          : c.borderControl,
                                    ),
                                  ),
                                  child: Text(
                                    sites[i].name,
                                    style: tt.labelMedium?.copyWith(
                                      color: selectedSite?.id == sites[i].id
                                          ? c.primaryOnColor
                                          : c.textPrimary,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ),
              if (selectedSite != null) ...[
                const SizedBox(height: 12),
                JagaSectionCard(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          JagaStatusDot(
                            label: siteStatusLabel(selectedSite.status),
                            color: c.primary,
                          ),
                          Text(_asOfText(selectedSite), style: tt.bodySmall),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(selectedSite.name, style: tt.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        widget.isOperational
                            ? 'Terverifikasi ${selectedSite.observedOccupancy ?? 0} warga. ${_capacityText(selectedSite)}.'
                            : '${siteKindLabel(selectedSite.kind)}. ${_capacityText(selectedSite)}.',
                        style: tt.bodyMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(selectedSite.sourceLabel, style: tt.bodySmall),
                    ],
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: tt.labelLarge),
                Text(detail, style: tt.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SchematicMapPainter extends CustomPainter {
  _SchematicMapPainter(this.lineColor);
  final Color lineColor;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = lineColor.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (var i = 1; i <= 4; i++) {
      canvas.drawCircle(
        Offset(size.width * 0.5, 42),
        size.width * 0.18 * i,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SchematicMapPainter oldDelegate) =>
      oldDelegate.lineColor != lineColor;
}
