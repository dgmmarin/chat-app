import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:diverse_chat/services/crypto/native/diverse_crypto_ffi.dart';

/// On-device proof that the Rust hybrid PQ crypto lib, cross-compiled and
/// bundled in the APK (jniLibs/<abi>/libdiverse_crypto.so), loads and runs on a
/// real Android emulator — and produces matching keys across two parties.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('hybrid X25519+ML-KEM handshake runs on-device and round-trips', () {
    // On Android, open by soname — resolved from the APK's bundled jniLibs.
    final crypto = DiverseCryptoFfi.open();

    final (bobXPriv, bobXPub) = crypto.x25519Keypair();
    final (bobDk, bobEk) = crypto.mlkemKeypair();
    final (ephPub, kemCt, aliceKey) = crypto.initiator(bobXPub, bobEk);
    final bobKey = crypto.responder(bobXPriv, bobDk, ephPub, kemCt);

    expect(bobKey, equals(aliceKey),
        reason: 'two parties must derive the same hybrid key on-device');

    const message = 'Hello-Bob-this-is-Alice-via-PQ-E2EE';
    final blob = crypto.aeadEncrypt(aliceKey, utf8.encode(message));
    final recovered = utf8.decode(crypto.aeadDecrypt(bobKey, blob));
    expect(recovered, equals(message));
  });
}
