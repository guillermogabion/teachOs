import 'package:teacheros/ai/generation/llm_runner.dart';
import 'lesson_language.dart';
import 'question_models.dart';

/// Turns lesson text into a set of quiz questions using the same
/// OnDeviceLlmRunner from Stage 1. No new backend concept here — this
/// only adds a prompt template and a parser for the model's output, so
/// swapping OllamaLlmRunner for LlamaCppLlmRunner later doesn't touch
/// this file at all.
class QuestionGenerator {
  QuestionGenerator(this.runner);

  final OnDeviceLlmRunner runner;

  /// Above this many questions in one go, a single model call gets
  /// unreliable well before token-ceiling truncation is even the
  /// bottleneck — format drift, repeated boilerplate, and outright
  /// looping all get more likely the longer one response runs, and this
  /// is the range Stage 2 was actually tested at. Larger requests are
  /// automatically split into several calls of this size instead.
  static const int _maxPerBatch = 8;

  /// How many previously-generated question prompts to remind the model
  /// about when asking for another batch, so it doesn't just reword the
  /// same handful of facts from the (truncated) lesson text over and
  /// over. Kept short on purpose — this is added to every batch prompt,
  /// so an unbounded list would eat into the same context budget the
  /// lesson text needs.
  static const int _maxRemindedPrompts = 15;

  /// Sentinel line the model is told to emit right after the last
  /// question, and simultaneously passed to the runner as a native stop
  /// sequence. When the backend honors it (see OllamaLlmRunner), this is
  /// what actually stops generation right after the requested count —
  /// distinctive enough that it should never appear in real quiz content
  /// by accident.
  static const String _stopSentinel = '<<<QUIZ_END>>>';

  /// Generates [count] multiple-choice questions from [lessonText].
  /// [choiceCount] controls how many options each question gets (3 → A-C,
  /// 4 → A-D, 5 → A-E). Every returned question has exactly [choiceCount]
  /// choices — there's no identification/short-answer fallback type, by
  /// design, since downstream code depends on every question having a
  /// complete, consistently-lettered choice set.
  ///
  /// [language] forces the quiz's language (English or Filipino). Pass
  /// null to auto-detect from [lessonText] via [LessonLanguageDetector]
  /// instead — detection runs once, up front, against the full combined
  /// text (not per batch, since the material's language doesn't change
  /// between batches of the same request), and the resolved language is
  /// reported through [onLanguageDetected] before any generation starts,
  /// so a caller can show it immediately rather than waiting on the
  /// first batch to complete.
  ///
  /// Requests above [_maxPerBatch] are split into several sequential model
  /// calls rather than one large one — see that constant for why. Each
  /// batch keeps its own token budget and truncation handling, so a
  /// 50-question request is just ~7 well-formed 8-question requests
  /// stitched together, not one 50-question request hoping for the best.
  ///
  /// [onToken] streams raw tokens across every batch, in order — a screen
  /// showing "View raw output" doesn't need to know batching happened.
  /// [onBatchProgress] optionally reports (questionsSoFar, totalRequested)
  /// after each batch completes, for a screen that wants to show progress
  /// on a request large enough to take a while.
  ///
  /// Caveat worth knowing: batches slide across [lessonText] (see
  /// [_windowFor]) so a long document gets real coverage, but a short
  /// lesson genuinely doesn't contain 50 questions' worth of distinct
  /// material — the anti-repeat reminder keeps the model from *literally*
  /// repeating a question, but it can't manufacture content that isn't
  /// there. Very large counts on a short lesson will still trend toward
  /// closely-related questions, not duplicates.
  Future<List<GeneratedQuestion>> generate(
    String lessonText, {
    int count = 5,
    int choiceCount = 4,
    LessonLanguage? language,
    void Function(String token)? onToken,
    void Function(int completed, int total)? onBatchProgress,
    void Function(LessonLanguage language)? onLanguageDetected,
  }) async {
    assert(
      choiceCount >= 3 && choiceCount <= 5,
      'choiceCount should be 3 (A-C), 4 (A-D), or 5 (A-E)',
    );
    assert(count >= 1, 'count must be at least 1');

    final resolvedLanguage =
        language ?? LessonLanguageDetector.detect(lessonText);
    onLanguageDetected?.call(resolvedLanguage);

    final results = <GeneratedQuestion>[];
    final askedPrompts = <String>[];

    // Loop rather than a single fixed split so a batch that comes back
    // short (some blocks dropped as truncated, say) gets topped up by
    // the next iteration instead of just leaving the total short.
    // consecutiveEmptyBatches guards against looping forever if the
    // model stops producing anything usable at all (bad connection,
    // model unloaded mid-run, etc.).
    var consecutiveEmptyBatches = 0;
    var batchIndex = 0;
    final estimatedBatches = (count / _maxPerBatch).ceil();

    while (results.length < count && consecutiveEmptyBatches < 2) {
      final remaining = count - results.length;
      final batchSize = remaining > _maxPerBatch ? _maxPerBatch : remaining;
      final window = _windowFor(lessonText, batchIndex, estimatedBatches);
      batchIndex++;

      final batch = await _generateBatch(
        window,
        batchSize,
        choiceCount,
        resolvedLanguage,
        askedPrompts,
        onToken,
      );

      if (batch.isEmpty) {
        consecutiveEmptyBatches++;
        continue;
      }
      consecutiveEmptyBatches = 0;

      results.addAll(batch);
      askedPrompts.addAll(batch.map((q) => q.prompt));
      onBatchProgress?.call(results.length, count);
    }

    return results.take(count).toList();
  }

  /// Picks a slice of [lessonText] for batch [batchIndex] of roughly
  /// [totalBatches], sliding across the full document so a large request
  /// (e.g. 50 questions ≈ 7 batches) actually draws from different parts
  /// of a long lesson instead of every batch seeing the same first ~4000
  /// characters. That was the real gap in generating 50 well: the
  /// "already asked" reminder in [_buildPrompt] stops literal repeats,
  /// but it can't make 50 genuinely distinct questions come out of one
  /// page of material — only more source text can do that.
  ///
  /// Short lesson text (at or under one batch's budget) has nothing to
  /// slide across, so it's reused in full for every batch — the reminder
  /// list is what carries the variety in that case, same as before.
  String _windowFor(String lessonText, int batchIndex, int totalBatches) {
    const chunkChars = 4000;
    if (lessonText.length <= chunkChars || totalBatches <= 1) {
      return lessonText;
    }
    final step = lessonText.length / totalBatches;
    final start = (step * batchIndex).floor() % lessonText.length;
    final end = (start + chunkChars).clamp(0, lessonText.length);
    return lessonText.substring(start, end);
  }

  Future<List<GeneratedQuestion>> _generateBatch(
    String lessonText,
    int batchCount,
    int choiceCount,
    LessonLanguage language,
    List<String> alreadyAsked,
    void Function(String token)? onToken,
  ) async {
    final prompt = _buildPrompt(
      lessonText,
      batchCount,
      choiceCount,
      language,
      alreadyAsked,
    );

    final buffer = StringBuffer();
    final questionStart = RegExp(r'(^|\n)\s*Q\s*:', caseSensitive: false);

    await for (final token in runner.generateStream(
      prompt,
      // Hard ceiling on this one batch's response, not a per-question
      // reservation. This is now purely a safety cap, not the primary
      // stopping mechanism — _stopSentinel (passed below) is what
      // actually ends generation right after the requested count in the
      // common case, well before this ceiling is ever reached.
      maxTokens: 320 * batchCount + 200,
      temperature: 0.4, // triggers well before this is reached
      stopSequences: const [_stopSentinel],
    )) {
      buffer.write(token);
      onToken?.call(token);

      // Backstop for when the model doesn't honor _stopSentinel (a few
      // Ollama issues note stop sequences aren't 100% reliable): each
      // "Q:" marks the start of a new question block, so once we've seen
      // batchCount + 1 of them, the batchCount-th block is fully written
      // and there's no reason to keep generating and discarding the
      // rest.
      final markers = questionStart.allMatches(buffer.toString()).length;
      if (markers > batchCount) {
        await runner.cancel();
        break;
      }
    }

    return _parse(buffer.toString(), choiceCount).take(batchCount).toList();
  }

  String _buildPrompt(
    String lessonText,
    int count,
    int choiceCount,
    LessonLanguage language,
    List<String> alreadyAsked,
  ) {
    // Lesson text is truncated defensively. A 0.5B model's context window
    // is small, and a wall of raw text crowds out the instruction — this
    // 4000-char budget is a starting point, tune it once real lesson
    // files (not test snippets) come through.
    final trimmed = lessonText.length > 4000
        ? lessonText.substring(0, 4000)
        : lessonText;

    final letters = List.generate(
      choiceCount,
      (i) => String.fromCharCode(65 + i),
    );
    final choiceLines = letters.map((l) => '$l) <choice>').join('\n');
    final letterRange = choiceCount == 3
        ? 'A, B, or C'
        : (choiceCount == 4 ? 'A, B, C, or D' : 'A, B, C, D, or E');

    // Letter labels (A, B, C...) and the sentinel line stay as-is
    // regardless of language — only the actual question/choice/lesson
    // content should switch, so parsing and the native stop sequence
    // keep working identically either way.
    final languageInstruction = language == LessonLanguage.filipino
        ? 'Write the entire quiz — every question and every choice — in '
              'Filipino (Tagalog), since the lesson text below is in '
              'Filipino. Keep the letter labels (A, B, C...) in English '
              'as shown in the format.'
        : 'Write the entire quiz — every question and every choice — in '
              'English.';

    // Only relevant for the 2nd+ batch of a multi-batch request — reminds
    // the model what's already been asked so it doesn't just reword the
    // same fact again. Capped at _maxRemindedPrompts and to the most
    // recent ones, since this list grows every batch and shouldn't crowd
    // out the lesson text itself.
    final reminder = alreadyAsked.isEmpty
        ? ''
        : '''

Questions already asked — do not repeat these or write close
rewordings of them:
${alreadyAsked.reversed.take(_maxRemindedPrompts).map((q) => '- $q').join('\n')}
''';

    return '''
You are a teacher writing a short multiple-choice quiz based on the
lesson text below. Write exactly $count questions. $languageInstruction
Every question must be multiple choice with exactly $choiceCount
choices, labeled ${letters.join(', ')} — do not write identification,
true/false, or short-answer questions; every single question needs all
$choiceCount labeled choices. Follow this EXACT format for every
question, with nothing before, between, or after the blocks:

Q: <question text>
$choiceLines
ANSWER: <$letterRange>
$reminder
After writing all $count questions, on a new line by itself, write
exactly this and nothing else: $_stopSentinel

LESSON TEXT:
$trimmed

QUESTIONS:
''';
  }

  List<GeneratedQuestion> _parse(String raw, int choiceCount) {
    // Strip the sentinel (and anything after it, in case the model wrote
    // more despite being told to stop) before block-splitting, so it
    // never gets mistaken for trailing content on the last question.
    final sentinelIndex = raw.indexOf(_stopSentinel);
    final cleaned = sentinelIndex == -1 ? raw : raw.substring(0, sentinelIndex);

    final letters = List.generate(
      choiceCount,
      (i) => String.fromCharCode(65 + i),
    );
    final questions = <GeneratedQuestion>[];

    // Loosened from requiring "Q:" + whitespace to just "Q" + optional
    // whitespace + ":" — different models format this differently (some
    // skip the space after the colon), and requiring the space meant two
    // questions could silently merge into one block, which is likely why
    // switching models undercounted the total (10 requested, 7 parsed).
    final questionMarker = RegExp(r'^\s*Q\s*:\s*', caseSensitive: false);
    final blocks = cleaned
        .split(RegExp(r'\n(?=\s*Q\s*:)', caseSensitive: false))
        .map((b) => b.trim())
        .where((b) => questionMarker.hasMatch(b));

    for (final block in blocks) {
      final lines = block.split('\n').map((l) => l.trim()).toList();
      final questionLine = lines.first.replaceFirst(questionMarker, '').trim();

      final answerLine = lines.firstWhere(
        (l) => l.toUpperCase().startsWith('ANSWER'),
        orElse: () => '',
      );
      final rawAnswer = answerLine
          .replaceFirst(RegExp(r'^ANSWER\s*:?\s*', caseSensitive: false), '')
          .trim();

      // Every complete block ends with an ANSWER line per the prompt
      // template — it's always the last line written for a question. If
      // generation got cut off by the token ceiling mid-block (most often
      // hits the last requested question, since it's the one with no
      // "next question started" signal to stop it early), this line won't
      // exist yet. Drop the block rather than show a partial question
      // with no answer and no choices — under-delivering by one question
      // is a far better failure mode than a visibly broken one.
      if (rawAnswer.isEmpty) {
        continue;
      }

      // Every question is multiple choice now (see _buildPrompt) — there's
      // no identification type to fall back to anymore. Requiring the
      // *full* choiceCount rather than just "2 or more" matters here: this
      // generator's whole reason for dropping identification was giving
      // downstream code (grading, review UI, etc.) a guarantee that every
      // GeneratedQuestion has a complete, consistently-lettered choice
      // set — a block with 3 of 4 choices extracted would technically
      // parse, but it breaks that guarantee just as much as having zero.
      // If a block falls short, it's dropped and the batch-level top-up
      // (see generate()) requests a replacement instead of ever handing
      // back a question with missing options.
      final choices = _extractChoices(lines, letters);
      if (choices.length != choiceCount) {
        continue;
      }

      final letterGuess = rawAnswer[0].toUpperCase();
      final index = letters.indexOf(letterGuess);
      final answerText = (index >= 0 && index < choices.length)
          ? choices[index]
          : (rawAnswer.isNotEmpty ? rawAnswer : choices.first);

      questions.add(
        GeneratedQuestion(
          type: QuestionType.multipleChoice,
          prompt: questionLine,
          choices: choices,
          answer: answerText,
        ),
      );
    }

    return questions;
  }

  /// Looks for choice lines in a handful of common bullet styles: "A)",
  /// "A.", "A:", "A-", case-insensitive, with or without a space after.
  /// Tolerates a leading list bullet ("-", "•", "*") before the letter, and
  /// falls back to splitting a single line that crams all choices together
  /// (e.g. "A) x B) y C) z D) w") when nothing matches per-line. Returns an
  /// empty list if nothing matches any style.
  List<String> _extractChoices(List<String> lines, List<String> letters) {
    final bulletStrip = RegExp(r'^[\-\*\u2022\u2013]+\s*');
    final stripped = lines.map((l) => l.replaceFirst(bulletStrip, '')).toList();

    final choices = <String>[];
    for (final letter in letters) {
      final pattern = RegExp(
        '^${RegExp.escape(letter)}\\s*[).:\\-]\\s*',
        caseSensitive: false,
      );
      final line = stripped.firstWhere(
        (l) => pattern.hasMatch(l),
        orElse: () => '',
      );
      if (line.isNotEmpty) {
        choices.add(line.replaceFirst(pattern, '').trim());
      }
    }
    if (choices.length >= 2) return choices;

    // Per-line matching came up short — check whether one line contains
    // two or more letter markers and, if so, split that line up instead.
    final markerPattern = RegExp(
      '(?:^|\\s)(${letters.map(RegExp.escape).join('|')})\\s*[).:\\-]\\s*',
      caseSensitive: false,
    );
    for (final line in stripped) {
      final matches = markerPattern.allMatches(line).toList();
      if (matches.length < 2) continue;

      final inline = <String>[];
      for (var i = 0; i < matches.length; i++) {
        final start = matches[i].end;
        final end = i + 1 < matches.length ? matches[i + 1].start : line.length;
        final text = line.substring(start, end).trim();
        if (text.isNotEmpty) inline.add(text);
      }
      if (inline.length >= 2) return inline;
    }

    return choices;
  }
}
