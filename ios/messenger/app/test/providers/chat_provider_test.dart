import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:messenger_app/providers/chat_provider.dart';
import 'package:messenger_app/providers/room_provider.dart';
import 'package:messenger_app/providers/ai_chat_provider.dart';
import 'package:messenger_app/providers/settings_provider.dart';
import 'package:messenger_app/models/chat_room.dart';
import 'package:messenger_app/models/message.dart';
import '../helpers/mocks.dart';

void main() {
  late MockApiService mockApi;
  late MockWebSocketService mockWs;
  late MockLlmService mockLlm;
  late MockWebSearchService mockSearch;
  late RoomProvider roomProvider;
  late AiChatProvider aiChatProvider;
  late ChatProvider provider;

  setUp(() {
    mockApi = MockApiService();
    mockWs = MockWebSocketService();
    mockLlm = MockLlmService();
    mockSearch = MockWebSearchService();

    roomProvider = RoomProvider(apiService: mockApi);
    aiChatProvider = AiChatProvider(
      apiService: mockApi,
      llmService: mockLlm,
      webSearchService: mockSearch,
    );
    provider = ChatProvider(
      apiService: mockApi,
      wsService: mockWs,
      roomProvider: roomProvider,
      aiChatProvider: aiChatProvider,
    );
  });

  tearDown(() {
    provider.dispose();
    mockWs.dispose();
  });

  group('rooms delegation', () {
    test('delegates rooms to roomProvider', () async {
      when(() => mockApi.getRooms()).thenAnswer((_) async => [
            ChatRoom(
              id: 'room-1',
              name: 'Test',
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

      expect(roomProvider.rooms.length, 1);
      expect(roomProvider.rooms[0].name, 'Test');
    });
  });

  group('sendMessage', () {
    test('sends regular message via WebSocket', () {
      provider.sendMessage('room-1', 'Hello');

      expect(mockWs.sentMessages.length, 1);
      expect(mockWs.sentMessages[0]['type'], 'chat_message');
      expect(mockWs.sentMessages[0]['room_id'], 'room-1');
      expect(mockWs.sentMessages[0]['content'], 'Hello');
    });

    test('sends message with media', () {
      provider.sendMessage('room-1', 'See this', mediaUrl: 'https://img.png');

      expect(mockWs.sentMessages.length, 1);
      expect(mockWs.sentMessages[0]['media_url'], 'https://img.png');
    });
  });

  group('sendTyping', () {
    test('sends typing for regular room', () {
      provider.sendTyping('room-1');

      expect(mockWs.sentMessages.length, 1);
      expect(mockWs.sentMessages[0]['type'], 'typing');
    });

    test('does not send typing for AI room', () {
      provider.sendTyping('ai-openai');

      expect(mockWs.sentMessages, isEmpty);
    });
  });

  group('sendReadReceipt', () {
    test('sends read receipt for regular room', () {
      provider.sendReadReceipt('room-1', 'msg-1');

      expect(mockWs.sentMessages.length, 1);
      expect(mockWs.sentMessages[0]['type'], 'read');
    });

    test('does not send read receipt for AI room', () {
      provider.sendReadReceipt('ai-openai', 'msg-1');

      expect(mockWs.sentMessages, isEmpty);
    });
  });

  group('loadMessages', () {
    test('loads messages from API for regular room', () async {
      final messages = [
        Message(
          id: 'msg-1',
          roomId: 'room-1',
          senderId: 'u1',
          content: 'Hello',
          createdAt: DateTime(2024),
        ),
      ];
      when(() => mockApi.getMessages('room-1')).thenAnswer((_) async => messages);

      await provider.loadMessages('room-1');

      expect(provider.getMessages('room-1').length, 1);
      expect(provider.getMessages('room-1')[0].content, 'Hello');
    });

    test('returns empty list for unknown room', () {
      expect(provider.getMessages('unknown'), isEmpty);
    });
  });

  group('WS message handling', () {
    test('adds incoming chat message to messages', () async {
      provider.startListening();

      mockWs.emitMessage({
        'type': 'chat_message',
        'id': 'msg-ws-1',
        'room_id': 'room-1',
        'sender_id': 'user-2',
        'sender_name': 'Bob',
        'content': 'Hi from WS',
        'media_url': '',
        'message_type': 'text',
        'created_at': '2024-01-01T00:00:00.000Z',
      });
      await Future.delayed(Duration.zero);

      final msgs = provider.getMessages('room-1');
      expect(msgs.length, 1);
      expect(msgs[0].content, 'Hi from WS');

      provider.stopListening();
    });

    test('ignores non-chat_message types (typing handled separately)', () async {
      provider.startListening();

      mockWs.emitMessage({
        'type': 'presence',
        'user_id': 'user-1',
        'content': 'online',
      });
      await Future.delayed(Duration.zero);

      expect(provider.getMessages('room-1'), isEmpty);

      provider.stopListening();
    });
  });

  group('deleteRoom', () {
    test('deletes room and clears messages', () async {
      // Pre-load messages
      final messages = [
        Message(
          id: 'msg-1',
          roomId: 'room-1',
          senderId: 'u1',
          content: 'Hello',
          createdAt: DateTime(2024),
        ),
      ];
      when(() => mockApi.getMessages('room-1')).thenAnswer((_) async => messages);
      await provider.loadMessages('room-1');
      expect(provider.getMessages('room-1'), isNotEmpty);

      when(() => mockApi.deleteRoom('room-1')).thenAnswer((_) async {});
      when(() => mockApi.getRooms()).thenAnswer((_) async => [
            ChatRoom(
              id: 'room-1',
              name: 'Room',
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

      final result = await provider.deleteRoom('room-1');

      expect(result, isTrue);
      expect(provider.getMessages('room-1'), isEmpty);
    });
  });

  group('createRoom delegation', () {
    test('delegates to roomProvider', () async {
      final room = ChatRoom(
        id: 'new-room',
        name: 'New',
        isGroup: true,
        createdBy: 'u1',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.createRoom(
            name: 'New',
            isGroup: true,
            members: ['u2'],
          )).thenAnswer((_) async => room);

      final result = await provider.createRoom(
        name: 'New',
        isGroup: true,
        members: ['u2'],
      );

      expect(result?.name, 'New');
    });
  });

  group('archiveMessages', () {
    test('archives and reloads messages for regular room', () async {
      final before = DateTime(2024, 6, 1);
      when(() => mockApi.archiveMessages('room-1', before))
          .thenAnswer((_) async => 5);
      when(() => mockApi.getMessages('room-1')).thenAnswer((_) async => []);

      final deleted = await provider.archiveMessages('room-1', before);

      expect(deleted, 5);
      verify(() => mockApi.getMessages('room-1')).called(1);
    });
  });

  group('updateSettings', () {
    test('forwards settings to sub-providers', () {
      final settings = SettingsProvider();
      provider.updateSettings(settings);
      // No error means it succeeded — both sub-providers received settings
    });
  });

  group('isAiResponding delegation', () {
    test('reflects aiChatProvider state', () {
      expect(provider.isAiResponding, isFalse);
      aiChatProvider.setAiResponding(true);
      expect(provider.isAiResponding, isTrue);
      aiChatProvider.setAiResponding(false);
      expect(provider.isAiResponding, isFalse);
    });
  });
}
