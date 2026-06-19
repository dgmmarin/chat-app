import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:diverse_chat/core/di.dart';
import 'package:diverse_chat/services/crypto/crypto_service.dart';
import 'package:diverse_chat/main.dart';

void main() {
  setUp(() {
    if (!getIt.isRegistered<CryptoService>()) {
      setupDependencies(env: Environment.test);
    }
  });

  tearDown(() => getIt.reset());

  testWidgets('App renders without crashing', (WidgetTester tester) async {
    await tester.pumpWidget(const DiverseChatApp());
    expect(find.byType(MaterialApp), findsOneWidget);
  });
}
