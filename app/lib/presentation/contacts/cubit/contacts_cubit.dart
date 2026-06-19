import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/errors.dart';
import '../../../core/result.dart';
import '../../../domain/entities/contact.dart';
// ignore: unused_import
// IdentifierType is used below via contact.dart re-export
import '../../../domain/repositories/discovery_repository.dart';
import '../../../services/contacts/contacts_service.dart';
import 'contacts_state.dart';

class ContactsCubit extends Cubit<ContactsState> {
  final ContactsService _contacts;
  final DiscoveryRepository _discovery;

  ContactsCubit({
    required ContactsService contacts,
    required DiscoveryRepository discovery,
  })  : _contacts = contacts,
        _discovery = discovery,
        super(const ContactsInitial());

  Future<void> load() async {
    emit(const ContactsLoading());

    final granted = await _contacts.requestPermission();
    if (!granted) {
      emit(const ContactsPermissionDenied());
      return;
    }

    final all = await _contacts.getContacts();
    if (all.isEmpty) {
      emit(const ContactsLoaded(registered: [], unregistered: []));
      return;
    }

    // Batch-lookup all hashes in one round-trip
    final hashes = all.map((c) => c.identifierHash).toList();
    final result = await _discovery.batchLookup(hashes);
    if (result.isErr) {
      emit(ContactsError(result.error));
      return;
    }

    final registered = <AppContact>[];
    final unregistered = <AppContact>[];
    for (final contact in all) {
      final found = result.value[contact.identifierHash];
      if (found != null) {
        registered.add(contact.withAccountId(found.accountId));
      } else {
        unregistered.add(contact.notFound());
      }
    }

    emit(ContactsLoaded(
      registered: registered,
      unregistered: unregistered,
    ));
  }

  /// Search for a single identifier (phone or email) by hash lookup.
  Future<void> search(String identifier) async {
    if (identifier.trim().isEmpty) return;
    final hash = _hashIdentifier(identifier.trim());
    final result = await _discovery.lookupByHash(hash);

    final current = state;
    final registered = current is ContactsLoaded ? current.registered : <AppContact>[];
    final unregistered = current is ContactsLoaded ? current.unregistered : <AppContact>[];

    final type = identifier.contains('@')
        ? IdentifierType.email
        : IdentifierType.phone;

    if (result.isErr) {
      emit(ContactsLoaded(
        registered: registered,
        unregistered: unregistered,
        searchResult: AppContact(
          name: identifier.trim(),
          identifier: identifier.trim(),
          identifierHash: hash,
          identifierType: type,
        ).notFound(),
      ));
      return;
    }

    emit(ContactsLoaded(
      registered: registered,
      unregistered: unregistered,
      searchResult: AppContact(
        name: identifier.trim(),
        identifier: identifier.trim(),
        identifierHash: hash,
        identifierType: type,
      ).withAccountId(result.value.accountId),
    ));
  }

  void clearSearch() {
    final current = state;
    if (current is ContactsLoaded) {
      emit(ContactsLoaded(
        registered: current.registered,
        unregistered: current.unregistered,
      ));
    }
  }

  String _hashIdentifier(String identifier) {
    final bytes = utf8.encode(identifier);
    return sha256.convert(bytes).toString();
  }
}
