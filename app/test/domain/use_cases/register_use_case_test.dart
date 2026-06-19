import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:diverse_chat/core/errors.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/domain/repositories/auth_repository.dart';
import 'package:diverse_chat/domain/use_cases/register_use_case.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  late MockAuthRepository auth;
  late RegisterUseCase useCase;

  setUp(() {
    auth = MockAuthRepository();
    useCase = RegisterUseCase(auth);
  });

  group('RegisterUseCase', () {
    test('empty identifier returns ValidationError without calling repo',
        () async {
      final r = await useCase('', 'sms');
      expect(r.isErr, isTrue);
      expect(r.error, isA<ValidationError>());
      verifyNever(() => auth.register(any(), any()));
    });

    test('invalid transport returns ValidationError', () async {
      final r = await useCase('+1555', 'fax');
      expect(r.error, isA<ValidationError>());
      verifyNever(() => auth.register(any(), any()));
    });

    test('valid call delegates to repository', () async {
      when(() => auth.register(any(), any()))
          .thenAnswer((_) async => const Ok(null));
      final r = await useCase('+15551234567', 'sms');
      expect(r.isOk, isTrue);
      verify(() => auth.register('+15551234567', 'sms')).called(1);
    });

    test('whitespace is trimmed before forwarding', () async {
      when(() => auth.register(any(), any()))
          .thenAnswer((_) async => const Ok(null));
      await useCase('  +15551234567  ', 'email');
      verify(() => auth.register('+15551234567', 'email')).called(1);
    });
  });
}
