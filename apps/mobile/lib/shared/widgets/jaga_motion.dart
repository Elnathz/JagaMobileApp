import 'package:material_ui/material_ui.dart';

/// Carries user reduced-motion preference down the widget tree.
/// Collapses all noncritical transitions to Duration.zero when enabled.
class JagaMotionScope extends InheritedWidget {
  const JagaMotionScope({
    super.key,
    required this.reducedMotion,
    required super.child,
  });

  final bool reducedMotion;

  static bool isReduced(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<JagaMotionScope>();
    final platformReduced =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return (scope?.reducedMotion ?? false) || platformReduced;
  }

  static Duration duration(BuildContext context, int milliseconds) {
    return isReduced(context)
        ? Duration.zero
        : Duration(milliseconds: milliseconds);
  }

  @override
  bool updateShouldNotify(JagaMotionScope oldWidget) =>
      reducedMotion != oldWidget.reducedMotion;
}

/// Subtle 120ms tactile press feedback (UI/UX Pro Max: no 0ms dead taps).
class JagaTapScale extends StatefulWidget {
  const JagaTapScale({
    super.key,
    required this.child,
    this.onTap,
    this.pressedScale = 0.975,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double pressedScale;

  @override
  State<JagaTapScale> createState() => _JagaTapScaleState();
}

class _JagaTapScaleState extends State<JagaTapScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final d = JagaMotionScope.duration(context, 120);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: widget.onTap == null ? null : (_) => _setPressed(true),
      onTapUp: widget.onTap == null ? null : (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? widget.pressedScale : 1.0,
        duration: d,
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: _pressed ? 0.92 : 1.0,
          duration: d,
          curve: Curves.easeOutCubic,
          child: widget.child,
        ),
      ),
    );
  }
}

/// Smooth 180ms fade + slight vertical glide for content or tab swaps.
class JagaAnimatedSwitcher extends StatelessWidget {
  const JagaAnimatedSwitcher({
    super.key,
    required this.child,
    this.durationMs = 190,
  });

  final Widget child;
  final int durationMs;

  @override
  Widget build(BuildContext context) {
    final reduced = JagaMotionScope.isReduced(context);
    final d = reduced ? Duration.zero : Duration(milliseconds: durationMs);
    return AnimatedSwitcher(
      duration: d,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        if (reduced) return child;
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.025),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: slide, child: child),
        );
      },
      child: child,
    );
  }
}

/// Calm 200ms page route with reduced-motion fallback.
Route<T> jagaPageRoute<T>(BuildContext context, Widget page) {
  final reduced = JagaMotionScope.isReduced(context);
  return PageRouteBuilder<T>(
    transitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 200),
    reverseTransitionDuration: reduced
        ? Duration.zero
        : const Duration(milliseconds: 170),
    pageBuilder: (_, _, _) => page,
    transitionsBuilder: (_, animation, _, child) {
      if (reduced) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, 0.03),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
    },
  );
}

/// Quiet identity initial avatar (Taste skill: people as themselves, pale distinct tints).
class JagaInitialAvatar extends StatelessWidget {
  const JagaInitialAvatar({super.key, required this.name, this.size = 40});

  final String name;
  final double size;

  static const _lightTints = [
    (bg: Color(0xFFEBF2FF), fg: Color(0xFF1E40AF)),
    (bg: Color(0xFFEFF6EE), fg: Color(0xFF166534)),
    (bg: Color(0xFFFEF3E7), fg: Color(0xFF9A3412)),
    (bg: Color(0xFFF3EEFA), fg: Color(0xFF5B21B6)),
    (bg: Color(0xFFEAF6F6), fg: Color(0xFF115E59)),
  ];

  static const _darkTints = [
    (bg: Color(0xFF1E3A8A), fg: Color(0xFFBFDBFE)),
    (bg: Color(0xFF14532D), fg: Color(0xFFBBF7D0)),
    (bg: Color(0xFF431407), fg: Color(0xFFFED7AA)),
    (bg: Color(0xFF3B0764), fg: Color(0xFFE9D5FF)),
    (bg: Color(0xFF134E4A), fg: Color(0xFF99F6E4)),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? _darkTints : _lightTints;
    final idx = name.codeUnits.fold<int>(0, (a, b) => a + b) % palette.length;
    final pair = palette[idx];
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();

    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: pair.bg,
        borderRadius: BorderRadius.circular(size * 0.34),
      ),
      child: Text(
        initial,
        style: TextStyle(
          fontSize: size * 0.42,
          fontWeight: FontWeight.w700,
          color: pair.fg,
        ),
      ),
    );
  }
}
