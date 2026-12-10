import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/data/merapi_fixture_repository.dart';
import '../../shared/widgets/jaga_motion.dart';
import '../../shared/widgets/jaga_widgets.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onReady});

  final VoidCallback onReady;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _dotsController;

  @override
  void initState() {
    super.initState();
    _dotsController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
    Future<void>.delayed(const Duration(milliseconds: 1100), () {
      if (mounted) widget.onReady();
    });
  }

  @override
  void dispose() {
    _dotsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final reduced = JagaMotionScope.isReduced(context);

    return Scaffold(
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Top-right soft Cobalt decorative circle (anchored cleanly to screen edge)
            Positioned(
              top: -96,
              right: -84,
              child: Container(
                width: 220,
                height: 220,
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            // Bottom-left subtle concentric Cobalt rings (never obscures footer text)
            Positioned(
              bottom: -110,
              left: -96,
              child: Container(
                width: 240,
                height: 240,
                decoration: BoxDecoration(
                  color: c.brandTint.withValues(alpha: 0.65),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            Positioned(
              bottom: -136,
              left: -124,
              child: Container(
                width: 196,
                height: 196,
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const Spacer(),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        begin: reduced ? 1.0 : 0.0,
                        end: 1.0,
                      ),
                      duration: JagaMotionScope.duration(context, 240),
                      curve: Curves.easeOutCubic,
                      builder: (context, t, child) {
                        return Opacity(
                          opacity: t,
                          child: Transform.scale(
                            scale: 0.90 + (0.10 * t),
                            child: child,
                          ),
                        );
                      },
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const JagaLogoMark(size: 88, borderRadius: 24),
                          const SizedBox(height: 20),
                          Text('JAGA', style: tt.displaySmall),
                          const SizedBox(height: 6),
                          Text(
                            'Siaga Bencana Geologi',
                            style: tt.bodyMedium,
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                    const Spacer(),
                    _PulsingDots(
                      controller: _dotsController,
                      reduced: reduced,
                      color: c.primary,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Menyiapkan aplikasi',
                      style: tt.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      InMemoryJagaFixtureRepository.officialDisclaimer,
                      textAlign: TextAlign.center,
                      style: tt.bodySmall,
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

class _PulsingDots extends StatelessWidget {
  const _PulsingDots({
    required this.controller,
    required this.reduced,
    required this.color,
  });

  final AnimationController controller;
  final bool reduced;
  final Color color;

  @override
  Widget build(BuildContext context) {
    if (reduced) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: color.withValues(alpha: i == 0 ? 0.9 : 0.4),
                shape: BoxShape.circle,
              ),
            ),
        ],
      );
    }

    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++)
              Builder(
                builder: (context) {
                  final phase = (controller.value - (i * 0.18)) % 1.0;
                  final pulse =
                      0.35 + (0.65 * math.sin(phase * math.pi).clamp(0.0, 1.0));
                  return Transform.scale(
                    scale: 0.82 + (0.24 * pulse),
                    child: Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: pulse),
                        shape: BoxShape.circle,
                      ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({
    super.key,
    required this.onOpenLogin,
    required this.onOpenGuest,
  });

  final VoidCallback onOpenLogin;
  final VoidCallback onOpenGuest;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final reduced = JagaMotionScope.isReduced(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: IntrinsicHeight(
                  child: Column(
                    children: [
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 32,
                          ),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween<double>(
                              begin: reduced ? 1.0 : 0.0,
                              end: 1.0,
                            ),
                            duration: JagaMotionScope.duration(context, 320),
                            curve: Curves.easeOutCubic,
                            builder: (context, t, child) {
                              return Transform.translate(
                                offset: Offset(0, 32 * (1.0 - t)),
                                child: Opacity(opacity: t, child: child),
                              );
                            },
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const JagaLogoMark(size: 84, borderRadius: 24),
                                const SizedBox(height: 18),
                                Text('JAGA', style: tt.displaySmall),
                                const SizedBox(height: 6),
                                Text(
                                  'Siaga Bencana Geologi',
                                  style: tt.bodyMedium,
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      TweenAnimationBuilder<double>(
                        tween: Tween<double>(
                          begin: reduced ? 1.0 : 0.0,
                          end: 1.0,
                        ),
                        duration: JagaMotionScope.duration(context, 320),
                        curve: Curves.easeOutCubic,
                        builder: (context, t, child) {
                          return Transform.translate(
                            offset: Offset(0, 72 * (1.0 - t)),
                            child: Opacity(
                              opacity: (0.2 + 0.8 * t).clamp(0.0, 1.0),
                              child: child,
                            ),
                          );
                        },
                        child: TopoContourBackdrop(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(32),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(24, 32, 24, 28),
                            child: SafeArea(
                              top: false,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Selamat datang',
                                    style: tt.headlineMedium?.copyWith(
                                      color: Colors.white,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'Pantau pembaruan gunung api, konfirmasi penerimaan informasi warga, dan koordinasikan pendampingan wilayah meski tanpa internet.',
                                    style: tt.bodyMedium?.copyWith(
                                      color: Colors.white.withValues(
                                        alpha: 0.9,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 12,
                                    children: [
                                      SizedBox(
                                        width: constraints.maxWidth < 360
                                            ? double.infinity
                                            : (constraints.maxWidth - 60) / 2,
                                        child: JagaTapScale(
                                          child: ElevatedButton(
                                            onPressed: onOpenLogin,
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(
                                                0xFF0F172A,
                                              ),
                                              foregroundColor: Colors.white,
                                            ),
                                            child: const Text('Masuk'),
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: constraints.maxWidth < 360
                                            ? double.infinity
                                            : (constraints.maxWidth - 60) / 2,
                                        child: JagaTapScale(
                                          child: OutlinedButton(
                                            onPressed: onOpenGuest,
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: Colors.white,
                                              backgroundColor: Colors.white
                                                  .withValues(alpha: 0.14),
                                              side: BorderSide(
                                                color: Colors.white.withValues(
                                                  alpha: 0.45,
                                                ),
                                              ),
                                            ),
                                            child: const Text('Akses Publik'),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 18),
                                  Center(
                                    child: Text(
                                      InMemoryJagaFixtureRepository
                                          .officialDisclaimer,
                                      textAlign: TextAlign.center,
                                      style: tt.bodySmall?.copyWith(
                                        color: Colors.white.withValues(
                                          alpha: 0.8,
                                        ),
                                      ),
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
              ),
            );
          },
        ),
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
  final _accountCtrl = TextEditingController(text: 'budi.umbulharjo');
  final _passwordCtrl = TextEditingController(text: 'jaga-umbulharjo');
  bool _obscure = true;

  @override
  void dispose() {
    _accountCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    await widget.controller.signIn(
      accountId: _accountCtrl.text,
      password: _passwordCtrl.text,
    );
  }

  void _fillAccount(String id, String pass) {
    setState(() {
      _accountCtrl.text = id;
      _passwordCtrl.text = pass;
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Cara Mendapatkan Akun', style: tt.titleLarge),
              const SizedBox(height: 10),
              Text(
                'Akun JAGA tidak menggunakan pendaftaran mandiri untuk menjaga cakupan data wilayah. Hubungi koordinator Desa Umbulharjo untuk memperoleh ID akun dan kata sandi sementara.',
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
                          duration: JagaMotionScope.duration(context, 220),
                          curve: Curves.easeOutCubic,
                          builder: (context, t, child) {
                            return Opacity(
                              opacity: t,
                              child: Transform.translate(
                                offset: Offset(0, 12 * (1.0 - t)),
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
                                'Gunakan akun yang diberikan koordinator Desa Umbulharjo.',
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
              duration: JagaMotionScope.duration(context, 280),
              curve: Curves.easeOutCubic,
              builder: (context, t, child) {
                return Transform.translate(
                  offset: Offset(0, -22 + (46 * (1.0 - t))),
                  child: Opacity(
                    opacity: (0.25 + 0.75 * t).clamp(0.0, 1.0),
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
                padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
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
                        hintText: 'Masukkan kata sandi',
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
                    const SizedBox(height: 18),
                    Text(
                      'Uji cepat akun lokal',
                      style: tt.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ActionChip(
                          label: const Text('Warga · Budi'),
                          onPressed: () => _fillAccount(
                            'budi.umbulharjo',
                            'jaga-umbulharjo',
                          ),
                        ),
                        ActionChip(
                          label: const Text('Relawan · Rina'),
                          onPressed: () =>
                              _fillAccount('rina.relawan', 'jaga-relawan'),
                        ),
                        ActionChip(
                          label: const Text('Koordinator · Hendra'),
                          onPressed: () => _fillAccount(
                            'hendra.koordinator',
                            'jaga-koordinator',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Center(
                      child: Text(
                        'Masuk pertama kali memerlukan koneksi internet.\n${InMemoryJagaFixtureRepository.officialDisclaimer}',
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
