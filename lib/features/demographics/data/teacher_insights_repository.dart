// TODO: adjust this import if your feature folder isn't named
// "demographics" -- assumed based on demographic_screen.dart's own
// relative import of ../attendance/repository/attendance_repository.dart,
// which places this file's sibling "presentation" folder at
// lib/features/demographics/presentation/.
import 'dart:math' as math;

import '../../../core/database/database_service.dart';

/// Cross-feature aggregate queries for the demographics dashboard's
/// Assessment, Teacher Planner, and AI sections. Lives here rather than
/// inside lesson_planner/question_bank/gradebook's own repositories
/// because it reaches into all of them at once purely for reporting --
/// same reasoning AttendanceRepository already applies for its own
/// cross-table analytics.
class TeacherInsightsRepository {
  final _dbService = DatabaseService.instance;

  /// Combines student_grades (gradebook), scan_results (OMR), and
  /// submissions (assignments) into one picture. Every record is
  /// normalized to a 0-100 percentage first (score ÷ its own max) since
  /// none of the three tables share a scale -- a 45/50 gradebook item
  /// and an 8/10 OMR quiz aren't otherwise comparable.
  Future<Map<String, dynamic>> getAssessmentStats() async {
    final db = await _dbService.database;

    final rows = await db.rawQuery('''
      SELECT percentage FROM (
        SELECT (sg.score_achieved * 100.0 / gi.max_points) as percentage
        FROM student_grades sg
        INNER JOIN grade_items gi ON sg.item_id = gi.id
        WHERE gi.max_points > 0

        UNION ALL

        SELECT (sr.score * 100.0 / sr.total) as percentage
        FROM scan_results sr
        WHERE sr.total > 0

        UNION ALL

        SELECT (sub.score * 100.0 / a.max_score) as percentage
        FROM submissions sub
        INNER JOIN assignments a ON sub.assignment_id = a.id
        WHERE sub.score IS NOT NULL AND a.max_score > 0
      )
    ''');

    if (rows.isEmpty) {
      return {
        'average': 0.0,
        'highest': 0.0,
        'lowest': 0.0,
        'distribution': <int>[0, 0, 0, 0, 0],
      };
    }

    final percentages = rows
        .map((r) => (r['percentage'] as num).toDouble())
        .toList();

    final average = percentages.reduce((a, b) => a + b) / percentages.length;
    final highest = percentages.reduce(math.max);
    final lowest = percentages.reduce(math.min);

    // Buckets: <60, 60-69, 70-79, 80-89, 90-100
    final buckets = List<int>.filled(5, 0);
    for (final p in percentages) {
      if (p < 60) {
        buckets[0]++;
      } else if (p < 70) {
        buckets[1]++;
      } else if (p < 80) {
        buckets[2]++;
      } else if (p < 90) {
        buckets[3]++;
      } else {
        buckets[4]++;
      }
    }

    return {
      'average': average,
      'highest': highest,
      'lowest': lowest,
      'distribution': buckets,
    };
  }

  /// lesson_plans has no status/completed column (confirmed against
  /// lesson_planner_db.dart's runMigrationV17) -- a plan counts as
  /// "completed" when none of its 9 lesson_sections rows are still
  /// ungenerated, rather than reading a stored flag that doesn't exist.
  Future<Map<String, int>> getLessonPlannerStats() async {
    final db = await _dbService.database;

    final plannedRows = await db.rawQuery(
      'SELECT COUNT(*) as c FROM lesson_plans',
    );
    final lessonsPlanned = plannedRows.first['c'] as int? ?? 0;

    final completedRows = await db.rawQuery('''
      SELECT COUNT(*) as c FROM lesson_plans lp
      WHERE NOT EXISTS (
        SELECT 1 FROM lesson_sections ls
        WHERE ls.lesson_plan_id = lp.id AND ls.generated_at IS NULL
      )
    ''');
    final completedLessons = completedRows.first['c'] as int? ?? 0;

    return {
      'lessonsPlanned': lessonsPlanned,
      'completedLessons': completedLessons,
    };
  }

  Future<Map<String, int>> getAiGenerationStats() async {
    final db = await _dbService.database;

    // Distinct from getLessonPlannerStats' "lessonsPlanned": that counts
    // every plan that exists; this counts only plans AI has actually
    // produced at least one section for.
    final lessonRows = await db.rawQuery('''
      SELECT COUNT(DISTINCT lesson_plan_id) as c FROM lesson_sections
      WHERE generated_at IS NOT NULL
    ''');
    final lessonPlansGenerated = lessonRows.first['c'] as int? ?? 0;

    // ASSUMPTION: one question_topics row = one AI-generated quiz.
    // question_bank_repository.dart's insertTopic() has no field
    // marking a topic as AI-created vs. manually entered, so if a topic
    // can ever be created by hand elsewhere in the app, this will
    // overcount. Flag it if that's the case and this needs a source
    // column on question_topics instead.
    final quizRows = await db.rawQuery(
      'SELECT COUNT(*) as c FROM question_topics',
    );
    final quizzesGenerated = quizRows.first['c'] as int? ?? 0;

    return {
      'lessonPlansGenerated': lessonPlansGenerated,
      'quizzesGenerated': quizzesGenerated,
    };
  }
}
