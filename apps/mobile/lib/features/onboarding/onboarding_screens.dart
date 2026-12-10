import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/data/merapi_fixture_repository.dart';
import '../../shared/widgets/jaga_widgets.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.onReady});

  final VoidCallback onReady;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 900), () {
      if (mounted) widget.onReady();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Spacer(),
              const JagaLogoMark(size: 88, borderRadius: 24),
              const SizedBox(height: 20),
              Text('JAGA', style: tt.displaySmall),
              const SizedBox(height: 6),
              Text('Siaga Bencana Geologi', style: tt.bodyMedium),
              const Spacer(),
              Text(
                'Menyiapkan sesi dan data lokal',
                style: tt.bodySmall?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: 8),
              Text(
                InMemoryJagaFixtureRepository.officialDisclaimer,
                textAlign: TextAlign.center,
                style: tt.bodySmall,
              ),
            ],
          ),
        ),
      ),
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
                      TopoContourBackdrop(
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
                                    color: Colors.white.withValues(alpha: 0.9),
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
                                    SizedBox(
                                      width: constraints.maxWidth < 360
                                          ? double.infinity
                                          : (constraints.maxWidth - 60) / 2,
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

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;

    return Scaffold(
      body: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TopoContourBackdrop(
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      IconButton(
                        onPressed: widget.onBack,
                        color: Colors.white,
                        tooltip: 'Kembali',
                        icon: const Icon(Icons.arrow_back),
                      ),
                      const SizedBox(height: 12),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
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
                    ],
                  ),
                ),
              ),
            ),
            Transform.translate(
              offset: const Offset(0, -18),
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
                        'Lupa sandi? Hubungi koordinator desa',
                        style: tt.bodySmall?.copyWith(color: c.textSecondary),
                      ),
                    ),
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        key: const ValueKey('login-submit-button'),
                        onPressed: widget.controller.isBusy ? null : _submit,
                        child: Text(
                          widget.controller.isBusy ? 'Memproses...' : 'Masuk',
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text(
                      'Uji cepat akun lokal (tanpa pendaftaran mandiri)',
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
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: widget.onOpenGuest,
                        icon: const Icon(Icons.menu_book_outlined, size: 20),
                        label: const Text('Lanjut tanpa akun (Akses Publik)'),
                      ),
                    ),
                    const SizedBox(height: 18),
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
