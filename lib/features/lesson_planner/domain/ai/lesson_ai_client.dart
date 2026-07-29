/// Abstraction over "send this prompt to the local model, get text back".
///
/// I don't know which inference engine TeacherOS uses to run Qwen 3B
/// on-device (llama.cpp via FFI, MLC-LLM, ONNX Runtime, etc.), so this
/// interface keeps the lesson planner logic completely decoupled from
/// that choice. Wire up one implementation of this against whatever
/// you're already using elsewhere in the app for on-device inference,
/// and everything in this feature works unchanged.
abstract class LessonAiClient {
  /// Sends [prompt] to the model and returns its raw text response.
  /// Implementations should NOT attempt any JSON parsing/cleanup here —
  /// that's handled by LessonSectionJsonParser so it stays testable
  /// independent of the actual model.
  ///
  /// If [cancel] is called while this is in flight, implementations
  /// must make this Future complete with a
  /// [LessonGenerationCancelledException] rather than returning
  /// partial/truncated text — otherwise callers can't tell a
  /// cancellation apart from malformed model output.
  Future<String> generate(String prompt, {int? maxTokens});

  /// Requests that whatever generate() call is currently in flight stop
  /// as soon as possible. Fire-and-forget: implementations that can't
  /// truly interrupt the underlying engine (e.g. a native inference call
  /// with no cancel hook) should still stop forwarding output to the
  /// caller and throw from generate() — even if the engine keeps
  /// running underneath. Safe to call with nothing in flight (no-op).
  void cancel();
}

/// Thrown by [LessonAiClient.generate] when [LessonAiClient.cancel] was
/// called while that generation was in flight. Kept distinct from any
/// other exception generate() might throw so callers can treat "the
/// user gave up on this" completely differently from "the model/network
/// failed" — the former should never be retried.
class LessonGenerationCancelledException implements Exception {
  const LessonGenerationCancelledException();

  @override
  String toString() => 'Lesson generation was cancelled.';
}
