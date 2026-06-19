import 'dart:typed_data';
import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/domain/entities/message.dart';
import 'package:diverse_chat/presentation/conversation/cubit/conversation_list_cubit.dart';
import 'package:diverse_chat/presentation/conversation/cubit/conversation_list_state.dart';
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

  Message makeMsg(String convId) => Message(
        id: 'msg_$convId',
        conversationId: convId,
        senderId: convId,
        ciphertext: Uint8List(0),
        plaintext: 'hello from $convId',
        msgType: 1,
        status: MessageStatus.delivered,
        direction: MessageDirection.inbound,
        createdAt: DateTime.now(),
      );

  ConversationListCubit makeCubit() =>
      ConversationListCubit(db: db, ws: ws);

  group('ConversationListCubit', () {
    blocTest<ConversationListCubit, ConversationListState>(
      'load emits Loaded with empty list when no messages',
      build: makeCubit,
      act: (c) => c.load(),
      expect: () => [
        const ConversationListLoading(),
        const ConversationListLoaded([]),
      ],
    );

    blocTest<ConversationListCubit, ConversationListState>(
      'load emits Loaded with conversations derived from messages',
      build: makeCubit,
      setUp: () async {
        await db.saveMessage(makeMsg('alice'));
        await db.saveMessage(makeMsg('bob'));
      },
      act: (c) => c.load(),
      expect: () => [
        const ConversationListLoading(),
        isA<ConversationListLoaded>(),
      ],
      verify: (c) {
        final loaded = c.state as ConversationListLoaded;
        expect(loaded.conversations, hasLength(2));
      },
    );

    blocTest<ConversationListCubit, ConversationListState>(
      'incoming socket frame triggers reload',
      build: makeCubit,
      act: (c) async {
        await c.load();
        await db.saveMessage(makeMsg('carol'));
        ws.injectFrame(PushFrame(
          messageId: 'new',
          payload: Uint8List(0),
          type: 1,
          at: DateTime.now(),
        ));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
      expect: () => [
        const ConversationListLoading(),    // initial load
        const ConversationListLoaded([]),   // loaded (empty)
        const ConversationListLoading(),    // reload triggered by frame
        isA<ConversationListLoaded>(),      // loaded with carol
      ],
    );
  });
}
