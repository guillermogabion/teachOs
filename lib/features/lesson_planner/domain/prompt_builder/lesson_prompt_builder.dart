import '../../data/models/lesson_plan_enums.dart';
import '../../data/models/lesson_plan_model.dart';
import 'section_prompt_templates.dart';

/// Builds the hidden AI prompt from a LessonPlan. The teacher never sees
/// or edits this string — it is assembled entirely from validated form
/// fields, which is the whole point: no free-form input reaches the model.
///
/// Two-part design:
///   1. Context block  — shared across every section call for one lesson
///      (subject, grade, competency, strategy, resources, etc.)
///   2. Section block  — changes per call, tells the model to produce
///      exactly one section as one small JSON object.
///
/// Splitting it this way keeps each call small (cheaper/faster on Qwen 3B)
/// and keeps the model's job narrow, which is the main defense against
/// hallucination for a small offline model.
class LessonPromptBuilder {
  /// Builds the full prompt for generating (or regenerating) ONE section.
  ///
  /// [priorSectionsContext] is optional — a short plain-text summary of
  /// already-generated sections (e.g. "Motivation: a guessing game about
  /// plant parts"), used only to keep tone/content coherent across
  /// sections. It must stay short (1-2 lines per section) since it's
  /// pure overhead tokens, and it is never required for the call to work.
  static String buildSectionPrompt(
    LessonPlan plan,
    LessonSectionType sectionType, {
    String? priorSectionsContext,
  }) {
    final template = sectionPromptTemplates[sectionType]!;

    final buffer = StringBuffer();

    buffer.writeln('You are an experienced professional teacher assistant.');
    buffer.writeln(
      'Generate ONLY the "${sectionType.label}" section of a detailed lesson plan.',
    );
    buffer.writeln();
    buffer.writeln(_buildContextBlock(plan));

    if (priorSectionsContext != null &&
        priorSectionsContext.trim().isNotEmpty) {
      buffer.writeln();
      buffer.writeln(
        'Context from already-generated sections (for coherence only, '
        'do not repeat this content):',
      );
      buffer.writeln(priorSectionsContext.trim());
    }

    buffer.writeln();
    buffer.writeln('Section to generate: ${sectionType.label}');
    buffer.writeln('Instructions: ${template.instruction}');
    buffer.writeln();
    buffer.writeln(
      'Return ONLY valid JSON matching this exact shape, '
      'with no markdown formatting, no code fences, and no explanation '
      'before or after it:',
    );
    buffer.writeln(template.jsonSchemaExample);

    return buffer.toString();
  }

  /// Builds a prompt for the "Generate Objectives" button in the
  /// Learning Objectives step — a special case since it can be requested
  /// before the rest of the sections exist.
  static String buildObjectivesPrompt(LessonPlan plan) {
    return buildSectionPrompt(plan, LessonSectionType.objectives);
  }

  /// The shared context block. Only fields the teacher actually filled in
  /// are included — omitted optional fields are left out entirely rather
  /// than sent as "N/A", which keeps the prompt shorter and avoids giving
  /// the model empty fields to awkwardly work around.
  static String _buildContextBlock(LessonPlan plan) {
    final buffer = StringBuffer();

    buffer.writeln('Subject: ${plan.subject}');
    buffer.writeln('Grade Level: ${plan.gradeLevel}');
    if (plan.quarter.trim().isNotEmpty) {
      buffer.writeln('Quarter: ${plan.quarter}');
    }
    buffer.writeln('Topic: ${plan.topic}');
    if (plan.lessonTitle.trim().isNotEmpty) {
      buffer.writeln('Lesson Title: ${plan.lessonTitle}');
    }
    buffer.writeln('Learning Competency: ${plan.learningCompetency}');
    buffer.writeln('Duration: ${plan.lessonDurationMinutes} minutes');

    if (plan.objectives.isNotEmpty) {
      buffer.writeln('Learning Objectives: ${plan.objectives.join('; ')}');
    }

    if (plan.teachingStrategies.isNotEmpty) {
      buffer.writeln(
        'Teaching Strategy: '
        '${plan.teachingStrategies.map((e) => e.label).join(', ')}',
      );
    }

    if (plan.learningStyles.isNotEmpty) {
      buffer.writeln(
        'Learning Styles: '
        '${plan.learningStyles.map((e) => e.label).join(', ')}',
      );
    }

    if (plan.classSize != null) {
      buffer.writeln('Class Size: ${plan.classSize}');
    }
    if (plan.studentAbility != null) {
      buffer.writeln('Student Ability: ${plan.studentAbility!.label}');
    }

    if (plan.resources.isNotEmpty) {
      final withoutNone = plan.resources.where(
        (r) => r != ClassroomResource.none,
      );
      if (withoutNone.isNotEmpty) {
        buffer.writeln(
          'Available Resources: ${withoutNone.map((e) => e.label).join(', ')}',
        );
      } else {
        buffer.writeln(
          'Available Resources: None — design activities '
          'that require no equipment or materials beyond paper.',
        );
      }
    }

    if (plan.assessmentTypes.isNotEmpty) {
      buffer.writeln(
        'Assessment Type: '
        '${plan.assessmentTypes.map((e) => e.label).join(', ')}',
      );
    }

    if (plan.bloomsLevels.isNotEmpty) {
      buffer.writeln(
        "Bloom's Taxonomy Level: ${plan.bloomsLevels.map((e) => e.label).join(', ')}",
      );
    }

    buffer.writeln(
      'Differentiated Instruction: '
      '${plan.differentiatedInstruction ? 'Yes' : 'No'}',
    );
    buffer.writeln('Language: ${plan.language.label}');

    if (plan.specialInstructions.trim().isNotEmpty) {
      buffer.writeln(
        'Special Instructions: ${plan.specialInstructions.trim()}',
      );
    }

    return buffer.toString().trimRight();
  }
}
