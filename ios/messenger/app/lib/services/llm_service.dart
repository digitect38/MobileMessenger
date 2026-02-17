import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/llm_config.dart';

class LlmException implements Exception {
  final String message;
  LlmException(this.message);
  @override
  String toString() => message;
}

abstract class ILlmService {
  Stream<String> getCompletionStream({
    required LlmProvider provider,
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
    String? endpoint,
  });

  Future<String> getCompletion({
    required LlmProvider provider,
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
  });

  Future<String> generateImage({
    required String apiKey,
    required String prompt,
    String size,
  });

  Future<String> generateImageGemini({
    required String apiKey,
    required String prompt,
  });

  Future<String> createVideo({
    required String apiKey,
    required String prompt,
    int seconds,
    String size,
  });

  Future<Map<String, dynamic>> getVideoStatus({
    required String apiKey,
    required String videoId,
  });

  Future<String> downloadVideo({
    required String apiKey,
    required String videoId,
  });

  Future<String> createVideoGemini({
    required String apiKey,
    required String prompt,
  });

  Future<Map<String, dynamic>> getVideoStatusGemini({
    required String apiKey,
    required String operationName,
  });

  Future<String> downloadVideoGemini({
    required String apiKey,
    required String videoUri,
  });
}

class LlmService implements ILlmService {
  @override
  Stream<String> getCompletionStream({
    required LlmProvider provider,
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
    String? endpoint,
  }) {
    switch (provider) {
      case LlmProvider.openai:
        return _streamOpenAI(apiKey, model, messages);
      case LlmProvider.anthropic:
        return _streamAnthropic(apiKey, model, messages);
      case LlmProvider.gemini:
        return _streamGemini(apiKey, model, messages);
      case LlmProvider.grok:
        return _streamGrok(apiKey, model, messages);
      case LlmProvider.ollama:
        return _streamOllama(endpoint ?? 'http://localhost:11434', model, messages);
    }
  }

  @override
  Future<String> getCompletion({
    required LlmProvider provider,
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
  }) async {
    final buffer = StringBuffer();
    await for (final chunk in getCompletionStream(
      provider: provider,
      apiKey: apiKey,
      model: model,
      messages: messages,
    )) {
      buffer.write(chunk);
    }
    return buffer.toString();
  }

  // OpenAI streaming
  Stream<String> _streamOpenAI(
      String apiKey, String model, List<Map<String, String>> messages) async* {
    yield* _streamOpenAICompatible(
      url: 'https://api.openai.com/v1/chat/completions',
      apiKey: apiKey,
      model: model,
      messages: messages,
    );
  }

  // Grok streaming (OpenAI-compatible)
  Stream<String> _streamGrok(
      String apiKey, String model, List<Map<String, String>> messages) async* {
    yield* _streamOpenAICompatible(
      url: 'https://api.x.ai/v1/chat/completions',
      apiKey: apiKey,
      model: model,
      messages: messages,
    );
  }

  // Ollama streaming (OpenAI-compatible, no auth needed)
  Stream<String> _streamOllama(
      String endpoint, String model, List<Map<String, String>> messages) async* {
    yield* _streamOpenAICompatible(
      url: '$endpoint/v1/chat/completions',
      apiKey: '',
      model: model,
      messages: messages,
    );
  }

  // Shared OpenAI-compatible streaming (OpenAI, Grok & Ollama)
  Stream<String> _streamOpenAICompatible({
    required String url,
    required String apiKey,
    required String model,
    required List<Map<String, String>> messages,
  }) async* {
    final request = http.Request('POST', Uri.parse(url));
    request.headers['Content-Type'] = 'application/json';
    if (apiKey.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $apiKey';
    }
    request.body = jsonEncode({
      'model': model,
      'messages': messages,
      'stream': true,
    });

    final client = http.Client();
    try {
      final response = await client.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        throw LlmException('API error ${response.statusCode}: $body');
      }
      yield* _parseSSE(response.stream, _extractOpenAIDelta);
    } finally {
      client.close();
    }
  }

  // Anthropic streaming
  Stream<String> _streamAnthropic(
      String apiKey, String model, List<Map<String, String>> messages) async* {
    // Separate system message from conversation
    String? systemPrompt;
    final conversationMessages = <Map<String, String>>[];
    for (final msg in messages) {
      if (msg['role'] == 'system') {
        systemPrompt = msg['content'];
      } else {
        conversationMessages.add(msg);
      }
    }

    final request = http.Request(
        'POST', Uri.parse('https://api.anthropic.com/v1/messages'));
    request.headers.addAll({
      'Content-Type': 'application/json',
      'x-api-key': apiKey,
      'anthropic-version': '2023-06-01',
    });
    final body = <String, dynamic>{
      'model': model,
      'max_tokens': 4096,
      'messages': conversationMessages,
      'stream': true,
    };
    if (systemPrompt != null) {
      body['system'] = systemPrompt;
    }
    request.body = jsonEncode(body);

    final client = http.Client();
    try {
      final response = await client.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        final respBody = await response.stream.bytesToString();
        throw LlmException('API error ${response.statusCode}: $respBody');
      }
      yield* _parseSSE(response.stream, _extractAnthropicDelta);
    } finally {
      client.close();
    }
  }

  // Gemini streaming
  Stream<String> _streamGemini(
      String apiKey, String model, List<Map<String, String>> messages) async* {
    // Convert messages to Gemini format
    String? systemInstruction;
    final contents = <Map<String, dynamic>>[];
    for (final msg in messages) {
      if (msg['role'] == 'system') {
        systemInstruction = msg['content'];
        continue;
      }
      contents.add({
        'role': msg['role'] == 'assistant' ? 'model' : 'user',
        'parts': [
          {'text': msg['content']}
        ],
      });
    }

    final url =
        'https://generativelanguage.googleapis.com/v1beta/models/$model:streamGenerateContent?alt=sse&key=$apiKey';
    final request = http.Request('POST', Uri.parse(url));
    request.headers['Content-Type'] = 'application/json';
    final body = <String, dynamic>{'contents': contents};
    if (systemInstruction != null) {
      body['systemInstruction'] = {
        'parts': [
          {'text': systemInstruction}
        ]
      };
    }
    request.body = jsonEncode(body);

    final client = http.Client();
    try {
      final response = await client.send(request).timeout(const Duration(seconds: 30));
      if (response.statusCode != 200) {
        final respBody = await response.stream.bytesToString();
        throw LlmException('API error ${response.statusCode}: $respBody');
      }
      yield* _parseSSE(response.stream, _extractGeminiDelta);
    } finally {
      client.close();
    }
  }

  // SSE parser shared across providers
  Stream<String> _parseSSE(
    Stream<List<int>> byteStream,
    String? Function(Map<String, dynamic>) extractor,
  ) async* {
    final buffer = StringBuffer();
    await for (final chunk in byteStream.transform(utf8.decoder)) {
      buffer.write(chunk);
      final text = buffer.toString();
      final lines = text.split('\n');
      // Keep the last potentially incomplete line in the buffer
      buffer.clear();
      buffer.write(lines.last);

      for (var i = 0; i < lines.length - 1; i++) {
        final line = lines[i].trim();
        if (line.isEmpty || line.startsWith(':')) continue;
        if (line == 'data: [DONE]') return;
        if (line.startsWith('data: ')) {
          final jsonStr = line.substring(6);
          try {
            final data = jsonDecode(jsonStr) as Map<String, dynamic>;
            final content = extractor(data);
            if (content != null && content.isNotEmpty) {
              yield content;
            }
          } catch (_) {
            // Skip malformed JSON chunks
          }
        }
      }
    }
  }

  // Extract text delta from OpenAI/Grok Chat Completions SSE chunk
  String? _extractOpenAIDelta(Map<String, dynamic> data) {
    final choices = data['choices'] as List?;
    if (choices == null || choices.isEmpty) return null;
    final delta = choices[0]['delta'] as Map<String, dynamic>?;
    return delta?['content'] as String?;
  }

  // Extract text delta from Anthropic SSE chunk
  String? _extractAnthropicDelta(Map<String, dynamic> data) {
    final type = data['type'] as String?;
    if (type == 'content_block_delta') {
      final delta = data['delta'] as Map<String, dynamic>?;
      return delta?['text'] as String?;
    }
    return null;
  }

  // Extract text delta from Gemini SSE chunk
  String? _extractGeminiDelta(Map<String, dynamic> data) {
    final candidates = data['candidates'] as List?;
    if (candidates == null || candidates.isEmpty) return null;
    final content = candidates[0]['content'] as Map<String, dynamic>?;
    final parts = content?['parts'] as List?;
    if (parts == null || parts.isEmpty) return null;
    return parts[0]['text'] as String?;
  }

  // Gemini Imagen image generation
  @override
  Future<String> generateImageGemini({
    required String apiKey,
    required String prompt,
  }) async {
    final response = await http.post(
      Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/imagen-4.0-generate-001:predict'),
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey,
      },
      body: jsonEncode({
        'instances': [{'prompt': prompt}],
        'parameters': {'sampleCount': 1},
      }),
    );

    if (response.statusCode != 200) {
      throw LlmException('Imagen error ${response.statusCode}: ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final predictions = data['predictions'] as List;
    final base64Image = predictions[0]['bytesBase64Encoded'] as String;
    final mimeType = (predictions[0]['mimeType'] as String?) ?? 'image/png';

    final ext = mimeType.contains('jpeg') || mimeType.contains('jpg') ? 'jpg' : 'png';
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/imagen_${DateTime.now().millisecondsSinceEpoch}.$ext');
    await file.writeAsBytes(base64Decode(base64Image));
    return file.path;
  }

  // Gemini Veo video generation - step 1: create job
  @override
  Future<String> createVideoGemini({
    required String apiKey,
    required String prompt,
  }) async {
    final response = await http.post(
      Uri.parse('https://generativelanguage.googleapis.com/v1beta/models/veo-2.0-generate-001:predictLongRunning'),
      headers: {
        'Content-Type': 'application/json',
        'x-goog-api-key': apiKey,
      },
      body: jsonEncode({
        'instances': [{'prompt': prompt}],
        'parameters': {'aspectRatio': '16:9'},
      }),
    );

    if (response.statusCode != 200) {
      throw LlmException('Veo error ${response.statusCode}: ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return data['name'] as String;
  }

  // Gemini Veo video generation - step 2: poll status
  @override
  Future<Map<String, dynamic>> getVideoStatusGemini({
    required String apiKey,
    required String operationName,
  }) async {
    final response = await http.get(
      Uri.parse('https://generativelanguage.googleapis.com/v1beta/$operationName'),
      headers: {'x-goog-api-key': apiKey},
    );

    if (response.statusCode != 200) {
      throw LlmException('Veo status error ${response.statusCode}: ${response.body}');
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  // Gemini Veo video generation - step 3: download video from URI
  @override
  Future<String> downloadVideoGemini({
    required String apiKey,
    required String videoUri,
  }) async {
    final uri = Uri.parse(videoUri);
    final finalUri = uri.replace(queryParameters: {...uri.queryParameters, 'key': apiKey});
    final response = await http.get(finalUri);

    if (response.statusCode != 200) {
      throw LlmException('Veo download error ${response.statusCode}');
    }

    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/veo_${DateTime.now().millisecondsSinceEpoch}.mp4');
    await file.writeAsBytes(response.bodyBytes);
    return file.path;
  }

  // DALL-E image generation
  @override
  Future<String> generateImage({
    required String apiKey,
    required String prompt,
    String size = '1024x1024',
  }) async {
    final response = await http.post(
      Uri.parse('https://api.openai.com/v1/images/generations'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $apiKey',
      },
      body: jsonEncode({
        'model': 'dall-e-3',
        'prompt': prompt,
        'n': 1,
        'size': size,
        'response_format': 'url',
      }),
    );

    if (response.statusCode != 200) {
      throw LlmException('DALL-E error ${response.statusCode}: ${response.body}');
    }

    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final images = data['data'] as List;
    return images[0]['url'] as String;
  }

  // Sora video generation - step 1: create job
  @override
  Future<String> createVideo({
    required String apiKey,
    required String prompt,
    int seconds = 5,
    String size = '1280x720',
  }) async {
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('https://api.openai.com/v1/videos'),
    );
    request.headers['Authorization'] = 'Bearer $apiKey';
    request.fields['prompt'] = prompt;
    request.fields['model'] = 'sora-2-pro';
    request.fields['size'] = size;
    request.fields['seconds'] = seconds.toString();

    final response = await request.send();
    final body = await response.stream.bytesToString();

    if (response.statusCode != 200 && response.statusCode != 201) {
      throw LlmException('Sora error ${response.statusCode}: $body');
    }

    final data = jsonDecode(body) as Map<String, dynamic>;
    return data['id'] as String;
  }

  // Sora video generation - step 2: poll status
  @override
  Future<Map<String, dynamic>> getVideoStatus({
    required String apiKey,
    required String videoId,
  }) async {
    final response = await http.get(
      Uri.parse('https://api.openai.com/v1/videos/$videoId'),
      headers: {'Authorization': 'Bearer $apiKey'},
    );

    if (response.statusCode != 200) {
      throw LlmException('Sora status error ${response.statusCode}: ${response.body}');
    }

    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  // Sora video generation - step 3: download completed video
  @override
  Future<String> downloadVideo({
    required String apiKey,
    required String videoId,
  }) async {
    final request = http.Request(
      'GET',
      Uri.parse('https://api.openai.com/v1/videos/$videoId/content'),
    );
    request.headers['Authorization'] = 'Bearer $apiKey';

    final client = http.Client();
    try {
      final response = await client.send(request);
      if (response.statusCode != 200) {
        final body = await response.stream.bytesToString();
        throw LlmException('Sora download error ${response.statusCode}: $body');
      }

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/sora_$videoId.mp4');
      final sink = file.openWrite();
      await response.stream.pipe(sink);
      await sink.close();
      return file.path;
    } finally {
      client.close();
    }
  }
}
