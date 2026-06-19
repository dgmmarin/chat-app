import 'dart:typed_data';
import 'package:equatable/equatable.dart';

enum MessageStatus { sending, sent, delivered, failed }
enum MessageDirection { outbound, inbound }

class Message extends Equatable {
  final String id;
  final String conversationId;
  final String? senderId;      // null = sealed sender
  final Uint8List ciphertext;  // always opaque on-wire; plaintext only after decrypt
  final String? plaintext;     // null until decrypted locally
  final int msgType;
  final MessageStatus status;
  final MessageDirection direction;
  final DateTime createdAt;
  final DateTime? expiresAt;   // for disappearing messages

  const Message({
    required this.id,
    required this.conversationId,
    this.senderId,
    required this.ciphertext,
    this.plaintext,
    required this.msgType,
    required this.status,
    required this.direction,
    required this.createdAt,
    this.expiresAt,
  });

  Message copyWith({String? plaintext, MessageStatus? status}) => Message(
        id: id,
        conversationId: conversationId,
        senderId: senderId,
        ciphertext: ciphertext,
        plaintext: plaintext ?? this.plaintext,
        msgType: msgType,
        status: status ?? this.status,
        direction: direction,
        createdAt: createdAt,
        expiresAt: expiresAt,
      );

  @override
  List<Object?> get props => [id, conversationId, senderId, plaintext, status, direction, createdAt];
}
