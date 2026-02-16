import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config.dart';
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
                final isServerProvided = provider == LlmProvider.openai && settings.serverChatGPTEnabled;
                final apiKey = settings.getApiKey(provider);
                final model = isServerProvided && settings.serverChatGPTModel.isNotEmpty
                    ? settings.serverChatGPTModel
                    : settings.getModel(provider);
                return ExpansionTile(
                  leading: Icon(
                    isOllama ? Icons.computer : Icons.smart_toy,
                    color: isConfigured ? Colors.green : Colors.grey,
                  ),
                  title: Row(
                    children: [
                      Text(LlmConfig.agentName(provider)),
                      if (isServerProvided) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.blue.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Server',
                            style: TextStyle(fontSize: 11, color: Colors.blue, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    isServerProvided
                        ? 'Server-provided ($model)'
                        : isConfigured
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
                    if (isServerProvided)
                      const ListTile(
                        leading: Icon(Icons.cloud_done, color: Colors.blue),
                        title: Text('Server-provided'),
                        subtitle: Text('ChatGPT is handled by the server. Your API key below is optional (fallback).'),
                      ),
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
                        title: Text(isServerProvided ? 'API Key (optional fallback)' : 'API Key'),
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
              const _SectionHeader('Web Search'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.withValues(alpha: 0.2)),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.travel_explore, size: 18, color: Colors.orange),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Enable AI agents to search the web for real-time information. '
                          'Requires a Google Custom Search API key and Search Engine ID.',
                          style: TextStyle(fontSize: 12.5, color: Colors.orange),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              ListTile(
                leading: Icon(
                  Icons.travel_explore,
                  color: settings.isWebSearchEnabled ? Colors.green : Colors.grey,
                ),
                title: const Text('Web Search'),
                subtitle: Text(settings.isWebSearchEnabled
                    ? 'Enabled'
                    : 'Not configured'),
                trailing: settings.isWebSearchEnabled
                    ? const Icon(Icons.check_circle, color: Colors.green, size: 20)
                    : null,
              ),
              ListTile(
                leading: const Icon(Icons.key),
                title: const Text('Google API Key'),
                subtitle: Text(settings.searchApiKey.isEmpty
                    ? 'Not set'
                    : '\u2022' * 8 + settings.searchApiKey.substring(
                        (settings.searchApiKey.length - 4).clamp(0, settings.searchApiKey.length))),
                onTap: () => _showSearchApiKeyDialog(context, settings),
              ),
              ListTile(
                leading: const Icon(Icons.search),
                title: const Text('Search Engine ID'),
                subtitle: Text(settings.searchEngineId.isEmpty
                    ? 'Not set'
                    : settings.searchEngineId),
                onTap: () => _showSearchEngineIdDialog(context, settings),
              ),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('Setup Guide'),
                subtitle: const Text('Create a Programmable Search Engine'),
                onTap: () => launchUrl(
                  Uri.parse('https://programmablesearchengine.google.com/'),
                  mode: LaunchMode.externalApplication,
                ),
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

  static String get _ollamaDefaultEndpoint {
    final serverHost = Uri.parse(AppConfig.baseUrl).host;
    return 'http://$serverHost:11434';
  }

  void _showOllamaEndpointDialog(BuildContext context, SettingsProvider settings) {
    final controller = TextEditingController(
      text: settings.ollamaEndpoint.isEmpty ? _ollamaDefaultEndpoint : settings.ollamaEndpoint,
    );
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ollama Endpoint'),
        content: TextField(
          controller: controller,
          decoration: InputDecoration(
            hintText: _ollamaDefaultEndpoint,
            border: const OutlineInputBorder(),
          ),
          keyboardType: TextInputType.url,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (settings.ollamaEndpoint.isNotEmpty)
            TextButton(
              onPressed: () {
                settings.setOllamaEndpoint('');
                Navigator.pop(context);
              },
              child: const Text('Remove', style: TextStyle(color: Colors.red)),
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
                  // Auto-set Ollama endpoint if not configured
                  if (provider == LlmProvider.ollama && settings.ollamaEndpoint.isEmpty) {
                    settings.setOllamaEndpoint(_ollamaDefaultEndpoint);
                  }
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

  void _showSearchApiKeyDialog(BuildContext context, SettingsProvider settings) {
    final controller = TextEditingController(text: settings.searchApiKey);
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Google API Key'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  hintText: 'Enter your Google API key',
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
                settings.setSearchApiKey(controller.text.trim());
                Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  void _showSearchEngineIdDialog(BuildContext context, SettingsProvider settings) {
    final controller = TextEditingController(text: settings.searchEngineId);
    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: const Text('Search Engine ID'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  hintText: 'e.g. a1b2c3d4e5f6g7h8i',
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
                    label: const Text('Remove', style: TextStyle(color: Colors.red)),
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
                settings.setSearchEngineId(controller.text.trim());
                Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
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
