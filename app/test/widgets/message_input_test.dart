import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/presentation/conversation/widgets/message_input.dart';

Widget wrap(Widget child) => MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.purple, useMaterial3: true),
      home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: child)),
    );

void main() {
  group('MessageInput', () {
    testWidgets('send button disabled when empty', (tester) async {
      var sent = false;
      await tester.pumpWidget(wrap(
        MessageInput(onSend: (_) => sent = true),
      ));
      // FAB should be present but send not triggered by empty tap
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump();
      expect(sent, isFalse);
    });

    testWidgets('send button fires with non-empty text', (tester) async {
      String? received;
      await tester.pumpWidget(wrap(
        MessageInput(onSend: (t) => received = t),
      ));
      await tester.enterText(find.byType(TextField), 'Hello!');
      await tester.pump();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump();
      expect(received, 'Hello!');
    });

    testWidgets('text field clears after send', (tester) async {
      await tester.pumpWidget(wrap(
        MessageInput(onSend: (_) {}),
      ));
      await tester.enterText(find.byType(TextField), 'Hi there');
      await tester.pump();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump();
      expect(find.text('Hi there'), findsNothing);
    });

    testWidgets('disabled input ignores send', (tester) async {
      var sent = false;
      await tester.pumpWidget(wrap(
        MessageInput(enabled: false, onSend: (_) => sent = true),
      ));
      await tester.enterText(find.byType(TextField), 'test');
      await tester.pump();
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pump();
      expect(sent, isFalse);
    });

    testWidgets('submitting via keyboard fires onSend', (tester) async {
      String? received;
      await tester.pumpWidget(wrap(
        MessageInput(onSend: (t) => received = t),
      ));
      await tester.enterText(find.byType(TextField), 'Enter key');
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(received, 'Enter key');
    });
  });
}
