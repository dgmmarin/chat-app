import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../domain/entities/contact.dart';
import 'contacts_service.dart';

class DeviceContactsService implements ContactsService {
  @override
  Future<bool> hasPermission() async =>
      await Permission.contacts.status.isGranted;

  @override
  Future<bool> requestPermission() async {
    final status = await Permission.contacts.request();
    return status.isGranted;
  }

  @override
  Future<List<AppContact>> getContacts() async {
    if (!await hasPermission()) return [];
    final contacts = await FlutterContacts.getContacts(withProperties: true);
    final result = <AppContact>[];
    final seen = <String>{};

    for (final c in contacts) {
      final displayName = c.displayName;

      // Phone numbers
      for (final phone in c.phones) {
        final normalized = _normalizePhone(phone.number);
        if (normalized.isEmpty || seen.contains(normalized)) continue;
        seen.add(normalized);
        result.add(AppContact(
          name: displayName.isNotEmpty ? displayName : normalized,
          identifier: normalized,
          identifierHash: _hash(normalized),
          identifierType: IdentifierType.phone,
        ));
      }

      // Email addresses
      for (final email in c.emails) {
        final addr = email.address.trim().toLowerCase();
        if (addr.isEmpty || seen.contains(addr)) continue;
        seen.add(addr);
        result.add(AppContact(
          name: displayName.isNotEmpty ? displayName : addr,
          identifier: addr,
          identifierHash: _hash(addr),
          identifierType: IdentifierType.email,
        ));
      }
    }
    return result;
  }

  /// Strips whitespace/dashes/parens; keeps leading '+'.
  /// Production should use a proper E.164 library (libphonenumber).
  String _normalizePhone(String raw) =>
      raw.replaceAll(RegExp(r'[\s\-\(\)]'), '');

  String _hash(String identifier) {
    final bytes = utf8.encode(identifier.trim());
    return sha256.convert(bytes).toString();
  }
}
