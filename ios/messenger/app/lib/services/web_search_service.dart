import 'dart:convert';
import 'package:http/http.dart' as http;

class SearchResult {
  final String title;
  final String url;
  final String snippet;

  SearchResult({required this.title, required this.url, required this.snippet});
}

abstract class IWebSearchService {
  Future<String> searchAndExtract(
    String query, {
    required String apiKey,
    required String searchEngineId,
  });
}

class WebSearchService implements IWebSearchService {
  /// Search via Google Custom Search JSON API.
  /// Requires a Google Cloud API key and a Programmable Search Engine ID (cx).
  Future<List<SearchResult>> search(
    String query, {
    required String apiKey,
    required String searchEngineId,
    int count = 3,
  }) async {
    final uri = Uri.parse(
      'https://www.googleapis.com/customsearch/v1'
      '?key=$apiKey'
      '&cx=$searchEngineId'
      '&q=${Uri.encodeComponent(query)}'
      '&num=$count',
    );

    final response = await http.get(uri).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw Exception('Search API error ${response.statusCode}: ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final items = data['items'] as List? ?? [];

    return items.map((item) {
      final m = item as Map<String, dynamic>;
      return SearchResult(
        title: m['title'] as String? ?? '',
        url: m['link'] as String? ?? '',
        snippet: m['snippet'] as String? ?? '',
      );
    }).toList();
  }

  /// Fetch a web page and extract readable plain text.
  Future<String> fetchPageText(String url, {int maxChars = 3000}) async {
    try {
      final response = await http.get(
        Uri.parse(url),
        headers: {
          'User-Agent': 'Mozilla/5.0 (compatible; MessengerBot/1.0)',
          'Accept': 'text/html',
        },
      ).timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) return '';
      return _extractText(response.body, maxChars);
    } catch (_) {
      return '';
    }
  }

  /// Search the web and return a formatted context string with page contents.
  @override
  Future<String> searchAndExtract(
    String query, {
    required String apiKey,
    required String searchEngineId,
  }) async {
    final results = await search(
      query,
      apiKey: apiKey,
      searchEngineId: searchEngineId,
    );

    if (results.isEmpty) return 'No search results found for: $query';

    final buffer = StringBuffer();
    buffer.writeln('Web search results for: "$query"\n');

    for (var i = 0; i < results.length; i++) {
      final r = results[i];
      buffer.writeln('--- Result ${i + 1}: ${r.title} ---');
      buffer.writeln('URL: ${r.url}');
      buffer.writeln('Snippet: ${r.snippet}');

      final pageText = await fetchPageText(r.url);
      if (pageText.isNotEmpty) {
        buffer.writeln('Page content:\n$pageText');
      }
      buffer.writeln();
    }

    return buffer.toString();
  }

  /// Strip HTML tags and extract readable text.
  String _extractText(String html, int maxChars) {
    // Remove script and style blocks
    var text = html.replaceAll(
        RegExp(r'<script[^>]*>[\s\S]*?</script>', caseSensitive: false), '');
    text = text.replaceAll(
        RegExp(r'<style[^>]*>[\s\S]*?</style>', caseSensitive: false), '');
    text = text.replaceAll(
        RegExp(r'<nav[^>]*>[\s\S]*?</nav>', caseSensitive: false), '');
    text = text.replaceAll(
        RegExp(r'<footer[^>]*>[\s\S]*?</footer>', caseSensitive: false), '');

    // Remove all HTML tags
    text = text.replaceAll(RegExp(r'<[^>]+>'), ' ');

    // Decode common HTML entities
    text = text
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&#x27;', "'")
        .replaceAll('&#x2F;', '/');

    // Collapse whitespace
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();

    // Truncate
    if (text.length > maxChars) {
      text = text.substring(0, maxChars);
    }

    return text;
  }
}
