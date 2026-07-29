import 'lesson_plan_enums.dart';

/// The structured form data collected from the teacher.
/// This is what gets persisted, what feeds the completeness score,
/// and what the hidden prompt builder consumes — the teacher never
/// edits a raw prompt, only this object via the form.
class LessonPlan {
  final String id;

  // Basic Information (all required for generation)
  final String subject;
  final String gradeLevel;
  final String quarter;
  final String topic;
  final String lessonTitle;
  final String learningCompetency;
  final int lessonDurationMinutes;

  // Learning Objectives — teacher-written OR AI-generated, stored either way
  final List<String> objectives;

  // Multi-selects
  final List<TeachingStrategy> teachingStrategies;
  final List<LearningStyle> learningStyles;
  final List<ClassroomResource> resources;
  final List<AssessmentType> assessmentTypes;
  final List<BloomsLevel> bloomsLevels;

  // Student Information
  final int? classSize;
  final StudentAbility? studentAbility;

  final bool differentiatedInstruction;
  final LessonLanguage language;
  final String specialInstructions;

  final DateTime createdAt;
  final DateTime updatedAt;

  const LessonPlan({
    required this.id,
    required this.subject,
    required this.gradeLevel,
    required this.quarter,
    required this.topic,
    required this.lessonTitle,
    required this.learningCompetency,
    required this.lessonDurationMinutes,
    this.objectives = const [],
    this.teachingStrategies = const [],
    this.learningStyles = const [],
    this.resources = const [],
    this.assessmentTypes = const [],
    this.bloomsLevels = const [],
    this.classSize,
    this.studentAbility,
    this.differentiatedInstruction = false,
    this.language = LessonLanguage.english,
    this.specialInstructions = '',
    required this.createdAt,
    required this.updatedAt,
  });

  /// [classSize]/[studentAbility] use explicit sentinel wrappers
  /// (see [_Unset]) rather than plain nullable params, so callers can
  /// distinguish "leave unchanged" from "clear this field back to null" —
  /// a bare `T?` param can't tell those apart once `??` is used.
  LessonPlan copyWith({
    String? subject,
    String? gradeLevel,
    String? quarter,
    String? topic,
    String? lessonTitle,
    String? learningCompetency,
    int? lessonDurationMinutes,
    List<String>? objectives,
    List<TeachingStrategy>? teachingStrategies,
    List<LearningStyle>? learningStyles,
    List<ClassroomResource>? resources,
    List<AssessmentType>? assessmentTypes,
    List<BloomsLevel>? bloomsLevels,
    Object? classSize = unsetSentinel,
    Object? studentAbility = unsetSentinel,
    bool? differentiatedInstruction,
    LessonLanguage? language,
    String? specialInstructions,
  }) {
    return LessonPlan(
      id: id,
      subject: subject ?? this.subject,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      quarter: quarter ?? this.quarter,
      topic: topic ?? this.topic,
      lessonTitle: lessonTitle ?? this.lessonTitle,
      learningCompetency: learningCompetency ?? this.learningCompetency,
      lessonDurationMinutes:
          lessonDurationMinutes ?? this.lessonDurationMinutes,
      objectives: objectives ?? this.objectives,
      teachingStrategies: teachingStrategies ?? this.teachingStrategies,
      learningStyles: learningStyles ?? this.learningStyles,
      resources: resources ?? this.resources,
      assessmentTypes: assessmentTypes ?? this.assessmentTypes,
      bloomsLevels: bloomsLevels ?? this.bloomsLevels,
      classSize: identical(classSize, unsetSentinel)
          ? this.classSize
          : classSize as int?,
      studentAbility: identical(studentAbility, unsetSentinel)
          ? this.studentAbility
          : studentAbility as StudentAbility?,
      differentiatedInstruction:
          differentiatedInstruction ?? this.differentiatedInstruction,
      language: language ?? this.language,
      specialInstructions: specialInstructions ?? this.specialInstructions,
      createdAt: createdAt,
      updatedAt: DateTime.now(),
    );
  }

  /// Shared "leave this field unchanged" marker for copyWith's nullable
  /// fields. Public so callers building their own passthrough layers
  /// (e.g. a form controller's own `_update` helper) can reference the
  /// exact same object rather than inventing their own, which
  /// `identical()` would never match.
  static const Object unsetSentinel = Object();

  Map<String, dynamic> toJson() => {
    'id': id,
    'subject': subject,
    'gradeLevel': gradeLevel,
    'quarter': quarter,
    'topic': topic,
    'lessonTitle': lessonTitle,
    'learningCompetency': learningCompetency,
    'lessonDurationMinutes': lessonDurationMinutes,
    'objectives': objectives,
    'teachingStrategies': teachingStrategies.map((e) => e.name).toList(),
    'learningStyles': learningStyles.map((e) => e.name).toList(),
    'resources': resources.map((e) => e.name).toList(),
    'assessmentTypes': assessmentTypes.map((e) => e.name).toList(),
    'bloomsLevels': bloomsLevels.map((e) => e.name).toList(),
    'classSize': classSize,
    'studentAbility': studentAbility?.name,
    'differentiatedInstruction': differentiatedInstruction,
    'language': language.name,
    'specialInstructions': specialInstructions,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  factory LessonPlan.fromJson(Map<String, dynamic> json) => LessonPlan(
    id: json['id'] as String,
    subject: json['subject'] as String,
    gradeLevel: json['gradeLevel'] as String,
    quarter: json['quarter'] as String,
    topic: json['topic'] as String,
    lessonTitle: json['lessonTitle'] as String,
    learningCompetency: json['learningCompetency'] as String,
    lessonDurationMinutes: json['lessonDurationMinutes'] as int,
    objectives: (json['objectives'] as List<dynamic>? ?? [])
        .map((e) => e as String)
        .toList(),
    teachingStrategies: (json['teachingStrategies'] as List<dynamic>? ?? [])
        .map((e) => TeachingStrategy.fromValue(e as String))
        .toList(),
    learningStyles: (json['learningStyles'] as List<dynamic>? ?? [])
        .map((e) => LearningStyle.fromValue(e as String))
        .toList(),
    resources: (json['resources'] as List<dynamic>? ?? [])
        .map((e) => ClassroomResource.fromValue(e as String))
        .toList(),
    assessmentTypes: (json['assessmentTypes'] as List<dynamic>? ?? [])
        .map((e) => AssessmentType.fromValue(e as String))
        .toList(),
    bloomsLevels: (json['bloomsLevels'] as List<dynamic>? ?? [])
        .map((e) => BloomsLevel.fromValue(e as String))
        .toList(),
    classSize: json['classSize'] as int?,
    studentAbility: json['studentAbility'] != null
        ? StudentAbility.fromValue(json['studentAbility'] as String)
        : null,
    differentiatedInstruction:
        json['differentiatedInstruction'] as bool? ?? false,
    language: json['language'] != null
        ? LessonLanguage.fromValue(json['language'] as String)
        : LessonLanguage.english,
    specialInstructions: json['specialInstructions'] as String? ?? '',
    createdAt: DateTime.parse(json['createdAt'] as String),
    updatedAt: DateTime.parse(json['updatedAt'] as String),
  );
}
