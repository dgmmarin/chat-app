import '../../core/result.dart';
import '../../domain/entities/conversation.dart';
import '../../domain/entities/message.dart';

abstract class MessageDb {
  Future<Result<void>> saveMessage(Message message);
  Future<Result<List<Message>>> getMessages(String conversationId,
      {int limit = 50});
  Future<Result<List<ConversationSummary>>> getRecentConversations(
      {int limit = 20});
  Future<Result<void>> deleteExpired();
  Future<Result<void>> deleteAll();
}
