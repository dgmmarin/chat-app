import 'package:equatable/equatable.dart';

class ConversationSummary extends Equatable {
  final String id;
  final String displayName;
  final String? lastText;
  final DateTime? lastAt;
  final int unreadCount;
  final bool hasKeyChange;

  const ConversationSummary({
    required this.id,
    required this.displayName,
    this.lastText,
    this.lastAt,
    this.unreadCount = 0,
    this.hasKeyChange = false,
  });

  @override
  List<Object?> get props => [id, displayName, lastText, lastAt, unreadCount, hasKeyChange];
}
