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

enum _AuthScreen { welcome, login }

/// Prevents Android 12+ StretchingOverscrollIndicator from distorting logo/text.
class _JagaScrollBehavior extends MaterialScrollBehavior {
  const _JagaScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics();
  }
}

class JagaApp extends StatefulWidget {
  const JagaApp({super.key, this.repository, this.skipSplash = false});

  final JagaUiFixtureSource? repository;
  final bool skipSplash;

  @override
  State<JagaApp> createState() => _JagaAppState();
}

class _JagaAppState extends State<JagaApp> {
  late final AppController _controller;
  _AuthScreen _screen = _AuthScreen.welcome;
  late bool _hasPlayedOpening;

  @override
  void initState() {
    super.initState();
    _controller = AppController(
      repository: widget.repository ?? InMemoryJagaFixtureRepository(),
    );
    _hasPlayedOpening = widget.skipSplash;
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
            setState(() {
              _hasPlayedOpening = true;
              _screen = _AuthScreen.login;
            });
          },
        ),
        JagaRole.warga => WargaShell(controller: _controller),
        JagaRole.relawan => RelawanShell(controller: _controller),
        JagaRole.koordinator => KoordinatorShell(controller: _controller),
      };
    }

    return switch (_screen) {
      _AuthScreen.welcome => OnboardingEntranceScreen(
        skipAnimation: _hasPlayedOpening,
        onAnimationComplete: () => _hasPlayedOpening = true,
        onOpenLogin: () => setState(() {
          _hasPlayedOpening = true;
          _screen = _AuthScreen.login;
        }),
        onOpenGuest: () {
          _hasPlayedOpening = true;
          _controller.enterGuestMode();
        },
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
            scrollBehavior: const _JagaScrollBehavior(),
            theme: JagaTheme.light(),
            darkTheme: JagaTheme.dark(),
            themeMode: _controller.themeMode,
            home: AnimatedSwitcher(
              key: const ValueKey('root-switcher'),
              duration: JagaMotionScope.duration(context, 220),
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
