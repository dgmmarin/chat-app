import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/data/repositories/key_repository_impl.dart';
import 'package:diverse_chat/domain/repositories/key_repository.dart';
import 'package:diverse_chat/services/crypto/crypto_service.dart';
import 'package:diverse_chat/services/crypto/hybrid_ffi_crypto_service.dart';
import 'package:diverse_chat/services/crypto/native/diverse_crypto_ffi.dart';
import 'package:diverse_chat/services/network/api_client.dart';
import 'package:diverse_chat/services/network/dio_api_client.dart';
import 'package:diverse_chat/services/storage/in_memory_secure_key_store.dart';
import 'package:diverse_chat/services/storage/secure_key_store.dart';

/// On-device end-to-end test of the REAL crypto path against the REAL backend.
/// Two independent client stacks (Alice, Bob) onboard with real hybrid
/// X25519+ML-KEM keys, then Alice sends Bob a message through the zero-knowledge
/// relay and Bob decrypts it correctly — the exact case that came out as garbage
/// under FakeCryptoService.
///
/// Tokens for two pre-seeded accounts are injected via --dart-define
/// (ALICE_TOKEN, BOB_TOKEN, BOB_ID) since the device can't read the dev DB for
/// verification codes.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const baseUrl =
      String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8080');
  const aliceToken = String.fromEnvironment('ALICE_TOKEN');
  const bobToken = String.fromEnvironment('BOB_TOKEN');
  const bobId = String.fromEnvironment('BOB_ID');

  ({CryptoService crypto, ApiClient api, KeyRepository keys}) party(String token) {
    final store = InMemorySecureKeyStore();
    store.saveString(SecureKeyStore.accessToken(), token);
    final api = DioApiClient(baseUrl: baseUrl, keyStore: store);
    final keys = KeyRepositoryImpl(api);
    final crypto = HybridFfiCryptoService(
      ffi: DiverseCryptoFfi.open(),
      store: store,
      keys: () => keys,
    );
    return (crypto: crypto, api: api, keys: keys);
  }

  test('Alice → backend → Bob decrypts the real message', () async {
    expect(aliceToken.isNotEmpty && bobToken.isNotEmpty && bobId.isNotEmpty, isTrue,
        reason: 'pass ALICE_TOKEN / BOB_TOKEN / BOB_ID via --dart-define');

    final alice = party(aliceToken);
    final bob = party(bobToken);

    // Onboard: generate real hybrid keys and upload public material.
    final aUpload = await alice.crypto.generateIdentity(11111);
    expect(aUpload.isOk, isTrue, reason: 'alice keygen');
    expect((await alice.keys.uploadKeys(aUpload.value)).isOk, isTrue);

    final bUpload = await bob.crypto.generateIdentity(22222);
    expect(bUpload.isOk, isTrue, reason: 'bob keygen');
    expect((await bob.keys.uploadKeys(bUpload.value)).isOk, isTrue);

    // Alice encrypts to Bob (fetches Bob's bundle + hybrid handshake internally).
    const message = 'Hello-Bob-this-is-Alice-via-PQ-E2EE';
    final enc = await alice.crypto.encrypt(message, 'session_$bobId');
    expect(enc.isOk, isTrue, reason: 'encrypt: ${enc.isErr ? enc.error : ''}');

    // Relay through the real zero-knowledge server.
    final sent = await alice.api.sendMessage(bobId, enc.value, 1);
    expect(sent.isOk, isTrue, reason: 'sendMessage');

    // Bob pulls and decrypts.
    final pulled = await bob.api.getMessages(limit: 100);
    expect(pulled.isOk, isTrue);
    final inbound = pulled.value.where((m) => m.type == 1).toList();
    expect(inbound, isNotEmpty, reason: 'Bob received no message');
    final env = inbound.last;

    final dec = await bob.crypto.decrypt(env.ciphertext, 'session_${env.senderId}');
    expect(dec.isOk, isTrue, reason: 'decrypt: ${dec.isErr ? dec.error : ''}');
    expect(dec.value, equals(message),
        reason: 'cross-device decryption must now be correct (was garbage under FakeCryptoService)');

    // Sanity: the relayed bytes are opaque (no plaintext).
    expect(String.fromCharCodes(env.ciphertext), isNot(contains('Hello-Bob')));
    // ignore: avoid_print
    print('REAL CRYPTO E2E ok — Bob decrypted: "${dec.value}"');
  });
}
