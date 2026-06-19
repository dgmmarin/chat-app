import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:diverse_chat/core/errors.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/domain/entities/token_pair.dart';
import 'package:diverse_chat/domain/repositories/auth_repository.dart';
import 'package:diverse_chat/domain/use_cases/verify_use_case.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late MockAuthRepository auth;
  late VerifyUseCase useCase;

  setUp(() {
    auth = MockAuthRepository();
    useCase = VerifyUseCase(auth);
  });

  const validToken = TokenPair(
    accessToken: 'at', refreshToken: 'rt', expiresIn: 900,
  );

  group('VerifyUseCase', () {
    test('code shorter than 6 digits returns ValidationError', () async {
      final r = await useCase('+1555', '12345', 1);
      expect(r.isErr, isTrue);
      expect(r.error, isA<ValidationError>());
      verifyNever(() => auth.verify(any(), any(), any()));
    });

    test('code longer than 6 digits returns ValidationError', () async {
      final r = await useCase('+1555', '1234567', 1);
      expect(r.isErr, isTrue);
      expect(r.error, isA<ValidationError>());
    });

    test('6-digit code delegates to repository', () async {
      when(() => auth.verify(any(), any(), any()))
          .thenAnswer((_) async => const Ok(validToken));
      final r = await useCase('+15551234567', '123456', 1);
      expect(r.isOk, isTrue);
      verify(() => auth.verify('+15551234567', '123456', 1)).called(1);
    });

    test('code is trimmed before length check', () async {
      when(() => auth.verify(any(), any(), any()))
          .thenAnswer((_) async => const Ok(validToken));
      // 6 digits with surrounding spaces should work
      final r = await useCase('+1555', '  123456  ', 1);
      expect(r.isOk, isTrue);
      verify(() => auth.verify('+1555', '123456', 1)).called(1);
    });

    test('repository error is propagated', () async {
      when(() => auth.verify(any(), any(), any()))
          .thenAnswer((_) async => const Err(AuthError('invalid code')));
      final r = await useCase('+1555', '000000', 1);
      expect(r.isErr, isTrue);
      expect(r.error, isA<AuthError>());
    });
  });
}
