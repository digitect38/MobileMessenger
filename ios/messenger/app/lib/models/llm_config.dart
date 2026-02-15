enum LlmProvider { openai, anthropic, gemini, grok, ollama }

class LlmConfig {
  static const providerNames = {
    LlmProvider.openai: 'OpenAI',
    LlmProvider.anthropic: 'Anthropic Claude',
    LlmProvider.gemini: 'Google Gemini',
    LlmProvider.grok: 'xAI Grok',
    LlmProvider.ollama: 'Ollama (Local)',
  };

  static const agentDisplayNames = {
    LlmProvider.openai: 'ChatGPT',
    LlmProvider.anthropic: 'Claude',
    LlmProvider.gemini: 'Gemini',
    LlmProvider.grok: 'Grok',
    LlmProvider.ollama: 'Ollama',
  };

  static const consoleUrls = {
    LlmProvider.openai: 'https://platform.openai.com/api-keys',
    LlmProvider.anthropic: 'https://console.anthropic.com/settings/keys',
    LlmProvider.gemini: 'https://aistudio.google.com/apikey',
    LlmProvider.grok: 'https://console.x.ai/',
    LlmProvider.ollama: 'https://ollama.com/library',
  };

  static const providerModels = {
    LlmProvider.openai: ['gpt-5.2', 'gpt-4o', 'gpt-4o-mini', 'o3', 'o4-mini'],
    LlmProvider.anthropic: ['claude-opus-4-6', 'claude-sonnet-4-5', 'claude-haiku-4-5'],
    LlmProvider.gemini: ['gemini-2.5-flash', 'gemini-2.5-pro', 'gemini-3-flash-preview', 'gemini-3-pro-preview'],
    LlmProvider.grok: ['grok-4-1-fast-non-reasoning', 'grok-4-1-fast-reasoning', 'grok-3', 'grok-3-mini'],
    LlmProvider.ollama: ['llama3.1', 'deepseek-coder-v2', 'mixtral', 'qwen2.5', 'gemma2', 'phi3'],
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

  static String aiUserId(LlmProvider provider) => 'ai-${provider.name}';

  static String defaultModel(LlmProvider provider) =>
      providerModels[provider]!.first;

  static String displayName(LlmProvider provider) =>
      providerNames[provider] ?? provider.name;
}
