import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/result.dart';
import '../../../domain/repositories/key_repository.dart';
import '../../../domain/use_cases/replenish_prekeys_use_case.dart';
import '../../../domain/use_cases/sync_messages_use_case.dart';
import '../../../services/realtime/websocket_service.dart';
import '../../../services/storage/message_db.dart';
import 'conversation_list_state.dart';

class ConversationListCubit extends Cubit<ConversationListState> {
  final MessageDb _db;
  final WebSocketService _ws;
  final ReplenishPrekeysUseCase? _replenish;
  final SyncMessagesUseCase? _sync;
  StreamSubscription<PushFrame>? _frameSub;

  ConversationListCubit({
    required MessageDb db,
    required WebSocketService ws,
    KeyRepository? keys,
    ReplenishPrekeysUseCase? replenish,
    SyncMessagesUseCase? sync,
  })  : _db = db,
        _ws = ws,
        _replenish = replenish,
        _sync = sync,
        super(const ConversationListLoading());

  Future<void> load() async {
    // Sync pending messages from server first (fire-and-forget reload after)
    _sync?.call().then((_) => _reload()).ignore();
    await _reload();
    _replenish?.callIfNeeded().ignore();
  }

  Future<void> _reload() async {
    if (isClosed) return;
    emit(const ConversationListLoading());
    final result = await _db.getRecentConversations();
    if (isClosed) return;
    result.fold(
      (convs) {
        emit(ConversationListLoaded(convs));
        _listenForUpdates();
      },
      (err) => emit(ConversationListError(err)),
    );
  }

  void _listenForUpdates() {
    _frameSub?.cancel();
    _frameSub = _ws.frames.listen((_) => _reload());
  }

  @override
  Future<void> close() {
    _frameSub?.cancel();
    return super.close();
  }
}
