import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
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
