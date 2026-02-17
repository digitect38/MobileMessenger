import 'dart:async';
import 'package:mocktail/mocktail.dart';
import 'package:messenger_app/services/api_service.dart';
import 'package:messenger_app/services/auth_service.dart';
import 'package:messenger_app/services/websocket_service.dart';
import 'package:messenger_app/services/llm_service.dart';
import 'package:messenger_app/services/web_search_service.dart';
import 'package:flutter/foundation.dart';

class MockApiService extends Mock implements IApiService {}

class MockAuthService extends Mock implements IAuthService {}

class MockLlmService extends Mock implements ILlmService {}

class MockWebSearchService extends Mock implements IWebSearchService {}

class MockWebSocketService extends ChangeNotifier implements IWebSocketService {
  final _messageController = StreamController<Map<String, dynamic>>.broadcast();
  ConnectionStatus _status = ConnectionStatus.disconnected;
  final List<Map<String, dynamic>> sentMessages = [];

  @override
  Stream<Map<String, dynamic>> get messages => _messageController.stream;

  @override
  ConnectionStatus get status => _status;

  @override
  void connect(String token) {
    _status = ConnectionStatus.connected;
    notifyListeners();
  }

  @override
  void send(Map<String, dynamic> message) {
    sentMessages.add(message);
  }

  @override
  void sendChatMessage(String roomId, String content, {String? mediaUrl}) {
    sentMessages.add({
      'type': 'chat_message',
      'room_id': roomId,
      'content': content,
      if (mediaUrl != null) 'media_url': mediaUrl,
    });
  }

  @override
  void sendTyping(String roomId) {
    sentMessages.add({'type': 'typing', 'room_id': roomId});
  }

  @override
  void sendReadReceipt(String roomId, String messageId) {
    sentMessages.add({
      'type': 'read',
      'room_id': roomId,
      'message_id': messageId,
    });
  }

  @override
  void disconnect() {
    _status = ConnectionStatus.disconnected;
    notifyListeners();
  }

  /// Emit a message to listeners (simulates server push)
  void emitMessage(Map<String, dynamic> data) {
    _messageController.add(data);
  }

  @override
  void dispose() {
    _messageController.close();
    super.dispose();
  }
}

