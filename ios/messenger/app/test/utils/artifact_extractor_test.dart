import 'package:flutter_test/flutter_test.dart';
import 'package:messenger_app/utils/artifact_extractor.dart';

void main() {
  group('ArtifactExtractor.extractCodeBlocks', () {
    test('extracts single code block', () {
      const markdown = '''Some text
```javascript
console.log("hello");
```
More text''';
      final blocks = ArtifactExtractor.extractCodeBlocks(markdown);

      expect(blocks.length, 1);
      expect(blocks[0].language, 'javascript');
      expect(blocks[0].code, 'console.log("hello");\n');
    });

    test('extracts multiple code blocks', () {
      const markdown = '''
```html
<div>Hello</div>
```

```css
body { color: red; }
```

```js
alert(1);
```''';
      final blocks = ArtifactExtractor.extractCodeBlocks(markdown);

      expect(blocks.length, 3);
      expect(blocks[0].language, 'html');
      expect(blocks[1].language, 'css');
      expect(blocks[2].language, 'js');
    });

    test('handles code block without language', () {
      const markdown = '''
```
plain code
```''';
      final blocks = ArtifactExtractor.extractCodeBlocks(markdown);

      expect(blocks.length, 1);
      expect(blocks[0].language, '');
      expect(blocks[0].code, 'plain code\n');
    });

    test('returns empty list for no code blocks', () {
      const markdown = 'Just plain text, no code blocks.';
      final blocks = ArtifactExtractor.extractCodeBlocks(markdown);
      expect(blocks, isEmpty);
    });
  });

  group('ArtifactExtractor.hasWebArtifact', () {
    test('returns true for html blocks', () {
      const md = '```html\n<div></div>\n```';
      expect(ArtifactExtractor.hasWebArtifact(md), isTrue);
    });

    test('returns true for css blocks', () {
      const md = '```css\nbody {}\n```';
      expect(ArtifactExtractor.hasWebArtifact(md), isTrue);
    });

    test('returns true for javascript blocks', () {
      const md = '```javascript\nalert(1);\n```';
      expect(ArtifactExtractor.hasWebArtifact(md), isTrue);
    });

    test('returns true for js blocks', () {
      const md = '```js\nalert(1);\n```';
      expect(ArtifactExtractor.hasWebArtifact(md), isTrue);
    });

    test('returns false for python blocks', () {
      const md = '```python\nprint("hi")\n```';
      expect(ArtifactExtractor.hasWebArtifact(md), isFalse);
    });

    test('returns false for no code blocks', () {
      expect(ArtifactExtractor.hasWebArtifact('no code'), isFalse);
    });
  });

  group('ArtifactExtractor.hasMultiBlockArtifact', () {
    test('returns true for multiple web blocks', () {
      const md = '```html\n<div></div>\n```\n```css\nbody{}\n```';
      expect(ArtifactExtractor.hasMultiBlockArtifact(md), isTrue);
    });

    test('returns false for single web block', () {
      const md = '```html\n<div></div>\n```';
      expect(ArtifactExtractor.hasMultiBlockArtifact(md), isFalse);
    });

    test('returns false for no web blocks', () {
      const md = '```python\nprint("hi")\n```\n```go\nfmt.Println()\n```';
      expect(ArtifactExtractor.hasMultiBlockArtifact(md), isFalse);
    });
  });

  group('ArtifactExtractor.buildHtmlDocument', () {
    test('combines html, css, and js blocks', () {
      const md = '''
```html
<h1>Hello</h1>
```

```css
h1 { color: red; }
```

```js
console.log("done");
```''';
      final doc = ArtifactExtractor.buildHtmlDocument(md);

      expect(doc, contains('<h1>Hello</h1>'));
      expect(doc, contains('h1 { color: red; }'));
      expect(doc, contains('console.log("done");'));
      expect(doc, contains('<!DOCTYPE html>'));
    });
  });

  group('ArtifactExtractor.isPython', () {
    test('recognizes python', () {
      expect(ArtifactExtractor.isPython('python'), isTrue);
      expect(ArtifactExtractor.isPython('py'), isTrue);
      expect(ArtifactExtractor.isPython('Python'), isTrue);
      expect(ArtifactExtractor.isPython('PY'), isTrue);
    });

    test('rejects non-python languages', () {
      expect(ArtifactExtractor.isPython('javascript'), isFalse);
      expect(ArtifactExtractor.isPython(''), isFalse);
      expect(ArtifactExtractor.isPython('dart'), isFalse);
    });
  });

  group('ArtifactExtractor.wrapInHtmlDocument', () {
    test('wraps body in full HTML document', () {
      final doc = ArtifactExtractor.wrapInHtmlDocument(
        body: '<p>Test</p>',
        css: 'p { color: blue; }',
        js: 'alert("hi");',
      );

      expect(doc, contains('<!DOCTYPE html>'));
      expect(doc, contains('<p>Test</p>'));
      expect(doc, contains('p { color: blue; }'));
      expect(doc, contains('alert("hi");'));
    });

    test('passes through full HTML documents', () {
      const html = '<!DOCTYPE html><html><head></head><body><p>Hi</p></body></html>';
      final doc = ArtifactExtractor.wrapInHtmlDocument(body: html);

      expect(doc, contains('<!DOCTYPE html>'));
      expect(doc, contains('<p>Hi</p>'));
    });

    test('injects css and js into existing full HTML', () {
      const html = '<html><head></head><body><p>Hi</p></body></html>';
      final doc = ArtifactExtractor.wrapInHtmlDocument(
        body: html,
        css: 'body { margin: 0; }',
        js: 'console.log("test");',
      );

      expect(doc, contains('<style>body { margin: 0; }</style>'));
      expect(doc, contains('<script>console.log("test");</script>'));
    });
  });

  group('ArtifactExtractor.buildPythonHtml', () {
    test('generates Pyodide runner HTML', () {
      final html = ArtifactExtractor.buildPythonHtml('print("hello")');
      expect(html, contains('pyodide'));
      expect(html, contains('print("hello")'));
      expect(html, contains('<!DOCTYPE html>'));
    });

    test('escapes special characters', () {
      final html = ArtifactExtractor.buildPythonHtml(r'cost = $100');
      expect(html, contains(r'cost = \$100'));
    });
  });
}
