import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:teacheros/core/database/database_service.dart';
// TODO: same path-check as ai_service_lesson_ai_client.dart -- adjust
// if ai_service.dart doesn't actually live at lib/ai/ai_service.dart.
import 'package:teacheros/ai/ai_service.dart';

import '../../data/local/lesson_planner_dao.dart';
import '../../domain/ai/ai_service_lesson_ai_client.dart';
import '../../domain/ai/qwen_lesson_generator.dart';
import 'lesson_planner_form_controller.dart';
import 'lesson_planner_form_screen.dart';

/// Wraps LessonPlannerFormScreen with the provider it needs. Use this
/// (not LessonPlannerFormScreen directly) anywhere you navigate to the
/// Lesson Planner -- e.g. as the dashboard's _QAItem.screen.
///
/// Waits on both the opened Database AND AIService.initialize() before
/// building the form. AIService.initialize() is a no-op if it's
/// already running/complete (e.g. kicked off earlier from a splash
/// screen) -- awaiting it here just guarantees this screen is never
/// shown in a state where hitting Generate would throw
/// "AIService.initialize() has not completed."
class LessonPlannerEntry extends StatelessWidget {
  const LessonPlannerEntry({super.key});

  Future<Database> _ready() async {
    final db = await DatabaseService.instance.database;
    await AIService.instance.initialize();
    return db;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Database>(
      future: _ready(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Text('Could not start Lesson Planner: ${snapshot.error}'),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        final dao = LessonPlannerDao(snapshot.data!);

        return ChangeNotifierProvider<LessonPlannerFormController>(
          create: (_) => LessonPlannerFormController(
            generator: QwenLessonGenerator(AiServiceLessonAiClient()),
            dao: dao,
            idGenerator: () => DateTime.now().microsecondsSinceEpoch.toString(),
          ),
          child: const LessonPlannerFormScreen(),
        );
      },
    );
  }
}
