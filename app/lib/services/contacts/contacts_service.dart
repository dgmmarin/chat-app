import '../../domain/entities/contact.dart';

abstract class ContactsService {
  /// Returns whether contacts permission has been granted.
  Future<bool> hasPermission();

  /// Requests contacts permission. Returns true if granted.
  Future<bool> requestPermission();

  /// Returns the device's contacts as [AppContact] entries with hashed identifiers.
  /// Returns an empty list if permission is denied.
  Future<List<AppContact>> getContacts();
}
