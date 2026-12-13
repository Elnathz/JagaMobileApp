import 'package:material_ui/material_ui.dart';

import '../../app/state/app_controller.dart';
import '../../app/theme/jaga_tokens.dart';
import '../../shared/widgets/jaga_widgets.dart';

/// Mandatory first-login password change gate (WBS 1.08 / UI02 / FR01 / T01).
///
/// Blocks access to private role shells whenever [SessionState.mustChangePassword]
/// is true while still allowing the user to sign out and open Guest public mode.
class FirstPasswordChangeScreen extends StatefulWidget {
  const FirstPasswordChangeScreen({
    super.key,
    required this.controller,
    required this.onSignOutToGuest,
  });

  final AppController controller;
  final VoidCallback onSignOutToGuest;

  @override
  State<FirstPasswordChangeScreen> createState() =>
      _FirstPasswordChangeScreenState();
}

class _FirstPasswordChangeScreenState extends State<FirstPasswordChangeScreen> {
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _validationError;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final current = _currentCtrl.text;
    final next = _newCtrl.text;
    final confirm = _confirmCtrl.text;

    if (current.isEmpty) {
      setState(
        () => _validationError = 'Masukkan kata sandi sementara saat ini.',
      );
      return;
    }
    if (next.length < 12) {
      setState(() => _validationError = 'Kata sandi baru minimal 12 karakter.');
      return;
    }
    if (next == current) {
      setState(
        () => _validationError =
            'Kata sandi baru harus berbeda dari kata sandi sementara.',
      );
      return;
    }
    if (next != confirm) {
      setState(
        () => _validationError = 'Konfirmasi kata sandi baru tidak cocok.',
      );
      return;
    }

    setState(() => _validationError = null);
    await widget.controller.submitFirstPasswordChange(
      currentPassword: current,
      newPassword: next,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.jaga;
    final tt = Theme.of(context).textTheme;
    final errorMessage = _validationError ?? widget.controller.lastError;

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
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 34),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const JagaLogoMark(size: 46, borderRadius: 14),
                      const SizedBox(height: 16),
                      Text(
                        'Ganti Kata Sandi Awal',
                        style: tt.headlineMedium?.copyWith(color: Colors.white),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Akun baru memakai sandi sementara dari koordinator. Ganti kata sandi sebelum membuka data komunitas.',
                        style: tt.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: 0.90),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 24, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.controller.isFixtureMode) ...[
                    const JagaSimulationBanner(compact: true),
                    const SizedBox(height: 16),
                  ],
                  JagaSectionCard(
                    padding: const EdgeInsets.all(14),
                    radius: 16,
                    child: JagaStatusDot(
                      label:
                          'Peran ${widget.controller.roleDisplayName} · Akses privat dikunci sampai sandi diperbarui.',
                      color: c.warningText,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text('Kata Sandi Sementara', style: tt.labelLarge),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey('fpc-current-password'),
                    controller: _currentCtrl,
                    obscureText: _obscureCurrent,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      hintText: 'Masukkan sandi sementara',
                      suffixIcon: IconButton(
                        tooltip: _obscureCurrent
                            ? 'Tampilkan sandi'
                            : 'Sembunyikan sandi',
                        onPressed: () =>
                            setState(() => _obscureCurrent = !_obscureCurrent),
                        icon: Icon(
                          _obscureCurrent
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Kata Sandi Baru (min. 12 karakter)',
                    style: tt.labelLarge,
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey('fpc-new-password'),
                    controller: _newCtrl,
                    obscureText: _obscureNew,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      hintText: 'Minimal 12 karakter',
                      suffixIcon: IconButton(
                        tooltip: _obscureNew
                            ? 'Tampilkan sandi'
                            : 'Sembunyikan sandi',
                        onPressed: () =>
                            setState(() => _obscureNew = !_obscureNew),
                        icon: Icon(
                          _obscureNew
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Konfirmasi Kata Sandi Baru', style: tt.labelLarge),
                  const SizedBox(height: 8),
                  TextField(
                    key: const ValueKey('fpc-confirm-password'),
                    controller: _confirmCtrl,
                    obscureText: _obscureConfirm,
                    onSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      hintText: 'Ulangi kata sandi baru',
                      suffixIcon: IconButton(
                        tooltip: _obscureConfirm
                            ? 'Tampilkan sandi'
                            : 'Sembunyikan sandi',
                        onPressed: () =>
                            setState(() => _obscureConfirm = !_obscureConfirm),
                        icon: Icon(
                          _obscureConfirm
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                  ),
                  if (errorMessage != null) ...[
                    const SizedBox(height: 14),
                    Container(
                      key: const ValueKey('fpc-error-banner'),
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.dangerTint,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: c.dangerText.withValues(alpha: 0.4),
                        ),
                      ),
                      child: JagaStatusDot(
                        label: errorMessage,
                        color: c.dangerText,
                      ),
                    ),
                  ],
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      key: const ValueKey('fpc-submit-button'),
                      onPressed: widget.controller.isBusy ? null : _submit,
                      child: Text(
                        widget.controller.isBusy
                            ? 'Menyimpan...'
                            : 'Simpan kata sandi baru',
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      key: const ValueKey('fpc-signout-button'),
                      onPressed: widget.controller.isBusy
                          ? null
                          : widget.onSignOutToGuest,
                      child: const Text('Keluar dan buka Akses Publik'),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Center(
                    child: Text(
                      jagaOfficialDisclaimer,
                      style: tt.bodySmall,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
