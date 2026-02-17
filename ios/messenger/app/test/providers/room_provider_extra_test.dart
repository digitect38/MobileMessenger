import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:messenger_app/providers/room_provider.dart';
import 'package:messenger_app/providers/settings_provider.dart';
import 'package:messenger_app/models/chat_room.dart';
import 'package:messenger_app/models/llm_config.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../helpers/mocks.dart';

void main() {
  late MockApiService mockApi;
  late RoomProvider provider;

  setUp(() {
    mockApi = MockApiService();
    provider = RoomProvider(apiService: mockApi);
    SharedPreferences.setMockInitialValues({});
  });

  group('AI rooms with configured settings', () {
    test('shows AI rooms for each configured provider', () async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key_openai': 'sk-test',
        'llm_api_key_anthropic': 'claude-key',
      });

      final settings = SettingsProvider();
      await settings.load();
      provider.updateSettings(settings);

      when(() => mockApi.getRooms()).thenAnswer((_) async => []);
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });

      await provider.loadRooms();

      final rooms = provider.rooms;
      final aiRoomIds = rooms.map((r) => r.id).toList();
      expect(aiRoomIds, contains('ai-openai'));
      expect(aiRoomIds, contains('ai-anthropic'));
      expect(aiRoomIds, isNot(contains('ai-gemini')));
    });

    test('AI rooms appear before server rooms', () async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key_openai': 'sk-test',
      });

      final settings = SettingsProvider();
      await settings.load();
      provider.updateSettings(settings);

      when(() => mockApi.getRooms()).thenAnswer((_) async => [
            ChatRoom(
              id: 'room-1',
              name: 'General',
              isGroup: true,
              createdBy: 'user-1',
              createdAt: DateTime(2024),
            ),
          ]);
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });

      await provider.loadRooms();

      final rooms = provider.rooms;
      expect(rooms.length, 2);
      expect(rooms[0].id, 'ai-openai'); // AI first
      expect(rooms[1].id, 'room-1'); // Server room second
    });
  });

  group('deleteRoom AI with server mapping', () {
    test('deletes server room and clears mapping', () async {
      final aiRoom = ChatRoom(
        id: 'server-ai-room',
        name: 'AI',
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.ensureAIRoom('ai-openai'))
          .thenAnswer((_) async => aiRoom);
      when(() => mockApi.deleteRoom('server-ai-room'))
          .thenAnswer((_) async {});

      // Create the mapping
      await provider.ensureAIServerRoom(LlmProvider.openai);
      expect(provider.aiServerRoomIds[LlmProvider.openai], 'server-ai-room');

      // Delete the AI room
      final result = await provider.deleteRoom('ai-openai');

      expect(result, isTrue);
      expect(provider.aiServerRoomIds[LlmProvider.openai], isNull);
      verify(() => mockApi.deleteRoom('server-ai-room')).called(1);
    });

    test('handles server deletion error gracefully', () async {
      final aiRoom = ChatRoom(
        id: 'server-ai-room',
        name: 'AI',
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.ensureAIRoom('ai-openai'))
          .thenAnswer((_) async => aiRoom);
      when(() => mockApi.deleteRoom('server-ai-room'))
          .thenThrow(Exception('Network error'));

      await provider.ensureAIServerRoom(LlmProvider.openai);

      // Should still succeed (AI room is local concept)
      final result = await provider.deleteRoom('ai-openai');
      expect(result, isTrue);
    });
  });

  group('ensureAIServerRoom caching', () {
    test('different providers have separate caches', () async {
      final openaiRoom = ChatRoom(
        id: 'openai-room',
        name: 'OpenAI',
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2024),
      );
      final claudeRoom = ChatRoom(
        id: 'claude-room',
        name: 'Claude',
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.ensureAIRoom('ai-openai'))
          .thenAnswer((_) async => openaiRoom);
      when(() => mockApi.ensureAIRoom('ai-anthropic'))
          .thenAnswer((_) async => claudeRoom);

      final id1 = await provider.ensureAIServerRoom(LlmProvider.openai);
      final id2 = await provider.ensureAIServerRoom(LlmProvider.anthropic);

      expect(id1, 'openai-room');
      expect(id2, 'claude-room');
    });
  });

  group('createRoom adds to beginning', () {
    test('new room appears first in serverRooms', () async {
      when(() => mockApi.getRooms()).thenAnswer((_) async => [
            ChatRoom(
              id: 'old-room',
              name: 'Old',
              isGroup: false,
              createdBy: 'u1',
              createdAt: DateTime(2024),
            ),
          ]);
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });
      await provider.loadRooms();

      final newRoom = ChatRoom(
        id: 'new-room',
        name: 'New',
        isGroup: false,
        createdBy: 'u1',
        createdAt: DateTime(2024, 6),
      );
      when(() => mockApi.createRoom(
            name: 'New',
            isGroup: false,
            members: ['u2'],
          )).thenAnswer((_) async => newRoom);

      await provider.createRoom(name: 'New', isGroup: false, members: ['u2']);

      expect(provider.serverRooms[0].id, 'new-room');
      expect(provider.serverRooms[1].id, 'old-room');
    });
  });

  group('fetchAIStatus with settings', () {
    test('updates settings provider', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = SettingsProvider();
      provider.updateSettings(settings);

      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': true,
            'model': 'gpt-4o',
          });
      final aiRoom = ChatRoom(
        id: 'ai-room',
        name: 'AI',
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.ensureAIRoom('ai-openai'))
          .thenAnswer((_) async => aiRoom);

      await provider.fetchAIStatus();

      expect(settings.serverChatGPTEnabled, isTrue);
      expect(settings.serverChatGPTModel, 'gpt-4o');
    });
  });
}
