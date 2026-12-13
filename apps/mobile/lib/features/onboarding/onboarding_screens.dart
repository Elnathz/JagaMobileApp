import 'dart:async';
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';

/// Unified choreographed opening scene: Splash -> Welcome in one smooth
/// flow with zero double-logo ghosting, respecting reduced-motion settings.
class OnboardingEntranceScreen extends StatefulWidget {
  const OnboardingEntranceScreen({
    super.key,
    required this.controller,
    required this.onOpenLogin,
    required this.onOpenGuest,
    this.skipAnimation = false,
    this.onAnimationComplete,
  });

  final AppController controller;
  final VoidCallback onOpenLogin;
  final VoidCallback onOpenGuest;
  final bool skipAnimation;
  final VoidCallback? onAnimationComplete;

  @override
  State<OnboardingEntranceScreen> createState() =>
      _OnboardingEntranceScreenState();
}

class _OnboardingEntranceScreenState extends State<OnboardingEntranceScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  Timer? _startTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2050),
    );
    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        widget.onAnimationComplete?.call();
      }
    });
    if (widget.skipAnimation) {
      _ctrl.value = 1.0;
      _started = true;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (JagaMotionScope.isReduced(context)) {
      _ctrl.value = 1.0;
      widget.onAnimationComplete?.call();
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _startTimer = Timer(const Duration(milliseconds: 180), () {
        if (mounted) _ctrl.forward();
      });
    });
  }

  @override
  void dispose() {
    _startTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  double _interval(
    double begin,
    double end, [
    Curve curve = Curves.easeOutQuart,
  ]) {
    final t = ((_ctrl.value - begin) / (end - begin)).clamp(0.0, 1.0);
    return curve.transform(t);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final sheetMaxHeight = (constraints.maxHeight * 0.48).clamp(
            320.0,
            440.0,
          );
          return AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              final logoIn = _interval(0.0, 0.28, Curves.easeOutQuart);
              final ringExpand = _interval(0.06, 0.42, Curves.easeOutCubic);
              final ringFade = 1.0 - _interval(0.48, 0.72, Curves.easeInCubic);
              final wordmarkIn = _interval(0.20, 0.44, Curves.easeOutCubic);
              final taglineIn = _interval(0.28, 0.50, Curves.easeOutCubic);
              final sheetRise = _interval(0.50, 0.90, Curves.easeOutQuart);
              final titleIn = _interval(0.66, 0.88, Curves.easeOutCubic);
              final ctaIn = _interval(0.76, 0.98, Curves.easeOutCubic);

              final brandOffsetY = lerpDouble(
                0.0,
                -sheetMaxHeight * 0.44,
                sheetRise,
              )!;
              final sheetTranslateY = sheetMaxHeight * (1.0 - sheetRise);

              return SizedBox.expand(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      top: -110,
                      right: -90,
                      child: Opacity(
                        opacity: (0.14 * logoIn) * (1.0 - 0.35 * sheetRise),
                        child: Container(
                          width: 240,
                          height: 240,
                          decoration: BoxDecoration(
                            color: c.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                    if (widget.controller.isFixtureMode)
                      Positioned(
                        top: 0,
                        left: 16,
                        right: 16,
                        child: SafeArea(
                          bottom: false,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: const JagaSimulationBanner(compact: true),
                          ),
                        ),
                      ),
                    SafeArea(
                      bottom: false,
                      child: Center(
                        child: Transform.translate(
                          offset: Offset(0, brandOffsetY),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 164,
                                height: 112,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    if (ringFade > 0.01) ...[
                                      Opacity(
                                        opacity:
                                            (0.20 *
                                                    ringFade *
                                                    (1.0 - 0.3 * ringExpand))
                                                .clamp(0.0, 1.0),
                                        child: Transform.scale(
                                          scale: 0.72 + (0.68 * ringExpand),
                                          child: Container(
                                            width: 110,
                                            height: 110,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: c.primary,
                                                width: 1.4,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      Opacity(
                                        opacity:
                                            (0.12 *
                                                    ringFade *
                                                    (1.0 - 0.2 * ringExpand))
                                                .clamp(0.0, 1.0),
                                        child: Transform.scale(
                                          scale: 0.85 + (0.90 * ringExpand),
                                          child: Container(
                                            width: 122,
                                            height: 122,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: c.primary,
                                                width: 1.0,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                    Opacity(
                                      opacity: logoIn,
                                      child: Transform.scale(
                                        scale: 0.82 + (0.18 * logoIn),
                                        child: const JagaLogoMark(
                                          size: 86,
                                          borderRadius: 24,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                              Opacity(
                                opacity: wordmarkIn,
                                child: Transform.translate(
                                  offset: Offset(0, 14 * (1.0 - wordmarkIn)),
                                  child: Text('JAGA', style: tt.displaySmall),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Opacity(
                                opacity: taglineIn,
                                child: Transform.translate(
                                  offset: Offset(0, 10 * (1.0 - taglineIn)),
                                  child: Text(
                                    'Siaga Bencana Geologi',
                                    style: tt.bodyMedium,
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Transform.translate(
                        offset: Offset(0, sheetTranslateY),
                        child: Opacity(
                          opacity: (sheetRise * 1.4).clamp(0.0, 1.0),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: constraints.maxHeight * 0.72,
                            ),
                            child: TopoContourBackdrop(
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(32),
                              ),
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(
                                  24,
                                  30,
                                  24,
                                  26,
                                ),
                                child: SafeArea(
                                  top: false,
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Opacity(
                                        opacity: titleIn,
                                        child: Transform.translate(
                                          offset: Offset(
                                            0,
                                            16 * (1.0 - titleIn),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'Selamat datang',
                                                style: tt.headlineMedium
                                                    ?.copyWith(
                                                      color: Colors.white,
                                                    ),
                                              ),
                                              const SizedBox(height: 10),
                                              Text(
                                                'Pantau pembaruan gunung api, konfirmasi penerimaan informasi warga, dan koordinasikan pendampingan wilayah meski tanpa internet.',
                                                style: tt.bodyMedium?.copyWith(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.90),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 24),
                                      Opacity(
                                        opacity: ctaIn,
                                        child: Transform.translate(
                                          offset: Offset(0, 14 * (1.0 - ctaIn)),
                                          child: Column(
                                            children: [
                                              Wrap(
                                                spacing: 12,
                                                runSpacing: 12,
                                                children: [
                                                  SizedBox(
                                                    width:
                                                        constraints.maxWidth <
                                                            360
                                                        ? double.infinity
                                                        : (constraints.maxWidth -
                                                                  60) /
                                                              2,
                                                    child: JagaTapScale(
                                                      child: ElevatedButton(
                                                        onPressed:
                                                            widget.onOpenLogin,
                                                        style:
                                                            ElevatedButton.styleFrom(
                                                              backgroundColor:
                                                                  const Color(
                                                                    0xFF0F172A,
                                                                  ),
                                                              foregroundColor:
                                                                  Colors.white,
                                                            ),
                                                        child: const Text(
                                                          'Masuk',
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  SizedBox(
                                                    width:
                                                        constraints.maxWidth <
                                                            360
                                                        ? double.infinity
                                                        : (constraints.maxWidth -
                                                                  60) /
                                                              2,
                                                    child: JagaTapScale(
                                                      child: OutlinedButton(
                                                        onPressed:
                                                            widget.onOpenGuest,
                                                        style: OutlinedButton.styleFrom(
                                                          foregroundColor:
                                                              Colors.white,
                                                          backgroundColor:
                                                              Colors.white
                                                                  .withValues(
                                                                    alpha: 0.14,
                                                                  ),
                                                          side: BorderSide(
                                                            color: Colors.white
                                                                .withValues(
                                                                  alpha: 0.45,
                                                                ),
                                                          ),
                                                        ),
                                                        child: const Text(
                                                          'Akses Publik',
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                              const SizedBox(height: 18),
                                              Center(
                                                child: Text(
                                                  jagaOfficialDisclaimer,
                                                  textAlign: TextAlign.center,
                                                  style: tt.bodySmall?.copyWith(
                                                    color: Colors.white
                                                        .withValues(
                                                          alpha: 0.80,
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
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
                    ),
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({
    super.key,
    required this.controller,
    required this.onBack,
    required this.onOpenGuest,
  });

  final AppController controller;
  final VoidCallback onBack;
  final VoidCallback onOpenGuest;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _accountCtrl;
  late final TextEditingController _passwordCtrl;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    final prefillFixture = widget.controller.krbWmsProxyBaseUrl == null;
    _accountCtrl = TextEditingController(text: prefillFixture ? 'warga' : '');
    _passwordCtrl = TextEditingController(
      text: prefillFixture ? 'simulasi-jaga-2026' : '',
    );
  }

  @override
  void dispose() {
    _accountCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    await widget.controller.signIn(
      username: _accountCtrl.text,
      password: _passwordCtrl.text,
    );
  }

  void _fillAccount(String username) {
    setState(() {
      _accountCtrl.text = username;
      _passwordCtrl.text = 'simulasi-jaga-2026';
    });
  }

  void _showAccountProvisionInfo(BuildContext context) {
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
          child: SizedBox(
            width: double.infinity,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Cara Mendapatkan Akun', style: tt.titleLarge),
                const SizedBox(height: 10),
                Text(
                  'Akun JAGA tidak menggunakan pendaftaran mandiri untuk menjaga cakupan data wilayah. Hubungi koordinator komunitas terdaftar untuk memperoleh ID akun dan kata sandi sementara.',
                  style: tt.bodyMedium,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Mengerti'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final reduced = JagaMotionScope.isReduced(context);

    return Scaffold(
      backgroundColor: c.card,
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TopoContourBackdrop(
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 20, 36),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconButton(
                        onPressed: widget.onBack,
                        color: Colors.white,
                        tooltip: 'Kembali',
                        icon: const Icon(Icons.arrow_back),
                      ),
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween<double>(
                            begin: reduced ? 1.0 : 0.0,
                            end: 1.0,
                          ),
                          duration: JagaMotionScope.duration(context, 300),
                          curve: Curves.easeOutQuart,
                          builder: (context, t, child) {
                            return Opacity(
                              opacity: t,
                              child: Transform.translate(
                                offset: Offset(0, 14 * (1.0 - t)),
                                child: child,
                              ),
                            );
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Masuk',
                                style: tt.displaySmall?.copyWith(
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Gunakan akun yang disediakan koordinator komunitas. Hak akses ditentukan server.',
                                style: tt.bodyMedium?.copyWith(
                                  color: Colors.white.withValues(alpha: 0.9),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: reduced ? 1.0 : 0.0, end: 1.0),
              duration: JagaMotionScope.duration(context, 380),
              curve: Curves.easeOutQuart,
              builder: (context, t, child) {
                return Transform.translate(
                  offset: Offset(0, -22 + (68 * (1.0 - t))),
                  child: Opacity(
                    opacity: (0.20 + 0.80 * t).clamp(0.0, 1.0),
                    child: child,
                  ),
                );
              },
              child: Container(
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(28),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (widget.controller.isFixtureMode) ...[
                      const JagaSimulationBanner(compact: true),
                      const SizedBox(height: 16),
                    ],
                    Text('ID Akun', style: tt.labelLarge),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('login-account-field'),
                      controller: _accountCtrl,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        hintText: 'Masukkan ID akun',
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text('Kata Sandi', style: tt.labelLarge),
                    const SizedBox(height: 8),
                    TextField(
                      key: const ValueKey('login-password-field'),
                      controller: _passwordCtrl,
                      obscureText: _obscure,
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        hintText: 'Minimal 12 karakter',
                        suffixIcon: IconButton(
                          tooltip: _obscure ? 'Tampilkan sandi' : 'Sembunyikan',
                          onPressed: () => setState(() => _obscure = !_obscure),
                          icon: Icon(
                            _obscure
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    if (widget.controller.lastError != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        widget.controller.lastError!,
                        style: tt.bodySmall?.copyWith(color: c.dangerText),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        'Lupa sandi? Hubungi koordinator',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: JagaTapScale(
                        child: ElevatedButton(
                          key: const ValueKey('login-submit-button'),
                          onPressed: widget.controller.isBusy ? null : _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isDark
                                ? c.primary
                                : const Color(0xFF0F172A),
                            foregroundColor: isDark
                                ? c.primaryOnColor
                                : Colors.white,
                          ),
                          child: Text(
                            widget.controller.isBusy ? 'Memproses...' : 'Masuk',
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(child: Divider(color: c.borderHairline)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text('atau', style: tt.bodySmall),
                        ),
                        Expanded(child: Divider(color: c.borderHairline)),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _LoginSecondaryTile(
                      icon: Icons.menu_book_outlined,
                      label: 'Buka Panduan Publik',
                      onTap: widget.onOpenGuest,
                    ),
                    const SizedBox(height: 10),
                    _LoginSecondaryTile(
                      icon: Icons.badge_outlined,
                      label: 'Cara Mendapatkan Akun',
                      onTap: () => _showAccountProvisionInfo(context),
                    ),
                    if (widget.controller.isFixtureMode) ...[
                      const SizedBox(height: 18),
                      Text(
                        'Pilih akun masuk cepat',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          ActionChip(
                            label: const Text('Warga'),
                            onPressed: () => _fillAccount('warga'),
                          ),
                          ActionChip(
                            label: const Text('Relawan'),
                            onPressed: () => _fillAccount('relawan'),
                          ),
                          ActionChip(
                            label: const Text('Petugas Posko'),
                            onPressed: () => _fillAccount('posko'),
                          ),
                          ActionChip(
                            label: const Text('Koordinator RT'),
                            onPressed: () => _fillAccount('koor_rt'),
                          ),
                          ActionChip(
                            label: const Text('Koordinator Desa'),
                            onPressed: () => _fillAccount('koor_desa'),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        'Masuk pertama kali memerlukan koneksi internet.\n$jagaOfficialDisclaimer',
                        textAlign: TextAlign.center,
                        style: tt.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoginSecondaryTile extends StatelessWidget {
  const _LoginSecondaryTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Material(
      color: c.card,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.borderHairline),
          ),
          child: Row(
            children: [
              Icon(icon, color: c.primary, size: 21),
              const SizedBox(width: 12),
              Expanded(child: Text(label, style: tt.labelLarge)),
              Icon(Icons.chevron_right, color: c.textMuted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}
