import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/result.dart';
import '../../../domain/entities/message.dart';
import '../../../services/realtime/websocket_service.dart';
import '../../../services/storage/message_db.dart';
import 'conversation_state.dart';

class ConversationCubit extends Cubit<ConversationState> {
  final MessageDb _db;
  final WebSocketService _ws;
  final String conversationId;
  StreamSubscription<PushFrame>? _frameSub;

  ConversationCubit({
    required this.conversationId,
    required MessageDb db,
    required WebSocketService ws,
  })  : _db = db,
        _ws = ws,
        super(const ConversationLoading());

  Future<void> load() async {
    final result = await _db.getMessages(conversationId);
    result.fold(
      (msgs) {
        emit(ConversationLoaded(msgs));
        _subscribeToSocket();
      },
      (err) => emit(ConversationError(err)),
    );
  }

  void _subscribeToSocket() {
    _frameSub = _ws.frames.listen(_appendIncoming);
  }

  void _appendIncoming(PushFrame frame) {
    if (state is! ConversationLoaded) return;
    final current = (state as ConversationLoaded).messages;
    if (current.any((m) => m.id == frame.messageId)) return; // dedup
    final msg = Message(
      id: frame.messageId,
      conversationId: conversationId,
      senderId: frame.senderId,
      ciphertext: frame.payload,
      msgType: frame.type,
      status: MessageStatus.delivered,
      direction: MessageDirection.inbound,
      createdAt: frame.at,
    );
    _db.saveMessage(msg);
    emit(ConversationLoaded([...current, msg]));
  }

  void appendOptimistic(Message message) {
    if (state is! ConversationLoaded) return;
    final current = (state as ConversationLoaded).messages;
    emit(ConversationLoaded([...current, message]));
  }

  @override
  Future<void> close() {
    _frameSub?.cancel();
    return super.close();
  }
}
