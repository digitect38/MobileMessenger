import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:messenger_app/providers/chat_provider.dart';
import 'package:messenger_app/providers/room_provider.dart';
import 'package:messenger_app/providers/ai_chat_provider.dart';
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

  group('WS message handling - server ChatGPT', () {
    test('maps server AI room messages to local AI room ID', () async {
      // Setup: enable server ChatGPT and set up room ID mapping
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': true,
            'model': 'gpt-4o',
          });
      when(() => mockApi.getRooms()).thenAnswer((_) async => []);
      final aiRoom = ChatRoom(
        id: 'server-room-123',
        name: 'AI',
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.ensureAIRoom('ai-openai'))
          .thenAnswer((_) async => aiRoom);

      await roomProvider.loadRooms();
      provider.startListening();

      // Simulate server sending a message from the AI in server room
      mockWs.emitMessage({
        'type': 'chat_message',
        'id': 'msg-1',
        'room_id': 'server-room-123',
        'sender_id': 'ai-openai',
        'sender_name': 'ChatGPT',
        'content': 'Hello from server AI',
        'media_url': '',
        'message_type': 'text',
        'created_at': '2024-01-01T00:00:00.000Z',
      });
      await Future.delayed(Duration.zero);

      // Should be mapped to local AI room
      final msgs = provider.getMessages('ai-openai');
      expect(msgs.length, 1);
      expect(msgs[0].content, 'Hello from server AI');

      // AI responding should be set to false
      expect(provider.isAiResponding, isFalse);

      provider.stopListening();
    });
  });

  group('sendMessage routing', () {
    test('AI room message creates local user message', () {
      // AI room without server ChatGPT — should create local message
      provider.sendMessage('ai-anthropic', 'Hello Claude');

      final msgs = provider.getMessages('ai-anthropic');
      expect(msgs.length, 1);
      expect(msgs[0].senderId, 'me');
      expect(msgs[0].content, 'Hello Claude');

      // Should NOT send via WebSocket for client-side AI
      expect(mockWs.sentMessages, isEmpty);
    });
  });

  group('loadMessages for AI rooms', () {
    test('loads from server room when mapped', () async {
      final aiRoom = ChatRoom(
        id: 'server-ai-room',
        name: 'AI',
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.ensureAIRoom('ai-openai'))
          .thenAnswer((_) async => aiRoom);
      when(() => mockApi.getMessages('server-ai-room'))
          .thenAnswer((_) async => [
                Message(
                  id: 'msg-1',
                  roomId: 'server-ai-room',
                  senderId: 'ai-openai',
                  content: 'Saved AI response',
                  createdAt: DateTime(2024),
                ),
              ]);

      await provider.loadMessages('ai-openai');

      final msgs = provider.getMessages('ai-openai');
      expect(msgs.length, 1);
      expect(msgs[0].content, 'Saved AI response');
    });

    test('returns early for unknown AI provider', () async {
      await provider.loadMessages('ai-unknown');
      expect(provider.getMessages('ai-unknown'), isEmpty);
    });
  });

  group('multiple messages accumulate', () {
    test('WS messages are prepended (newest first)', () async {
      provider.startListening();

      for (int i = 1; i <= 3; i++) {
        mockWs.emitMessage({
          'type': 'chat_message',
          'id': 'msg-$i',
          'room_id': 'room-1',
          'sender_id': 'user-2',
          'content': 'Message $i',
          'media_url': '',
          'message_type': 'text',
          'created_at': '2024-01-0${i}T00:00:00.000Z',
        });
        await Future.delayed(Duration.zero);
      }

      final msgs = provider.getMessages('room-1');
      expect(msgs.length, 3);
      // Newest first (prepended)
      expect(msgs[0].content, 'Message 3');

      provider.stopListening();
    });
  });

  group('archiveMessages for AI rooms', () {
    test('archives via server room ID', () async {
      final aiRoom = ChatRoom(
        id: 'server-ai-room',
        name: 'AI',
        isGroup: false,
        createdBy: 'system',
        createdAt: DateTime(2024),
      );
      when(() => mockApi.ensureAIRoom('ai-openai'))
          .thenAnswer((_) async => aiRoom);
      when(() => mockApi.archiveMessages('server-ai-room', any()))
          .thenAnswer((_) async => 3);
      when(() => mockApi.getMessages('server-ai-room'))
          .thenAnswer((_) async => []);

      final deleted =
          await provider.archiveMessages('ai-openai', DateTime(2024, 6, 1));

      expect(deleted, 3);
    });
  });

  group('sub-provider independence', () {
    test('roomProvider notifies independently (not via ChatProvider)', () async {
      int chatCount = 0;
      int roomCount = 0;
      provider.addListener(() => chatCount++);
      roomProvider.addListener(() => roomCount++);

      when(() => mockApi.getRooms()).thenAnswer((_) async => []);
      when(() => mockApi.getAIStatus()).thenAnswer((_) async => {
            'chatgpt_enabled': false,
            'model': '',
          });

      await roomProvider.loadRooms();

      expect(chatCount, 0);
      expect(roomCount, greaterThan(0));
    });

    test('aiChatProvider notifies independently (not via ChatProvider)', () {
      int chatCount = 0;
      int aiCount = 0;
      provider.addListener(() => chatCount++);
      aiChatProvider.addListener(() => aiCount++);

      aiChatProvider.setAiResponding(true);

      expect(chatCount, 0);
      expect(aiCount, greaterThan(0));
    });
  });

  group('startListening / stopListening', () {
    test('can start and stop multiple times', () {
      provider.startListening();
      provider.stopListening();
      provider.startListening();
      provider.stopListening();
      // No errors
    });

    test('stopListening prevents message processing', () async {
      provider.startListening();
      provider.stopListening();

      mockWs.emitMessage({
        'type': 'chat_message',
        'id': 'msg-1',
        'room_id': 'room-1',
        'sender_id': 'user-2',
        'content': 'Should not appear',
        'media_url': '',
        'message_type': 'text',
        'created_at': '2024-01-01T00:00:00.000Z',
      });
      await Future.delayed(Duration.zero);

      expect(provider.getMessages('room-1'), isEmpty);
    });
  });
}
