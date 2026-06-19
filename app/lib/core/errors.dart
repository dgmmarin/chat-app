/// Typed domain errors surfaced through Result<T>.
sealed class AppError {
  const AppError();
  String get message;
}

final class NetworkError extends AppError {
  @override
  final String message;
  final int? statusCode;
  const NetworkError(this.message, {this.statusCode});
  @override
  String toString() => 'NetworkError($statusCode: $message)';
}

final class AuthError extends AppError {
  @override
  final String message;
  const AuthError(this.message);
}

final class StorageError extends AppError {
  @override
  final String message;
  const StorageError(this.message);
}

final class CryptoError extends AppError {
  @override
  final String message;
  const CryptoError(this.message);
}

final class ValidationError extends AppError {
  final String field;
  @override
  final String message;
  const ValidationError(this.field, this.message);
}

final class NotFoundError extends AppError {
  @override
  final String message;
  const NotFoundError(this.message);
}

final class RateLimitError extends AppError {
  @override
  String get message => 'Too many requests — please wait before retrying.';
  const RateLimitError();
}
