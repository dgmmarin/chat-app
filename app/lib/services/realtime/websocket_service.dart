import 'dart:typed_data';

/// A single push frame received over WebSocket.
class PushFrame {
  final String messageId;
  final String? senderId;
  final Uint8List payload;
  final int type;
  final DateTime at;

  const PushFrame({
    required this.messageId,
    this.senderId,
    required this.payload,
    required this.type,
    required this.at,
  });
}

abstract class WebSocketService {
  /// Emits decoded push frames received from the server.
  Stream<PushFrame> get frames;
  bool get isConnected;
  Future<void> connect(String accessToken);
  Future<void> disconnect();
}
