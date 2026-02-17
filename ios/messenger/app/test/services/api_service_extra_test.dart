import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:messenger_app/services/api_service.dart';
import 'package:messenger_app/config.dart';

void main() {
  group('ApiService addMember', () {
    test('succeeds on 200', () async {
      final client = MockClient((req) async {
        expect(req.method, 'POST');
        expect(req.url.toString(), contains('/members'));
        final body = jsonDecode(req.body);
        expect(body['user_id'], 'user-2');
        return http.Response('', 200);
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      await api.addMember('room-1', 'user-2');
    });

    test('throws on failure', () async {
      final client = MockClient((req) async {
        return http.Response('', 500);
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      expect(() => api.addMember('room-1', 'user-2'),
          throwsA(isA<ApiException>()));
    });
  });

  group('ApiService ensureAIRoom', () {
    test('returns room on 200', () async {
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'id': 'ai-room-1',
            'name': 'AI Chat',
            'is_group': false,
            'created_by': 'user-1',
            'created_at': '2024-01-01T00:00:00Z',
            'members': [],
          }),
          200,
        );
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      final room = await api.ensureAIRoom('ai-openai');
      expect(room.id, 'ai-room-1');
    });

    test('returns room on 201', () async {
      final client = MockClient((req) async {
        return http.Response(
          jsonEncode({
            'id': 'ai-room-new',
            'name': '',
            'is_group': false,
            'created_by': 'user-1',
            'created_at': '2024-01-01T00:00:00Z',
          }),
          201,
        );
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      final room = await api.ensureAIRoom('ai-openai');
      expect(room.id, 'ai-room-new');
    });

    test('throws on error', () async {
      final client = MockClient((req) async {
        return http.Response(jsonEncode({'error': 'fail'}), 500);
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      expect(() => api.ensureAIRoom('ai-openai'),
          throwsA(isA<ApiException>()));
    });
  });

  group('ApiService saveAIMessage with default mediaUrl', () {
    test('sends empty media_url by default', () async {
      final client = MockClient((req) async {
        final body = jsonDecode(req.body);
        expect(body['media_url'], '');
        return http.Response(
          jsonEncode({
            'id': 'msg-1',
            'room_id': 'room-1',
            'sender_id': 'ai-openai',
            'content': 'hi',
            'media_url': '',
            'message_type': 'text',
            'created_at': '2024-01-01T00:00:00Z',
          }),
          201,
        );
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      await api.saveAIMessage('room-1', 'ai-openai', 'hi');
    });

    test('sends custom media_url', () async {
      final client = MockClient((req) async {
        final body = jsonDecode(req.body);
        expect(body['media_url'], '/api/media/img.png');
        return http.Response(
          jsonEncode({
            'id': 'msg-1',
            'room_id': 'room-1',
            'sender_id': 'ai-openai',
            'content': 'image',
            'media_url': '/api/media/img.png',
            'message_type': 'text',
            'created_at': '2024-01-01T00:00:00Z',
          }),
          201,
        );
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      await api.saveAIMessage('room-1', 'ai-openai', 'image',
          mediaUrl: '/api/media/img.png');
    });
  });

  group('ApiService getMessages with pagination', () {
    test('sends limit and offset parameters', () async {
      final client = MockClient((req) async {
        expect(req.url.queryParameters['limit'], '10');
        expect(req.url.queryParameters['offset'], '20');
        return http.Response(jsonEncode([]), 200);
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      await api.getMessages('room-1', limit: 10, offset: 20);
    });

    test('uses default limit and offset', () async {
      final client = MockClient((req) async {
        expect(req.url.queryParameters['limit'], '50');
        expect(req.url.queryParameters['offset'], '0');
        return http.Response(jsonEncode([]), 200);
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      await api.getMessages('room-1');
    });
  });

  group('ApiService headers', () {
    test('sends Content-Type and Authorization', () async {
      final client = MockClient((req) async {
        expect(req.headers['Content-Type'], 'application/json');
        expect(req.headers['Authorization'], 'Bearer test-token');
        return http.Response(jsonEncode([]), 200);
      });

      final api = ApiService(httpClient: client);
      api.setToken('test-token');
      await api.getRooms();
    });

    test('register does not send Authorization', () async {
      final client = MockClient((req) async {
        expect(req.headers['Authorization'], isNull);
        expect(req.headers['Content-Type'], 'application/json');
        return http.Response(
          jsonEncode({
            'token': 'jwt',
            'user': {
              'id': 'u1',
              'username': 'alice',
              'display_name': 'Alice',
              'avatar_url': '',
              'created_at': '2024-01-01T00:00:00Z',
            },
          }),
          201,
        );
      });

      final api = ApiService(httpClient: client);
      await api.register('alice', 'pass', 'Alice');
    });
  });

  group('ApiException', () {
    test('toString returns message', () {
      final ex = ApiException('Something went wrong');
      expect(ex.toString(), 'Something went wrong');
      expect(ex.message, 'Something went wrong');
    });
  });

  group('ApiService archiveMessages date format', () {
    test('sends UTC ISO8601 date', () async {
      final before = DateTime(2024, 6, 15, 12, 30, 45);
      final client = MockClient((req) async {
        final beforeParam = req.url.queryParameters['before']!;
        expect(beforeParam, contains('2024-06-15'));
        return http.Response(jsonEncode({'deleted': 0}), 200);
      });

      final api = ApiService(httpClient: client);
      api.setToken('jwt');
      await api.archiveMessages('room-1', before);
    });
  });
}
