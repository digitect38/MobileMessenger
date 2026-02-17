import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_app/models/llm_config.dart';

void main() {
  group('LlmConfig.agentRoomId', () {
    test('returns ai- prefixed room id for each provider', () {
      expect(LlmConfig.agentRoomId(LlmProvider.openai), 'ai-openai');
      expect(LlmConfig.agentRoomId(LlmProvider.anthropic), 'ai-anthropic');
      expect(LlmConfig.agentRoomId(LlmProvider.gemini), 'ai-gemini');
      expect(LlmConfig.agentRoomId(LlmProvider.grok), 'ai-grok');
      expect(LlmConfig.agentRoomId(LlmProvider.ollama), 'ai-ollama');
    });
  });

  group('LlmConfig.providerFromRoomId', () {
    test('returns correct provider for valid room ids', () {
      expect(LlmConfig.providerFromRoomId('ai-openai'), LlmProvider.openai);
      expect(LlmConfig.providerFromRoomId('ai-anthropic'), LlmProvider.anthropic);
      expect(LlmConfig.providerFromRoomId('ai-gemini'), LlmProvider.gemini);
      expect(LlmConfig.providerFromRoomId('ai-grok'), LlmProvider.grok);
      expect(LlmConfig.providerFromRoomId('ai-ollama'), LlmProvider.ollama);
    });

    test('returns null for unknown room ids', () {
      expect(LlmConfig.providerFromRoomId('ai-unknown'), isNull);
      expect(LlmConfig.providerFromRoomId('room-123'), isNull);
      expect(LlmConfig.providerFromRoomId(''), isNull);
    });
  });

  group('LlmConfig.isAiRoom', () {
    test('returns true for ai- prefixed rooms', () {
      expect(LlmConfig.isAiRoom('ai-openai'), isTrue);
      expect(LlmConfig.isAiRoom('ai-anthropic'), isTrue);
      expect(LlmConfig.isAiRoom('ai-anything'), isTrue);
    });

    test('returns false for non-ai rooms', () {
      expect(LlmConfig.isAiRoom('room-123'), isFalse);
      expect(LlmConfig.isAiRoom(''), isFalse);
      expect(LlmConfig.isAiRoom('openai'), isFalse);
    });
  });

  group('LlmConfig.defaultModel', () {
    test('returns first model for each provider', () {
      expect(LlmConfig.defaultModel(LlmProvider.openai), 'gpt-5.2');
      expect(LlmConfig.defaultModel(LlmProvider.anthropic), 'claude-opus-4-6');
      expect(LlmConfig.defaultModel(LlmProvider.gemini), 'gemini-2.5-flash');
      expect(LlmConfig.defaultModel(LlmProvider.grok), 'grok-4-1-fast-non-reasoning');
      expect(LlmConfig.defaultModel(LlmProvider.ollama), 'llama3.1');
    });
  });

  group('LlmConfig.agentName', () {
    test('returns display name for each provider', () {
      expect(LlmConfig.agentName(LlmProvider.openai), 'ChatGPT');
      expect(LlmConfig.agentName(LlmProvider.anthropic), 'Claude');
      expect(LlmConfig.agentName(LlmProvider.gemini), 'Gemini');
      expect(LlmConfig.agentName(LlmProvider.grok), 'Grok');
      expect(LlmConfig.agentName(LlmProvider.ollama), 'Ollama');
    });
  });

  group('LlmConfig.aiUserId', () {
    test('returns ai- prefixed user id', () {
      expect(LlmConfig.aiUserId(LlmProvider.openai), 'ai-openai');
      expect(LlmConfig.aiUserId(LlmProvider.anthropic), 'ai-anthropic');
    });
  });

  group('LlmConfig.displayName', () {
    test('returns human-readable provider names', () {
      expect(LlmConfig.displayName(LlmProvider.openai), 'OpenAI');
      expect(LlmConfig.displayName(LlmProvider.anthropic), 'Anthropic Claude');
      expect(LlmConfig.displayName(LlmProvider.gemini), 'Google Gemini');
      expect(LlmConfig.displayName(LlmProvider.grok), 'xAI Grok');
      expect(LlmConfig.displayName(LlmProvider.ollama), 'Ollama (Local)');
    });
  });

  group('LlmConfig.providerModels', () {
    test('all providers have at least one model', () {
      for (final provider in LlmProvider.values) {
        expect(LlmConfig.providerModels[provider], isNotEmpty);
      }
    });
  });
}
