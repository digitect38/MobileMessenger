import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/chat_room.dart';
import '../models/llm_config.dart';
import '../services/api_service.dart';
import 'settings_provider.dart';

class RoomProvider extends ChangeNotifier {
  final IApiService apiService;
  SettingsProvider? _settingsProvider;

  List<ChatRoom> _rooms = [];
  List<ChatRoom>? _cachedRooms;
  final Map<LlmProvider, String> _aiServerRoomIds = {};
  bool _isLoading = false;
  bool _serverChatGPTEnabled = false;

  RoomProvider({required this.apiService});

  List<ChatRoom> get serverRooms => _rooms;
  bool get isLoading => _isLoading;
  bool get serverChatGPTEnabled => _serverChatGPTEnabled;
  Map<LlmProvider, String> get aiServerRoomIds => _aiServerRoomIds;

  List<ChatRoom> get rooms {
    _cachedRooms ??= [..._buildAiRooms(), ..._rooms];
    return _cachedRooms!;
  }

  void _invalidateCache() => _cachedRooms = null;

  void updateSettings(SettingsProvider settings) {
    _settingsProvider = settings;
    _invalidateCache();
    scheduleMicrotask(notifyListeners);
  }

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

  Future<void> fetchAIStatus() async {
    try {
      debugPrint('[AI Status] Fetching /api/ai/status...');
      final status = await apiService.getAIStatus();
      debugPrint('[AI Status] Response: $status');
      _serverChatGPTEnabled = status['chatgpt_enabled'] == true;
      final model = status['model'] as String? ?? '';
      debugPrint('[AI Status] enabled=$_serverChatGPTEnabled model=$model');
      _settingsProvider?.setServerChatGPTStatus(_serverChatGPTEnabled, model);
      if (_serverChatGPTEnabled) {
        await ensureAIServerRoom(LlmProvider.openai);
      }
      _invalidateCache();
      notifyListeners();
    } catch (e) {
      debugPrint('[AI Status] Error: $e');
    }
  }

  Future<void> loadRooms() async {
    _isLoading = true;
    _invalidateCache();
    notifyListeners();

    try {
      _rooms = await apiService.getRooms();
    } catch (_) {}

    await fetchAIStatus();

    _isLoading = false;
    _invalidateCache();
    notifyListeners();
  }

  Future<String?> ensureAIServerRoom(LlmProvider provider) async {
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
      _invalidateCache();
      notifyListeners();
      return room;
    } catch (_) {
      return null;
    }
  }

  Future<bool> deleteRoom(String roomId) async {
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
      _invalidateCache();
      notifyListeners();
      return true;
    }

    try {
      await apiService.deleteRoom(roomId);
      _rooms.removeWhere((r) => r.id == roomId);
      _invalidateCache();
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }
}
