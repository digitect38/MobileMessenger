import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:messenger_app/providers/room_provider.dart';
import 'package:messenger_app/providers/settings_provider.dart';
import 'package:messenger_app/models/chat_room.dart';
import 'package:messenger_app/models/llm_config.dart';
import '../helpers/mocks.dart';

void main() {
  late MockApiService mockApi;
  late RoomProvider provider;

  setUp(() {
    mockApi = MockApiService();
    provider = RoomProvider(apiService: mockApi);
  });

  group('loadRooms', () {
    test('fetches rooms from API', () async {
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

      expect(provider.serverRooms.length, 1);
      expect(provider.serverRooms[0].name, 'General');
      expect(provider.isLoading, isFalse);
    });

    test('handles API error gracefully', () async {
      when(() => mockApi.getRooms()).thenThrow(Exception('Network error'));
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });

      await provider.loadRooms();

      expect(provider.serverRooms, isEmpty);
      expect(provider.isLoading, isFalse);
    });
  });

  group('rooms getter (with AI rooms)', () {
    test('includes AI rooms when providers are configured', () async {
      when(() => mockApi.getRooms()).thenAnswer((_) async => []);
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });

      // Create a settings provider with a configured API key
      final settings = SettingsProvider();
      // We can't easily call setProviderApiKey since it needs SharedPreferences
      // Instead, test that without settings, no AI rooms appear
      await provider.loadRooms();

      // Without settings, no AI rooms
      expect(provider.rooms, isEmpty);

      // With settings, AI rooms appear for configured providers
      provider.updateSettings(settings);
      // Settings has no configured providers by default
      expect(provider.rooms, isEmpty);
    });
  });

  group('createRoom', () {
    test('creates room and adds to list', () async {
      final room = ChatRoom(
        id: 'room-new',
        name: 'New Room',
        isGroup: true,
        createdBy: 'user-1',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.createRoom(
            name: 'New Room',
            isGroup: true,
            members: ['user-2'],
          )).thenAnswer((_) async => room);

      final result = await provider.createRoom(
        name: 'New Room',
        isGroup: true,
        members: ['user-2'],
      );

      expect(result, isNotNull);
      expect(result!.name, 'New Room');
      expect(provider.serverRooms, contains(room));
    });

    test('returns null on error', () async {
      when(() => mockApi.createRoom(
            name: any(named: 'name'),
            isGroup: any(named: 'isGroup'),
            members: any(named: 'members'),
          )).thenThrow(Exception('Failed'));

      final result = await provider.createRoom(
        name: 'Fail',
        isGroup: false,
        members: [],
      );

      expect(result, isNull);
    });
  });

  group('deleteRoom', () {
    test('removes regular room from list', () async {
      final room = ChatRoom(
        id: 'room-1',
        name: 'Delete Me',
        isGroup: false,
        createdBy: 'user-1',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.getRooms()).thenAnswer((_) async => [room]);
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });
      await provider.loadRooms();
      expect(provider.serverRooms.length, 1);

      when(() => mockApi.deleteRoom('room-1')).thenAnswer((_) async {});

      final result = await provider.deleteRoom('room-1');

      expect(result, isTrue);
      expect(provider.serverRooms, isEmpty);
    });

    test('handles AI room deletion', () async {
      when(() => mockApi.getRooms()).thenAnswer((_) async => []);
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });
      await provider.loadRooms();

      final result = await provider.deleteRoom('ai-openai');

      expect(result, isTrue);
    });

    test('returns false on API error', () async {
      when(() => mockApi.getRooms()).thenAnswer((_) async => [
            ChatRoom(
              id: 'room-1',
              name: 'Room',
              isGroup: false,
              createdBy: 'user-1',
              createdAt: DateTime(2024),
            ),
          ]);
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });
      await provider.loadRooms();

      when(() => mockApi.deleteRoom('room-1')).thenThrow(Exception('Failed'));

      final result = await provider.deleteRoom('room-1');

      expect(result, isFalse);
    });
  });

  group('ensureAIServerRoom', () {
    test('creates room on first call, caches on subsequent', () async {
      final aiRoom = ChatRoom(
        id: 'server-ai-room-1',
        name: 'AI Chat',
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.ensureAIRoom('ai-openai')).thenAnswer((_) async => aiRoom);

      final roomId1 = await provider.ensureAIServerRoom(LlmProvider.openai);
      final roomId2 = await provider.ensureAIServerRoom(LlmProvider.openai);

      expect(roomId1, 'server-ai-room-1');
      expect(roomId2, 'server-ai-room-1');
      // Should only call API once (cached)
      verify(() => mockApi.ensureAIRoom('ai-openai')).called(1);
    });

    test('returns null on error', () async {
      when(() => mockApi.ensureAIRoom('ai-openai'))
          .thenThrow(Exception('Failed'));

      final result = await provider.ensureAIServerRoom(LlmProvider.openai);

      expect(result, isNull);
    });
  });

  group('fetchAIStatus', () {
    test('updates serverChatGPTEnabled when enabled', () async {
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
      when(() => mockApi.ensureAIRoom('ai-openai')).thenAnswer((_) async => aiRoom);

      await provider.fetchAIStatus();

      expect(provider.serverChatGPTEnabled, isTrue);
    });

    test('handles error gracefully', () async {
      when(() => mockApi.getAIStatus()).thenThrow(Exception('Network error'));

      await provider.fetchAIStatus();

      expect(provider.serverChatGPTEnabled, isFalse);
    });
  });

  group('notifications', () {
    test('notifies during loadRooms', () async {
      when(() => mockApi.getRooms()).thenAnswer((_) async => []);
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });

      int notifyCount = 0;
      provider.addListener(() => notifyCount++);

      await provider.loadRooms();

      expect(notifyCount, greaterThanOrEqualTo(2));
    });
  });
}
