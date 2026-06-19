import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/di.dart';
import '../../../domain/use_cases/send_message_use_case.dart';
import '../../../services/storage/message_db.dart';
import '../../../services/realtime/websocket_service.dart';
import '../cubit/conversation_cubit.dart';
import '../cubit/conversation_state.dart';
import '../cubit/send_message_cubit.dart';
import '../cubit/send_message_state.dart';
import '../widgets/message_bubble.dart';
import '../widgets/message_input.dart';
import '../../safety_number/cubit/safety_number_cubit.dart';
import '../../safety_number/screens/safety_number_screen.dart';
import '../../../services/crypto/crypto_service.dart';

class ConversationScreen extends StatelessWidget {
  final String conversationId;
  final String? displayName;

  const ConversationScreen({
    super.key,
    required this.conversationId,
    this.displayName,
  });

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider(
          create: (_) => ConversationCubit(
            conversationId: conversationId,
            db: getIt<MessageDb>(),
            ws: getIt<WebSocketService>(),
          )..load(),
        ),
        BlocProvider(
          create: (_) => SendMessageCubit(getIt<SendMessageUseCase>()),
        ),
      ],
      child: _ConversationView(
          conversationId: conversationId, displayName: displayName),
    );
  }
}

class _ConversationView extends StatelessWidget {
  final String conversationId;
  final String? displayName;
  const _ConversationView(
      {required this.conversationId, this.displayName});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(displayName ?? conversationId),
        actions: [
          IconButton(
            icon: const Icon(Icons.security),
            tooltip: 'Safety number',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => BlocProvider(
                  create: (_) => SafetyNumberCubit(getIt<CryptoService>()),
                  child: SafetyNumberScreen(
                    localId: 'me',
                    remoteId: conversationId,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: BlocBuilder<ConversationCubit, ConversationState>(
              builder: (context, state) => switch (state) {
                ConversationLoading() =>
                  const Center(child: CircularProgressIndicator()),
                ConversationError(error: final e) =>
                  Center(child: Text(e.message)),
                ConversationLoaded(messages: final msgs) =>
                  ListView.builder(
                    reverse: true,
                    padding: const EdgeInsets.only(top: 8, bottom: 4),
                    itemCount: msgs.length,
                    itemBuilder: (_, i) =>
                        MessageBubble(message: msgs[msgs.length - 1 - i]),
                  ),
              },
            ),
          ),
          BlocConsumer<SendMessageCubit, SendMessageState>(
            listener: (context, state) {
              if (state is SendMessageSuccess) {
                context
                    .read<ConversationCubit>()
                    .appendOptimistic(state.message);
                context.read<SendMessageCubit>().reset();
              }
              if (state is SendMessageFailure) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(state.error.message)),
                );
                context.read<SendMessageCubit>().reset();
              }
            },
            builder: (context, state) => MessageInput(
              enabled: state is! SendMessageLoading,
              onSend: (text) => context.read<SendMessageCubit>().send(
                    text: text,
                    recipientId: conversationId,
                    conversationId: conversationId,
                    sessionId: 'session_$conversationId',
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
