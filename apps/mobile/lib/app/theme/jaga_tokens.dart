import 'package:material_ui/material_ui.dart';

@immutable
class JagaColors extends ThemeExtension<JagaColors> {
  const JagaColors({
    required this.canvas,
    required this.surfaceSecondary,
    required this.card,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.borderHairline,
    required this.borderControl,
    required this.primary,
    required this.primaryOnColor,
    required this.brandTint,
    required this.successText,
    required this.successTint,
    required this.warningText,
    required this.warningTint,
    required this.dangerText,
    required this.dangerTint,
    required this.infoText,
    required this.infoTint,
    required this.neutralText,
    required this.neutralTint,
  });

  final Color canvas;
  final Color surfaceSecondary;
  final Color card;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color borderHairline;
  final Color borderControl;
  final Color primary;
  final Color primaryOnColor;
  final Color brandTint;
  final Color successText;
  final Color successTint;
  final Color warningText;
  final Color warningTint;
  final Color dangerText;
  final Color dangerTint;
  final Color infoText;
  final Color infoTint;
  final Color neutralText;
  final Color neutralTint;

  static const light = JagaColors(
    canvas: Color(0xFFF5F7FB),
    surfaceSecondary: Color(0xFFEEF2F7),
    card: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF111827),
    textSecondary: Color(0xFF4B5563),
    textMuted: Color(0xFF6B7280),
    borderHairline: Color(0xFFE2E8F0),
    borderControl: Color(0xFFCBD5E1),
    primary: Color(0xFF1E40AF),
    primaryOnColor: Color(0xFFFFFFFF),
    brandTint: Color(0xFFEBF2FF),
    successText: Color(0xFF15803D),
    successTint: Color(0xFFECFDF3),
    warningText: Color(0xFFA16207),
    warningTint: Color(0xFFFEF9E7),
    dangerText: Color(0xFFB91C1C),
    dangerTint: Color(0xFFFEF2F2),
    infoText: Color(0xFF1D4ED8),
    infoTint: Color(0xFFEFF6FF),
    neutralText: Color(0xFF4B5563),
    neutralTint: Color(0xFFF1F5F9),
  );

  static const dark = JagaColors(
    canvas: Color(0xFF0F172A),
    surfaceSecondary: Color(0xFF1E293B),
    card: Color(0xFF1E293B),
    textPrimary: Color(0xFFF8FAFC),
    textSecondary: Color(0xFFCBD5E1),
    textMuted: Color(0xFF94A3B8),
    borderHairline: Color(0xFF334155),
    borderControl: Color(0xFF475569),
    primary: Color(0xFF60A5FA),
    primaryOnColor: Color(0xFF0F172A),
    brandTint: Color(0xFF1E3A8A),
    successText: Color(0xFF86EFAC),
    successTint: Color(0xFF14532D),
    warningText: Color(0xFFFDE047),
    warningTint: Color(0xFF422006),
    dangerText: Color(0xFFFCA5A5),
    dangerTint: Color(0xFF450A0A),
    infoText: Color(0xFF93C5FD),
    infoTint: Color(0xFF1E3A8A),
    neutralText: Color(0xFFCBD5E1),
    neutralTint: Color(0xFF334155),
  );

  @override
  JagaColors copyWith({
    Color? canvas,
    Color? surfaceSecondary,
    Color? card,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? borderHairline,
    Color? borderControl,
    Color? primary,
    Color? primaryOnColor,
    Color? brandTint,
    Color? successText,
    Color? successTint,
    Color? warningText,
    Color? warningTint,
    Color? dangerText,
    Color? dangerTint,
    Color? infoText,
    Color? infoTint,
    Color? neutralText,
    Color? neutralTint,
  }) {
    return JagaColors(
      canvas: canvas ?? this.canvas,
      surfaceSecondary: surfaceSecondary ?? this.surfaceSecondary,
      card: card ?? this.card,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      borderHairline: borderHairline ?? this.borderHairline,
      borderControl: borderControl ?? this.borderControl,
      primary: primary ?? this.primary,
      primaryOnColor: primaryOnColor ?? this.primaryOnColor,
      brandTint: brandTint ?? this.brandTint,
      successText: successText ?? this.successText,
      successTint: successTint ?? this.successTint,
      warningText: warningText ?? this.warningText,
      warningTint: warningTint ?? this.warningTint,
      dangerText: dangerText ?? this.dangerText,
      dangerTint: dangerTint ?? this.dangerTint,
      infoText: infoText ?? this.infoText,
      infoTint: infoTint ?? this.infoTint,
      neutralText: neutralText ?? this.neutralText,
      neutralTint: neutralTint ?? this.neutralTint,
    );
  }

  @override
  JagaColors lerp(ThemeExtension<JagaColors>? other, double t) {
    if (other is! JagaColors) return this;
    return JagaColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surfaceSecondary: Color.lerp(
        surfaceSecondary,
        other.surfaceSecondary,
        t,
      )!,
      card: Color.lerp(card, other.card, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      borderHairline: Color.lerp(borderHairline, other.borderHairline, t)!,
      borderControl: Color.lerp(borderControl, other.borderControl, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryOnColor: Color.lerp(primaryOnColor, other.primaryOnColor, t)!,
      brandTint: Color.lerp(brandTint, other.brandTint, t)!,
      successText: Color.lerp(successText, other.successText, t)!,
      successTint: Color.lerp(successTint, other.successTint, t)!,
      warningText: Color.lerp(warningText, other.warningText, t)!,
      warningTint: Color.lerp(warningTint, other.warningTint, t)!,
      dangerText: Color.lerp(dangerText, other.dangerText, t)!,
      dangerTint: Color.lerp(dangerTint, other.dangerTint, t)!,
      infoText: Color.lerp(infoText, other.infoText, t)!,
      infoTint: Color.lerp(infoTint, other.infoTint, t)!,
      neutralText: Color.lerp(neutralText, other.neutralText, t)!,
      neutralTint: Color.lerp(neutralTint, other.neutralTint, t)!,
    );
  }
}

extension JagaThemeContext on BuildContext {
  JagaColors get jaga =>
      Theme.of(this).extension<JagaColors>() ?? JagaColors.light;
}
