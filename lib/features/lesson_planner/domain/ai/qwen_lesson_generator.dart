import '../../data/models/lesson_plan_enums.dart';
import '../../data/models/lesson_plan_model.dart';
import '../../data/models/lesson_section_model.dart';
import '../prompt_builder/lesson_prompt_builder.dart' show LessonPromptBuilder;
import 'lesson_ai_client.dart';
import 'lesson_section_json_parser.dart';

class LessonGenerationException implements Exception {
  final String message;
  LessonGenerationException(this.message);

  @override
  String toString() => message;
}

/// Generates (or regenerates) exactly one lesson section at a time.
/// Never touches other sections — the caller decides which
/// LessonSection to pass in and only that one is returned updated.
class QwenLessonGenerator {
  final LessonAiClient client;

  /// One retry is usually enough: if the model's JSON is malformed or
  /// missing a field, we send it back with the specific error and ask
  /// for a corrected object. More retries than this rarely help with a
  /// 3B model and just burn time/battery on-device.
  final int maxRetries;

  QwenLessonGenerator(this.client, {this.maxRetries = 1});

  /// Forwards to the client's cancel() — stops whatever
  /// generateSection() call is currently in flight, without waiting
  /// for it to resolve.
  void cancel() => client.cancel();

  /// Generates content for [sectionType] and returns [existingSection]
  /// updated with the new contentJson, generatedAt, and isEdited reset
  /// to false. Throws [LessonGenerationException] if the model can't
  /// produce valid output within the retry budget — this includes both
  /// malformed JSON AND the client call itself failing (network error,
  /// timeout, not-yet-wired stub, etc.), so callers only ever need to
  /// catch one exception type.
  ///
  /// Throws [LessonGenerationCancelledException] instead, uncaught and
  /// unretried, if [cancel] was called mid-generation — that's a
  /// deliberate hard stop, not a failure.
  Future<LessonSection> generateSection({
    required LessonPlan plan,
    required LessonSectionType sectionType,
    required LessonSection existingSection,
    String? priorSectionsContext,
  }) async {
    assert(
      existingSection.sectionType == sectionType,
      'existingSection must match the section being generated',
    );

    final basePrompt = LessonPromptBuilder.buildSectionPrompt(
      plan,
      sectionType,
      priorSectionsContext: priorSectionsContext,
    );

    String prompt = basePrompt;
    SectionParseResult? lastResult;
    Object? lastClientError;

    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      String rawOutput;
      try {
        rawOutput = await client.generate(prompt);
      } on LessonGenerationCancelledException {
        // Hard stop — never retried, never wrapped in
        // LessonGenerationException. The controller catches this
        // distinctly and treats it as "abandoned", not an error.
        rethrow;
      } catch (e) {
        // The client call itself failed, rather than returning
        // malformed JSON. Record it and retry with the same prompt —
        // don't let it escape as an unhandled exception.
        lastClientError = e;
        continue;
      }

      final result = LessonSectionJsonParser.parse(rawOutput, sectionType);

      if (result.isSuccess) {
        return existingSection.copyWith(
          contentJson: result.contentJson!,
          generatedAt: DateTime.now(),
          isEdited: false,
        );
      }

      lastResult = result;
      prompt =
          '$basePrompt\n\n'
          'Your previous response was invalid: ${result.error}\n'
          'Return ONLY the corrected JSON object matching the required shape, '
          'with no other text.';
    }

    throw LessonGenerationException(
      lastClientError != null
          ? 'Failed to generate "${sectionType.label}": $lastClientError'
          : 'Failed to generate "${sectionType.label}" after '
                '${maxRetries + 1} attempt(s): '
                '${lastResult?.error ?? 'unknown error'}',
    );
  }

  /// Special case for the "Generate Objectives" button, which produces
  /// a plain list of strings for the form rather than a stored
  /// LessonSection (objectives can be requested before other sections
  /// exist, and the teacher may hand-edit the list afterward).
  ///
  /// NOTE: not part of the abort flow this fix targets — this path
  /// isn't called from LessonGenerationScreen, so a cancellation here
  /// would still fall into the generic catch/retry below rather than
  /// stopping. Flag if the form's "Generate Objectives" button ever
  /// needs the same cancel-on-leave treatment.
  Future<List<String>> generateObjectives(LessonPlan plan) async {
    final basePrompt = LessonPromptBuilder.buildObjectivesPrompt(plan);
    String prompt = basePrompt;
    SectionParseResult? lastResult;
    Object? lastClientError;

    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      String rawOutput;
      try {
        rawOutput = await client.generate(prompt);
      } catch (e) {
        lastClientError = e;
        continue;
      }

      final result = LessonSectionJsonParser.parse(
        rawOutput,
        LessonSectionType.objectives,
      );

      if (result.isSuccess) {
        final list = result.contentJson!['objectives'];
        if (list is List) {
          return list.map((e) => e.toString()).toList();
        }
        lastResult = const SectionParseResult.failure(
          '"objectives" field was not a list.',
        );
      } else {
        lastResult = result;
      }

      prompt =
          '$basePrompt\n\n'
          'Your previous response was invalid: ${lastResult.error}\n'
          'Return ONLY the corrected JSON object matching the required shape, '
          'with no other text.';
    }

    throw LessonGenerationException(
      lastClientError != null
          ? 'Failed to generate objectives: $lastClientError'
          : 'Failed to generate objectives after ${maxRetries + 1} '
                'attempt(s): ${lastResult?.error ?? 'unknown error'}',
    );
  }
}
