import 'dart:typed_data';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/domain/entities/message.dart';
import 'package:diverse_chat/presentation/conversation/cubit/conversation_cubit.dart';
import 'package:diverse_chat/presentation/conversation/cubit/conversation_state.dart';
import 'package:diverse_chat/services/realtime/fake_websocket_service.dart';
import 'package:diverse_chat/services/realtime/websocket_service.dart';
import 'package:diverse_chat/services/storage/in_memory_message_db.dart';

void main() {
  late InMemoryMessageDb db;
  late FakeWebSocketService ws;

  setUp(() {
    db = InMemoryMessageDb();
    ws = FakeWebSocketService();
  });

  tearDown(() => ws.dispose());

  Message makeMessage(String id) => Message(
        id: id,
        conversationId: 'conv1',
        ciphertext: Uint8List(0),
        plaintext: 'hi',
        msgType: 1,
        status: MessageStatus.delivered,
        direction: MessageDirection.inbound,
        createdAt: DateTime.now(),
      );

  ConversationCubit makeCubit() => ConversationCubit(
        conversationId: 'conv1',
        db: db,
        ws: ws,
      );

  group('ConversationCubit', () {
    blocTest<ConversationCubit, ConversationState>(
      'load emits Loaded with messages from DB',
      build: makeCubit,
      setUp: () async {
        await db.saveMessage(makeMessage('m1'));
        await db.saveMessage(makeMessage('m2'));
      },
      act: (c) => c.load(),
      expect: () => [isA<ConversationLoaded>()],
      verify: (c) {
        expect((c.state as ConversationLoaded).messages, hasLength(2));
      },
    );

    blocTest<ConversationCubit, ConversationState>(
      'socket frame appended without duplicates',
      build: makeCubit,
      act: (c) async {
        await c.load();
        final frame = PushFrame(
          messageId: 'new1',
          payload: Uint8List(0),
          type: 1,
          at: DateTime.now(),
        );
        ws.injectFrame(frame);
        ws.injectFrame(frame); // duplicate — must be ignored
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
      expect: () => [
        isA<ConversationLoaded>(), // from load()
        isA<ConversationLoaded>(), // from first frame
        // no third emit — second frame is a duplicate
      ],
      verify: (c) {
        final msgs = (c.state as ConversationLoaded).messages;
        expect(msgs.where((m) => m.id == 'new1'), hasLength(1));
      },
    );

    blocTest<ConversationCubit, ConversationState>(
      'appendOptimistic adds outbound message',
      build: makeCubit,
      act: (c) async {
        await c.load();
        c.appendOptimistic(makeMessage('opt1')
            .copyWith(status: MessageStatus.sending));
      },
      expect: () => [
        isA<ConversationLoaded>(),
        isA<ConversationLoaded>(),
      ],
    );
  });
}
