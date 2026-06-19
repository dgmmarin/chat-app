import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/presentation/safety_number/cubit/safety_number_cubit.dart';
import 'package:diverse_chat/presentation/safety_number/cubit/safety_number_state.dart';
import 'package:diverse_chat/services/crypto/fake_crypto_service.dart';

void main() {
  late FakeCryptoService crypto;

  setUp(() => crypto = FakeCryptoService());

  SafetyNumberCubit makeCubit() => SafetyNumberCubit(crypto);

  group('SafetyNumberCubit', () {
    blocTest<SafetyNumberCubit, SafetyNumberState>(
      'compute: loading → loaded with fingerprint',
      build: makeCubit,
      act: (c) => c.compute('alice', 'bob'),
      expect: () => [
        const SafetyNumberLoading(),
        isA<SafetyNumberLoaded>(),
      ],
      verify: (c) {
        final loaded = c.state as SafetyNumberLoaded;
        expect(loaded.fingerprint, isNotEmpty);
        expect(loaded.verified, isFalse);
      },
    );

    blocTest<SafetyNumberCubit, SafetyNumberState>(
      'fingerprint is deterministic for same inputs',
      build: makeCubit,
      act: (c) async {
        await c.compute('alice', 'bob');
        final fp1 = (c.state as SafetyNumberLoaded).fingerprint;
        await c.compute('alice', 'bob');
        final fp2 = (c.state as SafetyNumberLoaded).fingerprint;
        expect(fp1, equals(fp2));
      },
      expect: () => anything,
    );

    blocTest<SafetyNumberCubit, SafetyNumberState>(
      'markVerified sets verified=true',
      build: makeCubit,
      act: (c) async {
        await c.compute('alice', 'bob');
        c.markVerified();
      },
      expect: () => [
        const SafetyNumberLoading(),
        isA<SafetyNumberLoaded>(), // unverified
        isA<SafetyNumberLoaded>(), // verified
      ],
      verify: (c) {
        expect((c.state as SafetyNumberLoaded).verified, isTrue);
      },
    );

    test('markVerified is no-op when not loaded', () {
      final cubit = makeCubit();
      cubit.markVerified(); // should not throw
      expect(cubit.state, const SafetyNumberInitial());
    });
  });
}
