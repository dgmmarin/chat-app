import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'websocket_service.dart';

class WebSocketServiceImpl implements WebSocketService {
  final String _baseUrl;
  WebSocketChannel? _channel;
  bool _connected = false;
  bool _intentionalDisconnect = false;
  int _reconnectAttempt = 0;
  String? _lastToken;
  final _controller = StreamController<PushFrame>.broadcast();

  WebSocketServiceImpl(this._baseUrl);

  @override
  Stream<PushFrame> get frames => _controller.stream;

  @override
  bool get isConnected => _connected;

  @override
  Future<void> connect(String accessToken) async {
    _intentionalDisconnect = false;
    _lastToken = accessToken;
    _reconnectAttempt = 0;
    await _doConnect(accessToken);
  }

  Future<void> _doConnect(String accessToken) async {
    final wsUrl = _baseUrl
        .replaceFirst('https://', 'wss://')
        .replaceFirst('http://', 'ws://');
    try {
      _channel = WebSocketChannel.connect(Uri.parse('$wsUrl/v1/ws'));
      _channel!.stream.listen(
        _onFrame,
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
        cancelOnError: true,
      );
      _connected = true;
      _reconnectAttempt = 0;
    } catch (_) {
      _connected = false;
      _scheduleReconnect();
    }
  }

  void _onDisconnected() {
    _connected = false;
    if (!_intentionalDisconnect) _scheduleReconnect();
  }

  void _scheduleReconnect() {
    final token = _lastToken;
    if (token == null) return;
    final delaySecs = min(pow(2, _reconnectAttempt).toInt(), 30);
    _reconnectAttempt++;
    Future.delayed(Duration(seconds: delaySecs), () {
      if (!_intentionalDisconnect) _doConnect(token);
    });
  }

  @override
  Future<void> disconnect() async {
    _intentionalDisconnect = true;
    _connected = false;
    await _channel?.sink.close();
    _channel = null;
  }

  void _onFrame(dynamic raw) {
    try {
      final data = json.decode(raw as String) as Map<String, dynamic>;
      _controller.add(PushFrame(
        messageId: data['id'] as String,
        senderId: data['from'] as String?,
        payload: base64.decode(data['payload'] as String),
        type: data['t'] as int? ?? 0,
        at: DateTime.parse(data['at'] as String),
      ));
    } catch (_) {
      // Malformed frame — drop silently
    }
  }
}
