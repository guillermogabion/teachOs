import '../../data/models/lesson_plan_enums.dart';
import '../../data/models/lesson_section_model.dart';

/// Builds the `priorSectionsContext` string for LessonPromptBuilder from
/// whatever sections are already generated, with zero extra AI calls.
///
/// This is a deliberate middle ground: fully independent section
/// generation is cheapest but risks sections repeating each other
/// (e.g. Review restating what Motivation just covered); sending full
/// section content back in every prompt is the most coherent but
/// burns tokens fast on a 3B model. Pulling one representative field
/// out of each already-generated section's stored JSON gets most of
/// the coherence benefit for near-zero cost.
class SectionSummaryBuilder {
  /// Field to pull as the "headline" for each section type, when present.
  static const Map<LessonSectionType, String> _headlineField = {
    LessonSectionType.objectives: 'objectives',
    LessonSectionType.motivation: 'activityName',
    LessonSectionType.review: 'summary',
    LessonSectionType.lessonProper: 'explanation',
    LessonSectionType.guidedPractice: 'steps',
    LessonSectionType.independentActivity: 'task',
    LessonSectionType.assessment: 'assessmentType',
    LessonSectionType.assignment: 'task',
    LessonSectionType.reflection: 'teacherPrompt',
  };

  /// Builds a short multi-line summary from [sections], excluding
  /// [excludeSectionType] (normally the section currently being
  /// generated/regenerated, since it shouldn't reference itself).
  static String build(
    List<LessonSection> sections, {
    required LessonSectionType excludeSectionType,
  }) {
    final lines = <String>[];

    for (final section in sections) {
      if (section.sectionType == excludeSectionType) continue;
      if (!section.isGenerated) continue;

      final field = _headlineField[section.sectionType];
      final value = field != null ? section.contentJson[field] : null;
      if (value == null) continue;

      final headline = value is List ? value.join('; ') : value.toString();
      if (headline.trim().isEmpty) continue;

      // Keep each line short — this is overhead context, not content.
      final truncated = headline.length > 120
          ? '${headline.substring(0, 120)}…'
          : headline;

      lines.add('${section.sectionType.label}: $truncated');
    }

    return lines.join('\n');
  }
}
