import 'dart:async';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import '../models/chat_room.dart';
import '../models/message.dart';
import '../models/llm_config.dart';
import '../services/api_service.dart';
import '../services/websocket_service.dart';
import '../services/llm_service.dart';
import '../providers/settings_provider.dart';

class ChatProvider extends ChangeNotifier {
  final ApiService apiService;
  final WebSocketService wsService;
  SettingsProvider? _settingsProvider;
  final LlmService _llmService = LlmService();

  List<ChatRoom> _rooms = [];
  final Map<String, List<Message>> _messages = {};
  bool _isLoading = false;
  bool _isAiResponding = false;
  StreamSubscription? _wsSub;

  ChatProvider({required this.apiService, required this.wsService});

  List<ChatRoom> get rooms {
    final aiRooms = _buildAiRooms();
    return [...aiRooms, ..._rooms];
  }

  bool get isLoading => _isLoading;
  bool get isAiResponding => _isAiResponding;

  List<Message> getMessages(String roomId) => _messages[roomId] ?? [];

  List<ChatRoom> _buildAiRooms() {
    final settings = _settingsProvider;
    if (settings == null) return [];

    return settings.configuredProviders.map((provider) {
      return ChatRoom(
        id: LlmConfig.agentRoomId(provider),
        name: LlmConfig.agentName(provider),
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2000),
      );
    }).toList();
  }

  void updateSettings(SettingsProvider settings) {
    _settingsProvider = settings;
    notifyListeners();
  }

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
    // AI rooms are local-only — no server fetch needed
    if (LlmConfig.isAiRoom(roomId)) return;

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
    // AI rooms: just clear local messages
    if (LlmConfig.isAiRoom(roomId)) {
      _messages.remove(roomId);
      notifyListeners();
      return true;
    }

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
    // AI rooms: add user message locally and route to LLM
    if (LlmConfig.isAiRoom(roomId)) {
      final userMsg = Message(
        id: const Uuid().v4(),
        roomId: roomId,
        senderId: 'me',
        senderName: 'You',
        content: content,
        createdAt: DateTime.now(),
      );
      _messages.putIfAbsent(roomId, () => []);
      _messages[roomId]!.insert(0, userMsg);
      notifyListeners();
      _handleLlmRequest(roomId, content);
      return;
    }

    wsService.sendChatMessage(roomId, content, mediaUrl: mediaUrl);
  }

  void sendTyping(String roomId) {
    if (LlmConfig.isAiRoom(roomId)) return;
    wsService.sendTyping(roomId);
  }

  void sendReadReceipt(String roomId, String messageId) {
    if (LlmConfig.isAiRoom(roomId)) return;
    wsService.sendReadReceipt(roomId, messageId);
  }

  List<Map<String, String>> _buildContextMessages(String roomId, String userMessage) {
    final settings = _settingsProvider!;
    final messages = _messages[roomId] ?? [];
    final contextCount = settings.llmContextCount;
    final provider = LlmConfig.providerFromRoomId(roomId);
    final agentName = provider != null ? LlmConfig.agentName(provider) : 'AI';

    // Messages are stored newest-first, take the last N and reverse for chronological order
    final recentMessages = messages.take(contextCount).toList().reversed;

    final contextList = <Map<String, String>>[
      {'role': 'system', 'content': 'You are $agentName, a helpful AI assistant. Respond concisely and helpfully.'},
    ];

    for (final msg in recentMessages) {
      if (msg.senderId == 'ai-assistant') {
        contextList.add({'role': 'assistant', 'content': msg.content});
      } else {
        contextList.add({'role': 'user', 'content': msg.content});
      }
    }

    return contextList;
  }

  Future<void> _handleLlmRequest(String roomId, String userMessage) async {
    final settings = _settingsProvider;
    if (settings == null) return;

    final provider = LlmConfig.providerFromRoomId(roomId);
    if (provider == null || !settings.isProviderConfigured(provider)) return;

    _isAiResponding = true;
    notifyListeners();

    // Build context BEFORE inserting the empty placeholder
    final contextMessages = _buildContextMessages(roomId, userMessage);

    // Create placeholder message for streaming response
    final placeholderId = const Uuid().v4();
    final agentName = LlmConfig.agentName(provider);
    final placeholder = Message(
      id: placeholderId,
      roomId: roomId,
      senderId: 'ai-assistant',
      senderName: agentName,
      content: '',
      createdAt: DateTime.now(),
    );

    _messages.putIfAbsent(roomId, () => []);
    _messages[roomId]!.insert(0, placeholder);
    notifyListeners();

    try {
      final buffer = StringBuffer();

      await for (final chunk in _llmService.getCompletionStream(
        provider: provider,
        apiKey: settings.getApiKey(provider),
        model: settings.getModel(provider),
        messages: contextMessages,
      )) {
        buffer.write(chunk);
        _updatePlaceholder(roomId, placeholderId, buffer.toString(), agentName);
      }
    } catch (e) {
      _updatePlaceholder(roomId, placeholderId, 'Error: $e', LlmConfig.agentName(provider));
    }

    _isAiResponding = false;
    notifyListeners();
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
}
