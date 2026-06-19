import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../../domain/entities/contact.dart';
import 'contacts_service.dart';

/// Fake contacts service for tests and emulator use.
/// Seeded with both phone and email entries so the UI is non-empty.
class FakeContactsService implements ContactsService {
  final List<AppContact> _seed;

  FakeContactsService({List<AppContact>? seed}) : _seed = seed ?? _defaults();

  @override
  Future<bool> hasPermission() async => true;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<List<AppContact>> getContacts() async => List.unmodifiable(_seed);

  static List<AppContact> _defaults() {
    return [
      AppContact(
        name: 'Alice',
        identifier: '+15550000001',
        identifierHash: _hash('+15550000001'),
        identifierType: IdentifierType.phone,
      ),
      AppContact(
        name: 'Bob',
        identifier: '+15550000002',
        identifierHash: _hash('+15550000002'),
        identifierType: IdentifierType.phone,
      ),
      AppContact(
        name: 'Carol',
        identifier: 'carol@example.com',
        identifierHash: _hash('carol@example.com'),
        identifierType: IdentifierType.email,
      ),
      AppContact(
        name: 'Dave',
        identifier: 'dave@example.com',
        identifierHash: _hash('dave@example.com'),
        identifierType: IdentifierType.email,
      ),
    ];
  }

  static String _hash(String s) {
    final bytes = utf8.encode(s.trim());
    return sha256.convert(bytes).toString();
  }
}
