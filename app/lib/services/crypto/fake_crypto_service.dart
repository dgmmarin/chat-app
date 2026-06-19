import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import '../../core/errors.dart';
import '../../core/result.dart';
import '../../domain/entities/prekey_bundle.dart';
import 'crypto_service.dart';

/// In-memory fake for tests. Does NOT implement real cryptography.
class FakeCryptoService implements CryptoService {
  final _sessions = <String, _Session>{};
  final _rng = Random.secure();

  @override
  Future<Result<KeyUpload>> generateIdentity(int registrationId) async {
    return Ok(KeyUpload(
      identityKey: _randomBytes(32),
      ecSignedPrekey: EcSignedPrekey(
        keyId: 1,
        publicKey: _randomBytes(32),
        signature: _randomBytes(64),
      ),
      pqSignedPrekey: PqSignedPrekey(
        keyId: 1,
        kemPublicKey: _randomBytes(1184),
        signature: _randomBytes(64),
      ),
      ecOneTimePrekeys: List.generate(
        20,
        (i) => EcPrekey(keyId: i + 100, publicKey: _randomBytes(32)),
      ),
      pqOneTimePrekeys: List.generate(
        20,
        (i) => PqPrekey(keyId: i + 100, kemPublicKey: _randomBytes(1184)),
      ),
    ));
  }

  @override
  Future<Result<KeyUpload>> generateOneTimePrekeys(int count) async {
    return Ok(KeyUpload(
      identityKey: Uint8List(0),
      ecSignedPrekey:
          EcSignedPrekey(keyId: 0, publicKey: Uint8List(0), signature: Uint8List(0)),
      pqSignedPrekey:
          PqSignedPrekey(keyId: 0, kemPublicKey: Uint8List(0), signature: Uint8List(0)),
      ecOneTimePrekeys: List.generate(
          count, (i) => EcPrekey(keyId: i + 200, publicKey: _randomBytes(32))),
      pqOneTimePrekeys: List.generate(
          count, (i) => PqPrekey(keyId: i + 200, kemPublicKey: _randomBytes(1184))),
    ));
  }

  @override
  Future<Result<SessionId>> establishSession(
      String remoteUserId, PrekeyBundle bundle) async {
    final id = 'session_${remoteUserId}_${DateTime.now().millisecondsSinceEpoch}';
    _sessions[id] = _Session(key: _randomBytes(32));
    return Ok(id);
  }

  @override
  Future<Result<Uint8List>> encrypt(String plaintext, SessionId sessionId) async {
    final session = _sessions[sessionId] ?? _deriveSession(sessionId);
    final bytes = plaintext.codeUnits;
    final out = Uint8List(bytes.length);
    for (var i = 0; i < bytes.length; i++) {
      out[i] = bytes[i] ^ session.key[i % session.key.length];
    }
    return Ok(out);
  }

  @override
  Future<Result<String>> decrypt(
      Uint8List ciphertext, SessionId sessionId) async {
    final session = _sessions[sessionId] ?? _deriveSession(sessionId);
    final out = List<int>.generate(
      ciphertext.length,
      (i) => ciphertext[i] ^ session.key[i % session.key.length],
    );
    return Ok(String.fromCharCodes(out));
  }

  /// Derives a deterministic session key from the session ID.
  /// Both encrypt and decrypt reconstruct the same key from the same ID,
  /// so no prior [establishSession] call is required for the fake.
  _Session _deriveSession(String sessionId) {
    final idBytes = utf8.encode(sessionId);
    final key = Uint8List(32);
    for (var i = 0; i < 32; i++) {
      key[i] = idBytes[i % idBytes.length] ^ (i * 7);
    }
    final session = _Session(key: key);
    _sessions[sessionId] = session;
    return session;
  }

  @override
  Future<Result<String>> safetyNumber(String localId, String remoteId) async {
    return Ok('${localId.hashCode}-${remoteId.hashCode}');
  }

  Uint8List _randomBytes(int length) {
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = _rng.nextInt(256);
    }
    return bytes;
  }
}

class _Session {
  final Uint8List key;
  _Session({required this.key});
}
