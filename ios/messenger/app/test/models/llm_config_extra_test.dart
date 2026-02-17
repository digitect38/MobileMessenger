import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_app/models/llm_config.dart';

void main() {
  group('LlmConfig consistency', () {
    test('all providers have entries in providerNames', () {
      for (final p in LlmProvider.values) {
        expect(LlmConfig.providerNames[p], isNotNull,
            reason: '${p.name} missing from providerNames');
      }
    });

    test('all providers have entries in agentDisplayNames', () {
      for (final p in LlmProvider.values) {
        expect(LlmConfig.agentDisplayNames[p], isNotNull,
            reason: '${p.name} missing from agentDisplayNames');
      }
    });

    test('all providers have entries in consoleUrls', () {
      for (final p in LlmProvider.values) {
        expect(LlmConfig.consoleUrls[p], isNotNull,
            reason: '${p.name} missing from consoleUrls');
        expect(LlmConfig.consoleUrls[p], startsWith('http'),
            reason: '${p.name} consoleUrl should be a URL');
      }
    });

    test('all providers have at least one model', () {
      for (final p in LlmProvider.values) {
        final models = LlmConfig.providerModels[p];
        expect(models, isNotNull, reason: '${p.name} missing from providerModels');
        expect(models, isNotEmpty, reason: '${p.name} has no models');
      }
    });

    test('agentRoomId and aiUserId return same value', () {
      for (final p in LlmProvider.values) {
        expect(LlmConfig.agentRoomId(p), LlmConfig.aiUserId(p));
      }
    });
  });

  group('LlmConfig round-trip', () {
    test('providerFromRoomId inverts agentRoomId for all providers', () {
      for (final p in LlmProvider.values) {
        final roomId = LlmConfig.agentRoomId(p);
        final result = LlmConfig.providerFromRoomId(roomId);
        expect(result, p, reason: 'round-trip failed for ${p.name}');
      }
    });

    test('isAiRoom is true for all agentRoomIds', () {
      for (final p in LlmProvider.values) {
        expect(LlmConfig.isAiRoom(LlmConfig.agentRoomId(p)), isTrue);
      }
    });
  });

  group('LlmProvider enum', () {
    test('has exactly 5 providers', () {
      expect(LlmProvider.values.length, 5);
    });

    test('enum names match expected values', () {
      expect(LlmProvider.values.map((p) => p.name).toList(),
          ['openai', 'anthropic', 'gemini', 'grok', 'ollama']);
    });
  });

  group('LlmConfig.defaultModel consistency', () {
    test('defaultModel returns first element of providerModels', () {
      for (final p in LlmProvider.values) {
        expect(LlmConfig.defaultModel(p), LlmConfig.providerModels[p]!.first);
      }
    });
  });
}
