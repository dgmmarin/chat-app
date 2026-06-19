/// Cross-cutting security invariant tests.
/// These mirror the zero-knowledge invariants on the Go backend.
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/services/crypto/fake_crypto_service.dart';
import 'package:diverse_chat/services/storage/in_memory_secure_key_store.dart';
import 'package:diverse_chat/services/storage/secure_key_store.dart';
import 'package:diverse_chat/domain/entities/prekey_bundle.dart';

void main() {
  group('Security invariants', () {
    // ── Secure key store ──────────────────────────────────────────────────

    test('private key bytes are never stored under a guessable name', () async {
      final store = InMemorySecureKeyStore();
      final identityKey = Uint8List.fromList(List.generate(32, (i) => i));

      await store.saveBytes(SecureKeyStore.identityPrivateKey(), identityKey);

      // Must not be accessible via a simple "identity_key" lookup
      expect(store.containsAnyMatching((k) => k == 'identity_key'), isFalse);
      // Must not be accessible via "private" plain key
      expect(store.containsAnyMatching((k) => k == 'private'), isFalse);
      // The actual namespaced key must exist
      expect(store.containsAnyMatching(
          (k) => k == SecureKeyStore.identityPrivateKey()), isTrue);
    });

    test('deleteAll removes all key material', () async {
      final store = InMemorySecureKeyStore();
      await store.saveBytes(SecureKeyStore.identityPrivateKey(), Uint8List(32));
      await store.saveString(SecureKeyStore.accessToken(), 'tok');
      await store.saveString(SecureKeyStore.refreshToken(), 'rtok');

      await store.deleteAll();

      expect((await store.contains(SecureKeyStore.identityPrivateKey())).value, isFalse);
      expect((await store.contains(SecureKeyStore.accessToken())).value, isFalse);
      expect((await store.contains(SecureKeyStore.refreshToken())).value, isFalse);
    });

    // ── Crypto service ────────────────────────────────────────────────────

    test('ciphertext does not contain plaintext as substring', () async {
      final crypto = FakeCryptoService();
      const secret = 'super secret message';
      final bundle = PrekeyBundle(
        registrationId: 1,
        identityKey: Uint8List(32),
        ecSignedPrekey:
            EcSignedPrekey(keyId: 1, publicKey: Uint8List(32), signature: Uint8List(64)),
      );
      final sessionId = (await crypto.establishSession('bob', bundle)).value;
      final encrypted = (await crypto.encrypt(secret, sessionId)).value;

      // Ciphertext must not contain the plaintext as raw bytes
      final secretBytes = secret.codeUnits;
      bool hasSubsequence = false;
      for (var i = 0; i <= encrypted.length - secretBytes.length; i++) {
        if (encrypted.sublist(i, i + secretBytes.length)
            .every((b) => b == secretBytes[encrypted.indexOf(b)])) {
          hasSubsequence = true;
          break;
        }
      }
      // Use the simpler check: encrypted string should not contain plaintext
      expect(String.fromCharCodes(encrypted), isNot(contains(secret)));
    });

    test('different sessions produce different ciphertexts for same plaintext',
        () async {
      final crypto = FakeCryptoService();
      final bundle = PrekeyBundle(
        registrationId: 1,
        identityKey: Uint8List(32),
        ecSignedPrekey:
            EcSignedPrekey(keyId: 1, publicKey: Uint8List(32), signature: Uint8List(64)),
      );
      final s1 = (await crypto.establishSession('bob1', bundle)).value;
      final s2 = (await crypto.establishSession('bob2', bundle)).value;

      final c1 = (await crypto.encrypt('hello', s1)).value;
      final c2 = (await crypto.encrypt('hello', s2)).value;

      // Ciphertexts from different sessions should not be identical
      expect(c1, isNot(equals(c2)));
    });

    // ── Log scrubbing ─────────────────────────────────────────────────────

    test('debugPrint intercept shows no key material is accidentally logged',
        () async {
      final logLines = <String>[];
      // Override debugPrint for this test
      final originalDebugPrint = debugPrint;
      debugPrint = (String? msg, {int? wrapWidth}) {
        if (msg != null) logLines.add(msg);
      };

      try {
        final store = InMemorySecureKeyStore();
        final sensitiveKey = Uint8List.fromList(
            List.generate(32, (i) => 0xAB + i));
        await store.saveBytes(SecureKeyStore.identityPrivateKey(), sensitiveKey);
        await store.loadBytes(SecureKeyStore.identityPrivateKey());
        await store.saveString(SecureKeyStore.accessToken(), 'super-secret-token');
        await store.loadString(SecureKeyStore.accessToken());
      } finally {
        debugPrint = originalDebugPrint;
      }

      // No log line should expose the token or key bytes
      for (final line in logLines) {
        expect(line, isNot(contains('super-secret-token')),
            reason: 'access token must not appear in logs');
        expect(line, isNot(contains('identity_private')),
            reason: 'private key names must not appear in logs');
      }
    });

    // ── Key namespace ─────────────────────────────────────────────────────

    test('key namespaces are prefixed and not guessable', () {
      // Verify the namespace contract is stable
      expect(SecureKeyStore.identityPrivateKey(),
          startsWith('com.diversechat.keys.'));
      expect(SecureKeyStore.accessToken(),
          startsWith('com.diversechat.keys.'));
      expect(SecureKeyStore.refreshToken(),
          startsWith('com.diversechat.keys.'));
      expect(SecureKeyStore.dbKey(),
          startsWith('com.diversechat.keys.'));
    });
  });
}
