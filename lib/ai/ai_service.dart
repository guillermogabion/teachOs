import 'dart:async';

import 'ai_engine.dart';
import 'generation_config.dart';
import 'model_asset_loader.dart';
import 'generation/llm_runner.dart';

/// The single entry point every AI feature in TeachOS talks to.
///
/// Lesson Planner, Quiz Generator, Question Builder, and RAG all call
/// through here — never through [AIEngine] directly, and never through
/// llama_cpp_dart directly. This keeps every caller ignorant of which
/// inference engine or model is running underneath.
class AIService {
  AIService._internal();
  static final AIService instance = AIService._internal();

  final AIEngine _engine = AIEngine.instance;
  bool _initializing = false;

  bool get isReady => _engine.isInitialized;

  /// Call once during app startup (e.g. in a splash/init screen), not
  /// on-demand from a feature screen. Safe to call more than once —
  /// later calls are a no-op while already initialized.
  Future<void> initialize({
    GenerationConfig config = const GenerationConfig(),
  }) async {
    if (_engine.isInitialized || _initializing) return;
    _initializing = true;
    try {
      final modelPath = await ModelAssetLoader.ensureModelOnDisk();
      await _engine.initialize(modelPath: modelPath, config: config);
    } finally {
      _initializing = false;
    }
  }

  /// Non-streaming generation. Prefer [streamGenerate] for anything
  /// user-facing — this exists for background/batch use (e.g.
  /// generating a full quiz to save to the database in one shot).
  Future<String> generate(String prompt, {GenerationConfig? config}) {
    _assertReady();
    return _engine.generate(prompt, config: config);
  }

  /// Streaming generation for chat-style UI. Callers should update the
  /// UI incrementally as tokens arrive rather than waiting for done.
  Stream<String> streamGenerate(String prompt, {GenerationConfig? config}) {
    _assertReady();
    return _engine.streamGenerate(prompt, config: config);
  }

  /// Frees the model from memory. Use for low-memory conditions —
  /// not routinely between screens, since reloading is expensive.
  Future<void> unload() => _engine.unload();

  /// Full shutdown — call once from the app's dispose/exit path.
  Future<void> dispose() => _engine.dispose();

  void _assertReady() {
    if (!_engine.isInitialized) {
      throw StateError(
        'AIService.initialize() has not completed. '
        'Call it during app startup before generating.',
      );
    }
  }
}

/// Fully offline OnDeviceLlmRunner adapter over [AIService] — no network
/// calls of any kind, since AIService/AIEngine run the bundled GGUF model
/// on-device via llama_cpp_dart. Use this wherever OllamaLlmRunner was
/// only ever standing in for testing convenience; this is the one that
/// works with no wifi/LAN/Ollama server present.
class LlamaCppLlmRunner implements OnDeviceLlmRunner {
  LlamaCppLlmRunner({GenerationConfig config = const GenerationConfig()})
    : _config = config;

  final GenerationConfig _config;
  final AIService _service = AIService.instance;

  bool _cancelRequested = false;

  @override
  bool get isLoaded => _service.isReady;

  @override
  Future<void> loadModel({void Function(double progress)? onProgress}) async {
    if (_service.isReady) {
      onProgress?.call(1.0);
      return;
    }
    // AIService.initialize() copies the bundled GGUF to disk on first run
    // and loads it into the native engine — no HTTP involved. There's no
    // native progress callback wired up yet, so this reports a single
    // "in progress" tick rather than real percentages.
    onProgress?.call(0.2);
    await _service.initialize(config: _config);
    onProgress?.call(1.0);
  }

  @override
  Stream<String> generateStream(
    String prompt, {
    int maxTokens = 512,
    double temperature = 0.3,
    List<String>? stopSequences,
  }) {
    if (!_service.isReady) {
      throw StateError('Call loadModel() before generateStream().');
    }

    _cancelRequested = false;
    final controller = StreamController<String>();
    unawaited(_run(controller, prompt, maxTokens, temperature, stopSequences));
    return controller.stream;
  }

  Future<void> _run(
    StreamController<String> controller,
    String prompt,
    int maxTokens,
    double temperature,
    List<String>? stopSequences,
  ) async {
    try {
      final cfg = _config.copyWith(
        maxTokens: maxTokens,
        temperature: temperature,
      );

      // Unlike Ollama's options.stop, AIEngine/GenerationConfig have no
      // native stop-sequence support today -- there's no server-side
      // halt to hook into here. This checks the accumulated output after
      // every token and stops forwarding further tokens once a stop
      // sequence appears, the same kind of client-side backstop
      // QuestionGenerator already uses for its own Q:-counting check.
      // The native call underneath still runs to completion regardless
      // (see cancel()'s note below) -- this only stops what reaches the
      // caller, it doesn't make llama.cpp itself stop early.
      final buffer = StringBuffer();
      await for (final token in _service.streamGenerate(prompt, config: cfg)) {
        if (_cancelRequested) break;

        buffer.write(token);
        controller.add(token);

        if (stopSequences != null && stopSequences.isNotEmpty) {
          final seen = buffer.toString();
          if (stopSequences.any(seen.contains)) {
            break;
          }
        }
      }
    } catch (error) {
      if (!controller.isClosed) controller.addError(error);
    } finally {
      if (!controller.isClosed) await controller.close();
    }
  }

  @override
  Future<void> cancel() async {
    // AIEngine has no mid-generation cancel hook today — this stops
    // tokens from reaching the UI, but the native call underneath still
    // runs to completion. Fine for now; revisit if AIEngine grows real
    // cancellation.
    _cancelRequested = true;
  }

  @override
  Future<void> unloadModel() async {
    await cancel();
    await _service.unload();
  }
}
