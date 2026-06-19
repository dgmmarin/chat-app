import 'dart:typed_data';
import 'package:equatable/equatable.dart';

class Device extends Equatable {
  final int id;
  final String name;
  final Uint8List identityKey;
  final DateTime createdAt;
  final DateTime? lastSeen;
  const Device({
    required this.id,
    required this.name,
    required this.identityKey,
    required this.createdAt,
    this.lastSeen,
  });
  @override
  List<Object?> get props => [id, name, createdAt];
}
