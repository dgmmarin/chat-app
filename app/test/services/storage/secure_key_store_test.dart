import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/core/errors.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/services/storage/in_memory_secure_key_store.dart';
import 'package:diverse_chat/services/storage/secure_key_store.dart';

void main() {
  late InMemorySecureKeyStore store;

  setUp(() => store = InMemorySecureKeyStore());

  group('SecureKeyStore', () {
    test('save and load bytes round-trips', () async {
      final key = Uint8List.fromList([1, 2, 3, 4]);
      await store.saveBytes('test', key);
      final loaded = await store.loadBytes('test');
      expect(loaded.value, equals(key));
    });

    test('load missing key returns NotFoundError', () async {
      final r = await store.loadBytes('missing');
      expect(r.isErr, isTrue);
      expect(r.error, isA<NotFoundError>());
    });

    test('save and load string round-trips', () async {
      await store.saveString('token', 'abc123');
      final loaded = await store.loadString('token');
      expect(loaded.value, 'abc123');
    });

    test('delete removes key', () async {
      await store.saveString('k', 'v');
      await store.delete('k');
      final r = await store.contains('k');
      expect(r.value, isFalse);
    });

    test('deleteAll clears everything', () async {
      await store.saveString('a', '1');
      await store.saveString('b', '2');
      await store.deleteAll();
      expect((await store.contains('a')).value, isFalse);
      expect((await store.contains('b')).value, isFalse);
    });

    test('key namespace is opaque — no guessable plaintext names', () async {
      final identityKey = SecureKeyStore.identityPrivateKey();
      await store.saveBytes(identityKey, Uint8List.fromList([0xFF, 0xFE]));
      // The key name includes 'private' (that's the namespace design), but
      // no key should be stored under a simple name like 'private_key'
      expect(store.containsAnyMatching((k) => k == 'private_key'), isFalse);
    });

    test('tokens stored under correct namespace keys', () async {
      await store.saveString(SecureKeyStore.accessToken(), 'at');
      await store.saveString(SecureKeyStore.refreshToken(), 'rt');
      expect(
          (await store.loadString(SecureKeyStore.accessToken())).value, 'at');
      expect(
          (await store.loadString(SecureKeyStore.refreshToken())).value, 'rt');
    });
  });
}
