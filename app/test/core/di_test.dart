import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/core/di.dart';
import 'package:diverse_chat/domain/repositories/auth_repository.dart';
import 'package:diverse_chat/domain/repositories/key_repository.dart';
import 'package:diverse_chat/domain/repositories/message_repository.dart';
import 'package:diverse_chat/services/crypto/crypto_service.dart';
import 'package:diverse_chat/services/storage/message_db.dart';
import 'package:diverse_chat/services/storage/secure_key_store.dart';
import 'package:diverse_chat/services/realtime/websocket_service.dart';

void main() {
  setUp(() {
    if (getIt.isRegistered<CryptoService>()) getIt.reset();
    setupDependencies(env: Environment.test);
  });

  tearDown(() => getIt.reset());

  group('DI container (test mode)', () {
    test('resolves CryptoService', () => expect(getIt<CryptoService>(), isNotNull));
    test('resolves SecureKeyStore',
        () => expect(getIt<SecureKeyStore>(), isNotNull));
    test('resolves MessageDb', () => expect(getIt<MessageDb>(), isNotNull));
    test('resolves WebSocketService',
        () => expect(getIt<WebSocketService>(), isNotNull));
    test('resolves AuthRepository',
        () => expect(getIt<AuthRepository>(), isNotNull));
    test('resolves KeyRepository',
        () => expect(getIt<KeyRepository>(), isNotNull));
    test('resolves MessageRepository',
        () => expect(getIt<MessageRepository>(), isNotNull));
  });
}
