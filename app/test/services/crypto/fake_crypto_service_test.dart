import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/services/crypto/fake_crypto_service.dart';
import 'package:diverse_chat/domain/entities/prekey_bundle.dart';

PrekeyBundle _bundle() => PrekeyBundle(
      registrationId: 1,
      identityKey: Uint8List(32),
      ecSignedPrekey: EcSignedPrekey(
          keyId: 1, publicKey: Uint8List(32), signature: Uint8List(64)),
    );

void main() {
  late FakeCryptoService crypto;

  setUp(() => crypto = FakeCryptoService());

  group('FakeCryptoService', () {
    test('generateIdentity returns all required fields', () async {
      final r = await crypto.generateIdentity(12345);
      expect(r.isOk, isTrue);
      final upload = r.value;
      expect(upload.identityKey, hasLength(32));
      expect(upload.ecSignedPrekey.signature, hasLength(64));
      expect(upload.pqSignedPrekey.kemPublicKey, hasLength(1184));
      expect(upload.ecOneTimePrekeys, hasLength(20));
      expect(upload.pqOneTimePrekeys, hasLength(20));
    });

    test('encrypt then decrypt round-trips', () async {
      final sessionId =
          (await crypto.establishSession('bob', _bundle())).value;
      const plaintext = 'Hello, world!';
      final enc = (await crypto.encrypt(plaintext, sessionId)).value;
      final dec = (await crypto.decrypt(enc, sessionId)).value;
      expect(dec, equals(plaintext));
    });

    test('ciphertext is not the same bytes as plaintext', () async {
      final sessionId =
          (await crypto.establishSession('alice', _bundle())).value;
      final enc = (await crypto.encrypt('secret', sessionId)).value;
      expect(String.fromCharCodes(enc), isNot(contains('secret')));
    });

    test('unknown session is auto-derived — decrypt succeeds (no error)', () async {
      // FakeCryptoService derives a deterministic key from the session ID,
      // so encrypt/decrypt always succeed without a prior establishSession call.
      // This enables demo-mode messaging without a real key exchange.
      final enc = (await crypto.encrypt('hello', 'auto-session')).value;
      final dec = (await crypto.decrypt(enc, 'auto-session')).value;
      expect(dec, equals('hello'));
    });

    test('auto-derived sessions are consistent across encrypt/decrypt', () async {
      final enc = (await crypto.encrypt('test', 'session_bob')).value;
      final dec = (await crypto.decrypt(enc, 'session_bob')).value;
      expect(dec, equals('test'));
    });

    test('safetyNumber returns stable string for same inputs', () async {
      final a = (await crypto.safetyNumber('alice', 'bob')).value;
      final b = (await crypto.safetyNumber('alice', 'bob')).value;
      expect(a, equals(b));
    });
  });
}
