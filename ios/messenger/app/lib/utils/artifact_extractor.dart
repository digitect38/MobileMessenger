class CodeBlock {
  final String language;
  final String code;

  const CodeBlock({required this.language, required this.code});
}

class ArtifactExtractor {
  static final _codeBlockRegex = RegExp(
    r'```(\w*)\n([\s\S]*?)```',
    multiLine: true,
  );

  static const _webLanguages = {'html', 'css', 'javascript', 'js'};

  static List<CodeBlock> extractCodeBlocks(String markdown) {
    final matches = _codeBlockRegex.allMatches(markdown);
    return matches.map((m) {
      final lang = (m.group(1) ?? '').toLowerCase().trim();
      final code = m.group(2) ?? '';
      return CodeBlock(language: lang, code: code);
    }).toList();
  }

  static bool hasWebArtifact(String markdown) {
    final blocks = extractCodeBlocks(markdown);
    return blocks.any((b) => _webLanguages.contains(b.language));
  }

  static bool hasMultiBlockArtifact(String markdown) {
    final blocks = extractCodeBlocks(markdown);
    final webBlocks = blocks.where((b) => _webLanguages.contains(b.language));
    return webBlocks.length > 1;
  }

  static String buildHtmlDocument(String markdown) {
    final blocks = extractCodeBlocks(markdown);

    String htmlContent = '';
    String cssContent = '';
    String jsContent = '';

    for (final block in blocks) {
      switch (block.language) {
        case 'html':
          htmlContent += '${block.code}\n';
          break;
        case 'css':
          cssContent += '${block.code}\n';
          break;
        case 'javascript':
        case 'js':
          jsContent += '${block.code}\n';
          break;
      }
    }

    return wrapInHtmlDocument(body: htmlContent, css: cssContent, js: jsContent);
  }

  static String wrapInHtmlDocument({
    required String body,
    String css = '',
    String js = '',
  }) {
    final trimmed = body.trim();

    if (trimmed.toLowerCase().contains('<!doctype') ||
        trimmed.toLowerCase().contains('<html')) {
      var result = body;
      if (css.isNotEmpty && result.contains('</head>')) {
        result = result.replaceFirst('</head>', '<style>$css</style></head>');
      }
      if (js.isNotEmpty && result.contains('</body>')) {
        result = result.replaceFirst('</body>', '<script>$js</script></body>');
      }
      return result;
    }

    return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    * { margin: 0; padding: 0; box-sizing: border-box; }
    body { font-family: -apple-system, BlinkMacSystemFont, sans-serif; padding: 16px; }
    $css
  </style>
</head>
<body>
  $body
  ${js.isNotEmpty ? '<script>$js</script>' : ''}
</body>
</html>''';
  }
}
