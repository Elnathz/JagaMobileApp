import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/maps/location_service.dart';
import '../core/models/models.dart';
import '../core/providers/core_providers.dart';
import '../core/repository/jaga_repository.dart';
import '../core/security/road_report_draft_store.dart';
import '../features/guest/guest_shell.dart';
import '../features/koordinator/koordinator_shell.dart';
import '../features/onboarding/first_password_change_screen.dart';
import '../features/onboarding/onboarding_screens.dart';
import '../features/relawan/relawan_shell.dart';
import '../features/warga/warga_shell.dart';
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

class JagaApp extends ConsumerStatefulWidget {
  const JagaApp({
    super.key,
    this.repository,
    this.locationService,
    this.passwordChangeHandler,
    this.shareTextHandler,
    this.roadDraftStore,
    this.skipSplash = false,
    this.enableOnlineMapTiles = false,
  });

  final JagaRepository? repository;
  final LocationService? locationService;
  final PasswordChangeHandler? passwordChangeHandler;
  final ShareTextHandler? shareTextHandler;
  final RoadReportDraftStore? roadDraftStore;
  final bool skipSplash;
  final bool enableOnlineMapTiles;

  @override
  ConsumerState<JagaApp> createState() => _JagaAppState();
}

class _JagaAppState extends ConsumerState<JagaApp> with WidgetsBindingObserver {
  late final AppController _controller;
  late final JagaRepository _repository;
  _AuthScreen _screen = _AuthScreen.welcome;
  late bool _hasPlayedOpening;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository ?? ref.read(jagaRepositoryProvider);
    final LocationService locService =
        widget.locationService ?? ref.read(locationServiceProvider);
    final PasswordChangeHandler? pwHandler =
        widget.passwordChangeHandler ??
        (widget.repository == null
            ? ref.read(passwordChangeHandlerProvider)
            : null);
    final RoadReportDraftStore? roadDraftStore =
        widget.roadDraftStore ??
        (widget.repository == null
            ? ref.read(roadReportDraftStoreProvider)
            : null);
    _controller = AppController(
      repository: _repository,
      locationService: locService,
      passwordChangeHandler: pwHandler,
      shareTextHandler: widget.shareTextHandler,
      roadDraftStore: roadDraftStore,
      enableOnlineMapTiles: widget.enableOnlineMapTiles,
    );
    _hasPlayedOpening = widget.skipSplash;
    WidgetsBinding.instance.addObserver(this);
    _repository.setForeground(
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    // Foreground-only wake stream: only `resumed` keeps it alive. Backgrounding
    // the app must stop the stream; resuming reconnects it.
    _repository.setForeground(state == AppLifecycleState.resumed);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  Widget _buildHome() {
    if (_controller.isAuthenticated) {
      if (_controller.mustChangePassword) {
        return FirstPasswordChangeScreen(
          controller: _controller,
          onSignOutToGuest: () async {
            final ok = await _controller.signOut(discardPendingConfirmed: true);
            if (!mounted) return;
            if (ok) {
              _controller.enterGuestMode();
            }
          },
        );
      }

      return switch (_controller.session.role) {
        UserRole.warga => WargaShell(controller: _controller),
        UserRole.relawan => RelawanShell(
          key: const ValueKey('shell-relawan'),
          controller: _controller,
        ),
        UserRole.petugasPosko => RelawanShell(
          key: const ValueKey('shell-petugas-posko'),
          controller: _controller,
          initialTab: 1,
        ),
        UserRole.koordinatorRt ||
        UserRole.koordinatorDesa => KoordinatorShell(controller: _controller),
        UserRole.guest => GuestShell(
          controller: _controller,
          onRequestLogin: () {
            _controller.leaveGuestView();
            setState(() {
              _hasPlayedOpening = true;
              _screen = _AuthScreen.login;
            });
          },
        ),
      };
    }

    if (_controller.inGuestView) {
      return GuestShell(
        controller: _controller,
        onRequestLogin: () {
          _controller.leaveGuestView();
          setState(() {
            _hasPlayedOpening = true;
            _screen = _AuthScreen.login;
          });
        },
      );
    }

    return switch (_screen) {
      _AuthScreen.welcome => OnboardingEntranceScreen(
        controller: _controller,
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
        onBack: () {
          _controller.clearError();
          setState(() => _screen = _AuthScreen.welcome);
        },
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
        final routeKey = _controller.isAuthenticated
            ? (_controller.mustChangePassword
                  ? 'auth-must-change-password'
                  : 'auth-${_controller.session.role.name}')
            : _controller.inGuestView
            ? 'guest'
            : 'anon-${_screen.name}';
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
              child: KeyedSubtree(key: ValueKey(routeKey), child: home),
            ),
          ),
        );
      },
    );
  }
}
