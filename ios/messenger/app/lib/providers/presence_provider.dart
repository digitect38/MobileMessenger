import 'dart:async';
import 'package:flutter/material.dart';
import '../services/websocket_service.dart';

class PresenceProvider extends ChangeNotifier {
  final IWebSocketService wsService;

  final Map<String, bool> _onlineUsers = {};
  final Map<String, Map<String, DateTime>> _typingUsers = {}; // roomId -> {userId: timestamp}
  final Map<String, String> _userNames = {}; // userId -> username
  final Map<String, String> _userActivity = {}; // oderId -> activity (typing, generating image, etc.)
  StreamSubscription? _wsSub;
  Timer? _cleanupTimer;

  PresenceProvider({required this.wsService});

  bool isOnline(String userId) => _onlineUsers[userId] ?? false;

  List<String> getTypingUsers(String roomId) {
    final typing = _typingUsers[roomId];
    if (typing == null) return [];
    final now = DateTime.now();
    return typing.entries
        .where((e) => now.difference(e.value).inSeconds < 5)
        .map((e) => e.key)
        .toList();
  }

  String getUsername(String userId) => _userNames[userId] ?? '';
  String getActivity(String userId) => _userActivity[userId] ?? 'typing';

  void startListening() {
    _wsSub?.cancel();
    _wsSub = wsService.messages.listen(_handleWSMessage);
  }

  void stopListening() {
    _wsSub?.cancel();
    _wsSub = null;
    _cleanupTimer?.cancel();
    _cleanupTimer = null;
  }

  void _handleWSMessage(Map<String, dynamic> data) {
    final type = data['type'] as String?;
    final userId = data['user_id'] as String? ?? '';

    if (type == 'presence') {
      final status = data['content'] as String? ?? '';
      _onlineUsers[userId] = status == 'online';
      notifyListeners();
    } else if (type == 'typing') {
      final roomId = data['room_id'] as String? ?? '';
      final username = data['username'] as String? ?? '';
      final activity = data['content'] as String? ?? 'typing';
      if (username.isNotEmpty) _userNames[userId] = username;
      _userActivity[userId] = activity.isNotEmpty ? activity : 'typing';
      _typingUsers.putIfAbsent(roomId, () => {});
      _typingUsers[roomId]![userId] = DateTime.now();
      _ensureCleanupTimer();
      notifyListeners();
    }
  }

  void _ensureCleanupTimer() {
    _cleanupTimer ??= Timer.periodic(const Duration(seconds: 3), (_) {
      _cleanStaleTyping();
      if (_typingUsers.values.every((m) => m.isEmpty)) {
        _cleanupTimer?.cancel();
        _cleanupTimer = null;
      }
    });
  }

  void _cleanStaleTyping() {
    bool changed = false;
    final now = DateTime.now();
    for (final room in _typingUsers.values) {
      room.removeWhere((_, time) {
        final stale = now.difference(time).inSeconds >= 5;
        if (stale) changed = true;
        return stale;
      });
    }
    if (changed) notifyListeners();
  }

  @override
  void dispose() {
    stopListening();
    super.dispose();
  }
}
