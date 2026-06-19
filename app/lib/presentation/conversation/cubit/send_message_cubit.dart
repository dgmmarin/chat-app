import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/result.dart';
import '../../../domain/use_cases/send_message_use_case.dart';
import 'send_message_state.dart';

class SendMessageCubit extends Cubit<SendMessageState> {
  final SendMessageUseCase _useCase;

  SendMessageCubit(this._useCase) : super(const SendMessageIdle());

  Future<void> send({
    required String text,
    required String recipientId,
    required String conversationId,
    required String sessionId,
  }) async {
    if (text.trim().isEmpty) return;
    emit(const SendMessageLoading());
    final result = await _useCase(
      recipientId: recipientId,
      conversationId: conversationId,
      plaintext: text.trim(),
      sessionId: sessionId,
    );
    result.fold(
      (msg) => emit(SendMessageSuccess(msg)),
      (err) => emit(SendMessageFailure(err)),
    );
  }

  void reset() => emit(const SendMessageIdle());
}
