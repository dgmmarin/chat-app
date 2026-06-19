import 'package:flutter/material.dart';
import '../../../domain/entities/message.dart';

class MessageBubble extends StatelessWidget {
  final Message message;
  const MessageBubble({super.key, required this.message});

  @override
  Widget build(BuildContext context) {
    final isOutbound = message.direction == MessageDirection.outbound;
    final text = message.plaintext ?? '🔒 Encrypted';
    final scheme = Theme.of(context).colorScheme;
    return Align(
      alignment:
          isOutbound ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isOutbound
              ? scheme.primary
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              style: TextStyle(
                color: isOutbound ? scheme.onPrimary : scheme.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            if (isOutbound)
              _StatusIcon(
                status: message.status,
                color: scheme.onPrimary.withAlpha(180),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatusIcon extends StatelessWidget {
  final MessageStatus status;
  final Color color;
  const _StatusIcon({required this.status, required this.color});

  @override
  Widget build(BuildContext context) => Icon(
        switch (status) {
          MessageStatus.sending => Icons.schedule,
          MessageStatus.sent => Icons.check,
          MessageStatus.delivered => Icons.done_all,
          MessageStatus.failed => Icons.error_outline,
        },
        size: 14,
        color: color,
      );
}
