import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../config.dart';

typedef WSMessageHandler = void Function(Map<String, dynamic> message);

enum ConnectionStatus { disconnected, connecting, connected }

abstract class IWebSocketService extends ChangeNotifier {
  Stream<Map<String, dynamic>> get messages;
  ConnectionStatus get status;
  void connect(String token);
  void send(Map<String, dynamic> message);
  void sendChatMessage(String roomId, String content, {String? mediaUrl});
  void sendTyping(String roomId);
  void sendReadReceipt(String roomId, String messageId);
  void disconnect();
}

class WebSocketService extends IWebSocketService {
  WebSocketChannel? _channel;
  final _messageController = StreamController<Map<String, dynamic>>.broadcast();
  Timer? _reconnectTimer;
  String? _token;
  bool _disposed = false;
  ConnectionStatus _status = ConnectionStatus.disconnected;

  @override
  Stream<Map<String, dynamic>> get messages => _messageController.stream;
  @override
  ConnectionStatus get status => _status;

  void _setStatus(ConnectionStatus s) {
    if (_status != s) {
      _status = s;
      notifyListeners();
    }
  }

  @override
  void connect(String token) {
    _token = token;
    _doConnect();
  }

  void _doConnect() {
    if (_disposed) return;
    _setStatus(ConnectionStatus.connecting);

    try {
      final uri = Uri.parse('${AppConfig.wsUrl}?token=$_token');
      _channel = WebSocketChannel.connect(uri);

      // Handle async connection errors via .ready (prevents unhandled SocketException)
      _channel!.ready.then((_) {
        _setStatus(ConnectionStatus.connected);
      }).catchError((_) {
        _setStatus(ConnectionStatus.disconnected);
        _scheduleReconnect();
      });

      _channel!.stream.listen(
        (data) {
          _setStatus(ConnectionStatus.connected);
          try {
            final msg = jsonDecode(data as String) as Map<String, dynamic>;
            _messageController.add(msg);
          } catch (_) {}
        },
        onError: (error) {
          _setStatus(ConnectionStatus.disconnected);
          _scheduleReconnect();
        },
        onDone: () {
          _setStatus(ConnectionStatus.disconnected);
          _scheduleReconnect();
        },
      );
    } catch (_) {
      _setStatus(ConnectionStatus.disconnected);
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed || _token == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 3), _doConnect);
  }

  @override
  void send(Map<String, dynamic> message) {
    if (_channel != null) {
      _channel!.sink.add(jsonEncode(message));
    }
  }

  @override
  void sendChatMessage(String roomId, String content, {String? mediaUrl}) {
    send({
      'type': 'chat_message',
      'room_id': roomId,
      'content': content,
      if (mediaUrl != null) 'media_url': mediaUrl,
    });
  }

  @override
  void sendTyping(String roomId) {
    send({
      'type': 'typing',
      'room_id': roomId,
    });
  }

  @override
  void sendReadReceipt(String roomId, String messageId) {
    send({
      'type': 'read_receipt',
      'room_id': roomId,
      'message_id': messageId,
    });
  }

  @override
  void disconnect() {
    _reconnectTimer?.cancel();
    _channel?.sink.close();
    _channel = null;
    _token = null;
  }

  @override
  void dispose() {
    _disposed = true;
    disconnect();
    _messageController.close();
    super.dispose();
  }
}
