import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:diverse_chat/core/errors.dart';
import 'package:diverse_chat/core/result.dart';
import 'dart:typed_data';
import 'package:diverse_chat/domain/entities/prekey_bundle.dart';
import 'package:diverse_chat/domain/repositories/key_repository.dart';
import 'package:diverse_chat/presentation/onboarding/cubit/key_setup_cubit.dart';
import 'package:diverse_chat/presentation/onboarding/cubit/key_setup_state.dart';
import 'package:diverse_chat/services/crypto/fake_crypto_service.dart';

class MockKeyRepository extends Mock implements KeyRepository {}

void main() {
  late FakeCryptoService crypto;
  late MockKeyRepository keys;

  setUp(() {
    crypto = FakeCryptoService();
    keys = MockKeyRepository();
    registerFallbackValue(KeyUpload(
      identityKey: Uint8List(0),
      ecSignedPrekey:
          EcSignedPrekey(keyId: 0, publicKey: Uint8List(0), signature: Uint8List(0)),
      pqSignedPrekey:
          PqSignedPrekey(keyId: 0, kemPublicKey: Uint8List(0), signature: Uint8List(0)),
    ));
  });

  KeySetupCubit makeCubit() =>
      KeySetupCubit(crypto: crypto, keys: keys, registrationId: 1);

  group('KeySetupCubit', () {
    blocTest<KeySetupCubit, KeySetupState>(
      'generateAndUpload: generating → uploading → complete on success',
      build: makeCubit,
      setUp: () {
        when(() => keys.uploadKeys(any()))
            .thenAnswer((_) async => const Ok(null));
      },
      act: (c) => c.generateAndUpload(),
      expect: () => [
        const KeySetupGenerating(),
        const KeySetupUploading(),
        const KeySetupComplete(),
      ],
    );

    blocTest<KeySetupCubit, KeySetupState>(
      'generateAndUpload: failure on upload error',
      build: makeCubit,
      setUp: () {
        when(() => keys.uploadKeys(any()))
            .thenAnswer((_) async => const Err(NetworkError('timeout')));
      },
      act: (c) => c.generateAndUpload(),
      expect: () => [
        const KeySetupGenerating(),
        const KeySetupUploading(),
        isA<KeySetupFailure>(),
      ],
    );
  });
}
