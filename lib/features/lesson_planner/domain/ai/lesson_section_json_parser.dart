import 'dart:convert';

import '../../data/models/lesson_plan_enums.dart';

/// Result of attempting to parse a model's raw output for one section.
class SectionParseResult {
  final bool isSuccess;
  final Map<String, dynamic>? contentJson;
  final String? error;

  const SectionParseResult.success(this.contentJson)
    : isSuccess = true,
      error = null;

  const SectionParseResult.failure(this.error)
    : isSuccess = false,
      contentJson = null;
}

/// Expected top-level keys per section, matching the JSON schema examples
/// in section_prompt_templates.dart. Used only to validate the shape
/// actually came back correctly — not to coerce/guess missing data.
const Map<LessonSectionType, List<String>> _requiredKeys = {
  LessonSectionType.objectives: ['objectives'],
  LessonSectionType.motivation: [
    'activityName',
    'description',
    'materialsNeeded',
    'estimatedMinutes',
  ],
  LessonSectionType.review: ['summary', 'recallQuestions'],
  LessonSectionType.lessonProper: ['explanation', 'keyPoints', 'examples'],
  LessonSectionType.guidedPractice: ['steps', 'teacherRole', 'studentRole'],
  LessonSectionType.independentActivity: [
    'task',
    'instructions',
    'estimatedMinutes',
  ],
  LessonSectionType.assessment: ['assessmentType', 'items'],
  LessonSectionType.assignment: ['task', 'notes'],
  LessonSectionType.reflection: ['teacherPrompt', 'studentPrompts'],
};

class LessonSectionJsonParser {
  /// Parses [rawOutput] for the given [sectionType]. Handles the common
  /// small-model quirks despite prompt instructions saying not to do them:
  ///   - wrapping the JSON in ```json ... ``` code fences
  ///   - adding a sentence of preamble/explanation before or after the JSON
  ///   - trailing commas (rare but Qwen 3B has been known to do it)
  static SectionParseResult parse(
    String rawOutput,
    LessonSectionType sectionType,
  ) {
    final cleaned = _extractJsonSubstring(rawOutput);
    if (cleaned == null) {
      return const SectionParseResult.failure(
        'No JSON object found in model output.',
      );
    }

    Map<String, dynamic> decoded;
    try {
      final result = jsonDecode(_stripTrailingCommas(cleaned));
      if (result is! Map<String, dynamic>) {
        return const SectionParseResult.failure(
          'Model output was valid JSON but not an object.',
        );
      }
      decoded = result;
    } on FormatException catch (e) {
      return SectionParseResult.failure('Invalid JSON: ${e.message}');
    }

    final required = _requiredKeys[sectionType] ?? [];
    final missing = required.where((k) => !decoded.containsKey(k)).toList();
    if (missing.isNotEmpty) {
      return SectionParseResult.failure(
        'Missing required field(s): ${missing.join(', ')}',
      );
    }

    return SectionParseResult.success(decoded);
  }

  /// Finds the first `{` and its matching last `}` in the text, so a
  /// stray "Here is the JSON:" preamble or trailing note doesn't break
  /// parsing. Returns null if no braces are found at all.
  static String? _extractJsonSubstring(String text) {
    var trimmed = text.trim();

    // Strip ```json ... ``` or ``` ... ``` fences if present.
    final fenceMatch = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
    ).firstMatch(trimmed);
    if (fenceMatch != null) {
      trimmed = fenceMatch.group(1)!.trim();
    }

    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start == -1 || end == -1 || end <= start) return null;

    return trimmed.substring(start, end + 1);
  }

  /// Removes trailing commas before `}` or `]`, which standard jsonDecode
  /// rejects but small models occasionally produce.
  static String _stripTrailingCommas(String json) {
    return json.replaceAll(RegExp(r',\s*([}\]])'), r'$1');
  }
}
