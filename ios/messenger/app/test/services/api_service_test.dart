import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:messenger_app/services/api_service.dart';
import 'package:messenger_app/config.dart';

void main() {
  late ApiService apiService;

  ApiService createServiceWithClient(http.Client client) {
    final service = ApiService(httpClient: client);
    service.setToken('test-jwt-token');
    return service;
  }

  group('register', () {
    test('returns user data on success', () async {
      final client = MockClient((req) async {
        expect(req.url.toString(), '${AppConfig.apiUrl}/register');
        expect(req.method, 'POST');
        final body = jsonDecode(req.body);
        expect(body['username'], 'alice');
        expect(body['password'], 'pass123');
        expect(body['display_name'], 'Alice');

        return http.Response(
          jsonEncode({
            'token': 'jwt-token',
            'user': {
              'id': 'user-1',
              'username': 'alice',
              'display_name': 'Alice',
              'avatar_url': '',
              'created_at': '2024-01-01T00:00:00Z',
            },
          }),
          201,
        );
      });

      apiService = ApiService(httpClient: client);
      final result = await apiService.register('alice', 'pass123', 'Alice');

      expect(result['token'], 'jwt-token');
      expect(result['user']['username'], 'alice');
    });

    test('throws ApiException on failure', () async {
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode({'error': 'Username taken'}),
          409,
        );
      });

      apiService = ApiService(httpClient: client);
      expect(
        () => apiService.register('alice', 'pass', 'Alice'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('login', () {
    test('returns user data on success', () async {
      final client = MockClient((req) async {
        expect(req.url.toString(), '${AppConfig.apiUrl}/login');
        return http.Response(
          jsonEncode({
            'token': 'jwt-token',
            'user': {
              'id': 'user-1',
              'username': 'alice',
              'display_name': 'Alice',
              'avatar_url': '',
              'created_at': '2024-01-01T00:00:00Z',
            },
          }),
          200,
        );
      });

      apiService = ApiService(httpClient: client);
      final result = await apiService.login('alice', 'pass123');

      expect(result['token'], 'jwt-token');
    });

    test('throws on wrong credentials', () async {
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode({'error': 'Invalid credentials'}),
          401,
        );
      });

      apiService = ApiService(httpClient: client);
      expect(
        () => apiService.login('alice', 'wrong'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('getRooms', () {
    test('returns list of rooms', () async {
      final client = MockClient((req) async {
        expect(req.url.toString(), '${AppConfig.apiUrl}/rooms');
        expect(req.headers['Authorization'], 'Bearer test-jwt-token');
        return http.Response(
          jsonEncode([
            {
              'id': 'room-1',
              'name': 'General',
              'is_group': true,
              'created_by': 'user-1',
              'created_at': '2024-01-01T00:00:00Z',
              'members': [],
            },
          ]),
          200,
        );
      });

      apiService = createServiceWithClient(client);
      final rooms = await apiService.getRooms();

      expect(rooms.length, 1);
      expect(rooms[0].name, 'General');
      expect(rooms[0].isGroup, isTrue);
    });

    test('throws on error', () async {
      final client = MockClient((req) async {
        return http.Response('Internal Server Error', 500);
      });

      apiService = createServiceWithClient(client);
      expect(() => apiService.getRooms(), throwsA(isA<ApiException>()));
    });
  });

  group('createRoom', () {
    test('returns created room', () async {
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        final body = jsonDecode(req.body);
        expect(body['name'], 'New Room');
        expect(body['is_group'], true);
        expect(body['members'], ['user-2']);

        return http.Response(
          jsonEncode({
            'id': 'room-new',
            'name': 'New Room',
            'is_group': true,
            'created_by': 'user-1',
            'created_at': '2024-01-01T00:00:00Z',
            'members': [],
          }),
          201,
        );
      });

      apiService = createServiceWithClient(client);
      final room = await apiService.createRoom(
        name: 'New Room',
        isGroup: true,
        members: ['user-2'],
      );

      expect(room.name, 'New Room');
      expect(room.id, 'room-new');
    });
  });

  group('deleteRoom', () {
    test('succeeds on 200', () async {
      final client = MockClient((req) async {
        expect(req.method, 'DELETE');
        expect(req.url.toString(), '${AppConfig.apiUrl}/rooms/room-1');
        return http.Response('', 200);
      });

      apiService = createServiceWithClient(client);
      await apiService.deleteRoom('room-1');
    });

    test('throws on failure', () async {
      final client = MockClient((req) async {
        return http.Response('', 404);
      });

      apiService = createServiceWithClient(client);
      expect(
        () => apiService.deleteRoom('room-1'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('getMessages', () {
    test('returns list of messages', () async {
      final client = MockClient((req) async {
        expect(req.url.toString(),
            contains('${AppConfig.apiUrl}/rooms/room-1/messages'));
        return http.Response(
          jsonEncode([
            {
              'id': 'msg-1',
              'room_id': 'room-1',
              'sender_id': 'user-1',
              'sender_name': 'Alice',
              'content': 'Hello',
              'media_url': '',
              'message_type': 'text',
              'created_at': '2024-01-01T00:00:00Z',
            },
          ]),
          200,
        );
      });

      apiService = createServiceWithClient(client);
      final messages = await apiService.getMessages('room-1');

      expect(messages.length, 1);
      expect(messages[0].content, 'Hello');
    });
  });

  group('searchUsers', () {
    test('returns list of users', () async {
      final client = MockClient((req) async {
        expect(req.url.toString(), contains('q=ali'));
        return http.Response(
          jsonEncode([
            {
              'id': 'user-1',
              'username': 'alice',
              'display_name': 'Alice',
              'avatar_url': '',
              'created_at': '2024-01-01T00:00:00Z',
            },
          ]),
          200,
        );
      });

      apiService = createServiceWithClient(client);
      final users = await apiService.searchUsers('ali');

      expect(users.length, 1);
      expect(users[0].username, 'alice');
    });
  });

  group('getAIStatus', () {
    test('returns status map', () async {
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode({'chatgpt_enabled': true, 'model': 'gpt-4o'}),
          200,
        );
      });

      apiService = createServiceWithClient(client);
      final status = await apiService.getAIStatus();

      expect(status['chatgpt_enabled'], true);
      expect(status['model'], 'gpt-4o');
    });

    test('returns disabled on error', () async {
      final client = MockClient((req) async {
        return http.Response('Error', 500);
      });

      apiService = createServiceWithClient(client);
      final status = await apiService.getAIStatus();

      expect(status['chatgpt_enabled'], false);
    });
  });

  group('saveAIMessage', () {
    test('saves and returns message', () async {
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        final body = jsonDecode(req.body);
        expect(body['sender_id'], 'ai-openai');
        expect(body['content'], 'Hello from AI');

        return http.Response(
          jsonEncode({
            'id': 'msg-ai-1',
            'room_id': 'room-1',
            'sender_id': 'ai-openai',
            'content': 'Hello from AI',
            'media_url': '',
            'message_type': 'text',
            'created_at': '2024-01-01T00:00:00Z',
          }),
          201,
        );
      });

      apiService = createServiceWithClient(client);
      final msg = await apiService.saveAIMessage('room-1', 'ai-openai', 'Hello from AI');

      expect(msg.content, 'Hello from AI');
    });
  });

  group('archiveMessages', () {
    test('returns deleted count', () async {
      final before = DateTime.utc(2024, 6, 1);
      final client = MockClient((req) async {
        expect(req.method, 'DELETE');
        expect(req.url.toString(), contains('before='));
        return http.Response(jsonEncode({'deleted': 10}), 200);
      });

      apiService = createServiceWithClient(client);
      final deleted = await apiService.archiveMessages('room-1', before);

      expect(deleted, 10);
    });
  });

  group('updateAvatar', () {
    test('returns updated user', () async {
      final client = MockClient((req) async {
        expect(req.method, 'PUT');
        return http.Response(
          jsonEncode({
            'id': 'user-1',
            'username': 'alice',
            'display_name': 'Alice',
            'avatar_url': 'https://new.png',
            'created_at': '2024-01-01T00:00:00Z',
          }),
          200,
        );
      });

      apiService = createServiceWithClient(client);
      final user = await apiService.updateAvatar('https://new.png');

      expect(user.avatarUrl, 'https://new.png');
    });
  });

  group('executeCode', () {
    test('returns execution result', () async {
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        final body = jsonDecode(req.body);
        expect(body['code'], 'print("hello")');
        expect(body['language'], 'python');

        return http.Response(
          jsonEncode({'output': 'hello\n', 'error': ''}),
          200,
        );
      });

      apiService = createServiceWithClient(client);
      final result = await apiService.executeCode('print("hello")', 'python');

      expect(result['output'], 'hello\n');
    });

    test('throws on failure', () async {
      final client = MockClient((req) async {
        return http.Response(jsonEncode({'error': 'Execution failed'}), 500);
      });

      apiService = createServiceWithClient(client);
      expect(
        () => apiService.executeCode('bad code', 'python'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('setToken', () {
    test('includes token in subsequent requests', () async {
      final client = MockClient((req) async {
        expect(req.headers['Authorization'], 'Bearer my-token');
        return http.Response(jsonEncode([]), 200);
      });

      apiService = ApiService(httpClient: client);
      apiService.setToken('my-token');
      await apiService.getRooms();
    });
  });
}
