/// Tunable generation parameters exposed to the rest of TeachOS.
///
/// This is intentionally decoupled from llama_cpp_dart's own
/// ModelParams/ContextParams/SamplerParams types — AIService callers
/// (Lesson Planner, Quiz Generator, etc.) should never import
/// llama_cpp_dart directly, only this config.
class GenerationConfig {
  final int maxTokens;
  final double temperature;
  final int topK;
  final double topP;
  final double repeatPenalty;
  final int contextSize;

  const GenerationConfig({
    this.maxTokens = 768,
    this.temperature = 0.7,
    this.topK = 64,
    this.topP = 0.95,
    this.repeatPenalty = 1.1,
    this.contextSize = 2048,
  });

  GenerationConfig copyWith({
    int? maxTokens,
    double? temperature,
    int? topK,
    double? topP,
    double? repeatPenalty,
    int? contextSize,
  }) {
    return GenerationConfig(
      maxTokens: maxTokens ?? this.maxTokens,
      temperature: temperature ?? this.temperature,
      topK: topK ?? this.topK,
      topP: topP ?? this.topP,
      repeatPenalty: repeatPenalty ?? this.repeatPenalty,
      contextSize: contextSize ?? this.contextSize,
    );
  }
}
