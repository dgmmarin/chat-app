import 'dart:typed_data';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:diverse_chat/core/errors.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/domain/entities/prekey_bundle.dart';
import 'package:diverse_chat/domain/repositories/message_repository.dart';
import 'package:diverse_chat/domain/use_cases/send_message_use_case.dart';
import 'package:diverse_chat/presentation/conversation/cubit/send_message_cubit.dart';
import 'package:diverse_chat/presentation/conversation/cubit/send_message_state.dart';
import 'package:diverse_chat/services/crypto/fake_crypto_service.dart';
import 'package:diverse_chat/services/storage/in_memory_message_db.dart';

class MockMessageRepository extends Mock implements MessageRepository {}

// Shared test bundle
final _testBundle = PrekeyBundle(
  registrationId: 1,
  identityKey: Uint8List(32),
  ecSignedPrekey:
      EcSignedPrekey(keyId: 1, publicKey: Uint8List(32), signature: Uint8List(64)),
);

void main() {
  late MockMessageRepository msgs;
  late FakeCryptoService sharedCrypto;
  late SendMessageCubit cubit;

  setUp(() {
    msgs = MockMessageRepository();
    sharedCrypto = FakeCryptoService();
    registerFallbackValue(Uint8List(0));
    // cubit uses the SAME sharedCrypto so sessions are shared
    cubit = SendMessageCubit(
      SendMessageUseCase(msgs, sharedCrypto, InMemoryMessageDb()),
    );
  });

  tearDown(() => cubit.close());

  Future<String> sessionId() async =>
      (await sharedCrypto.establishSession('bob', _testBundle)).value;

  group('SendMessageCubit', () {
    blocTest<SendMessageCubit, SendMessageState>(
      'whitespace-only text emits nothing',
      build: () => cubit,
      act: (c) async {
        await c.send(
          text: '   ',
          recipientId: 'bob',
          conversationId: 'bob',
          sessionId: await sessionId(),
        );
      },
      expect: () => [],
    );

    blocTest<SendMessageCubit, SendMessageState>(
      'loading → success when repo succeeds',
      build: () => cubit,
      setUp: () {
        when(() => msgs.sendEnvelope(any(), any(), any()))
            .thenAnswer((_) async => const Ok('msg-1'));
      },
      act: (c) async {
        await c.send(
          text: 'hello',
          recipientId: 'bob',
          conversationId: 'bob',
          sessionId: await sessionId(),
        );
      },
      expect: () => [
        const SendMessageLoading(),
        isA<SendMessageSuccess>(),
      ],
    );

    blocTest<SendMessageCubit, SendMessageState>(
      'loading → failure when repo returns error',
      build: () => cubit,
      setUp: () {
        when(() => msgs.sendEnvelope(any(), any(), any()))
            .thenAnswer((_) async => const Err(NetworkError('net')));
      },
      act: (c) async {
        await c.send(
          text: 'hello',
          recipientId: 'bob',
          conversationId: 'bob',
          sessionId: await sessionId(),
        );
      },
      expect: () => [
        const SendMessageLoading(),
        isA<SendMessageFailure>(),
      ],
    );

    test('reset returns to idle', () {
      cubit.reset();
      expect(cubit.state, const SendMessageIdle());
    });
  });
}
