/// Abstraction over something that turns a prompt into generated text on
/// this device. The RAG/prompt-building layers above only ever talk to
/// this interface, never to llama.cpp directly, so swapping the backend
/// (different binding, different model, different quantization) never
/// touches Module 6/7 code.
///
/// If you already have an OnDeviceLlmRunner interface from the teaching
/// assistant feature, rename this to match its exact shape. This is a
/// reasonable default, not a hard requirement — the FakeLlmRunner stub
/// you built earlier should implement whichever version you settle on.
///
/// NOTE: generateStream() just gained an optional [stopSequences] param
/// (see QuestionGenerator's fix for over-generation) — if you have any
/// OTHER implementer of this interface besides OllamaLlmRunner (e.g. that
/// FakeLlmRunner stub), it needs this same optional parameter added to
/// its override or it won't compile against this interface anymore.
abstract class OnDeviceLlmRunner {
  bool get isLoaded;

  /// Loads the model into memory. Safe to call again if already loaded.
  /// Reports progress while the model file is read or mapped.
  /// A 0.5B GGUF on a low-end phone can take a few seconds to load.
  Future<void> loadModel({void Function(double progress)? onProgress});

  /// Streams generated text as it's produced. Always prefer this over a
  /// single future that returns a string for anything UI-facing — a 0.5B
  /// model on a low-end phone can take 10–30+ seconds for a full quiz, and
  /// spinner for that long reads as broken.
  ///
  /// [stopSequences], when supported by the backend, tells it to halt
  /// generation the instant one of these strings is produced — this is a
  /// native, server-side stop (immediate) rather than a client-side
  /// "notice output and cancel" (which always overshoots by at least the
  /// network round-trip). Implementations that can't support this natively
  /// should just ignore it — callers already keep their own client-side
  /// early-stop logic as a backstop.
  Stream<String> generateStream(
    String prompt, {
    int maxTokens = 512,
    double temperature = 0.3,
    List<String>? stopSequences,
  });

  /// Cancels an in-flight generation, if any.
  Future<void> cancel();

  Future<void> unloadModel();
}
