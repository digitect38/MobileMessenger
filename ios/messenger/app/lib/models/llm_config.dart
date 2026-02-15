enum LlmProvider { openai, anthropic, gemini, grok }

class LlmConfig {
  static const providerNames = {
    LlmProvider.openai: 'OpenAI',
    LlmProvider.anthropic: 'Anthropic Claude',
    LlmProvider.gemini: 'Google Gemini',
    LlmProvider.grok: 'xAI Grok',
  };

  static const agentDisplayNames = {
    LlmProvider.openai: 'ChatGPT',
    LlmProvider.anthropic: 'Claude',
    LlmProvider.gemini: 'Gemini',
    LlmProvider.grok: 'Grok',
  };

  static const providerModels = {
    LlmProvider.openai: ['gpt-4o', 'gpt-4o-mini', 'gpt-4-turbo', 'o1', 'o3-mini'],
    LlmProvider.anthropic: ['claude-sonnet-4-5-20250929', 'claude-haiku-4-5-20251001'],
    LlmProvider.gemini: ['gemini-2.0-flash', 'gemini-2.0-pro'],
    LlmProvider.grok: ['grok-3', 'grok-3-mini'],
  };

  static String agentRoomId(LlmProvider provider) => 'ai-${provider.name}';

  static LlmProvider? providerFromRoomId(String roomId) {
    for (final p in LlmProvider.values) {
      if (roomId == agentRoomId(p)) return p;
    }
    return null;
  }

  static bool isAiRoom(String roomId) => roomId.startsWith('ai-');

  static String agentName(LlmProvider provider) =>
      agentDisplayNames[provider] ?? provider.name;

  static String defaultModel(LlmProvider provider) =>
      providerModels[provider]!.first;

  static String displayName(LlmProvider provider) =>
      providerNames[provider] ?? provider.name;
}
