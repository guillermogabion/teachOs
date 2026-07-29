import 'package:flutter/foundation.dart';

import '../../data/local/lesson_planner_dao.dart';
import '../../data/models/lesson_plan_enums.dart';
import '../../data/models/lesson_plan_model.dart';
import '../../data/models/lesson_section_model.dart';
import '../../domain/ai/qwen_lesson_generator.dart';
import '../../domain/lesson_completeness.dart';

/// Holds the in-progress form state for a new (or edited) LessonPlan.
/// The form screen and its field widgets should only ever read from
/// this controller and call its update*/toggle* methods — nothing
/// should build a LessonPlan directly.
class LessonPlannerFormController extends ChangeNotifier {
  final QwenLessonGenerator _generator;
  final LessonPlannerDao _dao;
  final String Function() _idGenerator;

  LessonPlannerFormController({
    required QwenLessonGenerator generator,
    required LessonPlannerDao dao,
    required String Function() idGenerator,
    LessonPlan? initial,
  }) : _generator = generator,
       _dao = dao,
       _idGenerator = idGenerator,
       _draft = initial ?? _blankDraft(idGenerator());

  LessonPlan _draft;
  LessonPlan get draft => _draft;

  /// Exposed so the Generate button (in the form screen) can hand the
  /// same generator/dao instances straight to the LessonGenerationEntry
  /// it navigates to — there should only be one of each per session.
  QwenLessonGenerator get generator => _generator;
  LessonPlannerDao get dao => _dao;

  bool _isGeneratingObjectives = false;
  bool get isGeneratingObjectives => _isGeneratingObjectives;

  String? _objectivesError;
  String? get objectivesError => _objectivesError;

  LessonCompletenessResult get completeness =>
      LessonCompletenessScorer.score(_draft);

  static LessonPlan _blankDraft(String id) {
    final now = DateTime.now();
    return LessonPlan(
      id: id,
      subject: '',
      gradeLevel: '',
      quarter: '',
      topic: '',
      lessonTitle: '',
      learningCompetency: '',
      lessonDurationMinutes: 0,
      createdAt: now,
      updatedAt: now,
    );
  }

  // ---------------------------------------------------------------------
  // Basic Information
  // ---------------------------------------------------------------------

  void updateSubject(String value) => _update(subject: value);
  void updateGradeLevel(String value) => _update(gradeLevel: value);
  void updateQuarter(String value) => _update(quarter: value);
  void updateTopic(String value) => _update(topic: value);
  void updateLessonTitle(String value) => _update(lessonTitle: value);
  void updateLearningCompetency(String value) =>
      _update(learningCompetency: value);

  void updateDurationMinutes(int minutes) =>
      _update(lessonDurationMinutes: minutes);

  // ---------------------------------------------------------------------
  // Objectives
  // ---------------------------------------------------------------------

  void updateObjectives(List<String> objectives) =>
      _update(objectives: objectives);

  /// Calls the AI to draft objectives, then lets the teacher edit them —
  /// this never auto-locks the field, since teacher review matters more
  /// here than anywhere else in the form.
  Future<void> generateObjectives() async {
    if (_draft.topic.trim().isEmpty ||
        _draft.learningCompetency.trim().isEmpty) {
      _objectivesError =
          'Add a Topic and Learning Competency before generating objectives.';
      notifyListeners();
      return;
    }

    _isGeneratingObjectives = true;
    _objectivesError = null;
    notifyListeners();

    try {
      final objectives = await _generator.generateObjectives(_draft);
      _update(objectives: objectives);
    } on LessonGenerationException catch (e) {
      _objectivesError = e.message;
    } finally {
      _isGeneratingObjectives = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------
  // Multi-select toggles
  // ---------------------------------------------------------------------

  void toggleTeachingStrategy(TeachingStrategy strategy) {
    _update(teachingStrategies: _toggled(_draft.teachingStrategies, strategy));
  }

  void toggleLearningStyle(LearningStyle style) {
    _update(learningStyles: _toggled(_draft.learningStyles, style));
  }

  void toggleAssessmentType(AssessmentType type) {
    _update(assessmentTypes: _toggled(_draft.assessmentTypes, type));
  }

  void toggleBloomsLevel(BloomsLevel level) {
    _update(bloomsLevels: _toggled(_draft.bloomsLevels, level));
  }

  /// Resources has a special case: selecting "None" clears every other
  /// resource (they're mutually exclusive), and selecting any other
  /// resource clears "None".
  void toggleResource(ClassroomResource resource) {
    List<ClassroomResource> next;
    if (resource == ClassroomResource.none) {
      final hasNone = _draft.resources.contains(ClassroomResource.none);
      next = hasNone ? [] : [ClassroomResource.none];
    } else {
      next = _toggled(
        _draft.resources,
        resource,
      ).where((r) => r != ClassroomResource.none).toList();
    }
    _update(resources: next);
  }

  List<T> _toggled<T>(List<T> current, T value) {
    return current.contains(value)
        ? (List<T>.from(current)..remove(value))
        : (List<T>.from(current)..add(value));
  }

  // ---------------------------------------------------------------------
  // Student Information / Resources (single-value) / misc
  // ---------------------------------------------------------------------

  void updateClassSize(int? size) =>
      _update(classSize: size, setClassSize: true);
  void updateStudentAbility(StudentAbility? ability) =>
      _update(studentAbility: ability, setStudentAbility: true);
  void updateDifferentiatedInstruction(bool value) =>
      _update(differentiatedInstruction: value);
  void updateLanguage(LessonLanguage language) => _update(language: language);
  void updateSpecialInstructions(String value) =>
      _update(specialInstructions: value);

  // ---------------------------------------------------------------------
  // Submission
  // ---------------------------------------------------------------------

  /// Persists the draft plan and its 9 empty sections in one transaction
  /// (via LessonPlannerDao.createPlanWithEmptySections), and returns the
  /// created sections so the caller — the Generate button, in the form
  /// screen — can hand them straight to a LessonGenerationEntry without
  /// a re-fetch. Callers are expected to gate this on
  /// `completeness.canGenerate` first; this method doesn't re-check it.
  Future<List<LessonSection>> submitForGeneration() async {
    final sections = LessonSection.emptySectionsFor(
      _draft.id,
      idGenerator: _idGenerator,
    );
    await _dao.createPlanWithEmptySections(_draft, sections);
    return sections;
  }

  void _update({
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
    int? classSize,
    bool setClassSize = false,
    StudentAbility? studentAbility,
    bool setStudentAbility = false,
    bool? differentiatedInstruction,
    LessonLanguage? language,
    String? specialInstructions,
  }) {
    _draft = _draft.copyWith(
      subject: subject,
      gradeLevel: gradeLevel,
      quarter: quarter,
      topic: topic,
      lessonTitle: lessonTitle,
      learningCompetency: learningCompetency,
      lessonDurationMinutes: lessonDurationMinutes,
      objectives: objectives,
      teachingStrategies: teachingStrategies,
      learningStyles: learningStyles,
      resources: resources,
      assessmentTypes: assessmentTypes,
      bloomsLevels: bloomsLevels,
      // Only forwarded when the caller actually means to touch these
      // fields — otherwise omitted so copyWith's sentinel leaves them
      // as-is instead of reading a default `null` as "clear it".
      classSize: setClassSize ? classSize : LessonPlan.unsetSentinel,
      studentAbility: setStudentAbility
          ? studentAbility
          : LessonPlan.unsetSentinel,
      differentiatedInstruction: differentiatedInstruction,
      language: language,
      specialInstructions: specialInstructions,
    );
    notifyListeners();
  }
}
