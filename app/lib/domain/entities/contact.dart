import 'package:equatable/equatable.dart';

enum ContactStatus { registered, notRegistered, unknown }

enum IdentifierType { phone, email }

class AppContact extends Equatable {
  final String name;
  final String identifier; // phone or email as typed
  final String identifierHash; // SHA-256 hex
  final IdentifierType identifierType;
  final String? accountId; // set when registered
  final ContactStatus status;

  const AppContact({
    required this.name,
    required this.identifier,
    required this.identifierHash,
    this.identifierType = IdentifierType.phone,
    this.accountId,
    this.status = ContactStatus.unknown,
  });

  AppContact withAccountId(String id) => AppContact(
        name: name,
        identifier: identifier,
        identifierHash: identifierHash,
        identifierType: identifierType,
        accountId: id,
        status: ContactStatus.registered,
      );

  AppContact notFound() => AppContact(
        name: name,
        identifier: identifier,
        identifierHash: identifierHash,
        identifierType: identifierType,
        status: ContactStatus.notRegistered,
      );

  @override
  List<Object?> get props => [identifier, accountId, status];
}
