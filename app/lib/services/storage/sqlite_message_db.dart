import 'dart:typed_data';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;
import '../../core/errors.dart';
import '../../core/result.dart';
import '../../domain/entities/conversation.dart';
import '../../domain/entities/message.dart';
import 'message_db.dart';

/// Production MessageDb backed by SQLite via sqflite.
/// For full at-rest encryption add sqflite_sqlcipher and replace [openDatabase]
/// with the cipher variant, keyed from [SecureKeyStore.dbKey()].
class SqliteMessageDb implements MessageDb {
  static const _dbName = 'messages.db';
  static const _version = 1;

  Database? _db;

  Future<Database> get _database async {
    if (_db != null) return _db!;
    final path = p.join(await getDatabasesPath(), _dbName);
    _db = await openDatabase(
      path,
      version: _version,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE messages (
            id           TEXT PRIMARY KEY,
            conversation TEXT NOT NULL,
            sender_id    TEXT,
            ciphertext   BLOB NOT NULL,
            plaintext    TEXT,
            msg_type     INTEGER NOT NULL DEFAULT 0,
            status       TEXT NOT NULL,
            direction    TEXT NOT NULL,
            created_at   TEXT NOT NULL,
            expires_at   TEXT
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_msg_conv ON messages (conversation, created_at)',
        );
      },
    );
    return _db!;
  }

  @override
  Future<Result<void>> saveMessage(Message message) async {
    try {
      final db = await _database;
      await db.insert(
        'messages',
        _toRow(message),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      return const Ok(null);
    } catch (e) {
      return Err(StorageError('saveMessage failed: $e'));
    }
  }

  @override
  Future<Result<List<Message>>> getMessages(String conversationId,
      {int limit = 50}) async {
    try {
      final db = await _database;
      final rows = await db.query(
        'messages',
        where: 'conversation = ?',
        whereArgs: [conversationId],
        orderBy: 'created_at ASC',
        limit: limit,
      );
      return Ok(rows.map(_fromRow).toList());
    } catch (e) {
      return Err(StorageError('getMessages failed: $e'));
    }
  }

  @override
  Future<Result<List<ConversationSummary>>> getRecentConversations(
      {int limit = 20}) async {
    try {
      final db = await _database;
      // Latest message per conversation, sorted newest first
      final rows = await db.rawQuery('''
        SELECT conversation, sender_id, plaintext, created_at,
               COUNT(*) FILTER (WHERE direction = 'inbound' AND status != 'delivered') AS unread
        FROM messages
        GROUP BY conversation
        ORDER BY MAX(created_at) DESC
        LIMIT ?
      ''', [limit]);
      return Ok(rows.map((r) {
        final convId = r['conversation'] as String;
        return ConversationSummary(
          id: convId,
          displayName: r['sender_id'] as String? ?? convId,
          lastText: r['plaintext'] as String?,
          lastAt: r['created_at'] != null
              ? DateTime.tryParse(r['created_at'] as String)
              : null,
          unreadCount: (r['unread'] as int?) ?? 0,
        );
      }).toList());
    } catch (e) {
      return Err(StorageError('getRecentConversations failed: $e'));
    }
  }

  @override
  Future<Result<void>> deleteExpired() async {
    try {
      final db = await _database;
      await db.delete(
        'messages',
        where: "expires_at IS NOT NULL AND expires_at < ?",
        whereArgs: [DateTime.now().toIso8601String()],
      );
      return const Ok(null);
    } catch (e) {
      return Err(StorageError('deleteExpired failed: $e'));
    }
  }

  @override
  Future<Result<void>> deleteAll() async {
    try {
      final db = await _database;
      await db.delete('messages');
      return const Ok(null);
    } catch (e) {
      return Err(StorageError('deleteAll failed: $e'));
    }
  }

  Future<void> close() async => _db?.close();

  // ─── Row mapping ────────────────────────────────────────────────────────────

  Map<String, dynamic> _toRow(Message m) => {
        'id': m.id,
        'conversation': m.conversationId,
        'sender_id': m.senderId,
        'ciphertext': m.ciphertext,
        'plaintext': m.plaintext,
        'msg_type': m.msgType,
        'status': m.status.name,
        'direction': m.direction.name,
        'created_at': m.createdAt.toIso8601String(),
        'expires_at': m.expiresAt?.toIso8601String(),
      };

  Message _fromRow(Map<String, dynamic> r) => Message(
        id: r['id'] as String,
        conversationId: r['conversation'] as String,
        senderId: r['sender_id'] as String?,
        ciphertext: r['ciphertext'] as Uint8List,
        plaintext: r['plaintext'] as String?,
        msgType: r['msg_type'] as int,
        status: MessageStatus.values.byName(r['status'] as String),
        direction: MessageDirection.values.byName(r['direction'] as String),
        createdAt: DateTime.parse(r['created_at'] as String),
        expiresAt: r['expires_at'] != null
            ? DateTime.tryParse(r['expires_at'] as String)
            : null,
      );
}
