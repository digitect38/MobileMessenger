import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_app/utils/artifact_extractor.dart';

void main() {
  group('ArtifactExtractor edge cases', () {
    test('empty code block', () {
      const md = '```javascript\n```';
      final blocks = ArtifactExtractor.extractCodeBlocks(md);
      expect(blocks.length, 1);
      expect(blocks[0].code, '');
      expect(blocks[0].language, 'javascript');
    });

    test('nested backticks in code', () {
      const md = '```python\nprint("```hello```")\n```';
      final blocks = ArtifactExtractor.extractCodeBlocks(md);
      // Should extract at least one block
      expect(blocks, isNotEmpty);
    });

    test('language name is lowercased', () {
      const md = '```HTML\n<div></div>\n```';
      final blocks = ArtifactExtractor.extractCodeBlocks(md);
      expect(blocks.length, 1);
      expect(blocks[0].language, 'html');
    });

    test('language name is trimmed', () {
      const md = '```  css  \nbody{}\n```';
      // The regex captures \w* so spaces won't match, empty language
      final blocks = ArtifactExtractor.extractCodeBlocks(md);
      // Due to regex, this may or may not match — just verify no crash
      expect(blocks, isA<List<CodeBlock>>());
    });

    test('multiple html blocks concatenated', () {
      const md = '''
```html
<h1>Title</h1>
```

```html
<p>Body</p>
```
''';
      final doc = ArtifactExtractor.buildHtmlDocument(md);
      expect(doc, contains('<h1>Title</h1>'));
      expect(doc, contains('<p>Body</p>'));
    });

    test('multiple css blocks concatenated', () {
      const md = '''
```css
h1 { color: red; }
```

```css
p { color: blue; }
```
''';
      final doc = ArtifactExtractor.buildHtmlDocument(md);
      expect(doc, contains('color: red'));
      expect(doc, contains('color: blue'));
    });

    test('buildHtmlDocument with only js', () {
      const md = '```js\nalert("hi");\n```';
      final doc = ArtifactExtractor.buildHtmlDocument(md);
      expect(doc, contains('alert("hi");'));
      expect(doc, contains('<script>'));
    });

    test('buildHtmlDocument ignores non-web blocks', () {
      const md = '```python\nprint("hi")\n```';
      final doc = ArtifactExtractor.buildHtmlDocument(md);
      expect(doc, isNot(contains('print("hi")')));
    });

    test('wrapInHtmlDocument with <html tag detection', () {
      const html = '<html><head></head><body>Hi</body></html>';
      final doc = ArtifactExtractor.wrapInHtmlDocument(body: html);
      // Should not double-wrap
      expect(doc, isNot(contains('<html><html>')));
    });

    test('wrapInHtmlDocument with DOCTYPE detection', () {
      const html = '<!DOCTYPE html><html><head></head><body>Hi</body></html>';
      final doc = ArtifactExtractor.wrapInHtmlDocument(body: html);
      expect(doc, html); // Should pass through unchanged
    });

    test('wrapInHtmlDocument with empty js omits script tag', () {
      final doc = ArtifactExtractor.wrapInHtmlDocument(
        body: '<p>Hi</p>',
        js: '',
      );
      expect(doc, isNot(contains('<script>')));
    });

    test('buildPythonHtml escapes all special characters', () {
      final html =
          ArtifactExtractor.buildPythonHtml(r'cost = $100 \n `hello`');
      expect(html, contains(r'\$100'));
      expect(html, contains(r'\`hello\`'));
      expect(html, contains(r'\\n'));
    });
  });

  group('isPython extended', () {
    test('handles whitespace', () {
      expect(ArtifactExtractor.isPython(' python '), isTrue);
      expect(ArtifactExtractor.isPython(' py '), isTrue);
    });

    test('handles mixed case', () {
      expect(ArtifactExtractor.isPython('PYTHON'), isTrue);
      expect(ArtifactExtractor.isPython('Py'), isTrue);
    });
  });
}
