import 'dart:async';
import 'websocket_service.dart';

class FakeWebSocketService implements WebSocketService {
  final _controller = StreamController<PushFrame>.broadcast();
  bool _connected = false;

  @override
  Stream<PushFrame> get frames => _controller.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(String accessToken) async => _connected = true;

  @override
  Future<void> disconnect() async => _connected = false;

  /// Test helper: push a frame as if received from the server.
  void injectFrame(PushFrame frame) => _controller.add(frame);

  void dispose() => _controller.close();
}
