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
  static const _pythonLanguages = {'python', 'py'};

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

  static bool isPython(String language) {
    return _pythonLanguages.contains(language.trim().toLowerCase());
  }

  static String buildPythonHtml(String code) {
    final escaped = code
        .replaceAll('\\', '\\\\')
        .replaceAll('`', '\\`')
        .replaceAll('\$', '\\\$');
    return '''<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    * { margin: 0; padding: 0; box-sizing: border-box; }
    body { font-family: monospace; padding: 16px; background: #1e1e1e; color: #d4d4d4; }
    #status { color: #569cd6; margin-bottom: 12px; font-size: 14px; }
    #output { white-space: pre-wrap; word-wrap: break-word; font-size: 14px; line-height: 1.5; }
    .stdout { color: #d4d4d4; }
    .stderr { color: #f44747; }
    .result { color: #b5cea8; margin-top: 8px; padding-top: 8px; border-top: 1px solid #333; }
    .error { color: #f44747; font-weight: bold; }
    .plot { max-width: 100%; margin: 8px 0; border-radius: 4px; }
    .pkg { color: #569cd6; font-style: italic; }
  </style>
</head>
<body>
  <div id="status">Loading Python runtime...</div>
  <div id="output"></div>
  <script src="https://cdn.jsdelivr.net/pyodide/v0.27.4/full/pyodide.js"></script>
  <script>
    const output = document.getElementById('output');
    const status = document.getElementById('status');

    function addOutput(text, cls) {
      const span = document.createElement('span');
      span.className = cls;
      span.textContent = text;
      output.appendChild(span);
    }

    async function main() {
      try {
        status.textContent = 'Initializing Python...';
        const pyodide = await loadPyodide();

        // Install micropip for PyPI package installation
        await pyodide.loadPackage(['micropip']);

        // Redirect stdout/stderr
        pyodide.runPython(`
import sys
class OutputCapture:
    def __init__(self, cls):
        self.cls = cls
    def write(self, text):
        if text:
            from js import document
            span = document.createElement('span')
            span.className = self.cls
            span.textContent = text
            document.getElementById('output').appendChild(span)
    def flush(self):
        pass
sys.stdout = OutputCapture('stdout')
sys.stderr = OutputCapture('stderr')
`);

        const code = `$escaped`;

        // Auto-detect and install all imported packages
        status.textContent = 'Installing packages...';
        try {
          await pyodide.loadPackagesFromImports(code);
        } catch(e) {
          // Some packages need micropip instead
        }

        // Use micropip for any remaining packages
        // Parse import statements and try micropip for failures
        const importRegex = /^(?:import|from)\\s+(\\w+)/gm;
        let match;
        const pkgs = new Set();
        while ((match = importRegex.exec(code)) !== null) {
          pkgs.add(match[1]);
        }
        for (const pkg of pkgs) {
          try {
            pyodide.runPython(`import \${pkg}`);
          } catch(e) {
            try {
              addOutput(`Installing \${pkg}...\\n`, 'pkg');
              await pyodide.runPythonAsync(`
import micropip
await micropip.install('\${pkg}')
`);
            } catch(e2) {
              addOutput(`Could not install \${pkg}: \${e2.message}\\n`, 'stderr');
            }
          }
        }

        // Setup matplotlib if imported
        if (code.includes('matplotlib')) {
          try {
            pyodide.runPython(`
import matplotlib
matplotlib.use('AGG')
import matplotlib.pyplot as plt
plt.style.use('dark_background')
`);
          } catch(e) {}
        }

        status.textContent = 'Running...';
        const result = await pyodide.runPythonAsync(code);

        // Render matplotlib plots if any
        try {
          const hasPlot = pyodide.runPython(`
import matplotlib.pyplot as plt
len(plt.get_fignums()) > 0
`);
          if (hasPlot) {
            pyodide.runPython(`
import base64, io
for fig_num in plt.get_fignums():
    fig = plt.figure(fig_num)
    buf = io.BytesIO()
    fig.savefig(buf, format='png', dpi=150, bbox_inches='tight', facecolor='#1e1e1e')
    buf.seek(0)
    img_data = base64.b64encode(buf.read()).decode('utf-8')
    from js import document
    img = document.createElement('img')
    img.src = 'data:image/png;base64,' + img_data
    img.className = 'plot'
    document.getElementById('output').appendChild(img)
plt.close('all')
`);
          }
        } catch(e) {}

        if (result !== undefined && result !== null) {
          addOutput('\\n' + String(result), 'result');
        }
        status.textContent = 'Done';
      } catch(e) {
        addOutput(e.message, 'error');
        status.textContent = 'Error';
      }
    }
    main();
  </script>
</body>
</html>''';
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
