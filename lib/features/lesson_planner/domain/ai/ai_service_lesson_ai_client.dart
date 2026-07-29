import 'dart:async';

// TODO: adjust this import to wherever ai_service.dart and
// generation_config.dart actually live in your project structure --
// assumed flat lib/ai/ folder based on ai_engine_test_screen.dart's
// relative imports. Fix if that's wrong.
import 'package:teacheros/ai/ai_service.dart';
import 'package:teacheros/ai/generation_config.dart';

import 'lesson_ai_client.dart';

/// Adapts TeacherOS's real on-device inference singleton (AIService,
/// wrapping AIEngine/llama_cpp_dart) to the narrow LessonAiClient
/// interface the lesson planner expects.
///
/// This replaces OnDeviceLessonAiClient + OllamaLlmRunner, which this
/// feature was originally built against as placeholders -- TeacherOS's
/// actual inference path is AIService.instance, not an OnDeviceLlmRunner.
///
/// AIService.generate() has no cancellation hook of its own -- it's a
/// single Future<String>, not a stream, so there's nothing to stop
/// mid-flight the way OllamaLlmRunner could stop forwarding stream
/// chunks. cancel() here instead races the in-flight call against a
/// cancellation signal: if cancel() fires first, generate() throws
/// LessonGenerationCancelledException immediately even though the
/// underlying AIService call keeps running to completion underneath
/// (its eventual result is just discarded). This matches the "can't
/// truly interrupt the underlying engine" case the interface doc
/// explicitly allows for.
class AiServiceLessonAiClient implements LessonAiClient {
  final AIService _service;
  Completer<void>? _cancelSignal;

  AiServiceLessonAiClient([AIService? service])
    : _service = service ?? AIService.instance;

  @override
  Future<String> generate(String prompt, {int? maxTokens}) async {
    final cancelSignal = Completer<void>();
    _cancelSignal = cancelSignal;

    final generation = _service.generate(
      prompt,
      config: maxTokens != null ? GenerationConfig(maxTokens: maxTokens) : null,
    );

    final wasCancelled = await Future.any<bool>([
      generation.then((_) => false),
      cancelSignal.future.then((_) => true),
    ]);

    if (wasCancelled) {
      throw const LessonGenerationCancelledException();
    }

    // Not cancelled, so this is just the already-computed value (or, if
    // AIService.generate() threw, this rethrows that original error).
    return generation;
  }

  @override
  void cancel() {
    final signal = _cancelSignal;
    if (signal != null && !signal.isCompleted) {
      signal.complete();
    }
  }
}
