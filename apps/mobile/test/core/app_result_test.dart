import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jaga_mobile/core/core.dart';

void main() {
  group('guardIo typed boundary', () {
    test('returns AppSuccess and invokes onFinally', () async {
      var finallyCalled = false;
      final result = await guardIo<int>(() async {
        return 42;
      }, onFinally: () => finallyCalled = true);

      expect(result.isSuccess, isTrue);
      expect(result.dataOrNull, 42);
      expect(finallyCalled, isTrue);
    });

    test('maps TimeoutException to retryable timeout failure', () async {
      var finallyCalled = false;
      final result = await guardIo<void>(() async {
        throw TimeoutException('request timed out');
      }, onFinally: () => finallyCalled = true);

      expect(result.isFailure, isTrue);
      expect(result.failureOrNull?.kind, AppFailureKind.timeout);
      expect(result.failureOrNull?.isRetryable, isTrue);
      expect(finallyCalled, isTrue);
    });

    test('maps SocketException to offline failure', () async {
      final result = await guardIo<void>(() async {
        throw const SocketException('network unreachable');
      });

      expect(result.failureOrNull?.kind, AppFailureKind.offline);
      expect(result.failureOrNull?.isRetryable, isTrue);
    });

    test('maps FormatException to malformedPayload failure', () async {
      final result = await guardIo<void>(() async {
        throw const FormatException('bad json');
      });

      expect(result.failureOrNull?.kind, AppFailureKind.malformedPayload);
      expect(result.failureOrNull?.isRetryable, isFalse);
    });

    test('sanitizes unexpected errors without leaking raw text', () async {
      final result = await guardIo<void>(() async {
        throw StateError('sensitive internal stack token=xyz');
      });

      expect(result.failureOrNull?.kind, AppFailureKind.unexpected);
      expect(result.failureOrNull?.userMessage, isNot(contains('token=xyz')));
    });
  });
}
