import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/jaga_tokens.dart';
import '../data/merapi_fixture_repository.dart';
import '../models/jaga_models.dart';

class JagaLogoMark extends StatelessWidget {
  const JagaLogoMark({super.key, this.size = 76, this.borderRadius = 22});

  final double size;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Semantics(
      label: 'Logo JAGA',
      child: Container(
        key: const ValueKey('jaga-logo-mark'),
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: c.primary.withValues(alpha: 0.22),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: Image.asset(
            'assets/branding/jaga_logo_mark.png',
            width: size,
            height: size,
            fit: BoxFit.cover,
          ),
        ),
      ),
    );
  }
}

class TopoContourBackdrop extends StatelessWidget {
  const TopoContourBackdrop({
    super.key,
    required this.child,
    this.borderRadius,
  });

  final Widget child;
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: borderRadius ?? BorderRadius.zero,
      child: Stack(
        children: [
          Positioned.fill(child: Container(color: const Color(0xFF1E40AF))),
          Positioned.fill(child: CustomPaint(painter: _TopoLinesPainter())),
          child,
        ],
      ),
    );
  }
}

class _TopoLinesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;

    for (var i = 0; i < 6; i++) {
      final yOffset = size.height * (0.12 + i * 0.16);
      final path = Path()
        ..moveTo(-20, yOffset + 24)
        ..cubicTo(
          size.width * 0.28,
          yOffset - 22,
          size.width * 0.65,
          yOffset + 34,
          size.width + 20,
          yOffset - 16,
        );
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class JagaStatusDot extends StatelessWidget {
  const JagaStatusDot({
    super.key,
    required this.label,
    required this.color,
    this.textStyle,
  });

  final String label;
  final Color color;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            label,
            style:
                textStyle ??
                Theme.of(context).textTheme.labelMedium
                    ?.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

class JagaSectionCard extends StatelessWidget {
  const JagaSectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.radius = 22,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: c.borderHairline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class JagaSourceFooter extends StatelessWidget {
  const JagaSourceFooter({super.key, required this.sourceText, this.asOfText});

  final String sourceText;
  final String? asOfText;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Divider(color: c.borderHairline, height: 24),
        Text(
          asOfText == null
              ? 'Sumber $sourceText.'
              : 'Sumber $sourceText. $asOfText.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 2),
        Text(
          InMemoryJagaFixtureRepository.officialDisclaimer,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: c.textSecondary),
        ),
      ],
    );
  }
}

class JagaVolcanoCard extends StatelessWidget {
  const JagaVolcanoCard({
    super.key,
    required this.report,
    required this.onOpenDetail,
  });

  final VolcanoReport report;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.borderHairline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Minimalist Cobalt mountain silhouette banner
          SizedBox(
            height: 82,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [c.brandTint, c.card],
                    ),
                  ),
                ),
                CustomPaint(painter: _MountainSilhouettePainter(c.primary)),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Text(
                      'Informasi MAGMA',
                      style: tt.labelLarge?.copyWith(color: c.primary),
                    ),
                    Text(
                      report.distanceLabel,
                      style: tt.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(report.volcanoName, style: tt.headlineMedium),
                Divider(color: c.borderHairline, height: 24),
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  children: [
                    ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: 130,
                        maxWidth: 200,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Status aktivitas', style: tt.bodySmall),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: c.neutralTint,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: c.borderHairline),
                            ),
                            child: Text(
                              report.activityLevelText,
                              style: tt.labelMedium?.copyWith(
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 110),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Waktu terbit', style: tt.bodySmall),
                          const SizedBox(height: 8),
                          Text(report.issuedAtLabel, style: tt.titleMedium),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: onOpenDetail,
                    child: const Text('Lihat detail laporan'),
                  ),
                ),
                JagaSourceFooter(
                  sourceText: report.sourceLabel,
                  asOfText: report.asOfLabel,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MountainSilhouettePainter extends CustomPainter {
  _MountainSilhouettePainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final back = Paint()..color = color.withValues(alpha: 0.08);
    final front = Paint()..color = color.withValues(alpha: 0.13);

    final p1 = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width * 0.18, size.height * 0.34)
      ..lineTo(size.width * 0.42, size.height * 0.65)
      ..lineTo(size.width * 0.68, size.height * 0.22)
      ..lineTo(size.width, size.height * 0.56)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(p1, back);

    final p2 = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width * 0.30, size.height * 0.52)
      ..lineTo(size.width * 0.54, size.height * 0.28)
      ..lineTo(size.width * 0.84, size.height * 0.72)
      ..lineTo(size.width, size.height * 0.64)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(p2, front);
  }

  @override
  bool shouldRepaint(covariant _MountainSilhouettePainter oldDelegate) =>
      oldDelegate.color != color;
}

class JagaNavItem {
  const JagaNavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });

  final String label;
  final IconData icon;
  final IconData activeIcon;
}

class JagaFloatingNavBar extends StatelessWidget {
  const JagaFloatingNavBar({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  final List<JagaNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: RepaintBoundary(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                decoration: BoxDecoration(
                  color: c.card.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(color: c.borderHairline),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    for (var i = 0; i < items.length; i++)
                      Expanded(
                        child: _NavButton(
                          item: items[i],
                          selected: i == currentIndex,
                          onTap: () => onTap(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  final JagaNavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(22),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? c.brandTint : Colors.transparent,
            borderRadius: BorderRadius.circular(22),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? item.activeIcon : item.icon,
                size: 22,
                color: selected ? c.primary : c.textMuted,
              ),
              const SizedBox(height: 2),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? c.primary : c.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Color priorityColor(BuildContext context, PriorityBand band) {
  final c = context.jaga;
  return switch (band) {
    PriorityBand.urgentReview => c.dangerText,
    PriorityBand.assistance => c.warningText,
    PriorityBand.unassessed => c.neutralText,
    PriorityBand.followUp => c.infoText,
    PriorityBand.routine => c.successText,
  };
}

String priorityLabel(PriorityBand band) {
  return switch (band) {
    PriorityBand.urgentReview => 'Tinjau segera',
    PriorityBand.assistance => 'Butuh pendampingan',
    PriorityBand.unassessed => 'Profil belum dinilai',
    PriorityBand.followUp => 'Tindak lanjut',
    PriorityBand.routine => 'Mandiri tercatat',
  };
}
