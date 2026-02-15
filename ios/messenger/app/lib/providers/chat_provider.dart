import 'dart:async';
import 'package:flutter/material.dart';
import '../models/chat_room.dart';
import '../models/message.dart';
import '../services/api_service.dart';
import '../services/websocket_service.dart';

class ChatProvider extends ChangeNotifier {
  final ApiService apiService;
  final WebSocketService wsService;

  List<ChatRoom> _rooms = [];
  final Map<String, List<Message>> _messages = {};
  bool _isLoading = false;
  StreamSubscription? _wsSub;

  ChatProvider({required this.apiService, required this.wsService});

  List<ChatRoom> get rooms => _rooms;
  bool get isLoading => _isLoading;

  List<Message> getMessages(String roomId) => _messages[roomId] ?? [];

  void startListening() {
    _wsSub?.cancel();
    _wsSub = wsService.messages.listen(_handleWSMessage);
  }

  void stopListening() {
    _wsSub?.cancel();
    _wsSub = null;
  }

  void _handleWSMessage(Map<String, dynamic> data) {
    final type = data['type'] as String?;
    if (type == 'chat_message') {
      final msg = Message.fromJson(data);
      final roomId = msg.roomId;
      _messages.putIfAbsent(roomId, () => []);
      // Insert at beginning (newest first)
      _messages[roomId]!.insert(0, msg);
      notifyListeners();
    }
  }

  Future<void> loadRooms() async {
    _isLoading = true;
    notifyListeners();

    try {
      _rooms = await apiService.getRooms();
    } catch (_) {}

    _isLoading = false;
    notifyListeners();
  }

  Future<void> loadMessages(String roomId) async {
    try {
      final messages = await apiService.getMessages(roomId);
      _messages[roomId] = messages;
      notifyListeners();
    } catch (_) {}
  }

  Future<ChatRoom?> createRoom({
    required String name,
    required bool isGroup,
    required List<String> members,
  }) async {
    try {
      final room = await apiService.createRoom(
        name: name,
        isGroup: isGroup,
        members: members,
      );
      _rooms.insert(0, room);
      notifyListeners();
      return room;
    } catch (_) {
      return null;
    }
  }

  Future<bool> deleteRoom(String roomId) async {
    try {
      await apiService.deleteRoom(roomId);
      _rooms.removeWhere((r) => r.id == roomId);
      _messages.remove(roomId);
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void sendMessage(String roomId, String content, {String? mediaUrl}) {
    wsService.sendChatMessage(roomId, content, mediaUrl: mediaUrl);
  }

  void sendTyping(String roomId) {
    wsService.sendTyping(roomId);
  }

  void sendReadReceipt(String roomId, String messageId) {
    wsService.sendReadReceipt(roomId, messageId);
  }
}
