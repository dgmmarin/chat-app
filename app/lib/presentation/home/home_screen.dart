import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/di.dart';
import '../../domain/repositories/discovery_repository.dart';
import '../../domain/repositories/key_repository.dart';
import '../../domain/use_cases/replenish_prekeys_use_case.dart';
import '../../domain/use_cases/sync_messages_use_case.dart';
import '../../services/contacts/contacts_service.dart';
import '../../services/realtime/websocket_service.dart';
import '../../services/storage/message_db.dart';
import '../contacts/cubit/contacts_cubit.dart';
import '../contacts/screens/contacts_screen.dart';
import '../conversation/cubit/conversation_list_cubit.dart';
import '../conversation/screens/conversation_list_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tab,
        children: [
          // ── Chats tab ──────────────────────────────────────────────────────
          BlocProvider(
            create: (_) => ConversationListCubit(
              db: getIt<MessageDb>(),
              ws: getIt<WebSocketService>(),
              keys: getIt<KeyRepository>(),
              replenish: getIt<ReplenishPrekeysUseCase>(),
              sync: getIt<SyncMessagesUseCase>(),
            )..load(),
            child: const ConversationListScreen(),
          ),

          // ── Contacts tab ───────────────────────────────────────────────────
          BlocProvider(
            create: (_) => ContactsCubit(
              contacts: getIt<ContactsService>(),
              discovery: getIt<DiscoveryRepository>(),
            )..load(),
            child: const ContactsScreen(),
          ),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Chats',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Contacts',
          ),
        ],
      ),
    );
  }
}
