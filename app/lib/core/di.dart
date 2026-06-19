import 'package:get_it/get_it.dart';
import '../services/crypto/crypto_service.dart';
import '../services/crypto/fake_crypto_service.dart';
import '../services/crypto/hybrid_ffi_crypto_service.dart';
import '../services/crypto/native/diverse_crypto_ffi.dart';
import '../services/storage/secure_key_store.dart';
import '../services/storage/flutter_secure_key_store.dart';
import '../services/storage/in_memory_secure_key_store.dart';
import '../services/storage/message_db.dart';
import '../services/storage/in_memory_message_db.dart';
import '../services/storage/sqlite_message_db.dart';
import '../services/realtime/websocket_service.dart';
import '../services/realtime/fake_websocket_service.dart';
import '../services/realtime/websocket_service_impl.dart';
import '../services/network/api_client.dart';
import '../services/network/dio_api_client.dart';
import '../domain/repositories/auth_repository.dart';
import '../domain/repositories/key_repository.dart';
import '../domain/repositories/message_repository.dart';
import '../domain/repositories/device_repository.dart';
import '../data/repositories/auth_repository_impl.dart';
import '../data/repositories/key_repository_impl.dart';
import '../data/repositories/message_repository_impl.dart';
import '../data/repositories/device_repository_impl.dart';
import '../domain/repositories/discovery_repository.dart';
import '../data/repositories/discovery_repository_impl.dart';
import '../services/contacts/contacts_service.dart';
import '../services/contacts/device_contacts_service.dart';
import '../services/contacts/fake_contacts_service.dart';
import '../domain/use_cases/register_use_case.dart';
import '../domain/use_cases/verify_use_case.dart';
import '../domain/use_cases/send_message_use_case.dart';
import '../domain/use_cases/sync_messages_use_case.dart';
import '../domain/use_cases/replenish_prekeys_use_case.dart';

final getIt = GetIt.instance;

enum Environment { production, test }

void setupDependencies({
  Environment env = Environment.production,
  String apiBaseUrl = 'https://api.example.com',
}) {
  if (getIt.isRegistered<CryptoService>()) return;

  if (env == Environment.test) {
    getIt.registerLazySingleton<CryptoService>(() => FakeCryptoService());
    getIt.registerLazySingleton<SecureKeyStore>(
        () => InMemorySecureKeyStore());
    getIt.registerLazySingleton<MessageDb>(() => InMemoryMessageDb());
    getIt.registerLazySingleton<WebSocketService>(
        () => FakeWebSocketService());
    getIt.registerLazySingleton<ContactsService>(
        () => FakeContactsService());
  } else {
    // Real (spike-grade) hybrid X25519+ML-KEM crypto via Rust FFI. Two devices
    // derive a genuine shared key, so cross-device messages decrypt correctly.
    // NOT yet a full Double Ratchet — see LIBSIGNAL_INTEGRATION_PLAN.md.
    getIt.registerLazySingleton<CryptoService>(() => HybridFfiCryptoService(
          ffi: DiverseCryptoFfi.open(),
          store: getIt<SecureKeyStore>(),
          keys: () => getIt<KeyRepository>(),
        ));
    getIt.registerLazySingleton<SecureKeyStore>(
        () => FlutterSecureKeyStore());
    getIt.registerLazySingleton<WebSocketService>(
        () => WebSocketServiceImpl(apiBaseUrl));
    getIt.registerLazySingleton<MessageDb>(() => SqliteMessageDb());
    getIt.registerLazySingleton<ContactsService>(
        () => DeviceContactsService());
  }

  getIt.registerLazySingleton<ApiClient>(
    () => DioApiClient(
        baseUrl: apiBaseUrl, keyStore: getIt<SecureKeyStore>()),
  );

  getIt.registerLazySingleton<AuthRepository>(
    () => AuthRepositoryImpl(getIt<ApiClient>(), getIt<SecureKeyStore>()),
  );
  getIt.registerLazySingleton<KeyRepository>(
    () => KeyRepositoryImpl(getIt<ApiClient>()),
  );
  getIt.registerLazySingleton<MessageRepository>(
    () => MessageRepositoryImpl(getIt<ApiClient>()),
  );
  getIt.registerLazySingleton<DeviceRepository>(
    () => DeviceRepositoryImpl(getIt<ApiClient>()),
  );
  getIt.registerLazySingleton<DiscoveryRepository>(
    () => DiscoveryRepositoryImpl(getIt<ApiClient>()),
  );

  getIt.registerFactory(() => RegisterUseCase(getIt<AuthRepository>()));
  getIt.registerFactory(() => VerifyUseCase(getIt<AuthRepository>()));
  getIt.registerFactory(() => SendMessageUseCase(
        getIt<MessageRepository>(),
        getIt<CryptoService>(),
        getIt<MessageDb>(),
      ));
  getIt.registerFactory(
    () => ReplenishPrekeysUseCase(
        getIt<KeyRepository>(), getIt<CryptoService>()),
  );
  getIt.registerFactory(
    () => SyncMessagesUseCase(
        getIt<MessageRepository>(), getIt<CryptoService>(), getIt<MessageDb>()),
  );
}
