@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/services/crypto/native/diverse_crypto_ffi.dart';

/// Host (Linux/macOS) FFI round-trip proving the real Rust hybrid PQXDH crypto
/// does what FakeCryptoService cannot: two independent parties derive the SAME
/// key from each other's public material, with no pre-shared secret.
void main() {
  // Locate the cdylib built by `cargo build --release` in native/diverse_crypto.
  String? libPath = Platform.environment['DIVERSE_CRYPTO_LIB'];
  libPath ??= () {
    final ext = Platform.isMacOS ? 'dylib' : 'so';
    final candidates = [
      '../native/diverse_crypto/target/release/libdiverse_crypto.$ext',
      'native/diverse_crypto/target/release/libdiverse_crypto.$ext',
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return File(c).absolute.path;
    }
    return candidates.first;
  }();

  group('hybrid X25519 + ML-KEM-768 PQXDH (real Rust FFI)', () {
    late DiverseCryptoFfi crypto;

    setUpAll(() {
      if (!File(libPath!).existsSync()) {
        fail('Native lib not found at $libPath — run '
            '`cargo build --release` in native/diverse_crypto first.');
      }
      crypto = DiverseCryptoFfi.open(path: libPath);
    });

    test('two parties derive identical shared keys', () {
      // Bob publishes an X25519 prekey and an ML-KEM encapsulation key.
      final (bobXPriv, bobXPub) = crypto.x25519Keypair();
      final (bobDk, bobEk) = crypto.mlkemKeypair();

      // Alice initiates from Bob's public bundle.
      final (ephPub, kemCt, aliceKey) = crypto.initiator(bobXPub, bobEk);

      // Bob responds using his secrets + Alice's ephemeral/ciphertext.
      final bobKey = crypto.responder(bobXPriv, bobDk, ephPub, kemCt);

      expect(bobKey, equals(aliceKey),
          reason: 'hybrid shared keys must match across parties');
      expect(aliceKey.length, 32);
      // Sanity: the key is not all-zero / trivial.
      expect(aliceKey.any((b) => b != 0), isTrue);
    });

    test('message encrypts on Alice and decrypts on Bob', () {
      final (bobXPriv, bobXPub) = crypto.x25519Keypair();
      final (bobDk, bobEk) = crypto.mlkemKeypair();
      final (ephPub, kemCt, aliceKey) = crypto.initiator(bobXPub, bobEk);
      final bobKey = crypto.responder(bobXPriv, bobDk, ephPub, kemCt);

      const message = 'Hello-Bob-this-is-Alice-via-PQ-E2EE';
      final ciphertext =
          crypto.aeadEncrypt(aliceKey, utf8.encode(message));

      // Server would only ever see `ciphertext` — assert plaintext absent.
      expect(utf8.decode(ciphertext, allowMalformed: true), isNot(contains('Hello-Bob')));

      final recovered = utf8.decode(crypto.aeadDecrypt(bobKey, ciphertext));
      expect(recovered, equals(message),
          reason: 'this is the exact case that decrypted to garbage under FakeCryptoService');
    });

    test('a wrong key cannot decrypt (AEAD integrity)', () {
      final (bobXPriv, bobXPub) = crypto.x25519Keypair();
      final (bobDk, bobEk) = crypto.mlkemKeypair();
      final (ephPub, kemCt, aliceKey) = crypto.initiator(bobXPub, bobEk);
      final _ = crypto.responder(bobXPriv, bobDk, ephPub, kemCt);

      final blob = crypto.aeadEncrypt(aliceKey, utf8.encode('secret'));
      // An unrelated party's key.
      final (otherXPriv, otherXPub) = crypto.x25519Keypair();
      final (otherDk, otherEk) = crypto.mlkemKeypair();
      final (e2, c2, eveKey) = crypto.initiator(otherXPub, otherEk);
      crypto.responder(otherXPriv, otherDk, e2, c2);

      expect(() => crypto.aeadDecrypt(eveKey, blob), throwsStateError);
    });
  });
}
