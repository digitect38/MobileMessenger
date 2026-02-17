import 'package:flutter/material.dart';
import '../models/user.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';

class AuthProvider extends ChangeNotifier {
  final IApiService apiService;
  final IAuthService authService;

  User? _currentUser;
  String? _token;
  bool _isLoading = false;
  String? _error;

  AuthProvider({required this.apiService, required this.authService});

  User? get currentUser => _currentUser;
  String? get token => _token;
  bool get isLoading => _isLoading;
  bool get isLoggedIn => _token != null;
  String? get error => _error;

  Future<void> tryAutoLogin() async {
    final token = await authService.getToken();
    if (token == null) return;

    _token = token;
    apiService.setToken(token);

    final userId = await authService.getUserId();
    final username = await authService.getUsername();
    final displayName = await authService.getDisplayName();
    final avatarUrl = await authService.getAvatarUrl();

    if (userId != null && username != null) {
      _currentUser = User(
        id: userId,
        username: username,
        displayName: displayName ?? username,
        avatarUrl: avatarUrl ?? '',
        createdAt: DateTime.now(),
      );
    }

    notifyListeners();
  }

  Future<bool> register(
      String username, String password, String displayName) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final data = await apiService.register(username, password, displayName);
      await _handleAuthResponse(data);
      return true;
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<bool> login(String username, String password) async {
    _isLoading = true;
    _error = null;
    notifyListeners();

    try {
      final data = await apiService.login(username, password);
      await _handleAuthResponse(data);
      return true;
    } catch (e) {
      _error = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> _handleAuthResponse(Map<String, dynamic> data) async {
    _token = data['token'];
    _currentUser = User.fromJson(data['user']);
    apiService.setToken(_token!);

    await authService.saveSession(
      token: _token!,
      userId: _currentUser!.id,
      username: _currentUser!.username,
      displayName: _currentUser!.displayName,
      avatarUrl: _currentUser!.avatarUrl,
    );

    _isLoading = false;
    notifyListeners();
  }

  Future<bool> updateAvatar(String mediaUrl) async {
    try {
      final updatedUser = await apiService.updateAvatar(mediaUrl);
      _currentUser = updatedUser;
      await authService.saveAvatarUrl(mediaUrl);
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      notifyListeners();
      return false;
    }
  }

  Future<void> logout() async {
    _token = null;
    _currentUser = null;
    await authService.clearSession();
    notifyListeners();
  }

  void clearError() {
    _error = null;
    notifyListeners();
  }
}
