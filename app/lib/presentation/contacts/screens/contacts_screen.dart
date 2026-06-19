import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../domain/entities/contact.dart';
// ignore: unused_import — IdentifierType used in _ContactTile
import '../../conversation/screens/conversation_screen.dart';
import '../cubit/contacts_cubit.dart';
import '../cubit/contacts_state.dart';

class ContactsScreen extends StatefulWidget {
  const ContactsScreen({super.key});

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final _searchCtrl = TextEditingController();
  bool _searching = false;

  @override
  void initState() {
    super.initState();
    context.read<ContactsCubit>().load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearch(String value) {
    if (value.trim().isEmpty) {
      context.read<ContactsCubit>().clearSearch();
    } else {
      context.read<ContactsCubit>().search(value.trim());
    }
  }

  void _openConversation(BuildContext context, String accountId, String name) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ConversationScreen(
          conversationId: accountId,
          displayName: name,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Find by phone or email…',
                  border: InputBorder.none,
                ),
                onChanged: _onSearch,
              )
            : const Text('New conversation'),
        actions: [
          IconButton(
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () {
              setState(() => _searching = !_searching);
              if (!_searching) {
                _searchCtrl.clear();
                context.read<ContactsCubit>().clearSearch();
              }
            },
          ),
        ],
      ),
      body: BlocBuilder<ContactsCubit, ContactsState>(
        builder: (context, state) => switch (state) {
          ContactsInitial() || ContactsLoading() =>
            const Center(child: CircularProgressIndicator()),
          ContactsPermissionDenied() => _PermissionDeniedView(
              onRetry: () => context.read<ContactsCubit>().load(),
            ),
          ContactsError(error: final e) =>
            Center(child: Text(e.message)),
          ContactsLoaded(
            registered: final reg,
            unregistered: final unreg,
            searchResult: final sr
          ) =>
            ListView(
              children: [
                // Search result
                if (sr != null) ...[
                  _sectionHeader('Search result'),
                  if (sr.status == ContactStatus.registered)
                    _ContactTile(
                      contact: sr,
                      onTap: () => _openConversation(
                          context, sr.accountId!, sr.name),
                    )
                  else
                    _NotFoundTile(identifier: sr.identifier),
                  const Divider(),
                ],

                // On Diverse Chat
                if (reg.isNotEmpty) ...[
                  _sectionHeader('On Diverse Chat'),
                  ...reg.map((c) => _ContactTile(
                        contact: c,
                        onTap: () =>
                            _openConversation(context, c.accountId!, c.name),
                      )),
                  const Divider(),
                ],

                // Invite
                if (unreg.isNotEmpty) ...[
                  _sectionHeader('Invite to Diverse Chat'),
                  ...unreg.map((c) => _InviteTile(contact: c)),
                ],

                if (reg.isEmpty && unreg.isEmpty && sr == null)
                  const Padding(
                    padding: EdgeInsets.all(32),
                    child: Center(
                      child: Column(
                        children: [
                          Icon(Icons.contacts_outlined, size: 64),
                          SizedBox(height: 16),
                          Text('No contacts yet.\nTap 🔍 to find someone by phone or email.',
                              textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
        },
      ),
    );
  }

  Widget _sectionHeader(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.primary,
              letterSpacing: 0.5,
            )),
      );
}

class _ContactTile extends StatelessWidget {
  final AppContact contact;
  final VoidCallback onTap;
  const _ContactTile({required this.contact, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isEmail = contact.identifierType == IdentifierType.email;
    return ListTile(
      leading: CircleAvatar(
        child: Text(
          contact.name.isNotEmpty ? contact.name[0].toUpperCase() : '?',
        ),
      ),
      title: Text(contact.name),
      subtitle: Row(
        children: [
          Icon(
            isEmail ? Icons.email_outlined : Icons.phone_outlined,
            size: 13,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              contact.identifier,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      trailing: const Icon(Icons.chat_bubble_outline),
      onTap: onTap,
    );
  }
}

class _NotFoundTile extends StatelessWidget {
  final String identifier;
  const _NotFoundTile({required this.identifier});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const CircleAvatar(child: Icon(Icons.person_off_outlined)),
      title: Text(identifier),
      subtitle: const Text('Not on Diverse Chat yet'),
    );
  }
}

class _InviteTile extends StatelessWidget {
  final AppContact contact;
  const _InviteTile({required this.contact});

  @override
  Widget build(BuildContext context) {
    final isEmail = contact.identifierType == IdentifierType.email;
    return ListTile(
      leading: CircleAvatar(
        backgroundColor: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Text(
          contact.name.isNotEmpty ? contact.name[0].toUpperCase() : '?',
        ),
      ),
      title: Text(contact.name),
      subtitle: Row(
        children: [
          Icon(
            isEmail ? Icons.email_outlined : Icons.phone_outlined,
            size: 13,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              contact.identifier,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
      trailing: OutlinedButton(
        onPressed: () {}, // TODO: Share.share('Join me on Diverse Chat!')
        child: const Text('Invite'),
      ),
    );
  }
}

class _PermissionDeniedView extends StatelessWidget {
  final VoidCallback onRetry;
  const _PermissionDeniedView({required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.contacts_outlined, size: 64),
            const SizedBox(height: 16),
            const Text('Contacts permission needed to find friends.',
                textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: onRetry,
              child: const Text('Grant permission'),
            ),
            const SizedBox(height: 8),
            const Text('Or use the 🔍 search to find someone manually.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
