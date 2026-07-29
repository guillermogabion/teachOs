import 'dart:async';
import 'package:llama_cpp_dart/llama_cpp_dart.dart';

import 'generation_config.dart';

/// The only file in TeachOS that is allowed to import llama_cpp_dart.
///
/// This is a thin, singleton wrapper around [LlamaEngine]/[EngineSession]
/// (the llama_cpp_dart 0.9.x rewrite — NOT the old LlamaParent/LlamaLoad
/// API). It owns the model lifecycle (load once, keep loaded, dispose on
/// exit) and exposes a small surface — [initialize], [generate],
/// [streamGenerate], [unload] — that mirrors the spec's native API shape,
/// so swapping the underlying engine later doesn't touch AIService or
/// anything above it.
class AIEngine {
  AIEngine._internal();
  static final AIEngine instance = AIEngine._internal();

  LlamaEngine? _engine;
  EngineSession? _session;
  bool _isInitialized = false;
  bool _isGenerating = false;

  bool get isInitialized => _isInitialized;
  bool get isGenerating => _isGenerating;

  /// Loads the GGUF model and spawns the worker isolate that runs inference.
  ///
  /// [modelPath] must point to a file in writable storage (app documents
  /// directory), not directly into APK assets — see ModelAssetLoader.
  ///
  /// [libraryPath] is the native lib to open. With the AAR installed on
  /// Android, the basename 'libllama.so' resolves automatically (the AAR's
  /// jniLibs make it findable) — you don't need an absolute path the way
  /// you would on desktop. Only change this if you add iOS/macOS support
  /// later (those use `LlamaEngine.spawnFromProcess` instead).
  ///
  /// [gpuLayers] goes straight into ModelParams; 0 keeps everything on CPU,
  /// which is the safe default until you've validated a GPU/NPU path on
  /// target devices.
  Future<void> initialize({
    required String modelPath,
    GenerationConfig config = const GenerationConfig(),
    String libraryPath = 'libllama.so',
    int gpuLayers = 30,
  }) async {
    if (_isInitialized) return;

    final modelParams = ModelParams(path: modelPath, gpuLayers: gpuLayers);

    final contextParams = ContextParams(nCtx: config.contextSize);

    _engine = await LlamaEngine.spawn(
      libraryPath: libraryPath,
      modelParams: modelParams,
      contextParams: contextParams,
    );

    // An initial session is created here just so isInitialized/isGenerating
    // checks have something to point at; streamGenerate() always disposes
    // and replaces it before actually generating (see below), so this one
    // is never used for real inference.
    _session = await _engine!.createSession();
    _isInitialized = true;
  }

  /// Runs generation and returns the full response once complete.
  ///
  /// For UI-facing streaming use [streamGenerate] instead — this
  /// buffers the whole response in memory before returning.
  Future<String> generate(String prompt, {GenerationConfig? config}) async {
    _assertInitialized();
    final buffer = StringBuffer();
    await for (final token in streamGenerate(prompt, config: config)) {
      buffer.write(token);
    }
    return buffer.toString();
  }

  /// Streams generated tokens as they arrive from the native engine.
  ///
  /// Only one generation should run at a time per engine instance —
  /// callers (AIService) are responsible for queuing requests if the UI
  /// allows firing multiple prompts back to back.
  Stream<String> streamGenerate(
    String prompt, {
    GenerationConfig? config,
  }) async* {
    _assertInitialized();
    _isGenerating = true;
    final cfg = config ?? const GenerationConfig();

    try {
      // Every caller (AIService and everything above it) always sends a
      // complete, self-contained prompt per call -- LessonPromptBuilder,
      // for example, rebuilds the full context block from scratch every
      // time, never an incremental delta. Nothing expects conversation
      // history to persist between calls.
      //
      // EngineSession, however, keeps appending each new prompt's tokens
      // onto whatever's already in its KV cache unless it's a fresh
      // session. Reusing one _session across unrelated calls silently
      // accumulates context turn over turn until it overflows nCtx and
      // llama.cpp's prefill decode fails outright -- this is exactly
      // what caused "LlamaDecodeException: prefill decode failed (chunk
      // 0..2047)" on the 2nd+ call in a sequence (e.g. generating
      // multiple independent lesson sections back to back: the 1st
      // succeeds on an empty context, the 2nd's prompt lands on top of
      // the 1st's leftover tokens and overflows).
      //
      // Disposing and recreating the session before every generation
      // guarantees an empty context each time. This re-does cheap
      // per-session setup, not a model reload, so the cost here is
      // negligible next to an actual inference call.
      await _session?.dispose();
      _session = await _engine!.createSession();

      await for (final event in _session!.generate(
        prompt: prompt,
        addSpecial: true,
        maxTokens: cfg.maxTokens,
        sampler: SamplerParams(
          temperature: cfg.temperature,
          topP: cfg.topP,
          // Confirmed against the README quick-start: temperature/topP.
          // topK / repeat-penalty below are carried over from your old
          // 0.2.x config — the 0.9.x changelog says sampler fields were
          // "renamed to strictly match llama.cpp," so verify these two
          // still exist under these exact names before relying on them
          // (see note at the bottom of my reply).
          topK: cfg.topK,
          repeatPenalty: cfg.repeatPenalty,
        ),
      )) {
        switch (event) {
          case TokenEvent():
            yield event.text;
          case ShiftEvent():
            // KV cache was shifted to make room; no action needed here.
            break;
          case DoneEvent():
            return;
        }
      }
    } finally {
      _isGenerating = false;
    }
  }

  /// Unloads the model but keeps the engine ready to re-initialize.
  /// Call this on low-memory situations, not on every screen change.
  Future<void> unload() async {
    if (!_isInitialized) return;
    await _session?.dispose();
    await _engine?.dispose();
    _session = null;
    _engine = null;
    _isInitialized = false;
    _isGenerating = false;
  }

  /// Full teardown — call once, on app shutdown.
  Future<void> dispose() async {
    await unload();
  }

  void _assertInitialized() {
    if (!_isInitialized || _engine == null || _session == null) {
      throw StateError(
        'AIEngine.initialize() must complete before generating. '
        'Call AIService.initialize() during app startup.',
      );
    }
  }
}
