import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:diverse_chat/core/errors.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/domain/entities/token_pair.dart';
import 'package:diverse_chat/domain/repositories/auth_repository.dart';
import 'package:diverse_chat/domain/use_cases/register_use_case.dart';
import 'package:diverse_chat/domain/use_cases/verify_use_case.dart';
import 'package:diverse_chat/presentation/registration/cubit/registration_cubit.dart';
import 'package:diverse_chat/presentation/registration/cubit/registration_state.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late MockAuthRepository auth;

  setUp(() => auth = MockAuthRepository());

  RegistrationCubit makeCubit() => RegistrationCubit(
        register: RegisterUseCase(auth),
        verify: VerifyUseCase(auth),
      );

  group('RegistrationCubit', () {
    blocTest<RegistrationCubit, RegistrationState>(
      'requestCode: loading → codeSent on success',
      build: makeCubit,
      setUp: () => when(() => auth.register(any(), any()))
          .thenAnswer((_) async => const Ok(null)),
      act: (c) => c.requestCode('+15551234567', 'sms'),
      expect: () => [const RegistrationLoading(), isA<RegistrationCodeSent>()],
    );

    blocTest<RegistrationCubit, RegistrationState>(
      'requestCode: loading → failure on network error',
      build: makeCubit,
      setUp: () => when(() => auth.register(any(), any()))
          .thenAnswer((_) async => const Err(NetworkError('timeout'))),
      act: (c) => c.requestCode('+15551234567', 'sms'),
      expect: () => [const RegistrationLoading(), isA<RegistrationFailure>()],
    );

    blocTest<RegistrationCubit, RegistrationState>(
      'requestCode: validates empty identifier without calling repo',
      build: makeCubit,
      act: (c) => c.requestCode('', 'sms'),
      expect: () =>
          [const RegistrationLoading(), isA<RegistrationFailure>()],
      verify: (_) => verifyNever(() => auth.register(any(), any())),
    );

    blocTest<RegistrationCubit, RegistrationState>(
      'submitCode: loading → success after code sent',
      build: makeCubit,
      setUp: () {
        when(() => auth.register(any(), any()))
            .thenAnswer((_) async => const Ok(null));
        when(() => auth.verify(any(), any(), any()))
            .thenAnswer((_) async => const Ok(TokenPair(
                  accessToken: 'at',
                  refreshToken: 'rt',
                  expiresIn: 900,
                )));
      },
      act: (c) async {
        await c.requestCode('+15551234567', 'sms');
        await c.submitCode('123456', 1);
      },
      expect: () => [
        const RegistrationLoading(),
        isA<RegistrationCodeSent>(),
        const RegistrationLoading(),
        const RegistrationSuccess(),
      ],
    );
  });
}
