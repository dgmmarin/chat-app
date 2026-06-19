import 'dart:typed_data';
import '../../core/result.dart';
import '../../domain/entities/message.dart';
import '../../domain/repositories/message_repository.dart';
import '../../services/network/api_client.dart';

class MessageRepositoryImpl implements MessageRepository {
  final ApiClient _api;
  const MessageRepositoryImpl(this._api);

  @override
  Future<Result<String>> sendEnvelope(
          String recipientId, Uint8List ciphertext, int type) =>
      _api.sendMessage(recipientId, ciphertext, type);

  @override
  Future<Result<List<Message>>> getPending({int limit = 100}) async {
    final result = await _api.getMessages(limit: limit);
    if (result.isErr) return Err(result.error);
    return Ok(result.value
        .map((dto) => Message(
              id: dto.messageId,
              conversationId: dto.senderId ?? 'unknown',
              senderId: dto.senderId,
              ciphertext: dto.ciphertext,
              msgType: dto.type,
              status: MessageStatus.delivered,
              direction: MessageDirection.inbound,
              createdAt: dto.createdAt,
            ))
        .toList());
  }

  @override
  Future<Result<void>> sendReceipt(
          String recipientId, Uint8List envelope) =>
      _api.sendReceipt(recipientId, envelope);
}
