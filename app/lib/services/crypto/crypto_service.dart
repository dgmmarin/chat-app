import 'dart:typed_data';
import '../../core/result.dart';
import '../../domain/entities/prekey_bundle.dart';

/// Session state opaque handle (libsignal session ID or serialised bytes).
typedef SessionId = String;

abstract class CryptoService {
  /// Generate a new identity keypair and initial prekey batches.
  /// Private keys go directly to SecureKeyStore; only public material is returned.
  Future<Result<KeyUpload>> generateIdentity(int registrationId);

  /// Generate a fresh batch of one-time prekeys.
  Future<Result<KeyUpload>> generateOneTimePrekeys(int count);

  /// Run PQXDH against [bundle] to establish a new session.
  /// Returns an opaque [SessionId] for subsequent encrypt/decrypt calls.
  Future<Result<SessionId>> establishSession(
      String remoteUserId, PrekeyBundle bundle);

  /// Encrypt [plaintext] with the session identified by [sessionId].
  /// Returns opaque ciphertext. The plaintext is zeroed after encryption.
  Future<Result<Uint8List>> encrypt(String plaintext, SessionId sessionId);

  /// Decrypt [ciphertext] with the session identified by [sessionId].
  Future<Result<String>> decrypt(Uint8List ciphertext, SessionId sessionId);

  /// Compute the safety-number fingerprint for [localId] and [remoteId].
  Future<Result<String>> safetyNumber(String localId, String remoteId);
}
