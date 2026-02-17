import 'dart:convert';
import 'package:http/http.dart' as http;
import '../config.dart';
import '../models/user.dart';
import '../models/message.dart';
import '../models/chat_room.dart';

abstract class IApiService {
  void setToken(String token);
  Future<Map<String, dynamic>> register(String username, String password, String displayName);
  Future<Map<String, dynamic>> login(String username, String password);
  Future<Map<String, dynamic>> getAIStatus();
  Future<List<ChatRoom>> getRooms();
  Future<ChatRoom> createRoom({required String name, required bool isGroup, required List<String> members});
  Future<void> deleteRoom(String roomId);
  Future<void> addMember(String roomId, String userId);
  Future<ChatRoom> ensureAIRoom(String aiUserId);
  Future<Message> saveAIMessage(String roomId, String senderId, String content, {String mediaUrl});
  Future<int> archiveMessages(String roomId, DateTime before);
  Future<List<Message>> getMessages(String roomId, {int limit, int offset});
  Future<List<User>> searchUsers(String query);
  Future<User> updateAvatar(String avatarUrl);
  Future<Map<String, dynamic>> executeCode(String code, String language);
  Future<String> uploadFile(String filePath);
}

class ApiService implements IApiService {
  final http.Client _httpClient;
  String? _token;

  ApiService({http.Client? httpClient}) : _httpClient = httpClient ?? http.Client();

  @override
  void setToken(String token) {
    _token = token;
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        if (_token != null) 'Authorization': 'Bearer $_token',
      };

  // Auth

  @override
  Future<Map<String, dynamic>> register(
      String username, String password, String displayName) async {
    final res = await _httpClient.post(
      Uri.parse('${AppConfig.apiUrl}/register'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'username': username,
        'password': password,
        'display_name': displayName,
      }),
    );
    if (res.statusCode == 201) {
      return jsonDecode(res.body);
    }
    throw ApiException(jsonDecode(res.body)['error'] ?? 'Registration failed');
  }

  @override
  Future<Map<String, dynamic>> login(String username, String password) async {
    final res = await _httpClient.post(
      Uri.parse('${AppConfig.apiUrl}/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'username': username, 'password': password}),
    );
    if (res.statusCode == 200) {
      return jsonDecode(res.body);
    }
    throw ApiException(jsonDecode(res.body)['error'] ?? 'Login failed');
  }

  // AI status

  @override
  Future<Map<String, dynamic>> getAIStatus() async {
    final res = await _httpClient.get(
      Uri.parse('${AppConfig.apiUrl}/ai/status'),
      headers: _headers,
    );
    if (res.statusCode == 200) {
      return jsonDecode(res.body);
    }
    return {'chatgpt_enabled': false, 'model': ''};
  }

  // Rooms

  @override
  Future<List<ChatRoom>> getRooms() async {
    final res = await _httpClient.get(
      Uri.parse('${AppConfig.apiUrl}/rooms'),
      headers: _headers,
    );
    if (res.statusCode == 200) {
      final List<dynamic> data = jsonDecode(res.body);
      return data.map((r) => ChatRoom.fromJson(r)).toList();
    }
    throw ApiException('Failed to load rooms');
  }

  @override
  Future<ChatRoom> createRoom(
      {required String name,
      required bool isGroup,
      required List<String> members}) async {
    final res = await _httpClient.post(
      Uri.parse('${AppConfig.apiUrl}/rooms'),
      headers: _headers,
      body: jsonEncode({
        'name': name,
        'is_group': isGroup,
        'members': members,
      }),
    );
    if (res.statusCode == 201) {
      return ChatRoom.fromJson(jsonDecode(res.body));
    }
    throw ApiException(jsonDecode(res.body)['error'] ?? 'Failed to create room');
  }

  @override
  Future<void> deleteRoom(String roomId) async {
    final res = await _httpClient.delete(
      Uri.parse('${AppConfig.apiUrl}/rooms/$roomId'),
      headers: _headers,
    );
    if (res.statusCode != 200) {
      throw ApiException('Failed to delete room');
    }
  }

  @override
  Future<void> addMember(String roomId, String userId) async {
    final res = await _httpClient.post(
      Uri.parse('${AppConfig.apiUrl}/rooms/$roomId/members'),
      headers: _headers,
      body: jsonEncode({'user_id': userId}),
    );
    if (res.statusCode != 200) {
      throw ApiException('Failed to add member');
    }
  }

  // AI room helpers

  @override
  Future<ChatRoom> ensureAIRoom(String aiUserId) async {
    final res = await _httpClient.post(
      Uri.parse('${AppConfig.apiUrl}/rooms'),
      headers: _headers,
      body: jsonEncode({
        'name': '',
        'is_group': false,
        'members': [aiUserId],
      }),
    );
    if (res.statusCode == 200 || res.statusCode == 201) {
      return ChatRoom.fromJson(jsonDecode(res.body));
    }
    throw ApiException(jsonDecode(res.body)['error'] ?? 'Failed to ensure AI room');
  }

  @override
  Future<Message> saveAIMessage(String roomId, String senderId, String content, {String mediaUrl = ''}) async {
    final res = await _httpClient.post(
      Uri.parse('${AppConfig.apiUrl}/rooms/$roomId/messages'),
      headers: _headers,
      body: jsonEncode({
        'sender_id': senderId,
        'content': content,
        'media_url': mediaUrl,
      }),
    );
    if (res.statusCode == 201) {
      return Message.fromJson(jsonDecode(res.body));
    }
    throw ApiException('Failed to save AI message');
  }

  @override
  Future<int> archiveMessages(String roomId, DateTime before) async {
    final beforeStr = before.toUtc().toIso8601String();
    final res = await _httpClient.delete(
      Uri.parse('${AppConfig.apiUrl}/rooms/$roomId/messages?before=$beforeStr'),
      headers: _headers,
    );
    if (res.statusCode == 200) {
      return jsonDecode(res.body)['deleted'] as int;
    }
    throw ApiException('Failed to archive messages');
  }

  // Messages

  @override
  Future<List<Message>> getMessages(String roomId,
      {int limit = 50, int offset = 0}) async {
    final res = await _httpClient.get(
      Uri.parse(
          '${AppConfig.apiUrl}/rooms/$roomId/messages?limit=$limit&offset=$offset'),
      headers: _headers,
    );
    if (res.statusCode == 200) {
      final List<dynamic> data = jsonDecode(res.body);
      return data.map((m) => Message.fromJson(m)).toList();
    }
    throw ApiException('Failed to load messages');
  }

  // Users

  @override
  Future<List<User>> searchUsers(String query) async {
    final res = await _httpClient.get(
      Uri.parse('${AppConfig.apiUrl}/users?q=$query'),
      headers: _headers,
    );
    if (res.statusCode == 200) {
      final List<dynamic> data = jsonDecode(res.body);
      return data.map((u) => User.fromJson(u)).toList();
    }
    throw ApiException('Failed to search users');
  }

  // Avatar

  @override
  Future<User> updateAvatar(String avatarUrl) async {
    final res = await _httpClient.put(
      Uri.parse('${AppConfig.apiUrl}/users/me/avatar'),
      headers: _headers,
      body: jsonEncode({'avatar_url': avatarUrl}),
    );
    if (res.statusCode == 200) {
      return User.fromJson(jsonDecode(res.body));
    }
    throw ApiException('Failed to update avatar');
  }

  // Code execution

  @override
  Future<Map<String, dynamic>> executeCode(String code, String language) async {
    final res = await _httpClient.post(
      Uri.parse('${AppConfig.apiUrl}/execute'),
      headers: _headers,
      body: jsonEncode({'code': code, 'language': language}),
    );
    if (res.statusCode == 200) {
      return jsonDecode(res.body);
    }
    throw ApiException(jsonDecode(res.body)['error'] ?? 'Execution failed');
  }

  // Media

  @override
  Future<String> uploadFile(String filePath) async {
    final req =
        http.MultipartRequest('POST', Uri.parse('${AppConfig.apiUrl}/upload'));
    req.headers['Authorization'] = 'Bearer $_token';
    req.files.add(await http.MultipartFile.fromPath('file', filePath));
    final res = await req.send();
    if (res.statusCode == 201) {
      final body = await res.stream.bytesToString();
      return jsonDecode(body)['media_url'];
    }
    throw ApiException('Failed to upload file');
  }
}

class ApiException implements Exception {
  final String message;
  ApiException(this.message);

  @override
  String toString() => message;
}
