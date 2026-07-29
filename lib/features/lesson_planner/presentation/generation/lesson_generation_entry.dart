import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/local/lesson_planner_dao.dart';
import '../../data/models/lesson_plan_model.dart';
import '../../data/models/lesson_section_model.dart';
import '../../domain/ai/qwen_lesson_generator.dart';
import 'lesson_generation_controller.dart';
import 'lesson_generation_screen.dart';

/// Wraps LessonGenerationScreen with the provider it needs — same
/// pattern as LessonPlannerEntry. Use this (not LessonGenerationScreen
/// directly) anywhere you navigate to it, e.g. from the form screen's
/// Generate button right after LessonPlannerFormController.submitForGeneration().
class LessonGenerationEntry extends StatelessWidget {
  final LessonPlan plan;
  final List<LessonSection> initialSections;
  final QwenLessonGenerator generator;
  final LessonPlannerDao dao;

  const LessonGenerationEntry({
    super.key,
    required this.plan,
    required this.initialSections,
    required this.generator,
    required this.dao,
  });

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<LessonGenerationController>(
      create: (_) => LessonGenerationController(
        plan: plan,
        initialSections: initialSections,
        generator: generator,
        dao: dao,
      ),
      child: const LessonGenerationScreen(),
    );
  }
}
