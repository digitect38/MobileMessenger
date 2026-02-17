import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:messenger_app/providers/settings_provider.dart';
import 'package:messenger_app/models/llm_config.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('migration from old single-provider settings', () {
    test('migrates old llm_api_key when enabled', () async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key': 'old-key',
        'llm_enabled': true,
        'llm_provider': 0, // openai
        'llm_model': 'gpt-4o',
      });

      final settings = SettingsProvider();
      await settings.load();

      expect(settings.getApiKey(LlmProvider.openai), 'old-key');
      expect(settings.getModel(LlmProvider.openai), 'gpt-4o');
    });

    test('does not migrate when new keys exist', () async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key': 'old-key',
        'llm_enabled': true,
        'llm_provider': 0,
        'llm_api_key_anthropic': 'new-claude-key',
      });

      final settings = SettingsProvider();
      await settings.load();

      // Should use new key, not migrate old
      expect(settings.getApiKey(LlmProvider.anthropic), 'new-claude-key');
      expect(settings.getApiKey(LlmProvider.openai), '');
    });

    test('does not migrate when not enabled', () async {
      SharedPreferences.setMockInitialValues({
        'llm_api_key': 'old-key',
        'llm_enabled': false,
      });

      final settings = SettingsProvider();
      await settings.load();

      expect(settings.getApiKey(LlmProvider.openai), '');
    });
  });

  group('setSearchApiKey and setSearchEngineId', () {
    test('persist and update isWebSearchEnabled', () async {
      final settings = SettingsProvider();

      expect(settings.isWebSearchEnabled, isFalse);

      await settings.setSearchApiKey('api-key');
      expect(settings.isWebSearchEnabled, isFalse); // still needs engine ID

      await settings.setSearchEngineId('engine-id');
      expect(settings.isWebSearchEnabled, isTrue);
    });
  });

  group('setProviderModel', () {
    test('persists model selection', () async {
      final settings = SettingsProvider();
      await settings.setProviderModel(LlmProvider.openai, 'gpt-4o-mini');

      expect(settings.getModel(LlmProvider.openai), 'gpt-4o-mini');

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('llm_model_openai'), 'gpt-4o-mini');
    });
  });

  group('buildTextTheme', () {
    test('returns TextTheme with correct font size', () {
      final settings = SettingsProvider();
      final theme = settings.buildTextTheme();

      expect(theme.bodyMedium?.fontSize, 15.0);
      expect(theme.bodyLarge?.fontSize, 16.0);
      expect(theme.bodySmall?.fontSize, 13.0);
    });

    test('returns TextTheme with custom font family', () async {
      final settings = SettingsProvider();
      await settings.setFontFamily('Menlo');

      final theme = settings.buildTextTheme();
      expect(theme.bodyMedium?.fontFamily, 'Menlo');
    });

    test('returns TextTheme with null font family for System Default', () {
      final settings = SettingsProvider();
      final theme = settings.buildTextTheme();
      expect(theme.bodyMedium?.fontFamily, isNull);
    });
  });

  group('theme getter edge cases', () {
    test('returns first theme for unknown theme name', () async {
      final settings = SettingsProvider();
      await settings.setTheme('NonExistentTheme');

      // Should fall back to first theme
      expect(settings.theme.name, 'Magenta');
    });
  });

  group('contextCounts and fontFamilies constants', () {
    test('contextCounts has expected values', () {
      expect(SettingsProvider.contextCounts, [5, 10, 20, 30, 50]);
    });

    test('fontFamilies is not empty', () {
      expect(SettingsProvider.fontFamilies, isNotEmpty);
      expect(SettingsProvider.fontFamilies.first, 'System Default');
    });

    test('fontSizes is not empty', () {
      expect(SettingsProvider.fontSizes, isNotEmpty);
      expect(SettingsProvider.fontSizes['Medium'], 15.0);
    });
  });

  group('multiple notifications', () {
    test('setProviderApiKey notifies', () async {
      final settings = SettingsProvider();
      int count = 0;
      settings.addListener(() => count++);

      await settings.setProviderApiKey(LlmProvider.openai, 'key');
      expect(count, 1);
    });

    test('setSearchApiKey notifies', () async {
      final settings = SettingsProvider();
      int count = 0;
      settings.addListener(() => count++);

      await settings.setSearchApiKey('key');
      expect(count, 1);
    });

    test('setServerChatGPTStatus notifies', () {
      final settings = SettingsProvider();
      int count = 0;
      settings.addListener(() => count++);

      settings.setServerChatGPTStatus(true, 'gpt-4o');
      expect(count, 1);
    });
  });
}
