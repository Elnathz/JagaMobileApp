import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/models/jaga_models.dart';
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
  ShelterSite? _selectedSite;

  @override
  void initState() {
    super.initState();
    final sites = widget.controller.verifiedSites;
    if (sites.isNotEmpty) _selectedSite = sites.first;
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
                    'Menampilkan status resmi verbatim bila tersedia. Jarak bukan radius aman.',
              ),
              _LegendRow(
                icon: Icons.home_outlined,
                color: c.primary,
                title: 'Posko pengungsian',
                detail: 'Fasilitas terverifikasi petugas desa.',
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
    final sites = widget.controller.verifiedSites;

    return SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 104),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                        'Gunung Merapi dan fasilitas Desa Umbulharjo',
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
                                label: site.statusLabel,
                                color: c.primary,
                              ),
                              Text(site.asOfLabel, style: tt.bodySmall),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(site.name, style: tt.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            '${site.typeLabel}, ${site.areaLabel}',
                            style: tt.bodyMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${site.capacityText}. ${site.sourceLabel}.',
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
                          // Mount Merapi marker (no fake safe radius!)
                          Positioned(
                            left: box.maxWidth * 0.44 - 64,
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
                                  Text('Gunung Merapi', style: tt.labelLarge),
                                ],
                              ),
                            ),
                          ),
                          if (widget.isOperational) ...[
                            Positioned(
                              left: 16,
                              top: box.maxHeight * 0.30,
                              child: _AreaPill(label: 'Kinahrejo RT 01 · 4/7'),
                            ),
                            Positioned(
                              right: 16,
                              top: box.maxHeight * 0.28,
                              child: _AreaPill(label: 'Kaliadem RT 02 · 3/5'),
                            ),
                          ],
                          for (final site in sites)
                            Positioned(
                              left: (box.maxWidth * site.mapX - 64).clamp(
                                8.0,
                                box.maxWidth - 150,
                              ),
                              top: (box.maxHeight * site.mapY - 22).clamp(
                                68.0,
                                box.maxHeight - 56,
                              ),
                              child: GestureDetector(
                                onTap: () =>
                                    setState(() => _selectedSite = site),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _selectedSite?.id == site.id
                                        ? c.primary
                                        : c.card,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: _selectedSite?.id == site.id
                                          ? c.primary
                                          : c.borderControl,
                                    ),
                                  ),
                                  child: Text(
                                    site.name.replaceFirst(' Umbulharjo', ''),
                                    style: tt.labelMedium?.copyWith(
                                      color: _selectedSite?.id == site.id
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
              if (_selectedSite != null) ...[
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
                            label: _selectedSite!.statusLabel,
                            color: c.primary,
                          ),
                          Text(_selectedSite!.asOfLabel, style: tt.bodySmall),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(_selectedSite!.name, style: tt.titleMedium),
                      const SizedBox(height: 4),
                      Text(
                        widget.isOperational
                            ? 'Terverifikasi ${_selectedSite!.verifiedOccupancy} warga. ${_selectedSite!.capacityText}.'
                            : '${_selectedSite!.typeLabel}. ${_selectedSite!.capacityText}.',
                        style: tt.bodyMedium,
                      ),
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

class _AreaPill extends StatelessWidget {
  const _AreaPill({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.borderHairline),
      ),
      child: JagaStatusDot(label: label, color: c.primary),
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
