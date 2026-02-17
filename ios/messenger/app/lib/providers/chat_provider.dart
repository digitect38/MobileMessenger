import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/chat_room.dart';
import '../models/message.dart';
import '../models/llm_config.dart';
import '../services/api_service.dart';
import '../services/websocket_service.dart';
import 'room_provider.dart';
import 'ai_chat_provider.dart';
import 'settings_provider.dart';

class ChatProvider extends ChangeNotifier {
  final IApiService apiService;
  final IWebSocketService wsService;
  final RoomProvider roomProvider;
  final AiChatProvider aiChatProvider;

  final Map<String, List<Message>> _messages = {};
  StreamSubscription? _wsSub;

  ChatProvider({
    required this.apiService,
    required this.wsService,
    required this.roomProvider,
    required this.aiChatProvider,
  }) {
    // Forward notifications from sub-providers
    roomProvider.addListener(_onSubProviderChanged);
    aiChatProvider.addListener(_onSubProviderChanged);
  }

  void _onSubProviderChanged() {
    notifyListeners();
  }

  List<ChatRoom> get rooms => roomProvider.rooms;
  bool get isLoading => roomProvider.isLoading;
  bool get isAiResponding => aiChatProvider.isAiResponding;

  List<Message> getMessages(String roomId) => _messages[roomId] ?? [];

  void updateSettings(SettingsProvider settings) {
    roomProvider.updateSettings(settings);
    aiChatProvider.updateSettings(settings);
    notifyListeners();
  }

  Future<void> fetchAIStatus() => roomProvider.fetchAIStatus();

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
      var roomId = msg.roomId;

      // Map server AI room messages to the local AI room ID
      if (roomProvider.serverChatGPTEnabled) {
        final serverRoomId = roomProvider.aiServerRoomIds[LlmProvider.openai];
        if (serverRoomId != null && roomId == serverRoomId) {
          roomId = LlmConfig.agentRoomId(LlmProvider.openai);
          if (msg.senderId == 'ai-openai') {
            aiChatProvider.setAiResponding(false);
          }
        }
      }

      _messages.putIfAbsent(roomId, () => []);
      _messages[roomId]!.insert(0, msg);
      notifyListeners();
    } else if (type == 'typing') {
      if (roomProvider.serverChatGPTEnabled) {
        final senderId = data['user_id'] as String? ?? '';
        if (senderId == 'ai-openai') {
          final serverRoomId = roomProvider.aiServerRoomIds[LlmProvider.openai];
          final msgRoomId = data['room_id'] as String? ?? '';
          if (serverRoomId != null && msgRoomId == serverRoomId) {
            aiChatProvider.setAiResponding(true);
          }
        }
      }
    }
  }

  Future<void> loadRooms() => roomProvider.loadRooms();

  Future<void> loadMessages(String roomId) async {
    if (LlmConfig.isAiRoom(roomId)) {
      final provider = LlmConfig.providerFromRoomId(roomId);
      if (provider == null) return;
      final serverRoomId = await roomProvider.ensureAIServerRoom(provider);
      if (serverRoomId == null) return;
      try {
        final messages = await apiService.getMessages(serverRoomId);
        _messages[roomId] = messages;
        notifyListeners();
      } catch (_) {}
      return;
    }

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
  }) => roomProvider.createRoom(name: name, isGroup: isGroup, members: members);

  Future<bool> deleteRoom(String roomId) async {
    final result = await roomProvider.deleteRoom(roomId);
    if (result) {
      _messages.remove(roomId);
      notifyListeners();
    }
    return result;
  }

  void sendMessage(String roomId, String content, {String? mediaUrl}) {
    if (LlmConfig.isAiRoom(roomId)) {
      final provider = LlmConfig.providerFromRoomId(roomId);

      // Server-handled ChatGPT: send via WebSocket, bot responds via WS
      if (provider == LlmProvider.openai && roomProvider.serverChatGPTEnabled) {
        _sendServerChatGPT(roomId, content, mediaUrl: mediaUrl);
        return;
      }

      final userMsg = Message(
        id: const Uuid().v4(),
        roomId: roomId,
        senderId: 'me',
        senderName: 'You',
        content: content,
        mediaUrl: mediaUrl ?? '',
        createdAt: DateTime.now(),
      );
      _messages.putIfAbsent(roomId, () => []);
      _messages[roomId]!.insert(0, userMsg);
      notifyListeners();

      // Save user message to server in the background
      _saveUserMessageToServer(roomId, content, mediaUrl: mediaUrl);

      aiChatProvider.handleLlmRequest(
        roomId,
        content.isEmpty ? '(sent an image)' : content,
        _messages,
        roomProvider.ensureAIServerRoom,
        _updatePlaceholder,
        () => notifyListeners(),
      );
      return;
    }

    wsService.sendChatMessage(roomId, content, mediaUrl: mediaUrl);
  }

  Future<void> _sendServerChatGPT(String roomId, String content, {String? mediaUrl}) async {
    const provider = LlmProvider.openai;
    final serverRoomId = await roomProvider.ensureAIServerRoom(provider);
    if (serverRoomId == null) return;

    final userMsg = Message(
      id: const Uuid().v4(),
      roomId: roomId,
      senderId: 'me',
      senderName: 'You',
      content: content,
      mediaUrl: mediaUrl ?? '',
      createdAt: DateTime.now(),
    );
    _messages.putIfAbsent(roomId, () => []);
    _messages[roomId]!.insert(0, userMsg);
    aiChatProvider.setAiResponding(true);
    notifyListeners();

    wsService.sendChatMessage(serverRoomId, content, mediaUrl: mediaUrl);
  }

  Future<void> _saveUserMessageToServer(String roomId, String content, {String? mediaUrl}) async {
    final provider = LlmConfig.providerFromRoomId(roomId);
    if (provider == null) return;
    final serverRoomId = await roomProvider.ensureAIServerRoom(provider);
    if (serverRoomId == null) return;
    try {
      await apiService.saveAIMessage(serverRoomId, '', content, mediaUrl: mediaUrl ?? '');
    } catch (_) {}
  }

  void sendTyping(String roomId) {
    if (LlmConfig.isAiRoom(roomId)) return;
    wsService.sendTyping(roomId);
  }

  void sendReadReceipt(String roomId, String messageId) {
    if (LlmConfig.isAiRoom(roomId)) return;
    wsService.sendReadReceipt(roomId, messageId);
  }

  Future<int> archiveMessages(String roomId, DateTime before) async {
    if (LlmConfig.isAiRoom(roomId)) {
      final provider = LlmConfig.providerFromRoomId(roomId);
      if (provider == null) return 0;
      final serverRoomId = await roomProvider.ensureAIServerRoom(provider);
      if (serverRoomId == null) return 0;
      final deleted = await apiService.archiveMessages(serverRoomId, before);
      await loadMessages(roomId);
      return deleted;
    }
    final deleted = await apiService.archiveMessages(roomId, before);
    await loadMessages(roomId);
    return deleted;
  }

  void _updatePlaceholder(String roomId, String messageId, String content, String senderName) {
    final messages = _messages[roomId];
    if (messages == null) return;

    final index = messages.indexWhere((m) => m.id == messageId);
    if (index == -1) return;

    messages[index] = Message(
      id: messageId,
      roomId: roomId,
      senderId: 'ai-assistant',
      senderName: senderName,
      content: content,
      createdAt: messages[index].createdAt,
    );
    notifyListeners();
  }

  @override
  void dispose() {
    roomProvider.removeListener(_onSubProviderChanged);
    aiChatProvider.removeListener(_onSubProviderChanged);
    stopListening();
    super.dispose();
  }
}
