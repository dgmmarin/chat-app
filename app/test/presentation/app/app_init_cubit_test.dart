import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'dart:typed_data';
import 'package:diverse_chat/core/errors.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/domain/entities/prekey_bundle.dart';
import 'package:diverse_chat/domain/repositories/key_repository.dart';
import 'package:diverse_chat/domain/use_cases/replenish_prekeys_use_case.dart';
import 'package:diverse_chat/presentation/app/cubit/app_init_cubit.dart';
import 'package:diverse_chat/presentation/app/cubit/app_init_state.dart';
import 'package:diverse_chat/services/crypto/fake_crypto_service.dart';
import 'package:diverse_chat/services/storage/in_memory_secure_key_store.dart';
import 'package:diverse_chat/services/storage/secure_key_store.dart';

class MockKeyRepository extends Mock implements KeyRepository {}

void main() {
  late InMemorySecureKeyStore keyStore;
  late MockKeyRepository keys;
  late ReplenishPrekeysUseCase replenish;

  setUp(() {
    keyStore = InMemorySecureKeyStore();
    keys = MockKeyRepository();
    replenish = ReplenishPrekeysUseCase(keys, FakeCryptoService());
    when(() => keys.getCount()).thenAnswer((_) async =>
        const Ok(KeyCount(ecOneTimePrekeys: 20, pqOneTimePrekeys: 20, lowPrekeys: false)));
  });

  AppInitCubit makeCubit() =>
      AppInitCubit(keyStore: keyStore, replenish: replenish);

  group('AppInitCubit', () {
    blocTest<AppInitCubit, AppInitState>(
      'unauthenticated when no access token',
      build: makeCubit,
      act: (c) => c.init(),
      expect: () => [const AppInitUnauthenticated()],
    );

    blocTest<AppInitCubit, AppInitState>(
      'unauthenticated when access token is empty string',
      build: makeCubit,
      setUp: () async =>
          keyStore.saveString(SecureKeyStore.accessToken(), ''),
      act: (c) => c.init(),
      expect: () => [const AppInitUnauthenticated()],
    );

    blocTest<AppInitCubit, AppInitState>(
      'authenticated when valid access token exists',
      build: makeCubit,
      setUp: () async =>
          keyStore.saveString(SecureKeyStore.accessToken(), 'eyJ.valid.token'),
      act: (c) => c.init(),
      expect: () => [const AppInitAuthenticated()],
    );

    blocTest<AppInitCubit, AppInitState>(
      'authenticated with token even when prekey count is low',
      build: makeCubit,
      setUp: () async {
        await keyStore.saveString(SecureKeyStore.accessToken(), 'tok');
        // registerFallbackValue must precede any when() using any()
        registerFallbackValue(KeyUpload(
          identityKey: Uint8List(0),
          ecSignedPrekey:
              EcSignedPrekey(keyId: 0, publicKey: Uint8List(0), signature: Uint8List(0)),
          pqSignedPrekey:
              PqSignedPrekey(keyId: 0, kemPublicKey: Uint8List(0), signature: Uint8List(0)),
        ));
        // Low prekeys — replenishment fires in background, cubit still authenticates
        when(() => keys.getCount()).thenAnswer((_) async =>
            const Ok(KeyCount(ecOneTimePrekeys: 5, pqOneTimePrekeys: 5, lowPrekeys: true)));
        when(() => keys.uploadKeys(any()))
            .thenAnswer((_) async => const Ok(null));
      },
      act: (c) async {
        await c.init();
        // Give background replenishment time to settle
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
      expect: () => [const AppInitAuthenticated()],
    );
  });
}
