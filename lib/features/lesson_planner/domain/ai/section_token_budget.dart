import '../../data/models/lesson_plan_enums.dart';

/// Per-section token budgets for AI generation, sized to how much content
/// each of the 9 template sections actually needs -- a 2-3 sentence
/// Reflection doesn't need the same budget as Lesson Proper (explanation +
/// key points + examples, the largest section). Total across all 9 is
/// 1024, deliberately modest so a full "Generate All" pass stays fast on
/// an on-device 3B model.
///
/// NOTE: Lesson Proper (320) and Assessment (120) are both below the old
/// 768-token default on_device_lesson_ai_client.dart used specifically
/// because those two sections were observed running past 512 tokens and
/// getting truncated mid-JSON-object. If either starts failing
/// LessonSectionJsonParser with "missing required field(s)" after this
/// change, truncation from too tight a budget is the first thing to
/// check -- it's a different failure mode than the context-overflow
/// issue fixed in AIEngine.
const Map<LessonSectionType, int> sectionMaxTokens = {
  LessonSectionType.motivation: 80,
  LessonSectionType.review: 80,
  LessonSectionType.objectives: 60,
  LessonSectionType.lessonProper: 320,
  LessonSectionType.guidedPractice: 140,
  LessonSectionType.independentActivity: 120,
  LessonSectionType.assessment: 120,
  LessonSectionType.assignment: 60,
  LessonSectionType.reflection: 44,
};
