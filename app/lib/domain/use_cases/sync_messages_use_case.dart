import '../../core/result.dart';
import '../entities/message.dart';
import '../repositories/message_repository.dart';
import '../../services/crypto/crypto_service.dart';
import '../../services/storage/message_db.dart';

/// Pulls undelivered messages from the server, attempts decryption,
/// and persists them to the local MessageDb.
/// Called on app start and when the socket reconnects.
class SyncMessagesUseCase {
  final MessageRepository _remote;
  final CryptoService _crypto;
  final MessageDb _db;

  const SyncMessagesUseCase(this._remote, this._crypto, this._db);

  Future<void> call() async {
    final result = await _remote.getPending(limit: 500);
    if (result.isErr) return;

    for (final msg in result.value) {
      // Attempt decryption using the sender as the session identifier.
      // With FakeCryptoService the key is derived deterministically so
      // this succeeds; with libsignal it will use the ratchet state.
      final sessionId = msg.senderId != null
          ? 'session_${msg.senderId}'
          : 'session_unknown';

      final decResult = await _crypto.decrypt(msg.ciphertext, sessionId);
      final plaintext = decResult.isOk ? decResult.value : null;

      await _db.saveMessage(msg.copyWith(plaintext: plaintext));
    }
  }
}

extension on Message {
  Message copyWith({String? plaintext}) => Message(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        ciphertext: ciphertext,
        plaintext: plaintext ?? this.plaintext,
        msgType: msgType,
        status: MessageStatus.delivered,
        direction: direction,
        createdAt: createdAt,
        expiresAt: expiresAt,
      );
}
