import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/llm_config.dart';
import '../providers/settings_provider.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Consumer<SettingsProvider>(
        builder: (context, settings, _) {
          return ListView(
            children: [
              const _SectionHeader('Theme'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: SettingsProvider.themes.map((t) {
                    final isSelected = t.name == settings.themeName;
                    return GestureDetector(
                      onTap: () => settings.setTheme(t.name),
                      child: Column(
                        children: [
                          Container(
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              color: t.appBar,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected
                                    ? Colors.white
                                    : Colors.transparent,
                                width: 3,
                              ),
                              boxShadow: isSelected
                                  ? [
                                      BoxShadow(
                                        color: t.appBar.withValues(alpha: 0.5),
                                        blurRadius: 8,
                                        spreadRadius: 2,
                                      )
                                    ]
                                  : null,
                            ),
                            child: isSelected
                                ? const Icon(Icons.check,
                                    color: Colors.white, size: 28)
                                : null,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            t.name,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 8),
              const Divider(),
              const _SectionHeader('Font'),
              ListTile(
                leading: const Icon(Icons.font_download),
                title: const Text('Font Family'),
                subtitle: Text(settings.fontFamily),
                onTap: () => _showFontFamilyPicker(context, settings),
              ),
              ListTile(
                leading: const Icon(Icons.format_size),
                title: const Text('Font Size'),
                subtitle: Text(settings.fontSizeLabel),
                onTap: () => _showFontSizePicker(context, settings),
              ),
              const Divider(),
              const _SectionHeader('AI Agents'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.blue.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.blue.withValues(alpha: 0.2)),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline, size: 18, color: Colors.blue),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Each AI provider requires its own API key with paid credits. '
                          'Get your key from each provider\'s developer console.',
                          style: TextStyle(fontSize: 12.5, color: Colors.blue),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ...LlmProvider.values.map((provider) {
                final isConfigured = settings.isProviderConfigured(provider);
                final isOllama = provider == LlmProvider.ollama;
                final apiKey = settings.getApiKey(provider);
                final model = settings.getModel(provider);
                return ExpansionTile(
                  leading: Icon(
                    isOllama ? Icons.computer : Icons.smart_toy,
                    color: isConfigured ? Colors.green : Colors.grey,
                  ),
                  title: Text(LlmConfig.agentName(provider)),
                  subtitle: Text(
                    isConfigured
                        ? model
                        : 'Not configured',
                    style: TextStyle(
                      color: isConfigured ? null : Colors.grey,
                      fontSize: 13,
                    ),
                  ),
                  trailing: isConfigured
                      ? const Icon(Icons.check_circle, color: Colors.green, size: 20)
                      : null,
                  children: [
                    if (isOllama)
                      ListTile(
                        leading: const Icon(Icons.link),
                        title: const Text('Endpoint URL'),
                        subtitle: Text(settings.ollamaEndpoint.isEmpty
                            ? 'Not set'
                            : settings.ollamaEndpoint),
                        onTap: () => _showOllamaEndpointDialog(context, settings),
                      )
                    else
                      ListTile(
                        leading: const Icon(Icons.key),
                        title: const Text('API Key'),
                        subtitle: Text(apiKey.isEmpty
                            ? 'Not set'
                            : '\u2022' * 8 + apiKey.substring(
                                (apiKey.length - 4).clamp(0, apiKey.length))),
                        onTap: () => _showApiKeyDialog(context, settings, provider),
                      ),
                    ListTile(
                      leading: const Icon(Icons.model_training),
                      title: const Text('Model'),
                      subtitle: Text(model),
                      onTap: () => _showModelPicker(context, settings, provider),
                    ),
                    ListTile(
                      leading: const Icon(Icons.open_in_new),
                      title: Text(isOllama ? 'Browse Models' : 'Get API Key'),
                      subtitle: Text(isOllama
                          ? 'Ollama Model Library'
                          : '${LlmConfig.displayName(provider)} Developer Console'),
                      onTap: () => launchUrl(
                        Uri.parse(LlmConfig.consoleUrls[provider]!),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                  ],
                );
              }),
              ListTile(
                leading: const Icon(Icons.history),
                title: const Text('Context Messages'),
                subtitle: Text('${settings.llmContextCount} messages'),
                onTap: () => _showContextCountPicker(context, settings),
              ),
              const Divider(),
              const _SectionHeader('Preview'),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: settings.theme.otherBubble,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: settings.theme.seed),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hello! This is a preview.',
                        style: TextStyle(
                          fontFamily: settings.resolvedFontFamily,
                          fontSize: settings.fontSize,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'The quick brown fox jumps over the lazy dog.',
                        style: TextStyle(
                          fontFamily: settings.resolvedFontFamily,
                          fontSize: settings.fontSize,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'ABCDEFG abcdefg 0123456789',
                        style: TextStyle(
                          fontFamily: settings.resolvedFontFamily,
                          fontSize: settings.fontSize,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showFontFamilyPicker(BuildContext context, SettingsProvider settings) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.7,
        minChildSize: 0.4,
        maxChildSize: 0.9,
        expand: false,
        builder: (context, scrollController) => Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Select Font',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ),
            Expanded(
              child: ListView.builder(
                controller: scrollController,
                itemCount: SettingsProvider.fontFamilies.length,
                itemBuilder: (context, index) {
                  final family = SettingsProvider.fontFamilies[index];
                  final isSelected = family == settings.fontFamily;
                  return ListTile(
                    title: Text(
                      family,
                      style: TextStyle(
                        fontFamily:
                            family == 'System Default' ? null : family,
                        fontWeight: isSelected ? FontWeight.w600 : null,
                      ),
                    ),
                    subtitle: Text(
                      'The quick brown fox',
                      style: TextStyle(
                        fontFamily:
                            family == 'System Default' ? null : family,
                        fontSize: 13,
                        color: Colors.grey,
                      ),
                    ),
                    trailing: isSelected
                        ? Icon(Icons.check,
                            color: settings.theme.appBar)
                        : null,
                    onTap: () {
                      settings.setFontFamily(family);
                      Navigator.pop(context);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showOllamaEndpointDialog(BuildContext context, SettingsProvider settings) {
    final controller = TextEditingController(text: settings.ollamaEndpoint);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ollama Endpoint'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            hintText: 'http://localhost:11434',
            border: OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              settings.setOllamaEndpoint(controller.text.trim());
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showApiKeyDialog(BuildContext context, SettingsProvider settings, LlmProvider provider) {
    final controller = TextEditingController(text: settings.getApiKey(provider));
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) => AlertDialog(
            title: Text('${LlmConfig.agentName(provider)} API Key'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: controller,
                  decoration: const InputDecoration(
                    hintText: 'Enter your API key',
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final data = await Clipboard.getData(Clipboard.kTextPlain);
                      if (data?.text != null) {
                        controller.text = data!.text!;
                        controller.selection = TextSelection.collapsed(
                            offset: controller.text.length);
                        setState(() {});
                      }
                    },
                    icon: const Icon(Icons.paste, size: 18),
                    label: const Text('Paste from Clipboard'),
                  ),
                ),
                if (controller.text.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: TextButton.icon(
                      onPressed: () {
                        controller.clear();
                        setState(() {});
                      },
                      icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                      label: const Text('Remove Key', style: TextStyle(color: Colors.red)),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () {
                  settings.setProviderApiKey(provider, controller.text.trim());
                  Navigator.pop(context);
                },
                child: const Text('Save'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _showModelPicker(BuildContext context, SettingsProvider settings, LlmProvider provider) {
    final models = LlmConfig.providerModels[provider] ?? [];
    final currentModel = settings.getModel(provider);
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('${LlmConfig.agentName(provider)} Model',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ),
            ...models.map((model) {
              final isSelected = model == currentModel;
              return ListTile(
                title: Text(
                  model,
                  style: TextStyle(
                      fontWeight: isSelected ? FontWeight.w600 : null),
                ),
                trailing: isSelected
                    ? Icon(Icons.check, color: settings.theme.appBar)
                    : null,
                onTap: () {
                  settings.setProviderModel(provider, model);
                  Navigator.pop(context);
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  void _showContextCountPicker(BuildContext context, SettingsProvider settings) {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Context Messages',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ),
            ...SettingsProvider.contextCounts.map((count) {
              final isSelected = count == settings.llmContextCount;
              return ListTile(
                title: Text(
                  '$count messages',
                  style: TextStyle(
                      fontWeight: isSelected ? FontWeight.w600 : null),
                ),
                trailing: isSelected
                    ? Icon(Icons.check, color: settings.theme.appBar)
                    : null,
                onTap: () {
                  settings.setLlmContextCount(count);
                  Navigator.pop(context);
                },
              );
            }),
          ],
        ),
      ),
    );
  }

  void _showFontSizePicker(BuildContext context, SettingsProvider settings) {
    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Select Font Size',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            ),
            ...SettingsProvider.fontSizes.entries.map((entry) {
              final isSelected = entry.value == settings.fontSize;
              return ListTile(
                title: Text(
                  entry.key,
                  style: TextStyle(
                    fontSize: entry.value,
                    fontWeight: isSelected ? FontWeight.w600 : null,
                  ),
                ),
                subtitle: Text('${entry.value.toInt()}px'),
                trailing: isSelected
                    ? Icon(Icons.check, color: settings.theme.appBar)
                    : null,
                onTap: () {
                  settings.setFontSize(entry.value);
                  Navigator.pop(context);
                },
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}
