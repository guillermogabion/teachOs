/// Enums for AI Lesson Planner structured form fields.
/// Each enum has a `label` for display and a `value` for storage/prompt-building,
/// so renaming display text later never breaks stored data.

enum TeachingStrategy {
  lecture('Lecture'),
  discussion('Discussion'),
  demonstration('Demonstration'),
  inquiryBased('Inquiry-Based Learning'),
  projectBased('Project-Based Learning'),
  collaborative('Collaborative Learning'),
  problemBased('Problem-Based Learning'),
  blended('Blended Learning');

  final String label;
  const TeachingStrategy(this.label);

  static TeachingStrategy fromValue(String value) =>
      TeachingStrategy.values.firstWhere((e) => e.name == value);
}

enum LearningStyle {
  visual('Visual'),
  auditory('Auditory'),
  readingWriting('Reading/Writing'),
  kinesthetic('Kinesthetic');

  final String label;
  const LearningStyle(this.label);

  static LearningStyle fromValue(String value) =>
      LearningStyle.values.firstWhere((e) => e.name == value);
}

enum StudentAbility {
  belowAverage('Below Average'),
  average('Average'),
  advanced('Advanced'),
  mixedAbility('Mixed Ability');

  final String label;
  const StudentAbility(this.label);

  static StudentAbility fromValue(String value) =>
      StudentAbility.values.firstWhere((e) => e.name == value);
}

enum ClassroomResource {
  laptop('Laptop'),
  projector('Projector'),
  internet('Internet'),
  whiteboard('Whiteboard'),
  printedMaterials('Printed Materials'),
  laboratoryEquipment('Laboratory Equipment'),
  mobilePhones('Mobile Phones'),
  tv('TV'),
  none('None');

  final String label;
  const ClassroomResource(this.label);

  static ClassroomResource fromValue(String value) =>
      ClassroomResource.values.firstWhere((e) => e.name == value);
}

enum AssessmentType {
  oralRecitation('Oral Recitation'),
  quiz('Quiz'),
  activity('Activity'),
  groupWork('Group Work'),
  performanceTask('Performance Task'),
  writtenExamination('Written Examination'),
  reflection('Reflection');

  final String label;
  const AssessmentType(this.label);

  static AssessmentType fromValue(String value) =>
      AssessmentType.values.firstWhere((e) => e.name == value);
}

enum BloomsLevel {
  remember('Remember'),
  understand('Understand'),
  apply('Apply'),
  analyze('Analyze'),
  evaluate('Evaluate'),
  create('Create');

  final String label;
  const BloomsLevel(this.label);

  static BloomsLevel fromValue(String value) =>
      BloomsLevel.values.firstWhere((e) => e.name == value);
}

enum LessonLanguage {
  english('English'),
  filipino('Filipino'),
  bisaya('Bisaya');

  final String label;
  const LessonLanguage(this.label);

  static LessonLanguage fromValue(String value) =>
      LessonLanguage.values.firstWhere((e) => e.name == value);
}

/// The 9 template sections. Order matters — it drives display order
/// and is also used to determine "next ungenerated section" logic.
enum LessonSectionType {
  objectives('Lesson Objectives'),
  motivation('Motivation'),
  review('Review'),
  lessonProper('Lesson Proper'),
  guidedPractice('Guided Practice'),
  independentActivity('Independent Activity'),
  assessment('Assessment'),
  assignment('Assignment'),
  reflection('Reflection');

  final String label;
  const LessonSectionType(this.label);

  static LessonSectionType fromValue(String value) =>
      LessonSectionType.values.firstWhere((e) => e.name == value);
}
