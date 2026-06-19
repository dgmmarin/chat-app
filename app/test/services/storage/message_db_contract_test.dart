/// Contract tests for MessageDb — run against InMemoryMessageDb.
/// These same tests can be run against SqliteMessageDb in integration mode.
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/core/result.dart';
import 'package:diverse_chat/domain/entities/message.dart';
import 'package:diverse_chat/services/storage/in_memory_message_db.dart';
import 'package:diverse_chat/services/storage/message_db.dart';

void main() {
  late InMemoryMessageDb db;

  setUp(() => db = InMemoryMessageDb());

  Message msg(String id, String conv,
      {MessageDirection dir = MessageDirection.inbound,
      String? plaintext,
      DateTime? at,
      DateTime? expiresAt}) =>
      Message(
        id: id,
        conversationId: conv,
        senderId: 'alice',
        ciphertext: Uint8List(4),
        plaintext: plaintext,
        msgType: 1,
        status: MessageStatus.delivered,
        direction: dir,
        createdAt: at ?? DateTime.now(),
        expiresAt: expiresAt,
      );

  group('MessageDb contract', () {
    test('saveMessage then getMessages round-trips', () async {
      await db.saveMessage(msg('m1', 'conv1', plaintext: 'hello'));
      final r = await db.getMessages('conv1');
      expect(r.isOk, isTrue);
      expect(r.value, hasLength(1));
      expect(r.value.first.plaintext, 'hello');
    });

    test('getMessages returns empty list for unknown conversation', () async {
      final r = await db.getMessages('nonexistent');
      expect(r.value, isEmpty);
    });

    test('saveMessage replaces existing message with same id', () async {
      final original = msg('m1', 'conv1', plaintext: 'original');
      final updated = msg('m1', 'conv1', plaintext: 'updated');
      await db.saveMessage(original);
      await db.saveMessage(updated);
      final r = await db.getMessages('conv1');
      expect(r.value, hasLength(1));
      expect(r.value.first.plaintext, 'updated');
    });

    test('getMessages respects limit', () async {
      for (var i = 0; i < 10; i++) {
        await db.saveMessage(msg('m$i', 'conv1',
            at: DateTime.now().add(Duration(seconds: i))));
      }
      final r = await db.getMessages('conv1', limit: 3);
      expect(r.value, hasLength(3));
    });

    test('getMessages returns messages sorted oldest-first', () async {
      final now = DateTime.now();
      await db.saveMessage(msg('m2', 'conv1', at: now.add(const Duration(seconds: 2))));
      await db.saveMessage(msg('m1', 'conv1', at: now.add(const Duration(seconds: 1))));
      final r = await db.getMessages('conv1');
      expect(r.value.map((m) => m.id).toList(), ['m1', 'm2']);
    });

    test('getRecentConversations returns one entry per conversation', () async {
      await db.saveMessage(msg('a1', 'alice'));
      await db.saveMessage(msg('a2', 'alice'));
      await db.saveMessage(msg('b1', 'bob'));
      final r = await db.getRecentConversations();
      expect(r.value, hasLength(2));
    });

    test('getRecentConversations is sorted newest-first', () async {
      final now = DateTime.now();
      await db.saveMessage(msg('a1', 'alice', at: now.subtract(const Duration(seconds: 10))));
      await db.saveMessage(msg('b1', 'bob', at: now));
      final r = await db.getRecentConversations();
      expect(r.value.first.id, 'bob');
    });

    test('deleteExpired removes messages past their TTL', () async {
      final past = DateTime.now().subtract(const Duration(minutes: 1));
      final future = DateTime.now().add(const Duration(minutes: 10));
      await db.saveMessage(msg('gone', 'conv1', expiresAt: past));
      await db.saveMessage(msg('keep', 'conv1', expiresAt: future));
      await db.deleteExpired();
      final r = await db.getMessages('conv1');
      expect(r.value.map((m) => m.id).toList(), ['keep']);
    });

    test('deleteAll clears all conversations', () async {
      await db.saveMessage(msg('m1', 'conv1'));
      await db.saveMessage(msg('m2', 'conv2'));
      await db.deleteAll();
      expect((await db.getMessages('conv1')).value, isEmpty);
      expect((await db.getMessages('conv2')).value, isEmpty);
    });
  });
}
