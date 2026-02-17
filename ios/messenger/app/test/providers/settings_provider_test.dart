import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:messenger_app/providers/settings_provider.dart';
import 'package:messenger_app/models/llm_config.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('defaults', () {
    test('has correct defaults before load', () {
      final settings = SettingsProvider();

      expect(settings.fontFamily, 'System Default');
      expect(settings.fontSize, 15.0);
      expect(settings.themeName, 'Magenta');
      expect(settings.llmContextCount, 10);
      expect(settings.ollamaEndpoint, '');
      expect(settings.searchApiKey, '');
      expect(settings.searchEngineId, '');
      expect(settings.serverChatGPTEnabled, isFalse);
      expect(settings.isWebSearchEnabled, isFalse);
    });
  });

  group('load', () {
    test('loads saved settings', () async {
      SharedPreferences.setMockInitialValues({
        'font_family': 'Menlo',
        'font_size': 17.0,
        'theme': 'Dark',
        'llm_context_count': 20,
        'ollama_endpoint': 'http://localhost:11434',
        'search_api_key': 'search-key',
        'search_engine_id': 'engine-id',
      });

      final settings = SettingsProvider();
      await settings.load();

      expect(settings.fontFamily, 'Menlo');
      expect(settings.fontSize, 17.0);
      expect(settings.themeName, 'Dark');
      expect(settings.llmContextCount, 20);
      expect(settings.ollamaEndpoint, 'http://localhost:11434');
      expect(settings.searchApiKey, 'search-key');
      expect(settings.searchEngineId, 'engine-id');
      expect(settings.isWebSearchEnabled, isTrue);
    });

    test('loads per-provider API keys and models', () async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key_openai': 'sk-openai',
        'llm_model_openai': 'gpt-4o',
        'llm_api_key_anthropic': 'sk-claude',
      });

      final settings = SettingsProvider();
      await settings.load();

      expect(settings.getApiKey(LlmProvider.openai), 'sk-openai');
      expect(settings.getModel(LlmProvider.openai), 'gpt-4o');
      expect(settings.getApiKey(LlmProvider.anthropic), 'sk-claude');
      expect(settings.getApiKey(LlmProvider.gemini), '');
    });
  });

  group('isProviderConfigured', () {
    test('returns true when API key is set', () async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key_anthropic': 'sk-claude',
      });

      final settings = SettingsProvider();
      await settings.load();

      expect(settings.isProviderConfigured(LlmProvider.anthropic), isTrue);
      expect(settings.isProviderConfigured(LlmProvider.openai), isFalse);
    });

    test('returns true for OpenAI when server ChatGPT is enabled', () {
      final settings = SettingsProvider();
      settings.setServerChatGPTStatus(true, 'gpt-4o');

      expect(settings.isProviderConfigured(LlmProvider.openai), isTrue);
    });

    test('returns true for Ollama when endpoint is set', () async {
      SharedPreferences.setMockInitialValues({
        'ollama_endpoint': 'http://localhost:11434',
      });

      final settings = SettingsProvider();
      await settings.load();

      expect(settings.isProviderConfigured(LlmProvider.ollama), isTrue);
    });
  });

  group('configuredProviders', () {
    test('returns list of configured providers', () async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key_openai': 'sk-openai',
        'llm_api_key_gemini': 'gemini-key',
      });

      final settings = SettingsProvider();
      await settings.load();

      final configured = settings.configuredProviders;
      expect(configured, contains(LlmProvider.openai));
      expect(configured, contains(LlmProvider.gemini));
      expect(configured, isNot(contains(LlmProvider.anthropic)));
    });
  });

  group('getModel', () {
    test('returns saved model', () async {
      SharedPreferences.setMockInitialValues({
        'llm_model_openai': 'gpt-4o-mini',
      });

      final settings = SettingsProvider();
      await settings.load();

      expect(settings.getModel(LlmProvider.openai), 'gpt-4o-mini');
    });

    test('returns default model when none saved', () {
      final settings = SettingsProvider();

      expect(settings.getModel(LlmProvider.openai), LlmConfig.defaultModel(LlmProvider.openai));
      expect(settings.getModel(LlmProvider.anthropic), LlmConfig.defaultModel(LlmProvider.anthropic));
    });
  });

  group('setters', () {
    test('setFontFamily persists', () async {
      final settings = SettingsProvider();
      await settings.setFontFamily('Menlo');

      expect(settings.fontFamily, 'Menlo');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('font_family'), 'Menlo');
    });

    test('setFontSize persists', () async {
      final settings = SettingsProvider();
      await settings.setFontSize(19.0);

      expect(settings.fontSize, 19.0);
    });

    test('setTheme persists', () async {
      final settings = SettingsProvider();
      await settings.setTheme('Dark');

      expect(settings.themeName, 'Dark');
    });

    test('setProviderApiKey persists and empties remove', () async {
      final settings = SettingsProvider();
      await settings.setProviderApiKey(LlmProvider.openai, 'sk-new');

      expect(settings.getApiKey(LlmProvider.openai), 'sk-new');
      expect(settings.isProviderConfigured(LlmProvider.openai), isTrue);

      await settings.setProviderApiKey(LlmProvider.openai, '');
      expect(settings.isProviderConfigured(LlmProvider.openai), isFalse);
    });

    test('setOllamaEndpoint persists', () async {
      final settings = SettingsProvider();
      await settings.setOllamaEndpoint('http://localhost:11434');

      expect(settings.ollamaEndpoint, 'http://localhost:11434');
      expect(settings.isProviderConfigured(LlmProvider.ollama), isTrue);
    });

    test('setLlmContextCount persists', () async {
      final settings = SettingsProvider();
      await settings.setLlmContextCount(30);

      expect(settings.llmContextCount, 30);
    });
  });

  group('setServerChatGPTStatus', () {
    test('updates status and model', () {
      final settings = SettingsProvider();
      settings.setServerChatGPTStatus(true, 'gpt-4o');

      expect(settings.serverChatGPTEnabled, isTrue);
      expect(settings.serverChatGPTModel, 'gpt-4o');
    });
  });

  group('theme', () {
    test('returns matching theme', () {
      final settings = SettingsProvider();
      expect(settings.theme.name, 'Magenta');
    });

    test('all themes exist', () {
      expect(SettingsProvider.themes.length, greaterThanOrEqualTo(8));
    });
  });

  group('font helpers', () {
    test('fontSizeLabel returns correct label', () {
      final settings = SettingsProvider();
      expect(settings.fontSizeLabel, 'Medium');
    });

    test('resolvedFontFamily returns null for System Default', () {
      final settings = SettingsProvider();
      expect(settings.resolvedFontFamily, isNull);
    });

    test('resolvedFontFamily returns family name otherwise', () async {
      final settings = SettingsProvider();
      await settings.setFontFamily('Menlo');
      expect(settings.resolvedFontFamily, 'Menlo');
    });
  });

  group('notifications', () {
    test('notifies on setFontFamily', () async {
      final settings = SettingsProvider();
      int count = 0;
      settings.addListener(() => count++);

      await settings.setFontFamily('Menlo');
      expect(count, 1);
    });

    test('notifies on load', () async {
      final settings = SettingsProvider();
      int count = 0;
      settings.addListener(() => count++);

      await settings.load();
      expect(count, 1);
    });
  });
}
