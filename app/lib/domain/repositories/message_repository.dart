import 'dart:typed_data';
import '../../core/result.dart';
import '../entities/message.dart';

abstract class MessageRepository {
  Future<Result<String>> sendEnvelope(String recipientId, Uint8List ciphertext, int type);
  Future<Result<List<Message>>> getPending({int limit = 100});
  Future<Result<void>> sendReceipt(String recipientId, Uint8List envelope);
}
