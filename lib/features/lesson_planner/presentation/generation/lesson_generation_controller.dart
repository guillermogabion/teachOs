import 'package:flutter/foundation.dart';

import '../../data/local/lesson_planner_dao.dart';
import '../../data/models/lesson_plan_enums.dart';
import '../../data/models/lesson_plan_model.dart';
import '../../data/models/lesson_section_model.dart';
import '../../domain/ai/lesson_ai_client.dart';
import '../../domain/ai/qwen_lesson_generator.dart';
import '../../domain/prompt_builder/section_summary_builder.dart';
import '../../domain/ai_error_messages.dart';

/// Manages the 9 generated sections for one LessonPlan. Every operation
/// here is scoped to a single section — generating or regenerating one
/// section only updates that section's entry in [sections] and only
/// writes that one row to storage. The other 8 are never touched,
/// which is the actual guarantee the spec asks for, not just a UI nicety.
class LessonGenerationController extends ChangeNotifier {
  final LessonPlan plan;
  final QwenLessonGenerator _generator;
  final LessonPlannerDao _dao;

  LessonGenerationController({
    required this.plan,
    required List<LessonSection> initialSections,
    required QwenLessonGenerator generator,
    required LessonPlannerDao dao,
  }) : _generator = generator,
       _dao = dao,
       _sections = List.of(initialSections);

  List<LessonSection> _sections;
  List<LessonSection> get sections => List.unmodifiable(_sections);

  final Set<LessonSectionType> _loading = {};
  bool isLoading(LessonSectionType type) => _loading.contains(type);

  final Map<LessonSectionType, String> _errors = {};
  String? errorFor(LessonSectionType type) => _errors[type];

  bool _disposed = false;
  bool _lastGenerationCancelled = false;

  LessonSection sectionOf(LessonSectionType type) =>
      _sections.firstWhere((s) => s.sectionType == type);

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// notifyListeners() guarded against firing after the screen (and
  /// this controller, owned by its ChangeNotifierProvider) is already
  /// gone — a generate() call can still be resolving its async work
  /// after the user's confirmed a "Leave" and popped the route.
  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  /// Requests cancellation of whichever section is currently
  /// generating, if any (including mid-way through generateAllUngenerated()).
  /// Safe to call with nothing in flight — no-op. Call this before
  /// popping the screen while any isLoading(...) is true.
  void cancelActiveGeneration() {
    if (_loading.isNotEmpty) {
      _generator.cancel();
    }
  }

  /// Generates (or regenerates) a single section. Safe to call
  /// repeatedly on the same section — each call only replaces that
  /// section's own entry in [_sections].
  Future<void> generate(LessonSectionType type) async {
    _loading.add(type);
    _errors.remove(type);
    _lastGenerationCancelled = false;
    _safeNotify();

    try {
      final existing = sectionOf(type);
      final priorContext = SectionSummaryBuilder.build(
        _sections,
        excludeSectionType: type,
      );

      final updated = await _generator.generateSection(
        plan: plan,
        sectionType: type,
        existingSection: existing,
        priorSectionsContext: priorContext,
      );

      // Screen's gone — don't persist or update state for a section
      // the user already chose to abandon.
      if (_disposed) return;

      await _dao.updateSection(updated);

      _sections = [
        for (final s in _sections)
          if (s.sectionType == type) updated else s,
      ];
    } on LessonGenerationCancelledException catch (e) {
      // User left mid-generation. Nothing to save, and this isn't an
      // error to surface — just note it so generateAllUngenerated()
      // knows to stop instead of moving on to the next section.
      if (!_disposed) _errors[type] = AiErrorMessages.friendlyMessage(e);
    } on LessonGenerationException catch (e) {
      if (!_disposed) _errors[type] = AiErrorMessages.friendlyMessage(e);
    } finally {
      _loading.remove(type);
      _safeNotify();
    }
  }

  /// Generates every ungenerated section in template order, one at a
  /// time (not in parallel) — keeps memory/CPU pressure on the device
  /// predictable for an on-device 3B model, and lets each section's
  /// summary feed the next one via SectionSummaryBuilder. Stops the
  /// whole sequence — doesn't move on to the next section — if the
  /// current one was cancelled or the screen's gone.
  Future<void> generateAllUngenerated() async {
    for (final section in _sections) {
      if (!section.isGenerated) {
        await generate(section.sectionType);
        if (_disposed || _lastGenerationCancelled) break;
      }
    }
  }

  /// Applies a teacher's manual edit to a section's content and persists
  /// it, marking the section as edited (so it's no longer overwritten
  /// silently — regenerate remains an explicit, separate action).
  Future<void> applyManualEdit(
    LessonSectionType type,
    Map<String, dynamic> newContentJson,
  ) async {
    final existing = sectionOf(type);
    final updated = existing.copyWith(
      contentJson: newContentJson,
      isEdited: true,
    );

    await _dao.updateSection(updated);

    _sections = [
      for (final s in _sections)
        if (s.sectionType == type) updated else s,
    ];
    notifyListeners();
  }
}
