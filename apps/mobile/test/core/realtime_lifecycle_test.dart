import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/errors/app_failure.dart';
import 'package:jaga_mobile/core/realtime/realtime_controller.dart';
import 'package:jaga_mobile/core/realtime/realtime_notifier.dart';
import 'package:jaga_mobile/core/realtime/sse_frame.dart';
import 'package:jaga_mobile/core/realtime/sse_transport.dart';

class _FakeTransport implements SseTransport {
  final List<StreamController<SseFrame>> controllers =
      <StreamController<SseFrame>>[];

  final List<String> tokens = <String>[];
  Completer<void>? cancelGate;
  int activeCount = 0;

  int get connectCount => controllers.length;

  @override
  Stream<SseFrame> connect({required String accessToken}) {
    tokens.add(accessToken);
    final controller = StreamController<SseFrame>(
      onListen: () => activeCount++,
      onCancel: () async {
        await cancelGate?.future;
        activeCount--;
      },
    );
    controllers.add(controller);
    return controller.stream;
  }

  void emit(SseFrame frame) => controllers.last.add(frame);

  void fail(Object error) {
    final controller = controllers.last;
    if (!controller.isClosed) controller.addError(error);
  }

  Future<void> dispose() async {
    for (final controller in controllers) {
      if (!controller.isClosed) await controller.close();
    }
  }
}

class _CountingNotifier implements RealtimeNotifier {
  int notices = 0;

  @override
  void notifyReceivedUpdate() => notices++;
}

const _hintFrame = SseFrame(
  event: 'invalidate',
  data: '{"kind":"changes_available"}',
);

Future<void> _waitForPull(
  bool Function() condition, {
  int maxAttempts = 500,
}) async {
  for (var attempt = 0; attempt < maxAttempts; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  fail('Trailing pull did not start');
}

void main() {
  late _FakeTransport transport;
  late _CountingNotifier notifier;
  late int connectedTrue;
  late int connectedFalse;
  late int lockedCalls;
  late int pullCount;
  late List<int> pullGenerations;
  late List<int> appliedPullIds;
  Completer<void>? pullGate;
  late Future<String?> Function() tokenReader;
  late Future<String> Function() refreshReader;
  late RealtimeController controller;

  setUp(() {
    transport = _FakeTransport();
    notifier = _CountingNotifier();
    connectedTrue = 0;
    connectedFalse = 0;
    lockedCalls = 0;
    pullCount = 0;
    pullGenerations = <int>[];
    appliedPullIds = <int>[];
    pullGate = null;
    tokenReader = () async => 'token-123';
    refreshReader = () async => 'token-456';
    controller = RealtimeController(
      transport: transport,
      readAccessToken: () => tokenReader(),
      refreshAfterUnauthorized: () => refreshReader(),
      onPull: (generation, isCurrent) {
        pullGenerations.add(generation);
        final pullId = ++pullCount;
        final pending = pullGate;
        if (pending == null) return Future<void>.value();
        return pending.future.then((_) {
          if (isCurrent()) appliedPullIds.add(pullId);
        });
      },
      notifier: notifier,
      onConnectionChanged: (connected) =>
          connected ? connectedTrue++ : connectedFalse++,
      onLocked: () => lockedCalls++,
      jitter: () => 0,
      heartbeatTimeout: const Duration(milliseconds: 40),
      backoff: const <Duration>[
        Duration(milliseconds: 3),
        Duration(milliseconds: 6),
        Duration(milliseconds: 12),
      ],
      fallbackPollMin: const Duration(milliseconds: 20),
      fallbackPollMax: const Duration(milliseconds: 30),
    );
  });

  tearDown(() async {
    await controller.dispose();
    await transport.dispose();
  });

  Future<void> settle([int ms = 3]) =>
      Future<void>.delayed(Duration(milliseconds: ms));

  test('does not connect until authenticated', () async {
    expect(transport.connectCount, 0);
    controller.setAuthenticated(true);
    await settle();
    expect(transport.connectCount, 1);
  });

  test('announces connected only after the first server signal', () async {
    controller.setAuthenticated(true);
    await settle();
    expect(transport.connectCount, 1);
    expect(
      controller.isConnected,
      isFalse,
      reason: 'no signal yet must not be reported as connected',
    );
    expect(connectedTrue, 0);

    transport.emit(const SseFrame(heartbeat: true));
    await settle();
    expect(controller.isConnected, isTrue);
    expect(connectedTrue, 1);
    expect(pullCount, 0);
    expect(notifier.notices, 0);
  });

  test('hint triggers the notifier and a single-flight pull', () async {
    controller.setAuthenticated(true);
    await settle();
    pullGate = Completer<void>();
    transport.emit(_hintFrame);
    transport.emit(_hintFrame);
    await settle();
    expect(pullCount, 1, reason: 'second hint joins the in-flight pull');
    expect(notifier.notices, 2);
    pullGate!.complete();
    await settle();
  });

  test('a hint during a pull is drained by a trailing pull', () async {
    controller.setAuthenticated(true);
    await settle();
    final firstPull = Completer<void>();
    pullGate = firstPull;

    transport.emit(_hintFrame);
    await settle();
    expect(pullCount, 1);

    transport.emit(_hintFrame);
    await settle();
    expect(
      pullCount,
      1,
      reason: 'the in-flight pull is not duplicated immediately',
    );

    pullGate = null;
    firstPull.complete();
    await _waitForPull(() => pullCount == 2);
    await settle();

    expect(pullCount, 2);
    expect(appliedPullIds, <int>[1]);
  });

  test(
    'new session gets a separate pull while stale completion is fenced',
    () async {
      final oldPull = Completer<void>();
      final newPull = Completer<void>();

      controller.setAuthenticated(true, sessionIdentity: 'session-old');
      await settle();
      transport.emit(const SseFrame(heartbeat: true));
      await settle();

      pullGate = oldPull;
      transport.emit(_hintFrame);
      await settle();
      expect(pullCount, 1);

      controller.setAuthenticated(false);
      controller.setAuthenticated(true, sessionIdentity: 'session-new');
      await settle(15);
      expect(transport.connectCount, 2);
      transport.emit(const SseFrame(heartbeat: true));
      await settle();

      pullGate = newPull;
      transport.emit(_hintFrame);
      await settle();
      expect(
        pullCount,
        2,
        reason: 'the new session must not join the old session pull',
      );
      expect(pullGenerations[0], isNot(pullGenerations[1]));

      oldPull.complete();
      await settle();
      expect(
        appliedPullIds,
        isEmpty,
        reason: 'a stale pull completion must not apply its result',
      );

      newPull.complete();
      await settle();
      expect(appliedPullIds, <int>[2]);
    },
  );

  test('comment/heartbeat frames refresh liveness without pulling', () async {
    controller.setAuthenticated(true);
    await settle();
    transport.emit(const SseFrame(heartbeat: true));
    await settle();
    expect(pullCount, 0);
    expect(notifier.notices, 0);
    expect(controller.isConnected, isTrue);
  });

  test(
    'periodic heartbeats keep a single connection past the idle timeout',
    () async {
      controller.setAuthenticated(true);
      await settle();
      expect(transport.connectCount, 1);
      // heartbeatTimeout is 40ms; a comment every ~20ms must keep it alive.
      for (var i = 0; i < 5; i++) {
        transport.emit(const SseFrame(heartbeat: true));
        await settle(20);
      }
      expect(
        transport.connectCount,
        1,
        reason: 'heartbeats reset the watchdog, so no reconnect should happen',
      );
      expect(controller.isConnected, isTrue);
    },
  );

  test('401 refreshes once then reconnects, a second 401 locks', () async {
    controller.setAuthenticated(true);
    await settle();
    expect(transport.connectCount, 1);

    transport.fail(AppFailure.unauthorized());
    await settle(15);
    expect(transport.connectCount, 2, reason: 'one refresh then reconnect');
    expect(lockedCalls, 0);

    transport.fail(AppFailure.unauthorized());
    await settle(15);
    expect(lockedCalls, 1, reason: 'no second refresh in the same cycle');
    expect(controller.isConnected, isFalse);
  });

  test('403 locks and stops without retrying', () async {
    controller.setAuthenticated(true);
    await settle();
    transport.fail(AppFailure.forbidden());
    await settle(15);
    expect(lockedCalls, 1);
    expect(transport.connectCount, 1, reason: 'must not reconnect on 403');
    expect(controller.isConnected, isFalse);
  });

  test('background stops the stream and foreground reconnects', () async {
    controller.setAuthenticated(true);
    await settle();
    transport.emit(const SseFrame(heartbeat: true));
    await settle();
    expect(controller.isConnected, isTrue);

    controller.setForeground(false);
    await settle();
    expect(controller.isConnected, isFalse);
    expect(connectedFalse, greaterThanOrEqualTo(1));

    controller.setForeground(true);
    await settle();
    expect(transport.connectCount, 2);
    expect(
      controller.isConnected,
      isFalse,
      reason: 'a fresh stream is not connected until it signals',
    );
    transport.emit(const SseFrame(heartbeat: true));
    await settle();
    expect(controller.isConnected, isTrue);
  });

  test('logout stops the stream', () async {
    controller.setAuthenticated(true);
    await settle();
    controller.setAuthenticated(false);
    await settle();
    expect(controller.isConnected, isFalse);
  });

  test(
    'a delayed token read cannot connect after logout and a new login',
    () async {
      final staleToken = Completer<String?>();
      var readCount = 0;
      tokenReader = () {
        readCount++;
        return readCount == 1 ? staleToken.future : Future.value('token-new');
      };

      controller.setAuthenticated(true, sessionIdentity: 'session-old');
      await settle();
      controller.setAuthenticated(false);
      controller.setAuthenticated(true, sessionIdentity: 'session-new');
      await settle();

      expect(transport.tokens, <String>['token-new']);
      staleToken.complete('token-old');
      await settle();

      expect(transport.tokens, <String>['token-new']);
      expect(transport.activeCount, 1);
    },
  );

  test(
    'a failed refresh from an old session cannot lock the new session',
    () async {
      final staleRefresh = Completer<String>();
      tokenReader = () async => 'token-session';
      refreshReader = () => staleRefresh.future;

      controller.setAuthenticated(true, sessionIdentity: 'session-old');
      await settle();
      transport.fail(AppFailure.unauthorized());
      await settle();

      controller.setAuthenticated(false);
      controller.setAuthenticated(true, sessionIdentity: 'session-new');
      await settle();
      expect(transport.connectCount, 2);

      staleRefresh.completeError(AppFailure.unauthorized());
      await settle();

      expect(lockedCalls, 0);
      transport.emit(const SseFrame(heartbeat: true));
      await settle();
      expect(controller.isConnected, isTrue);
    },
  );

  test(
    'resume waits for old stream cancellation and uses the new session token',
    () async {
      var tokenNumber = 0;
      tokenReader = () async => 'token-${++tokenNumber}';
      transport.cancelGate = Completer<void>();
      controller.setAuthenticated(true, sessionIdentity: 'session-one');
      await settle();
      expect(transport.activeCount, 1);

      controller.setForeground(false);
      controller.setForeground(true);
      await settle();

      expect(transport.connectCount, 1);
      expect(transport.activeCount, 1);
      transport.cancelGate!.complete();
      await settle();

      expect(transport.connectCount, 2);
      expect(transport.tokens, <String>['token-1', 'token-2']);
      expect(transport.activeCount, 1);
    },
  );

  test('idle watchdog reconnects when no frame arrives', () async {
    controller.setAuthenticated(true);
    await settle();
    expect(transport.connectCount, 1);
    await settle(70);
    expect(
      transport.connectCount,
      greaterThanOrEqualTo(2),
      reason: 'idle > heartbeat timeout must reconnect',
    );
  });

  test(
    'a failing wake pull is caught cleanly, keeps stream alive, and drains trailing wake',
    () async {
      final firstGate = Completer<void>();
      final pullErrors = <Object>[];
      var calls = 0;
      late final RealtimeController resilient;
      resilient = RealtimeController(
        transport: transport,
        readAccessToken: () async => 'token-123',
        refreshAfterUnauthorized: () async => 'token-456',
        onPull: (_, _) async {
          calls++;
          if (calls == 1) {
            await firstGate.future;
            throw AppFailure.offline();
          }
        },
        onPullError: (error, _) => pullErrors.add(error),
        notifier: notifier,
        onConnectionChanged: (connected) {
          if (connected) {
            connectedTrue++;
          } else {
            connectedFalse++;
          }
        },
        jitter: () => 0.0,
        heartbeatTimeout: const Duration(milliseconds: 200),
      );
      addTearDown(resilient.dispose);

      resilient.setAuthenticated(true);
      await settle();
      transport.emit(const SseFrame(heartbeat: true));
      transport.emit(_hintFrame);
      await _waitForPull(() => calls == 1);

      // A second wake arrives while the first pull is still running and about
      // to fail: the error must be contained and the trailing wake must run.
      transport.emit(_hintFrame);
      await settle();
      firstGate.complete();
      await _waitForPull(() => calls == 2);

      expect(pullErrors, hasLength(1));
      expect(pullErrors.single, isA<AppFailure>());
      expect(resilient.isConnected, isTrue);
    },
  );

  test(
    'a failing fallback pull is contained and keeps polling while disconnected',
    () async {
      final pullErrors = <Object>[];
      var calls = 0;
      final polling = RealtimeController(
        transport: transport,
        readAccessToken: () async => 'token-123',
        refreshAfterUnauthorized: () async => 'token-456',
        onPull: (_, _) async {
          calls++;
          throw StateError('transient pull failure');
        },
        onPullError: (error, _) => pullErrors.add(error),
        jitter: () => 0.0,
        fallbackPollMin: const Duration(milliseconds: 12),
        fallbackPollMax: const Duration(milliseconds: 12),
        heartbeatTimeout: const Duration(seconds: 5),
      );
      addTearDown(polling.dispose);

      polling.setAuthenticated(true);
      await _waitForPull(() => pullErrors.length >= 2);

      expect(calls, greaterThanOrEqualTo(2));
      expect(pullErrors.length, greaterThanOrEqualTo(2));
      expect(pullErrors.every((e) => e is StateError), isTrue);
    },
  );

  test(
    'initialForeground=false suppresses SSE connect until setForeground(true)',
    () async {
      final gated = RealtimeController(
        transport: transport,
        readAccessToken: () async => 'token-123',
        refreshAfterUnauthorized: () async => 'token-456',
        onPull: (_, _) async {},
        initialForeground: false,
        jitter: () => 0.0,
      );
      addTearDown(gated.dispose);

      gated.setAuthenticated(true);
      await settle();
      expect(transport.connectCount, 0);

      gated.setForeground(true);
      await settle();
      expect(transport.connectCount, 1);
    },
  );
}
