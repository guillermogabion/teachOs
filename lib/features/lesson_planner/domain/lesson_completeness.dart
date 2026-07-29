import '../data/models/lesson_plan_model.dart';

/// Result of scoring a LessonPlan's completeness.
/// The UI checklist (✔/⚠) and the "block generation" validation
/// both read from this same object, so they can never disagree.
class LessonCompletenessResult {
  final List<CompletenessItem> requiredItems;
  final List<CompletenessItem> optionalItems;
  final int overallPercent;

  const LessonCompletenessResult({
    required this.requiredItems,
    required this.optionalItems,
    required this.overallPercent,
  });

  /// True only when every required field is present. Optional fields
  /// never block generation — they only affect the displayed percentage.
  bool get canGenerate => requiredItems.every((item) => item.isComplete);

  List<CompletenessItem> get missingRequired =>
      requiredItems.where((item) => !item.isComplete).toList();
}

class CompletenessItem {
  final String label;
  final bool isComplete;
  const CompletenessItem(this.label, this.isComplete);
}

/// Required fields must all be true before "Generate" is enabled.
/// Optional fields each contribute weight to the displayed percentage,
/// encouraging (but not forcing) teachers to fill in more detail —
/// more detail = fewer hallucinations from Qwen 3B.
class LessonCompletenessScorer {
  static LessonCompletenessResult score(LessonPlan plan) {
    final required = <CompletenessItem>[
      CompletenessItem('Subject', plan.subject.trim().isNotEmpty),
      CompletenessItem('Grade Level', plan.gradeLevel.trim().isNotEmpty),
      CompletenessItem('Topic', plan.topic.trim().isNotEmpty),
      CompletenessItem(
        'Learning Competency',
        plan.learningCompetency.trim().isNotEmpty,
      ),
      CompletenessItem('Lesson Duration', plan.lessonDurationMinutes > 0),
    ];

    final optional = <CompletenessItem>[
      CompletenessItem('Lesson Title', plan.lessonTitle.trim().isNotEmpty),
      CompletenessItem('Quarter', plan.quarter.trim().isNotEmpty),
      CompletenessItem('Teaching Strategy', plan.teachingStrategies.isNotEmpty),
      CompletenessItem('Learning Styles', plan.learningStyles.isNotEmpty),
      CompletenessItem('Resources', plan.resources.isNotEmpty),
      CompletenessItem('Assessment Type', plan.assessmentTypes.isNotEmpty),
      CompletenessItem("Bloom's Taxonomy", plan.bloomsLevels.isNotEmpty),
      CompletenessItem('Student Ability', plan.studentAbility != null),
      CompletenessItem('Class Size', plan.classSize != null),
      CompletenessItem(
        'Special Instructions',
        plan.specialInstructions.trim().isNotEmpty,
      ),
    ];

    // Required fields are weighted more heavily than optional ones,
    // since they matter more for output quality — but a fully-optional
    // plan still can't exceed ~100% without the required fields present.
    const requiredWeight = 2;
    const optionalWeight = 1;

    final totalWeight =
        required.length * requiredWeight + optional.length * optionalWeight;
    final earnedWeight =
        required.where((i) => i.isComplete).length * requiredWeight +
        optional.where((i) => i.isComplete).length * optionalWeight;

    final percent = totalWeight == 0
        ? 0
        : ((earnedWeight / totalWeight) * 100).round();

    return LessonCompletenessResult(
      requiredItems: required,
      optionalItems: optional,
      overallPercent: percent,
    );
  }
}
