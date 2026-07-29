/// Deliberately not the same model as your existing Question Bank —
/// this is the raw shape the LLM's output parses into. Map it into your
/// Question Bank's schema explicitly in Stage 3, once you've seen how
/// reliable the model's output actually is and can decide what's worth
/// keeping (e.g. do you want to store [choices] verbatim, or only the
/// question text and answer key).
enum QuestionType { multipleChoice, identification }

class GeneratedQuestion {
  GeneratedQuestion({
    required this.type,
    required this.prompt,
    this.choices = const [],
    required this.answer,
  });

  final QuestionType type;
  final String prompt;

  /// Only populated for [QuestionType.multipleChoice]. Each entry is the
  /// full choice text without the "A)" label — the label is derived from
  /// list position when displaying.
  final List<String> choices;

  /// For MCQ this is the correct choice's text; for identification it's
  /// the expected short answer.
  final String answer;
}
