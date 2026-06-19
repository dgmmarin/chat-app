import 'package:equatable/equatable.dart';
import '../../../core/errors.dart';
import '../../../domain/entities/message.dart';

sealed class SendMessageState extends Equatable {
  const SendMessageState();
}

final class SendMessageIdle extends SendMessageState {
  const SendMessageIdle();
  @override List<Object?> get props => [];
}

final class SendMessageLoading extends SendMessageState {
  const SendMessageLoading();
  @override List<Object?> get props => [];
}

final class SendMessageSuccess extends SendMessageState {
  final Message message;
  const SendMessageSuccess(this.message);
  @override List<Object?> get props => [message];
}

final class SendMessageFailure extends SendMessageState {
  final AppError error;
  const SendMessageFailure(this.error);
  @override List<Object?> get props => [error];
}
