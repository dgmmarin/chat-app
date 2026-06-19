import 'dart:typed_data';
import '../../core/result.dart';
import '../../domain/entities/device.dart';
import '../../domain/entities/prekey_bundle.dart';
import '../../domain/entities/token_pair.dart';
import '../../domain/repositories/key_repository.dart';

class StoredEnvelopeDto {
  final String messageId;
  final String? senderId;
  final Uint8List ciphertext;
  final int type;
  final DateTime createdAt;

  const StoredEnvelopeDto({
    required this.messageId,
    this.senderId,
    required this.ciphertext,
    required this.type,
    required this.createdAt,
  });
}

abstract class ApiClient {
  Future<Result<void>> register(String identifier, String transport);
  Future<Result<TokenPair>> verify(
      String identifier, String code, int registrationId);
  Future<Result<TokenPair>> refresh(String refreshToken);
  Future<Result<void>> deleteAccount();
  Future<Result<void>> uploadKeys(KeyUpload upload);
  Future<Result<PrekeyBundle>> fetchBundle(String userId);
  Future<Result<KeyCount>> getKeyCount();
  Future<Result<String>> sendMessage(
      String recipientId, Uint8List ciphertext, int type);
  Future<Result<List<StoredEnvelopeDto>>> getMessages({int limit = 100});
  Future<Result<void>> sendReceipt(String recipientId, Uint8List envelope);
  Future<Result<List<Device>>> listDevices();
  Future<Result<Device>> linkDevice(String name, Uint8List identityKey);
  Future<Result<void>> unlinkDevice(int id);

  // ─── Discovery ──────────────────────────────────────────────────────────────
  Future<Result<String>> getMyAccountId();
  Future<Result<String>> lookupByHash(String hash);
  Future<Result<Map<String, String>>> batchLookup(List<String> hashes);
}
