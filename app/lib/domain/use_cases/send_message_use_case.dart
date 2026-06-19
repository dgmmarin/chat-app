import '../repositories/message_repository.dart';
import '../../services/crypto/crypto_service.dart';
import '../../services/storage/message_db.dart';
import '../../core/result.dart';
import '../entities/message.dart';

class SendMessageUseCase {
  final MessageRepository _messages;
  final CryptoService _crypto;
  final MessageDb _db;

  const SendMessageUseCase(this._messages, this._crypto, this._db);

  Future<Result<Message>> call({
    required String recipientId,
    required String conversationId,
    required String plaintext,
    required String sessionId,
  }) async {
    // 1. Encrypt on-device — plaintext never leaves this method as plaintext
    final encryptResult = await _crypto.encrypt(plaintext, sessionId);
    if (encryptResult.isErr) return Err(encryptResult.error);
    final ciphertext = encryptResult.value;

    // 2. Send the opaque envelope
    final sendResult = await _messages.sendEnvelope(recipientId, ciphertext, 1);
    if (sendResult.isErr) return Err(sendResult.error);

    // 3. Persist locally (already encrypted; store plaintext for UI display)
    final msg = Message(
      id: sendResult.value,
      conversationId: conversationId,
      ciphertext: ciphertext,
      plaintext: plaintext,
      msgType: 1,
      status: MessageStatus.sent,
      direction: MessageDirection.outbound,
      createdAt: DateTime.now(),
    );
    await _db.saveMessage(msg);
    return Ok(msg);
  }
}
