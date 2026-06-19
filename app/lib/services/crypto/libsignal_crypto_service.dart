import 'dart:typed_data';
import '../../core/errors.dart';
import '../../core/result.dart';
import '../../domain/entities/prekey_bundle.dart';
import 'crypto_service.dart';

/// Production implementation using libsignal via FFI.
/// TODO: replace stub Err returns with real libsignal Dart bindings.
class LibsignalCryptoService implements CryptoService {
  static const _pending = CryptoError('libsignal FFI not yet integrated');

  @override
  Future<Result<KeyUpload>> generateIdentity(int registrationId) async =>
      const Err(_pending);

  @override
  Future<Result<KeyUpload>> generateOneTimePrekeys(int count) async =>
      const Err(_pending);

  @override
  Future<Result<SessionId>> establishSession(
          String remoteUserId, PrekeyBundle bundle) async =>
      const Err(_pending);

  @override
  Future<Result<Uint8List>> encrypt(String plaintext, SessionId sessionId) async =>
      const Err(_pending);

  @override
  Future<Result<String>> decrypt(
          Uint8List ciphertext, SessionId sessionId) async =>
      const Err(_pending);

  @override
  Future<Result<String>> safetyNumber(String localId, String remoteId) async =>
      const Err(_pending);
}
