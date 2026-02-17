import 'package:shared_preferences/shared_preferences.dart';

abstract class IAuthService {
  Future<void> saveSession({
    required String token,
    required String userId,
    required String username,
    required String displayName,
    String avatarUrl,
  });
  Future<void> saveAvatarUrl(String avatarUrl);
  Future<String?> getAvatarUrl();
  Future<String?> getToken();
  Future<String?> getUserId();
  Future<String?> getUsername();
  Future<String?> getDisplayName();
  Future<bool> isLoggedIn();
  Future<void> clearSession();
}

class AuthService implements IAuthService {
  static const _tokenKey = 'auth_token';
  static const _userIdKey = 'user_id';
  static const _usernameKey = 'username';
  static const _displayNameKey = 'display_name';
  static const _avatarUrlKey = 'avatar_url';

  @override
  Future<void> saveSession({
    required String token,
    required String userId,
    required String username,
    required String displayName,
    String avatarUrl = '',
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
    await prefs.setString(_userIdKey, userId);
    await prefs.setString(_usernameKey, username);
    await prefs.setString(_displayNameKey, displayName);
    await prefs.setString(_avatarUrlKey, avatarUrl);
  }

  @override
  Future<void> saveAvatarUrl(String avatarUrl) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_avatarUrlKey, avatarUrl);
  }

  @override
  Future<String?> getAvatarUrl() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_avatarUrlKey);
  }

  @override
  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  @override
  Future<String?> getUserId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_userIdKey);
  }

  @override
  Future<String?> getUsername() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_usernameKey);
  }

  @override
  Future<String?> getDisplayName() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_displayNameKey);
  }

  @override
  Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  @override
  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    await prefs.remove(_userIdKey);
    await prefs.remove(_usernameKey);
    await prefs.remove(_displayNameKey);
  }
}
