import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:messenger_app/services/auth_service.dart';

void main() {
  late AuthService authService;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    authService = AuthService();
  });

  group('saveSession and getters', () {
    test('saves and retrieves all session data', () async {
      await authService.saveSession(
        token: 'jwt-token',
        userId: 'user-1',
        username: 'alice',
        displayName: 'Alice Smith',
        avatarUrl: 'https://example.com/alice.png',
      );

      expect(await authService.getToken(), 'jwt-token');
      expect(await authService.getUserId(), 'user-1');
      expect(await authService.getUsername(), 'alice');
      expect(await authService.getDisplayName(), 'Alice Smith');
      expect(await authService.getAvatarUrl(), 'https://example.com/alice.png');
    });

    test('saves session with default empty avatar', () async {
      await authService.saveSession(
        token: 'jwt',
        userId: 'u1',
        username: 'bob',
        displayName: 'Bob',
      );

      expect(await authService.getAvatarUrl(), '');
    });
  });

  group('saveAvatarUrl', () {
    test('updates avatar independently', () async {
      await authService.saveSession(
        token: 'jwt',
        userId: 'u1',
        username: 'alice',
        displayName: 'Alice',
        avatarUrl: 'old.png',
      );

      await authService.saveAvatarUrl('new.png');

      expect(await authService.getAvatarUrl(), 'new.png');
      // Other data unchanged
      expect(await authService.getToken(), 'jwt');
    });
  });

  group('isLoggedIn', () {
    test('returns false when no token', () async {
      expect(await authService.isLoggedIn(), isFalse);
    });

    test('returns true when token exists', () async {
      await authService.saveSession(
        token: 'jwt',
        userId: 'u1',
        username: 'alice',
        displayName: 'Alice',
      );

      expect(await authService.isLoggedIn(), isTrue);
    });
  });

  group('clearSession', () {
    test('removes token, userId, username, displayName', () async {
      await authService.saveSession(
        token: 'jwt',
        userId: 'u1',
        username: 'alice',
        displayName: 'Alice',
      );
      expect(await authService.isLoggedIn(), isTrue);

      await authService.clearSession();

      expect(await authService.getToken(), isNull);
      expect(await authService.getUserId(), isNull);
      expect(await authService.getUsername(), isNull);
      expect(await authService.getDisplayName(), isNull);
      expect(await authService.isLoggedIn(), isFalse);
    });
  });

  group('returns null for missing data', () {
    test('all getters return null when nothing saved', () async {
      expect(await authService.getToken(), isNull);
      expect(await authService.getUserId(), isNull);
      expect(await authService.getUsername(), isNull);
      expect(await authService.getDisplayName(), isNull);
      expect(await authService.getAvatarUrl(), isNull);
    });
  });
}
