import 'package:equatable/equatable.dart';
import '../../../core/errors.dart';

sealed class SafetyNumberState extends Equatable {
  const SafetyNumberState();
}

final class SafetyNumberInitial extends SafetyNumberState {
  const SafetyNumberInitial();
  @override List<Object?> get props => [];
}

final class SafetyNumberLoading extends SafetyNumberState {
  const SafetyNumberLoading();
  @override List<Object?> get props => [];
}

final class SafetyNumberLoaded extends SafetyNumberState {
  final String fingerprint;
  final bool verified;
  const SafetyNumberLoaded({required this.fingerprint, this.verified = false});
  @override List<Object?> get props => [fingerprint, verified];
}

final class SafetyNumberError extends SafetyNumberState {
  final AppError error;
  const SafetyNumberError(this.error);
  @override List<Object?> get props => [error];
}
