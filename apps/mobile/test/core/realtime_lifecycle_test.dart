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

  int get connectCount => controllers.length;

  @override
  Stream<SseFrame> connect({required String accessToken}) {
    final controller = StreamController<SseFrame>();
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

void main() {
  late _FakeTransport transport;
  late _CountingNotifier notifier;
  late int connectedTrue;
  late int connectedFalse;
  late int lockedCalls;
  late int pullCount;
  Completer<void>? pullGate;
  late RealtimeController controller;

  setUp(() {
    transport = _FakeTransport();
    notifier = _CountingNotifier();
    connectedTrue = 0;
    connectedFalse = 0;
    lockedCalls = 0;
    pullCount = 0;
    pullGate = null;
    controller = RealtimeController(
      transport: transport,
      readAccessToken: () async => 'token-123',
      refreshAfterUnauthorized: () async => 'token-456',
      onPull: () {
        pullCount++;
        return pullGate?.future ?? Future<void>.value();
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
}
