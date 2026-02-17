import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:messenger_app/providers/ai_chat_provider.dart';
import 'package:messenger_app/providers/settings_provider.dart';
import 'package:messenger_app/models/message.dart';
import 'package:messenger_app/models/llm_config.dart';
import '../helpers/mocks.dart';

// A minimal SettingsProvider stub for testing
class TestSettingsProvider extends SettingsProvider {
  final Map<LlmProvider, String> _keys;
  final bool _webSearchEnabled;

  TestSettingsProvider({
    Map<LlmProvider, String>? keys,
    bool webSearchEnabled = false,
  })  : _keys = keys ?? {},
        _webSearchEnabled = webSearchEnabled;

  @override
  bool isProviderConfigured(LlmProvider provider) {
    return (_keys[provider] ?? '').isNotEmpty;
  }

  @override
  String getApiKey(LlmProvider provider) => _keys[provider] ?? '';

  @override
  String getModel(LlmProvider provider) => LlmConfig.defaultModel(provider);

  @override
  int get llmContextCount => 10;

  @override
  String get ollamaEndpoint => '';

  @override
  bool get isWebSearchEnabled => _webSearchEnabled;

  @override
  String get searchApiKey => 'search-key';

  @override
  String get searchEngineId => 'engine-id';
}

void main() {
  late MockApiService mockApi;
  late MockLlmService mockLlm;
  late MockWebSearchService mockSearch;
  late AiChatProvider provider;

  setUp(() {
    mockApi = MockApiService();
    mockLlm = MockLlmService();
    mockSearch = MockWebSearchService();
    provider = AiChatProvider(
      apiService: mockApi,
      llmService: mockLlm,
      webSearchService: mockSearch,
    );
  });

  group('setAiResponding', () {
    test('updates state and notifies', () {
      int count = 0;
      provider.addListener(() => count++);

      provider.setAiResponding(true);
      expect(provider.isAiResponding, isTrue);
      expect(count, 1);

      provider.setAiResponding(false);
      expect(provider.isAiResponding, isFalse);
      expect(count, 2);
    });
  });

  group('buildContextMessages', () {
    test('builds context with system prompt for OpenAI', () {
      final settings = TestSettingsProvider(
        keys: {LlmProvider.openai: 'sk-test'},
      );
      provider.updateSettings(settings);

      final messages = {
        'ai-openai': [
          Message(
            id: 'm1',
            roomId: 'ai-openai',
            senderId: 'me',
            content: 'Hello',
            createdAt: DateTime(2024),
          ),
        ],
      };

      final context = provider.buildContextMessages('ai-openai', 'Hello', messages);

      expect(context.first['role'], 'system');
      expect(context.first['content'], contains('ChatGPT'));
      expect(context.last['role'], 'user');
      expect(context.last['content'], 'Hello');
    });

    test('builds context with system prompt for Gemini', () {
      final settings = TestSettingsProvider(
        keys: {LlmProvider.gemini: 'gemini-key'},
      );
      provider.updateSettings(settings);

      final context = provider.buildContextMessages('ai-gemini', 'Hi', {});

      expect(context.first['content'], contains('Gemini'));
    });

    test('builds context with generic prompt for other providers', () {
      final settings = TestSettingsProvider(
        keys: {LlmProvider.anthropic: 'claude-key'},
      );
      provider.updateSettings(settings);

      final context = provider.buildContextMessages('ai-anthropic', 'Hi', {});

      expect(context.first['content'], contains('Claude'));
    });

    test('includes web search instruction when enabled', () {
      final settings = TestSettingsProvider(
        keys: {LlmProvider.openai: 'sk-test'},
        webSearchEnabled: true,
      );
      provider.updateSettings(settings);

      final context = provider.buildContextMessages('ai-openai', 'Hi', {});

      expect(context.first['content'], contains('web search'));
    });

    test('includes recent messages as context', () {
      final settings = TestSettingsProvider(
        keys: {LlmProvider.openai: 'sk-test'},
      );
      provider.updateSettings(settings);

      final messages = {
        'ai-openai': [
          Message(
            id: 'm3',
            roomId: 'ai-openai',
            senderId: 'me',
            content: 'Third',
            createdAt: DateTime(2024, 1, 3),
          ),
          Message(
            id: 'm2',
            roomId: 'ai-openai',
            senderId: 'ai-assistant',
            content: 'Response',
            createdAt: DateTime(2024, 1, 2),
          ),
          Message(
            id: 'm1',
            roomId: 'ai-openai',
            senderId: 'me',
            content: 'First',
            createdAt: DateTime(2024, 1, 1),
          ),
        ],
      };

      final context =
          provider.buildContextMessages('ai-openai', 'Third', messages);

      // system + 3 messages
      expect(context.length, 4);
      expect(context[0]['role'], 'system');
      expect(context[1]['role'], 'user');
      expect(context[1]['content'], 'First');
      expect(context[2]['role'], 'assistant');
      expect(context[2]['content'], 'Response');
      expect(context[3]['role'], 'user');
      expect(context[3]['content'], 'Third');
    });
  });

  group('handleLlmRequest', () {
    test('returns early when settings is null', () async {
      // Don't call updateSettings — settings stays null
      final allMessages = <String, List<Message>>{};
      bool notified = false;

      await provider.handleLlmRequest(
        'ai-openai',
        'Hello',
        allMessages,
        (_) async => 'server-room',
        (_, __, ___, ____) {},
        () => notified = true,
      );

      expect(notified, isFalse);
      expect(allMessages, isEmpty);
    });

    test('returns early when provider is not configured', () async {
      final settings = TestSettingsProvider(keys: {}); // No keys configured
      provider.updateSettings(settings);

      final allMessages = <String, List<Message>>{};
      bool notified = false;

      await provider.handleLlmRequest(
        'ai-openai',
        'Hello',
        allMessages,
        (_) async => 'server-room',
        (_, __, ___, ____) {},
        () => notified = true,
      );

      expect(notified, isFalse);
    });

    test('streams LLM response and updates placeholder', () async {
      final settings = TestSettingsProvider(
        keys: {LlmProvider.openai: 'sk-test'},
      );
      provider.updateSettings(settings);

      when(() => mockLlm.getCompletionStream(
            provider: LlmProvider.openai,
            apiKey: 'sk-test',
            model: any(named: 'model'),
            messages: any(named: 'messages'),
            endpoint: any(named: 'endpoint'),
          )).thenAnswer((_) => Stream.fromIterable(['Hello', ' world']));

      when(() => mockApi.saveAIMessage(
            any(),
            any(),
            any(),
            mediaUrl: any(named: 'mediaUrl'),
          )).thenAnswer((_) async => Message(
            id: 'saved',
            roomId: 'room',
            senderId: 'ai',
            content: 'saved',
            createdAt: DateTime(2024),
          ));
      when(() => mockApi.ensureAIRoom(any())).thenAnswer((_) async =>
          throw Exception('not called through this path'));

      final allMessages = <String, List<Message>>{};
      final updates = <String>[];

      await provider.handleLlmRequest(
        'ai-openai',
        'Hello',
        allMessages,
        (_) async => 'server-room',
        (roomId, messageId, content, senderName) {
          updates.add(content);
        },
        () {},
      );

      // Should have streamed chunks
      expect(updates, isNotEmpty);
      expect(updates.last, 'Hello world');
      // Should have created a placeholder message
      expect(allMessages['ai-openai'], isNotEmpty);
      // AI responding should be false after completion
      expect(provider.isAiResponding, isFalse);
    });

    test('detects [IMAGE: ...] tag and triggers image generation', () async {
      final settings = TestSettingsProvider(
        keys: {LlmProvider.openai: 'sk-test'},
      );
      provider.updateSettings(settings);

      when(() => mockLlm.getCompletionStream(
            provider: LlmProvider.openai,
            apiKey: 'sk-test',
            model: any(named: 'model'),
            messages: any(named: 'messages'),
            endpoint: any(named: 'endpoint'),
          )).thenAnswer((_) => Stream.fromIterable(['[IMAGE: a cute cat]']));

      when(() => mockLlm.generateImage(
            apiKey: 'sk-test',
            prompt: 'a cute cat',
          )).thenAnswer((_) async => 'https://example.com/cat.png');

      when(() => mockApi.saveAIMessage(
            any(),
            any(),
            any(),
            mediaUrl: any(named: 'mediaUrl'),
          )).thenAnswer((_) async => Message(
            id: 'saved',
            roomId: 'room',
            senderId: 'ai',
            content: 'saved',
            createdAt: DateTime(2024),
          ));

      final allMessages = <String, List<Message>>{};

      await provider.handleLlmRequest(
        'ai-openai',
        'Draw me a cute cat',
        allMessages,
        (_) async => 'server-room',
        (_, __, ___, ____) {},
        () {},
      );

      verify(() => mockLlm.generateImage(
            apiKey: 'sk-test',
            prompt: 'a cute cat',
          )).called(1);
    });

    test('detects [SEARCH: ...] tag and performs web search', () async {
      final settings = TestSettingsProvider(
        keys: {LlmProvider.openai: 'sk-test'},
        webSearchEnabled: true,
      );
      provider.updateSettings(settings);

      // First call returns [SEARCH: ...], second call returns actual response
      var callCount = 0;
      when(() => mockLlm.getCompletionStream(
            provider: LlmProvider.openai,
            apiKey: 'sk-test',
            model: any(named: 'model'),
            messages: any(named: 'messages'),
            endpoint: any(named: 'endpoint'),
          )).thenAnswer((_) {
        callCount++;
        if (callCount == 1) {
          return Stream.fromIterable(['[SEARCH: latest Flutter news]']);
        }
        return Stream.fromIterable(['Here are the latest Flutter updates...']);
      });

      when(() => mockSearch.searchAndExtract(
            'latest Flutter news',
            apiKey: any(named: 'apiKey'),
            searchEngineId: any(named: 'searchEngineId'),
          )).thenAnswer((_) async => 'Search results: Flutter 3.19 released...');

      when(() => mockApi.saveAIMessage(
            any(),
            any(),
            any(),
            mediaUrl: any(named: 'mediaUrl'),
          )).thenAnswer((_) async => Message(
            id: 'saved',
            roomId: 'room',
            senderId: 'ai',
            content: 'saved',
            createdAt: DateTime(2024),
          ));

      final allMessages = <String, List<Message>>{};

      await provider.handleLlmRequest(
        'ai-openai',
        'What is the latest Flutter news?',
        allMessages,
        (_) async => 'server-room',
        (_, __, ___, ____) {},
        () {},
      );

      verify(() => mockSearch.searchAndExtract(
            'latest Flutter news',
            apiKey: any(named: 'apiKey'),
            searchEngineId: any(named: 'searchEngineId'),
          )).called(1);
    });

    test('handles LLM error gracefully', () async {
      final settings = TestSettingsProvider(
        keys: {LlmProvider.openai: 'sk-test'},
      );
      provider.updateSettings(settings);

      when(() => mockLlm.getCompletionStream(
            provider: LlmProvider.openai,
            apiKey: 'sk-test',
            model: any(named: 'model'),
            messages: any(named: 'messages'),
            endpoint: any(named: 'endpoint'),
          )).thenAnswer((_) => Stream.error(Exception('API error')));

      final allMessages = <String, List<Message>>{};
      final updates = <String>[];

      await provider.handleLlmRequest(
        'ai-openai',
        'Hello',
        allMessages,
        (_) async => 'server-room',
        (roomId, messageId, content, senderName) {
          updates.add(content);
        },
        () {},
      );

      expect(updates.last, contains('Error'));
      expect(provider.isAiResponding, isFalse);
    });
  });
}
