import 'package:equatable/equatable.dart';
import '../../../core/errors.dart';

sealed class RegistrationState extends Equatable {
  const RegistrationState();
}

final class RegistrationInitial extends RegistrationState {
  const RegistrationInitial();
  @override
  List<Object?> get props => [];
}

final class RegistrationLoading extends RegistrationState {
  const RegistrationLoading();
  @override
  List<Object?> get props => [];
}

final class RegistrationCodeSent extends RegistrationState {
  final String identifier;
  const RegistrationCodeSent(this.identifier);
  @override
  List<Object?> get props => [identifier];
}

final class RegistrationSuccess extends RegistrationState {
  const RegistrationSuccess();
  @override
  List<Object?> get props => [];
}

final class RegistrationFailure extends RegistrationState {
  final AppError error;
  const RegistrationFailure(this.error);
  @override
  List<Object?> get props => [error];
}
