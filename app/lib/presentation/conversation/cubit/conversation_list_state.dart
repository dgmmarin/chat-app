import 'package:equatable/equatable.dart';
import '../../../core/errors.dart';
import '../../../domain/entities/conversation.dart';

sealed class ConversationListState extends Equatable {
  const ConversationListState();
}

final class ConversationListLoading extends ConversationListState {
  const ConversationListLoading();
  @override List<Object?> get props => [];
}

final class ConversationListLoaded extends ConversationListState {
  final List<ConversationSummary> conversations;
  const ConversationListLoaded(this.conversations);
  @override List<Object?> get props => [conversations];
}

final class ConversationListError extends ConversationListState {
  final AppError error;
  const ConversationListError(this.error);
  @override List<Object?> get props => [error];
}
