import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:messenger_app/providers/auth_provider.dart';
import 'package:messenger_app/models/user.dart';
import '../helpers/mocks.dart';

void main() {
  late MockApiService mockApi;
  late MockAuthService mockAuth;
  late AuthProvider provider;

  setUp(() {
    mockApi = MockApiService();
    mockAuth = MockAuthService();
    provider = AuthProvider(apiService: mockApi, authService: mockAuth);
  });

  group('login', () {
    test('success sets token and currentUser', () async {
      when(() => mockApi.login('alice', 'pass123')).thenAnswer((_) async => {
            'token': 'jwt-token',
            'user': {
              'id': 'user-1',
              'username': 'alice',
              'display_name': 'Alice',
              'avatar_url': '',
              'created_at': '2024-01-01T00:00:00.000Z',
            },
          });
      when(() => mockAuth.saveSession(
            token: any(named: 'token'),
            userId: any(named: 'userId'),
            username: any(named: 'username'),
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
          )).thenAnswer((_) async {});

      final result = await provider.login('alice', 'pass123');

      expect(result, isTrue);
      expect(provider.isLoggedIn, isTrue);
      expect(provider.token, 'jwt-token');
      expect(provider.currentUser?.username, 'alice');
      expect(provider.isLoading, isFalse);
      expect(provider.error, isNull);
    });

    test('failure sets error', () async {
      when(() => mockApi.login('alice', 'wrong')).thenThrow(Exception('Invalid credentials'));

      final result = await provider.login('alice', 'wrong');

      expect(result, isFalse);
      expect(provider.isLoggedIn, isFalse);
      expect(provider.error, contains('Invalid credentials'));
      expect(provider.isLoading, isFalse);
    });
  });

  group('register', () {
    test('success sets token and currentUser', () async {
      when(() => mockApi.register('bob', 'pass', 'Bob')).thenAnswer((_) async => {
            'token': 'new-jwt',
            'user': {
              'id': 'user-2',
              'username': 'bob',
              'display_name': 'Bob',
              'avatar_url': '',
              'created_at': '2024-01-01T00:00:00.000Z',
            },
          });
      when(() => mockAuth.saveSession(
            token: any(named: 'token'),
            userId: any(named: 'userId'),
            username: any(named: 'username'),
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
          )).thenAnswer((_) async {});

      final result = await provider.register('bob', 'pass', 'Bob');

      expect(result, isTrue);
      expect(provider.isLoggedIn, isTrue);
      expect(provider.currentUser?.displayName, 'Bob');
    });

    test('failure sets error', () async {
      when(() => mockApi.register('bob', 'pass', 'Bob'))
          .thenThrow(Exception('Username taken'));

      final result = await provider.register('bob', 'pass', 'Bob');

      expect(result, isFalse);
      expect(provider.error, contains('Username taken'));
    });
  });

  group('logout', () {
    test('clears token and user', () async {
      // First login
      when(() => mockApi.login('alice', 'pass')).thenAnswer((_) async => {
            'token': 'jwt',
            'user': {
              'id': 'u1',
              'username': 'alice',
              'display_name': 'Alice',
              'avatar_url': '',
              'created_at': '2024-01-01T00:00:00.000Z',
            },
          });
      when(() => mockAuth.saveSession(
            token: any(named: 'token'),
            userId: any(named: 'userId'),
            username: any(named: 'username'),
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
          )).thenAnswer((_) async {});
      when(() => mockAuth.clearSession()).thenAnswer((_) async {});

      await provider.login('alice', 'pass');
      expect(provider.isLoggedIn, isTrue);

      await provider.logout();
      expect(provider.isLoggedIn, isFalse);
      expect(provider.currentUser, isNull);
      expect(provider.token, isNull);
    });
  });

  group('tryAutoLogin', () {
    test('restores session from auth service', () async {
      when(() => mockAuth.getToken()).thenAnswer((_) async => 'saved-jwt');
      when(() => mockAuth.getUserId()).thenAnswer((_) async => 'user-1');
      when(() => mockAuth.getUsername()).thenAnswer((_) async => 'alice');
      when(() => mockAuth.getDisplayName()).thenAnswer((_) async => 'Alice');
      when(() => mockAuth.getAvatarUrl()).thenAnswer((_) async => '');

      await provider.tryAutoLogin();

      expect(provider.isLoggedIn, isTrue);
      expect(provider.token, 'saved-jwt');
      expect(provider.currentUser?.username, 'alice');
      verify(() => mockApi.setToken('saved-jwt')).called(1);
    });

    test('does nothing when no saved token', () async {
      when(() => mockAuth.getToken()).thenAnswer((_) async => null);

      await provider.tryAutoLogin();

      expect(provider.isLoggedIn, isFalse);
      expect(provider.currentUser, isNull);
    });
  });

  group('updateAvatar', () {
    test('updates currentUser on success', () async {
      // Login first
      when(() => mockApi.login('alice', 'pass')).thenAnswer((_) async => {
            'token': 'jwt',
            'user': {
              'id': 'u1',
              'username': 'alice',
              'display_name': 'Alice',
              'avatar_url': '',
              'created_at': '2024-01-01T00:00:00.000Z',
            },
          });
      when(() => mockAuth.saveSession(
            token: any(named: 'token'),
            userId: any(named: 'userId'),
            username: any(named: 'username'),
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
          )).thenAnswer((_) async {});
      await provider.login('alice', 'pass');

      final updatedUser = User(
        id: 'u1',
        username: 'alice',
        displayName: 'Alice',
        avatarUrl: 'https://new-avatar.png',
        createdAt: DateTime.utc(2024),
      );
      when(() => mockApi.updateAvatar('https://new-avatar.png'))
          .thenAnswer((_) async => updatedUser);
      when(() => mockAuth.saveAvatarUrl('https://new-avatar.png'))
          .thenAnswer((_) async {});

      final result = await provider.updateAvatar('https://new-avatar.png');

      expect(result, isTrue);
      expect(provider.currentUser?.avatarUrl, 'https://new-avatar.png');
    });
  });

  group('clearError', () {
    test('clears the error', () async {
      when(() => mockApi.login('x', 'y')).thenThrow(Exception('fail'));
      await provider.login('x', 'y');
      expect(provider.error, isNotNull);

      provider.clearError();
      expect(provider.error, isNull);
    });
  });

  group('notifications', () {
    test('notifies listeners on login', () async {
      when(() => mockApi.login('alice', 'pass')).thenAnswer((_) async => {
            'token': 'jwt',
            'user': {
              'id': 'u1',
              'username': 'alice',
              'display_name': 'Alice',
              'avatar_url': '',
              'created_at': '2024-01-01T00:00:00.000Z',
            },
          });
      when(() => mockAuth.saveSession(
            token: any(named: 'token'),
            userId: any(named: 'userId'),
            username: any(named: 'username'),
            displayName: any(named: 'displayName'),
            avatarUrl: any(named: 'avatarUrl'),
          )).thenAnswer((_) async {});

      int notifyCount = 0;
      provider.addListener(() => notifyCount++);

      await provider.login('alice', 'pass');

      // Should notify at least twice: loading=true, then loading=false
      expect(notifyCount, greaterThanOrEqualTo(2));
    });
  });
}
