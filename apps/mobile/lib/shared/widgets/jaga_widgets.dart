import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/jaga_tokens.dart';
import '../data/merapi_fixture_repository.dart';
import '../models/jaga_models.dart';
import 'jaga_motion.dart';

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
                Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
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
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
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
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.borderHairline),
        boxShadow: [
          BoxShadow(
            color: const Color(
              0xFF0F172A,
            ).withValues(alpha: isDark ? 0.25 : 0.06),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 136,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Hero(
                  tag: 'volcano-hero-${report.id}',
                  child: Image.asset(
                    'assets/illustrations/hero_merapi_editorial.jpg',
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, -0.15),
                  ),
                ),
                if (isDark)
                  Container(
                    color: const Color(0xFF0F172A).withValues(alpha: 0.42),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 52,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          c.card.withValues(alpha: 0.0),
                          c.card.withValues(alpha: 0.92),
                          c.card,
                        ],
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: c.card.withValues(alpha: 0.90),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: c.borderHairline.withValues(alpha: 0.8),
                      ),
                    ),
                    child: Text(
                      report.distanceLabel,
                      style: tt.bodySmall?.copyWith(
                        color: c.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    JagaStatusDot(
                      label: 'Informasi MAGMA',
                      color: c.primary,
                      textStyle: tt.labelMedium?.copyWith(
                        color: c.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      report.cycleVersionLabel,
                      style: tt.bodySmall?.copyWith(color: c.textMuted),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  report.volcanoName,
                  style: tt.headlineMedium?.copyWith(letterSpacing: -0.5),
                ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: c.surfaceSecondary.withValues(alpha: 0.72),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.borderHairline),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final narrow = constraints.maxWidth < 250;
                      if (narrow) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _MetricCell(
                              label: 'Status aktivitas',
                              value: report.activityLevelText,
                            ),
                            Divider(color: c.borderHairline, height: 18),
                            _MetricCell(
                              label: 'Waktu terbit',
                              value: report.issuedAtLabel,
                            ),
                          ],
                        );
                      }
                      return IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: _MetricCell(
                                label: 'Status aktivitas',
                                value: report.activityLevelText,
                              ),
                            ),
                            VerticalDivider(
                              color: c.borderHairline,
                              width: 24,
                              thickness: 1,
                            ),
                            Expanded(
                              flex: 2,
                              child: _MetricCell(
                                label: 'Waktu terbit',
                                value: report.issuedAtLabel,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: onOpenDetail,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('Lihat detail laporan'),
                        SizedBox(width: 8),
                        Icon(Icons.arrow_forward, size: 18),
                      ],
                    ),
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

class _MetricCell extends StatelessWidget {
  const _MetricCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: tt.bodySmall?.copyWith(color: c.textMuted)),
        const SizedBox(height: 4),
        Text(
          value,
          style: tt.labelLarge?.copyWith(color: c.textPrimary, height: 1.35),
        ),
      ],
    );
  }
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
        child: RepaintBoundary(
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(30),
              boxShadow: [
                BoxShadow(
                  color: const Color(
                    0xFF0F172A,
                  ).withValues(alpha: isDark ? 0.35 : 0.10),
                  blurRadius: 28,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: c.card.withValues(alpha: 0.94),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(
                      color: c.borderHairline.withValues(alpha: 0.75),
                    ),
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
      child: Center(
        heightFactor: 1.0,
        child: JagaTapScale(
          onTap: onTap,
          pressedScale: 0.94,
          child: AnimatedContainer(
            duration: JagaMotionScope.duration(context, 160),
            curve: Curves.easeOutCubic,
            constraints: const BoxConstraints(minHeight: 48, minWidth: 68),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? c.brandTint : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  selected ? item.activeIcon : item.icon,
                  size: 21,
                  color: selected ? c.primary : c.textMuted,
                ),
                const SizedBox(height: 2),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? c.primary : c.textSecondary,
                  ),
                ),
              ],
            ),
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
