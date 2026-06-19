import 'package:equatable/equatable.dart';
import '../../../core/errors.dart';

sealed class KeySetupState extends Equatable {
  const KeySetupState();
}

final class KeySetupInitial extends KeySetupState {
  const KeySetupInitial();
  @override List<Object?> get props => [];
}

final class KeySetupGenerating extends KeySetupState {
  const KeySetupGenerating();
  @override List<Object?> get props => [];
}

final class KeySetupUploading extends KeySetupState {
  const KeySetupUploading();
  @override List<Object?> get props => [];
}

final class KeySetupComplete extends KeySetupState {
  const KeySetupComplete();
  @override List<Object?> get props => [];
}

final class KeySetupFailure extends KeySetupState {
  final AppError error;
  const KeySetupFailure(this.error);
  @override List<Object?> get props => [error];
}
