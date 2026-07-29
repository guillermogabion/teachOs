import 'dart:async';

import 'package:teacheros/ai/generation/llm_runner.dart'; // TODO: point this at the actual path to llm_runner.dart in your project

import 'lesson_ai_client.dart';

/// Adapts the app's OnDeviceLlmRunner abstraction to LessonAiClient.
/// Not the live path today (AiServiceLessonAiClient is), but kept in
/// sync with the interface so it doesn't silently rot.
class OnDeviceLessonAiClient implements LessonAiClient {
  final OnDeviceLlmRunner _runner;
  final int maxTokens;
  final double temperature;
  bool _cancelRequested = false;

  OnDeviceLessonAiClient(
    this._runner, {
    this.maxTokens = 768,
    this.temperature = 0.3,
  });

  @override
  Future<String> generate(String prompt, {int? maxTokens}) async {
    if (!_runner.isLoaded) {
      await _runner.loadModel();
    }

    _cancelRequested = false;
    final effectiveMaxTokens = maxTokens ?? this.maxTokens;
    final buffer = StringBuffer();

    await for (final chunk in _runner.generateStream(
      prompt,
      maxTokens: effectiveMaxTokens,
      temperature: temperature,
    )) {
      if (_cancelRequested) {
        throw const LessonGenerationCancelledException();
      }
      buffer.write(chunk);
    }

    if (_cancelRequested) {
      throw const LessonGenerationCancelledException();
    }

    return buffer.toString();
  }

  @override
  void cancel() {
    _cancelRequested = true;
    // Runner's own cancel() only stops tokens reaching us (see its
    // doc comment) — fire-and-forget is fine, we don't need to await it.
    unawaited(_runner.cancel());
  }
}
