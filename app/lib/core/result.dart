import 'errors.dart';

/// Typed result wrapper — eliminates bare exceptions from service boundaries.
sealed class Result<T> {
  const Result();
}

final class Ok<T> extends Result<T> {
  final T value;
  const Ok(this.value);
  @override
  bool operator ==(Object other) => other is Ok<T> && other.value == value;
  @override
  int get hashCode => value.hashCode;
  @override
  String toString() => 'Ok($value)';
}

final class Err<T> extends Result<T> {
  final AppError error;
  const Err(this.error);
  @override
  bool operator ==(Object other) => other is Err && other.error == error;
  @override
  int get hashCode => error.hashCode;
  @override
  String toString() => 'Err($error)';
}

extension ResultX<T> on Result<T> {
  bool get isOk => this is Ok<T>;
  bool get isErr => this is Err<T>;

  T get value => (this as Ok<T>).value;
  AppError get error => (this as Err<T>).error;

  R fold<R>(R Function(T) onOk, R Function(AppError) onErr) =>
      switch (this) {
        Ok<T> ok => onOk(ok.value),
        Err<T> err => onErr(err.error),
      };

  Result<R> map<R>(R Function(T) f) => switch (this) {
        Ok<T> ok => Ok(f(ok.value)),
        Err<T> err => Err(err.error),
      };
}
