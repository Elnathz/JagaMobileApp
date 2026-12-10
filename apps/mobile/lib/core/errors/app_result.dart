import 'dart:async';
import 'dart:io';

import 'app_failure.dart';

/// Discriminated result type for all [JagaRepository] operations.
sealed class AppResult<T> {
  const AppResult();

  bool get isSuccess => this is AppSuccess<T>;
  bool get isFailure => this is AppError<T>;

  T? get dataOrNull => switch (this) {
        AppSuccess<T>(:final data) => data,
        AppError<T>() => null,
      };

  AppFailure? get failureOrNull => switch (this) {
        AppSuccess<T>() => null,
        AppError<T>(:final failure) => failure,
      };

  R when<R>({
    required R Function(T data) success,
    required R Function(AppFailure failure) failure,
  }) =>
      switch (this) {
        AppSuccess<T>(:final data) => success(data),
        AppError<T>(failure: final f) => failure(f),
      };
}

final class AppSuccess<T> extends AppResult<T> {
  const AppSuccess(this.data);
  final T data;
}

final class AppError<T> extends AppResult<T> {
  const AppError(this.failure);
  final AppFailure failure;
}

/// Executes an I/O action with mandatory typed `try / on / catch / finally`
/// handling so exceptions are never swallowed and loading states always reset.
Future<AppResult<T>> guardIo<T>(
  Future<T> Function() action, {
  void Function()? onFinally,
}) async {
  try {
    final value = await action();
    return AppSuccess<T>(value);
  } on AppFailure catch (failure) {
    return AppError<T>(failure);
  } on TimeoutException {
    return AppError<T>(AppFailure.timeout());
  } on SocketException {
    return AppError<T>(AppFailure.offline());
  } on FormatException {
    return AppError<T>(AppFailure.malformedPayload());
  } catch (_) {
    return AppError<T>(AppFailure.unexpected());
  } finally {
    onFinally?.call();
  }
}
