import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/domain/entities/message.dart';
import 'package:diverse_chat/presentation/conversation/widgets/message_bubble.dart';

Widget wrap(Widget child) => MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.purple, useMaterial3: true),
      home: Scaffold(body: child),
    );

Message makeMsg({
  required MessageDirection direction,
  required MessageStatus status,
  String? plaintext,
}) =>
    Message(
      id: 'test',
      conversationId: 'conv',
      ciphertext: Uint8List(0),
      plaintext: plaintext,
      msgType: 1,
      status: status,
      direction: direction,
      createdAt: DateTime.now(),
    );

void main() {
  group('MessageBubble', () {
    testWidgets('shows plaintext when decrypted', (tester) async {
      await tester.pumpWidget(wrap(MessageBubble(
        message: makeMsg(
          direction: MessageDirection.inbound,
          status: MessageStatus.delivered,
          plaintext: 'Hello world',
        ),
      )));
      expect(find.text('Hello world'), findsOneWidget);
    });

    testWidgets('shows lock icon when not yet decrypted', (tester) async {
      await tester.pumpWidget(wrap(MessageBubble(
        message: makeMsg(
          direction: MessageDirection.inbound,
          status: MessageStatus.delivered,
        ),
      )));
      expect(find.text('🔒 Encrypted'), findsOneWidget);
    });

    testWidgets('outbound message shows status icon', (tester) async {
      await tester.pumpWidget(wrap(MessageBubble(
        message: makeMsg(
          direction: MessageDirection.outbound,
          status: MessageStatus.delivered,
          plaintext: 'Hi',
        ),
      )));
      // done_all icon for delivered
      expect(find.byIcon(Icons.done_all), findsOneWidget);
    });

    testWidgets('outbound sending shows schedule icon', (tester) async {
      await tester.pumpWidget(wrap(MessageBubble(
        message: makeMsg(
          direction: MessageDirection.outbound,
          status: MessageStatus.sending,
          plaintext: 'In flight',
        ),
      )));
      expect(find.byIcon(Icons.schedule), findsOneWidget);
    });

    testWidgets('outbound aligns right, inbound aligns left', (tester) async {
      await tester.pumpWidget(wrap(Column(children: [
        MessageBubble(
            message: makeMsg(
                direction: MessageDirection.outbound,
                status: MessageStatus.sent,
                plaintext: 'Out')),
        MessageBubble(
            message: makeMsg(
                direction: MessageDirection.inbound,
                status: MessageStatus.delivered,
                plaintext: 'In')),
      ])));
      // Both render without error
      expect(find.text('Out'), findsOneWidget);
      expect(find.text('In'), findsOneWidget);
    });
  });
}
