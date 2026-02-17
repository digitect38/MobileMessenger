import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import '../models/message.dart';
import '../models/llm_config.dart';
import '../services/api_service.dart';
import '../services/llm_service.dart';
import '../services/web_search_service.dart';
import 'settings_provider.dart';

class AiChatProvider extends ChangeNotifier {
  final IApiService apiService;
  final ILlmService llmService;
  final IWebSearchService webSearchService;
  SettingsProvider? _settingsProvider;

  bool _isAiResponding = false;

  AiChatProvider({
    required this.apiService,
    required this.llmService,
    required this.webSearchService,
  });

  bool get isAiResponding => _isAiResponding;

  void setAiResponding(bool value) {
    _isAiResponding = value;
    notifyListeners();
  }

  void updateSettings(SettingsProvider settings) {
    _settingsProvider = settings;
  }

  static const _mediaGenSystemPrompt = '''
You can generate images and videos. When the user asks you to create, draw, generate, or make an image or picture, respond ONLY with:
[IMAGE: detailed prompt describing the image]

When the user asks you to create or generate a video or animation, respond ONLY with:
[VIDEO: detailed prompt describing the video]

For image/video requests, refine the user's description into a detailed English prompt. Do NOT add any other text — respond ONLY with the tag. For all other requests, respond normally as a helpful assistant.''';

  static const _openAiSystemPrompt = 'You are ChatGPT, a helpful AI assistant. Respond concisely and helpfully.\n$_mediaGenSystemPrompt';

  static const _webSearchInstruction = '''

You have web search capability. When the user asks about current events, recent news, real-time data, live scores, weather, stock prices, or anything that requires up-to-date information beyond your training data, respond ONLY with:
[SEARCH: your optimized search query]

Do NOT add any other text when you decide to search. Only use search when the question truly requires current/real-time information. For general knowledge questions, answer directly.''';

  static const _geminiSystemPrompt = 'You are Gemini, a helpful AI assistant by Google. Respond concisely and helpfully.\n$_mediaGenSystemPrompt';

  static final _imageTagRegex = RegExp(r'^\[IMAGE:\s*(.+)\]$', dotAll: true);
  static final _videoTagRegex = RegExp(r'^\[VIDEO:\s*(.+)\]$', dotAll: true);
  static final _searchTagRegex = RegExp(r'^\[SEARCH:\s*(.+)\]$', dotAll: true);

  List<Map<String, String>> buildContextMessages(
    String roomId,
    String userMessage,
    Map<String, List<Message>> allMessages,
  ) {
    final settings = _settingsProvider!;
    final messages = allMessages[roomId] ?? [];
    final contextCount = settings.llmContextCount;
    final provider = LlmConfig.providerFromRoomId(roomId);
    final agentName = provider != null ? LlmConfig.agentName(provider) : 'AI';

    String systemContent;
    if (provider == LlmProvider.openai) {
      systemContent = _openAiSystemPrompt;
    } else if (provider == LlmProvider.gemini) {
      systemContent = _geminiSystemPrompt;
    } else {
      systemContent = 'You are $agentName, a helpful AI assistant. Respond concisely and helpfully.';
    }

    if (settings.isWebSearchEnabled) {
      systemContent += _webSearchInstruction;
    }

    final recentMessages = messages.take(contextCount).toList().reversed;

    final contextList = <Map<String, String>>[
      {'role': 'system', 'content': systemContent},
    ];

    for (final msg in recentMessages) {
      if (msg.senderId == 'ai-assistant' || LlmConfig.isAiRoom(msg.senderId)) {
        contextList.add({'role': 'assistant', 'content': msg.content});
      } else {
        contextList.add({'role': 'user', 'content': msg.content});
      }
    }

    return contextList;
  }

  Future<void> handleLlmRequest(
    String roomId,
    String userMessage,
    Map<String, List<Message>> allMessages,
    Future<String?> Function(LlmProvider) ensureAIServerRoom,
    void Function(String roomId, String messageId, String content, String senderName) updatePlaceholder,
    void Function() onNotify,
  ) async {
    final settings = _settingsProvider;
    if (settings == null) {
      debugPrint('[LLM] settings is null, returning');
      return;
    }

    final provider = LlmConfig.providerFromRoomId(roomId);
    if (provider == null || !settings.isProviderConfigured(provider)) {
      debugPrint('[LLM] provider=$provider configured=${provider != null ? settings.isProviderConfigured(provider) : false}');
      return;
    }

    debugPrint('[LLM] Starting request for $provider');
    _isAiResponding = true;
    onNotify();

    final contextMessages = buildContextMessages(roomId, userMessage, allMessages);

    final placeholderId = const Uuid().v4();
    final agentName = LlmConfig.agentName(provider);
    final placeholder = Message(
      id: placeholderId,
      roomId: roomId,
      senderId: 'ai-assistant',
      senderName: agentName,
      content: '',
      createdAt: DateTime.now(),
    );

    allMessages.putIfAbsent(roomId, () => []);
    allMessages[roomId]!.insert(0, placeholder);
    onNotify();

    try {
      final buffer = StringBuffer();

      final stream = llmService.getCompletionStream(
        provider: provider,
        apiKey: settings.getApiKey(provider),
        model: settings.getModel(provider),
        messages: contextMessages,
        endpoint: provider == LlmProvider.ollama ? settings.ollamaEndpoint : null,
      ).timeout(const Duration(seconds: 60), onTimeout: (sink) {
        sink.close();
      });

      debugPrint('[LLM] Stream started, waiting for chunks...');
      await for (final chunk in stream) {
        buffer.write(chunk);
        updatePlaceholder(roomId, placeholderId, buffer.toString(), agentName);
      }
      debugPrint('[LLM] Stream completed, buffer length=${buffer.length}');

      final response = buffer.toString().trim();

      if (settings.isWebSearchEnabled) {
        final searchMatch = _searchTagRegex.firstMatch(response);
        if (searchMatch != null) {
          final query = searchMatch.group(1)!.trim();
          debugPrint('[LLM] Web search requested: $query');
          updatePlaceholder(roomId, placeholderId, 'Searching the web...', agentName);

          await _handleWebSearch(
            roomId, placeholderId, query, agentName, provider, contextMessages,
            allMessages, ensureAIServerRoom, updatePlaceholder,
          );
          return;
        }
      }

      if (provider == LlmProvider.openai || provider == LlmProvider.gemini) {
        final imageMatch = _imageTagRegex.firstMatch(response);
        final videoMatch = _videoTagRegex.firstMatch(response);

        if (imageMatch != null) {
          final prompt = imageMatch.group(1)!.trim();
          updatePlaceholder(roomId, placeholderId, 'Generating image...', agentName);
          await _handleImageGeneration(
            roomId, placeholderId, prompt, agentName,
            provider: provider, allMessages: allMessages,
            ensureAIServerRoom: ensureAIServerRoom, onNotify: onNotify,
          );
          return;
        }

        if (videoMatch != null) {
          final prompt = videoMatch.group(1)!.trim();
          updatePlaceholder(roomId, placeholderId, 'Starting video generation...', agentName);
          await _handleVideoGeneration(
            roomId, placeholderId, prompt, agentName,
            provider: provider, allMessages: allMessages,
            ensureAIServerRoom: ensureAIServerRoom, updatePlaceholder: updatePlaceholder,
            onNotify: onNotify,
          );
          return;
        }
      }

      _saveAIResponseToServer(roomId, provider, buffer.toString(), ensureAIServerRoom);
    } catch (e) {
      debugPrint('[LLM] Error: $e');
      updatePlaceholder(roomId, placeholderId, 'Error: $e', LlmConfig.agentName(provider));
    } finally {
      debugPrint('[LLM] Finally block - setting isAiResponding=false');
      _isAiResponding = false;
      onNotify();
    }
  }

  Future<void> _handleWebSearch(
    String roomId,
    String placeholderId,
    String query,
    String agentName,
    LlmProvider provider,
    List<Map<String, String>> originalContext,
    Map<String, List<Message>> allMessages,
    Future<String?> Function(LlmProvider) ensureAIServerRoom,
    void Function(String, String, String, String) updatePlaceholder,
  ) async {
    final settings = _settingsProvider!;

    try {
      final searchContext = await webSearchService.searchAndExtract(
        query,
        apiKey: settings.searchApiKey,
        searchEngineId: settings.searchEngineId,
      );
      debugPrint('[LLM] Search complete, context length=${searchContext.length}');

      updatePlaceholder(roomId, placeholderId, 'Reading search results...', agentName);

      final augmentedMessages = List<Map<String, String>>.from(originalContext);
      augmentedMessages.add({
        'role': 'user',
        'content': 'Here are web search results. Use them to answer my question:\n\n$searchContext',
      });

      final buffer = StringBuffer();
      final stream = llmService.getCompletionStream(
        provider: provider,
        apiKey: settings.getApiKey(provider),
        model: settings.getModel(provider),
        messages: augmentedMessages,
        endpoint: provider == LlmProvider.ollama ? settings.ollamaEndpoint : null,
      ).timeout(const Duration(seconds: 60), onTimeout: (sink) {
        sink.close();
      });

      debugPrint('[LLM] Streaming search-augmented response...');
      await for (final chunk in stream) {
        buffer.write(chunk);
        updatePlaceholder(roomId, placeholderId, buffer.toString(), agentName);
      }
      debugPrint('[LLM] Search-augmented response complete, length=${buffer.length}');

      _saveAIResponseToServer(roomId, provider, buffer.toString(), ensureAIServerRoom);
    } catch (e) {
      debugPrint('[LLM] Web search error: $e');
      updatePlaceholder(roomId, placeholderId, 'Web search failed: $e', agentName);
    }
  }

  Future<void> _handleImageGeneration(
    String roomId, String placeholderId, String prompt, String senderName, {
    LlmProvider provider = LlmProvider.openai,
    required Map<String, List<Message>> allMessages,
    required Future<String?> Function(LlmProvider) ensureAIServerRoom,
    required void Function() onNotify,
  }) async {
    final settings = _settingsProvider;
    if (settings == null) return;

    try {
      final String imageUrl;
      if (provider == LlmProvider.gemini) {
        imageUrl = await llmService.generateImageGemini(
          apiKey: settings.getApiKey(LlmProvider.gemini),
          prompt: prompt,
        );
      } else {
        imageUrl = await llmService.generateImage(
          apiKey: settings.getApiKey(LlmProvider.openai),
          prompt: prompt,
        );
      }

      final messages = allMessages[roomId];
      if (messages == null) return;
      final index = messages.indexWhere((m) => m.id == placeholderId);
      if (index == -1) return;

      messages[index] = Message(
        id: placeholderId,
        roomId: roomId,
        senderId: 'ai-assistant',
        senderName: senderName,
        content: prompt,
        mediaUrl: imageUrl,
        createdAt: messages[index].createdAt,
      );
      onNotify();

      final roomProvider = LlmConfig.providerFromRoomId(roomId);
      if (roomProvider != null) {
        _saveAIResponseToServer(roomId, roomProvider, prompt, ensureAIServerRoom, mediaUrl: imageUrl);
      }
    } catch (e) {
      _updatePlaceholderInMessages(allMessages, roomId, placeholderId, 'Image generation failed: $e', senderName);
      onNotify();
    }
  }

  Future<void> _handleVideoGeneration(
    String roomId, String placeholderId, String prompt, String senderName, {
    LlmProvider provider = LlmProvider.openai,
    required Map<String, List<Message>> allMessages,
    required Future<String?> Function(LlmProvider) ensureAIServerRoom,
    required void Function(String, String, String, String) updatePlaceholder,
    required void Function() onNotify,
  }) async {
    final settings = _settingsProvider;
    if (settings == null) return;

    try {
      if (provider == LlmProvider.gemini) {
        await _handleVideoGenerationGemini(
          roomId, placeholderId, prompt, senderName,
          allMessages: allMessages, ensureAIServerRoom: ensureAIServerRoom,
          updatePlaceholder: updatePlaceholder, onNotify: onNotify,
        );
      } else {
        await _handleVideoGenerationOpenAI(
          roomId, placeholderId, prompt, senderName,
          allMessages: allMessages, ensureAIServerRoom: ensureAIServerRoom,
          updatePlaceholder: updatePlaceholder, onNotify: onNotify,
        );
      }
    } catch (e) {
      updatePlaceholder(roomId, placeholderId, 'Video generation failed: $e', senderName);
    }
  }

  Future<void> _handleVideoGenerationOpenAI(
    String roomId, String placeholderId, String prompt, String senderName, {
    required Map<String, List<Message>> allMessages,
    required Future<String?> Function(LlmProvider) ensureAIServerRoom,
    required void Function(String, String, String, String) updatePlaceholder,
    required void Function() onNotify,
  }) async {
    final apiKey = _settingsProvider!.getApiKey(LlmProvider.openai);
    final videoId = await llmService.createVideo(
      apiKey: apiKey,
      prompt: prompt,
    );

    while (true) {
      await Future.delayed(const Duration(seconds: 15));
      final status = await llmService.getVideoStatus(
        apiKey: apiKey,
        videoId: videoId,
      );

      final state = status['status'] as String? ?? '';
      final progress = status['progress'] as int? ?? 0;

      if (state == 'failed') {
        updatePlaceholder(roomId, placeholderId, 'Video generation failed.', senderName);
        return;
      }

      if (state == 'completed') {
        updatePlaceholder(roomId, placeholderId, 'Downloading video...', senderName);
        final localPath = await llmService.downloadVideo(
          apiKey: apiKey,
          videoId: videoId,
        );
        _replaceWithMedia(allMessages, roomId, placeholderId, prompt, senderName, localPath, ensureAIServerRoom, onNotify);
        return;
      }

      updatePlaceholder(roomId, placeholderId, 'Generating video... $progress%', senderName);
    }
  }

  Future<void> _handleVideoGenerationGemini(
    String roomId, String placeholderId, String prompt, String senderName, {
    required Map<String, List<Message>> allMessages,
    required Future<String?> Function(LlmProvider) ensureAIServerRoom,
    required void Function(String, String, String, String) updatePlaceholder,
    required void Function() onNotify,
  }) async {
    final apiKey = _settingsProvider!.getApiKey(LlmProvider.gemini);
    final operationName = await llmService.createVideoGemini(
      apiKey: apiKey,
      prompt: prompt,
    );

    while (true) {
      await Future.delayed(const Duration(seconds: 15));
      final status = await llmService.getVideoStatusGemini(
        apiKey: apiKey,
        operationName: operationName,
      );

      final done = status['done'] as bool? ?? false;

      if (done) {
        final response = status['response'] as Map<String, dynamic>?;
        if (response == null) {
          updatePlaceholder(roomId, placeholderId, 'Video generation failed.', senderName);
          return;
        }

        final genResponse = response['generateVideoResponse'] as Map<String, dynamic>?;
        final samples = genResponse?['generatedSamples'] as List?;
        if (samples == null || samples.isEmpty) {
          updatePlaceholder(roomId, placeholderId, 'Video generation failed.', senderName);
          return;
        }

        final videoUri = samples[0]['video']?['uri'] as String?;
        if (videoUri == null) {
          updatePlaceholder(roomId, placeholderId, 'Video generation failed.', senderName);
          return;
        }

        updatePlaceholder(roomId, placeholderId, 'Downloading video...', senderName);
        final localPath = await llmService.downloadVideoGemini(
          apiKey: apiKey,
          videoUri: videoUri,
        );
        _replaceWithMedia(allMessages, roomId, placeholderId, prompt, senderName, localPath, ensureAIServerRoom, onNotify);
        return;
      }

      updatePlaceholder(roomId, placeholderId, 'Generating video...', senderName);
    }
  }

  void _replaceWithMedia(
    Map<String, List<Message>> allMessages,
    String roomId, String placeholderId, String prompt, String senderName,
    String mediaPath,
    Future<String?> Function(LlmProvider) ensureAIServerRoom,
    void Function() onNotify,
  ) {
    final messages = allMessages[roomId];
    if (messages == null) return;
    final index = messages.indexWhere((m) => m.id == placeholderId);
    if (index == -1) return;

    messages[index] = Message(
      id: placeholderId,
      roomId: roomId,
      senderId: 'ai-assistant',
      senderName: senderName,
      content: prompt,
      mediaUrl: mediaPath,
      createdAt: messages[index].createdAt,
    );
    onNotify();

    final provider = LlmConfig.providerFromRoomId(roomId);
    if (provider != null) {
      _saveAIResponseToServer(roomId, provider, prompt, ensureAIServerRoom, mediaUrl: mediaPath);
    }
  }

  void _updatePlaceholderInMessages(
    Map<String, List<Message>> allMessages,
    String roomId, String messageId, String content, String senderName,
  ) {
    final messages = allMessages[roomId];
    if (messages == null) return;
    final index = messages.indexWhere((m) => m.id == messageId);
    if (index == -1) return;

    messages[index] = Message(
      id: messageId,
      roomId: roomId,
      senderId: 'ai-assistant',
      senderName: senderName,
      content: content,
      createdAt: messages[index].createdAt,
    );
  }

  Future<void> _saveAIResponseToServer(
    String roomId, LlmProvider provider, String content,
    Future<String?> Function(LlmProvider) ensureAIServerRoom,
    {String mediaUrl = ''}
  ) async {
    final serverRoomId = await ensureAIServerRoom(provider);
    if (serverRoomId == null) return;
    try {
      final aiUserId = LlmConfig.aiUserId(provider);
      await apiService.saveAIMessage(serverRoomId, aiUserId, content, mediaUrl: mediaUrl);
    } catch (_) {}
  }
}
