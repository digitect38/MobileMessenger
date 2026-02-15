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
  final Map<LlmProvider, String> _aiServerRoomIds = {};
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

  Future<String?> _ensureAIServerRoom(LlmProvider provider) async {
    if (_aiServerRoomIds.containsKey(provider)) {
      return _aiServerRoomIds[provider];
    }
    try {
      final aiUserId = LlmConfig.aiUserId(provider);
      final room = await apiService.ensureAIRoom(aiUserId);
      _aiServerRoomIds[provider] = room.id;
      return room.id;
    } catch (_) {
      return null;
    }
  }

  Future<void> loadMessages(String roomId) async {
    if (LlmConfig.isAiRoom(roomId)) {
      final provider = LlmConfig.providerFromRoomId(roomId);
      if (provider == null) return;
      final serverRoomId = await _ensureAIServerRoom(provider);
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
    // AI rooms: delete server room and clear local state
    if (LlmConfig.isAiRoom(roomId)) {
      final provider = LlmConfig.providerFromRoomId(roomId);
      if (provider != null) {
        final serverRoomId = _aiServerRoomIds[provider];
        if (serverRoomId != null) {
          try {
            await apiService.deleteRoom(serverRoomId);
          } catch (_) {}
          _aiServerRoomIds.remove(provider);
        }
      }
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
    // AI rooms: persist to server and route to LLM
    if (LlmConfig.isAiRoom(roomId)) {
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

      _handleLlmRequest(roomId, content.isEmpty ? '(sent an image)' : content);
      return;
    }

    wsService.sendChatMessage(roomId, content, mediaUrl: mediaUrl);
  }

  Future<void> _saveUserMessageToServer(String roomId, String content, {String? mediaUrl}) async {
    final provider = LlmConfig.providerFromRoomId(roomId);
    if (provider == null) return;
    final serverRoomId = await _ensureAIServerRoom(provider);
    if (serverRoomId == null) return;
    try {
      // Empty sender_id → server defaults to authenticated user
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

  static const _openAiSystemPrompt = '''You are ChatGPT, a helpful AI assistant. Respond concisely and helpfully.

You can generate images and videos. When the user asks you to create, draw, generate, or make an image or picture, respond ONLY with:
[IMAGE: detailed prompt describing the image]

When the user asks you to create or generate a video or animation, respond ONLY with:
[VIDEO: detailed prompt describing the video]

For image/video requests, refine the user's description into a detailed English prompt. Do NOT add any other text — respond ONLY with the tag. For all other requests, respond normally as a helpful assistant.''';

  static final _imageTagRegex = RegExp(r'^\[IMAGE:\s*(.+)\]$', dotAll: true);
  static final _videoTagRegex = RegExp(r'^\[VIDEO:\s*(.+)\]$', dotAll: true);

  List<Map<String, String>> _buildContextMessages(String roomId, String userMessage) {
    final settings = _settingsProvider!;
    final messages = _messages[roomId] ?? [];
    final contextCount = settings.llmContextCount;
    final provider = LlmConfig.providerFromRoomId(roomId);
    final agentName = provider != null ? LlmConfig.agentName(provider) : 'AI';

    final isOpenAi = provider == LlmProvider.openai;
    final systemContent = isOpenAi
        ? _openAiSystemPrompt
        : 'You are $agentName, a helpful AI assistant. Respond concisely and helpfully.';

    // Messages are stored newest-first, take the last N and reverse for chronological order
    final recentMessages = messages.take(contextCount).toList().reversed;

    final contextList = <Map<String, String>>[
      {'role': 'system', 'content': systemContent},
    ];

    for (final msg in recentMessages) {
      if (msg.senderId == 'ai-assistant' || LlmConfig.isAiRoom(msg.senderId)) {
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
        endpoint: provider == LlmProvider.ollama ? settings.ollamaEndpoint : null,
      )) {
        buffer.write(chunk);
        _updatePlaceholder(roomId, placeholderId, buffer.toString(), agentName);
      }

      // For OpenAI: check if GPT responded with an image/video generation tag
      if (provider == LlmProvider.openai) {
        final response = buffer.toString().trim();
        final imageMatch = _imageTagRegex.firstMatch(response);
        final videoMatch = _videoTagRegex.firstMatch(response);

        if (imageMatch != null) {
          final prompt = imageMatch.group(1)!.trim();
          _updatePlaceholder(roomId, placeholderId, 'Generating image...', agentName);
          await _handleImageGeneration(roomId, placeholderId, prompt, agentName);
          _isAiResponding = false;
          notifyListeners();
          return;
        }

        if (videoMatch != null) {
          final prompt = videoMatch.group(1)!.trim();
          _updatePlaceholder(roomId, placeholderId, 'Starting video generation...', agentName);
          await _handleVideoGeneration(roomId, placeholderId, prompt, agentName);
          _isAiResponding = false;
          notifyListeners();
          return;
        }
      }

      // Save AI response to server
      _saveAIResponseToServer(roomId, provider, buffer.toString());
    } catch (e) {
      _updatePlaceholder(roomId, placeholderId, 'Error: $e', LlmConfig.agentName(provider));
    }

    _isAiResponding = false;
    notifyListeners();
  }

  Future<void> _handleImageGeneration(
    String roomId, String placeholderId, String prompt, String senderName,
  ) async {
    final settings = _settingsProvider;
    if (settings == null) return;

    try {
      final imageUrl = await _llmService.generateImage(
        apiKey: settings.getApiKey(LlmProvider.openai),
        prompt: prompt,
      );

      // Replace placeholder with image message
      final messages = _messages[roomId];
      if (messages == null) return;
      final index = messages.indexWhere((m) => m.id == placeholderId);
      if (index == -1) return;

      messages[index] = Message(
        id: placeholderId,
        roomId: roomId,
        senderId: 'ai-assistant',
        senderName: senderName,
        content: prompt,
        mediaUrl: imageUrl,
        createdAt: messages[index].createdAt,
      );
      notifyListeners();

      // Save image message to server
      final provider = LlmConfig.providerFromRoomId(roomId);
      if (provider != null) {
        _saveAIResponseToServer(roomId, provider, prompt, mediaUrl: imageUrl);
      }
    } catch (e) {
      _updatePlaceholder(roomId, placeholderId, 'Image generation failed: $e', senderName);
    }
  }

  Future<void> _handleVideoGeneration(
    String roomId, String placeholderId, String prompt, String senderName,
  ) async {
    final settings = _settingsProvider;
    if (settings == null) return;

    try {
      final apiKey = settings.getApiKey(LlmProvider.openai);
      final videoId = await _llmService.createVideo(
        apiKey: apiKey,
        prompt: prompt,
      );

      // Poll for completion
      while (true) {
        await Future.delayed(const Duration(seconds: 15));
        final status = await _llmService.getVideoStatus(
          apiKey: apiKey,
          videoId: videoId,
        );

        final state = status['status'] as String? ?? '';
        final progress = status['progress'] as int? ?? 0;

        if (state == 'failed') {
          _updatePlaceholder(roomId, placeholderId, 'Video generation failed.', senderName);
          return;
        }

        if (state == 'completed') {
          _updatePlaceholder(roomId, placeholderId, 'Downloading video...', senderName);
          final localPath = await _llmService.downloadVideo(
            apiKey: apiKey,
            videoId: videoId,
          );

          // Replace placeholder with video message
          final messages = _messages[roomId];
          if (messages == null) return;
          final index = messages.indexWhere((m) => m.id == placeholderId);
          if (index == -1) return;

          messages[index] = Message(
            id: placeholderId,
            roomId: roomId,
            senderId: 'ai-assistant',
            senderName: senderName,
            content: prompt,
            mediaUrl: localPath,
            createdAt: messages[index].createdAt,
          );
          notifyListeners();

          // Save video message to server
          final provider = LlmConfig.providerFromRoomId(roomId);
          if (provider != null) {
            _saveAIResponseToServer(roomId, provider, prompt, mediaUrl: localPath);
          }
          return;
        }

        _updatePlaceholder(
          roomId, placeholderId,
          'Generating video... $progress%',
          senderName,
        );
      }
    } catch (e) {
      _updatePlaceholder(roomId, placeholderId, 'Video generation failed: $e', senderName);
    }
  }

  Future<void> _saveAIResponseToServer(String roomId, LlmProvider provider, String content, {String mediaUrl = ''}) async {
    final serverRoomId = await _ensureAIServerRoom(provider);
    if (serverRoomId == null) return;
    try {
      final aiUserId = LlmConfig.aiUserId(provider);
      await apiService.saveAIMessage(serverRoomId, aiUserId, content, mediaUrl: mediaUrl);
    } catch (_) {}
  }

  Future<int> archiveMessages(String roomId, DateTime before) async {
    if (LlmConfig.isAiRoom(roomId)) {
      final provider = LlmConfig.providerFromRoomId(roomId);
      if (provider == null) return 0;
      final serverRoomId = await _ensureAIServerRoom(provider);
      if (serverRoomId == null) return 0;
      final deleted = await apiService.archiveMessages(serverRoomId, before);
      // Reload messages after archive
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
}
