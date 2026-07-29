import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'llm_runner.dart';

/// Lightweight Ollama-backed implementation for local generation.
///
/// This keeps the app compatible with the existing OnDeviceLlmRunner
/// interface while avoiding the fragile native llama_cpp_dart setup.
/// The runner talks to a local Ollama instance over HTTP, so it works for
/// local development and testing without requiring native binaries.
class OllamaLlmRunner implements OnDeviceLlmRunner {
  OllamaLlmRunner({
    this.modelPath = 'qwen2.5:3b-instruct',
    this.baseUrl = 'http://10.107.29.236:11434',
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String modelPath;
  final String baseUrl;
  final http.Client _client;

  bool _isLoaded = false;
  bool _cancelRequested = false;

  @override
  bool get isLoaded => _isLoaded;

  @override
  Future<void> loadModel({void Function(double progress)? onProgress}) async {
    if (_isLoaded) {
      onProgress?.call(1.0);
      return;
    }

    onProgress?.call(0.2);
    final uri = Uri.parse('$baseUrl/api/tags');
    final response = await _client.get(uri);

    if (response.statusCode != 200) {
      throw HttpException(
        'Unable to reach Ollama at $uri (${response.statusCode})',
      );
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final models = body['models'] as List<dynamic>? ?? const [];
    final hasModel = models.any((model) {
      final name = model is Map<String, dynamic> ? model['name'] : null;
      return name is String && name == modelPath;
    });

    if (!hasModel) {
      throw StateError('Model "$modelPath" is not available in Ollama.');
    }

    _isLoaded = true;
    onProgress?.call(1.0);
  }

  @override
  Stream<String> generateStream(
    String prompt, {
    int maxTokens = 512,
    double temperature = 0.3,
    List<String>? stopSequences,
  }) {
    if (!_isLoaded) {
      throw StateError('Call loadModel() before generateStream().');
    }

    final controller = StreamController<String>();
    unawaited(
      _runGeneration(controller, prompt, maxTokens, temperature, stopSequences),
    );
    return controller.stream;
  }

  Future<void> _runGeneration(
    StreamController<String> controller,
    String prompt,
    int maxTokens,
    double temperature,
    List<String>? stopSequences,
  ) async {
    _cancelRequested = false;

    try {
      final uri = Uri.parse('$baseUrl/api/generate');
      final request = http.Request('POST', uri)
        ..headers['Content-Type'] = 'application/json';
      request.body = jsonEncode({
        'model': modelPath,
        'prompt': prompt,
        'stream': true,
        'options': {
          'num_predict': maxTokens,
          'temperature': temperature,
          // Ollama's default context window varies by model/modelfile and
          // isn't guaranteed to be large enough once QuestionGenerator
          // starts sending longer batch prompts (lesson slice + a
          // growing "already asked" reminder list + up to ~8 questions of
          // generation). 8192 comfortably covers that with room to spare
          // without being wastefully large for a LAN Ollama instance.
          'num_ctx': 8192,
          // Native, server-side stop: generation halts the instant one of
          // these strings is produced, rather than waiting for the client
          // to notice output and call cancel() over the network. This is
          // what actually fixes "asked for 5, got 20 in the raw output" —
          // QuestionGenerator's own marker-based check remains as a
          // client-side backstop for cases where the model doesn't honor
          // this (a few Ollama GitHub issues note stop sequences aren't
          // 100% reliable), but this is the fast path when it works.
          if (stopSequences != null && stopSequences.isNotEmpty)
            'stop': stopSequences,
        },
      });

      final response = await _client.send(request);
      if (response.statusCode != 200) {
        throw HttpException(
          'Generation request failed (${response.statusCode})',
        );
      }

      await for (final line
          in response.stream
              .transform(utf8.decoder)
              .transform(const LineSplitter())) {
        if (_cancelRequested) {
          break;
        }

        if (line.trim().isEmpty) {
          continue;
        }

        final decoded = jsonDecode(line) as Map<String, dynamic>;
        final chunk = decoded['response'] as String? ?? '';
        if (chunk.isNotEmpty) {
          controller.add(chunk);
        }
        if (decoded['done'] == true) {
          break;
        }
      }
    } catch (error) {
      if (!controller.isClosed) {
        controller.addError(error);
      }
    } finally {
      if (!controller.isClosed) {
        controller.close();
      }
    }
  }

  @override
  Future<void> cancel() async {
    _cancelRequested = true;
  }

  @override
  Future<void> unloadModel() async {
    await cancel();
    _isLoaded = false;
  }
}

/// Backward-compatible name for the old llama-based stub.
class LlamaCppLlmRunner extends OllamaLlmRunner {
  LlamaCppLlmRunner({required super.modelPath, super.baseUrl, super.client});
}
