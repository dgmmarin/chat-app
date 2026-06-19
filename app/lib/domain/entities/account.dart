import 'package:equatable/equatable.dart';

class Account extends Equatable {
  final String id;
  final int registrationId;
  final DateTime createdAt;

  const Account({
    required this.id,
    required this.registrationId,
    required this.createdAt,
  });

  @override
  List<Object?> get props => [id, registrationId, createdAt];
}
