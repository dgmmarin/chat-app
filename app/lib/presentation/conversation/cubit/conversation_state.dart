import 'package:equatable/equatable.dart';
import '../../../core/errors.dart';
import '../../../domain/entities/message.dart';

sealed class ConversationState extends Equatable {
  const ConversationState();
}

final class ConversationLoading extends ConversationState {
  const ConversationLoading();
  @override
  List<Object?> get props => [];
}

final class ConversationLoaded extends ConversationState {
  final List<Message> messages;
  const ConversationLoaded(this.messages);
  @override
  List<Object?> get props => [messages];
}

final class ConversationError extends ConversationState {
  final AppError error;
  const ConversationError(this.error);
  @override
  List<Object?> get props => [error];
}
