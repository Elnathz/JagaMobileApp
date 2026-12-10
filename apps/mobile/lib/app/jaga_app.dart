import 'package:material_ui/material_ui.dart';

import '../features/guest/guest_shell.dart';
import '../features/koordinator/koordinator_shell.dart';
import '../features/onboarding/onboarding_screens.dart';
import '../features/relawan/relawan_shell.dart';
import '../features/warga/warga_shell.dart';
import '../shared/data/merapi_fixture_repository.dart';
import '../shared/models/jaga_models.dart';
import '../shared/widgets/jaga_motion.dart';
import 'state/app_controller.dart';
import 'theme/jaga_theme.dart';

enum _AuthScreen { splash, welcome, login }

class JagaApp extends StatefulWidget {
  const JagaApp({super.key, this.repository, this.skipSplash = false});

  final JagaRepository? repository;
  final bool skipSplash;

  @override
  State<JagaApp> createState() => _JagaAppState();
}

class _JagaAppState extends State<JagaApp> {
  late final AppController _controller;
  late _AuthScreen _screen;

  @override
  void initState() {
    super.initState();
    _controller = AppController(
      repository: widget.repository ?? InMemoryJagaFixtureRepository(),
    );
    _screen = widget.skipSplash ? _AuthScreen.welcome : _AuthScreen.splash;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildHome() {
    final session = _controller.session;
    if (session != null) {
      return switch (session.role) {
        JagaRole.guest => GuestShell(
          controller: _controller,
          onRequestLogin: () {
            _controller.signOut();
            setState(() => _screen = _AuthScreen.login);
          },
        ),
        JagaRole.warga => WargaShell(controller: _controller),
        JagaRole.relawan => RelawanShell(controller: _controller),
        JagaRole.koordinator => KoordinatorShell(controller: _controller),
      };
    }

    return switch (_screen) {
      _AuthScreen.splash => SplashScreen(
        onReady: () => setState(() => _screen = _AuthScreen.welcome),
      ),
      _AuthScreen.welcome => WelcomeScreen(
        onOpenLogin: () => setState(() => _screen = _AuthScreen.login),
        onOpenGuest: () => _controller.enterGuestMode(),
      ),
      _AuthScreen.login => LoginScreen(
        controller: _controller,
        onBack: () => setState(() => _screen = _AuthScreen.welcome),
        onOpenGuest: () => _controller.enterGuestMode(),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final home = _buildHome();
        return JagaMotionScope(
          reducedMotion: _controller.reducedMotion,
          child: MaterialApp(
            title: 'JAGA',
            debugShowCheckedModeBanner: false,
            theme: JagaTheme.light(),
            darkTheme: JagaTheme.dark(),
            themeMode: _controller.themeMode,
            home: AnimatedSwitcher(
              key: const ValueKey('root-switcher'),
              duration: JagaMotionScope.duration(context, 180),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: KeyedSubtree(
                key: ValueKey(
                  '${_controller.session?.role ?? "anon"}-${_screen.name}',
                ),
                child: home,
              ),
            ),
          ),
        );
      },
    );
  }
}
