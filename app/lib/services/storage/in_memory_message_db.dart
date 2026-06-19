import '../../core/result.dart';
import '../../domain/entities/conversation.dart';
import '../../domain/entities/message.dart';
import 'message_db.dart';

class InMemoryMessageDb implements MessageDb {
  final _store = <String, List<Message>>{};

  @override
  Future<Result<void>> saveMessage(Message message) async {
    _store.putIfAbsent(message.conversationId, () => []);
    _store[message.conversationId]!
        .removeWhere((m) => m.id == message.id);
    _store[message.conversationId]!.add(message);
    _store[message.conversationId]!
        .sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return const Ok(null);
  }

  @override
  Future<Result<List<Message>>> getMessages(String conversationId,
      {int limit = 50}) async {
    final msgs = _store[conversationId] ?? [];
    final start = msgs.length > limit ? msgs.length - limit : 0;
    return Ok(msgs.sublist(start));
  }

  @override
  Future<Result<List<ConversationSummary>>> getRecentConversations(
      {int limit = 20}) async {
    final latest = <String, Message>{};
    final unread = <String, int>{};
    for (final msgs in _store.values) {
      for (final msg in msgs) {
        final prev = latest[msg.conversationId];
        if (prev == null || msg.createdAt.isAfter(prev.createdAt)) {
          latest[msg.conversationId] = msg;
        }
        if (msg.direction == MessageDirection.inbound &&
            msg.status != MessageStatus.delivered) {
          unread[msg.conversationId] =
              (unread[msg.conversationId] ?? 0) + 1;
        }
      }
    }
    final summaries = latest.entries
        .map((e) => ConversationSummary(
              id: e.key,
              displayName: e.value.senderId ?? e.key,
              lastText: e.value.plaintext,
              lastAt: e.value.createdAt,
              unreadCount: unread[e.key] ?? 0,
            ))
        .toList()
      ..sort((a, b) =>
          (b.lastAt ?? DateTime(0)).compareTo(a.lastAt ?? DateTime(0)));
    return Ok(summaries.length > limit
        ? summaries.sublist(0, limit)
        : summaries);
  }

  @override
  Future<Result<void>> deleteExpired() async {
    final now = DateTime.now();
    for (final key in _store.keys) {
      _store[key]!.removeWhere(
          (m) => m.expiresAt != null && m.expiresAt!.isBefore(now));
    }
    return const Ok(null);
  }

  @override
  Future<Result<void>> deleteAll() async {
    _store.clear();
    return const Ok(null);
  }
}
