import 'lesson_plan_enums.dart';

/// One generated section of the lesson plan (e.g. "Guided Practice").
/// Stored as its own row/object so that regenerating a single section
/// only touches that section's `contentJson` + `generatedAt` — the
/// other 8 sections are completely untouched.
///
/// `contentJson` is deliberately a Map<String, dynamic>, not a raw string.
/// Each section type has its own expected shape (see prompt builder),
/// e.g. guidedPractice -> { steps: [...], teacherRole: "...", studentRole: "..." }
/// This keeps things structured for editing in the UI and for export,
/// rather than dealing with free-form AI text.
class LessonSection {
  final String id;
  final String lessonPlanId;
  final LessonSectionType sectionType;
  final Map<String, dynamic> contentJson;
  final DateTime? generatedAt;
  final bool isEdited;

  const LessonSection({
    required this.id,
    required this.lessonPlanId,
    required this.sectionType,
    this.contentJson = const {},
    this.generatedAt,
    this.isEdited = false,
  });

  bool get isGenerated => generatedAt != null;

  LessonSection copyWith({
    Map<String, dynamic>? contentJson,
    DateTime? generatedAt,
    bool? isEdited,
  }) {
    return LessonSection(
      id: id,
      lessonPlanId: lessonPlanId,
      sectionType: sectionType,
      contentJson: contentJson ?? this.contentJson,
      generatedAt: generatedAt ?? this.generatedAt,
      isEdited: isEdited ?? this.isEdited,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'lessonPlanId': lessonPlanId,
    'sectionType': sectionType.name,
    'contentJson': contentJson,
    'generatedAt': generatedAt?.toIso8601String(),
    'isEdited': isEdited,
  };

  factory LessonSection.fromJson(Map<String, dynamic> json) => LessonSection(
    id: json['id'] as String,
    lessonPlanId: json['lessonPlanId'] as String,
    sectionType: LessonSectionType.fromValue(json['sectionType'] as String),
    contentJson: (json['contentJson'] as Map<String, dynamic>? ?? {}),
    generatedAt: json['generatedAt'] != null
        ? DateTime.parse(json['generatedAt'] as String)
        : null,
    isEdited: json['isEdited'] as bool? ?? false,
  );

  /// Convenience: creates the 9 empty (ungenerated) sections for a new lesson plan.
  static List<LessonSection> emptySectionsFor(
    String lessonPlanId, {
    required String Function() idGenerator,
  }) {
    return LessonSectionType.values
        .map(
          (type) => LessonSection(
            id: idGenerator(),
            lessonPlanId: lessonPlanId,
            sectionType: type,
          ),
        )
        .toList();
  }
}
