import '../../../core/database/database_service.dart';
import '../models/standing_model.dart';

// NOTE ON IMPORT PATHS: this file assumes it lives alongside
// section_repository.dart / enrollment_repository.dart at
// lib/features/class_management/repositories/analytics_repository.dart,
// matching the "../../../core/..." depth those files already use. If your
// actual folder layout differs, this is the only line that needs updating --
// everything else is plain SQL against the shared DatabaseService, so it
// doesn't depend on GradebookRepository's or AttendanceRepository's own
// folder locations.

/// Computes per-student classroom standings for a section: a weighted
/// overall grade broken down by grading category, plus attendance, ranked
/// highest-to-lowest.
///
/// This intentionally does its own joins against grade_items /
/// student_grades / grade_categories / attendance rather than composing
/// GradebookRepository + AttendanceRepository, because it needs the raw
/// rows for ALL students and ALL categories in one shot to rank them
/// against each other -- fetching that student-by-student through the
/// existing per-student repository methods would be one query per student
/// per category instead of a handful of queries total.
class AnalyticsRepository {
  final _dbService = DatabaseService.instance;

  Future<List<StudentStanding>> getClassStandings(String sectionId) async {
    final db = await _dbService.database;

    // 1. Which framework (and therefore which weighted categories) this
    // section uses.
    final sectionRows = await db.query(
      'sections',
      columns: ['framework_id'],
      where: 'id = ?',
      whereArgs: [sectionId],
      limit: 1,
    );
    final frameworkId = sectionRows.isNotEmpty
        ? sectionRows.first['framework_id'] as String
        : 'default_framework';

    final categories = await db.query(
      'grade_categories',
      where: 'framework_id = ?',
      whereArgs: [frameworkId],
      orderBy: 'order_index ASC',
    );

    // 2. Students enrolled in this section. CAST to TEXT to match
    // enrollments.student_id / student_grades.student_id / attendance's
    // student_id, all of which are stored as TEXT even though students.id
    // is an INTEGER PRIMARY KEY (same cast used throughout the rest of the
    // codebase, e.g. GradebookRepository.getEnrolledStudentsForSection).
    final students = await db.rawQuery(
      '''
      SELECT CAST(s.id AS TEXT) AS id, s.full_name, s.gender
      FROM students s
      INNER JOIN enrollments e ON s.id = e.student_id
      WHERE e.section_id = ?
      ORDER BY s.full_name ASC
      ''',
      [sectionId],
    );

    if (students.isEmpty) return [];

    // 3. Every grade item for this section, grouped by category, so we can
    // compute each category's earned/possible totals per student without
    // re-querying per student.
    final items = await db.query(
      'grade_items',
      columns: ['id', 'category_id', 'max_points'],
      where: 'section_id = ?',
      whereArgs: [sectionId],
    );
    final itemsByCategory = <String, List<Map<String, Object?>>>{};
    for (final item in items) {
      final catId = item['category_id'] as String;
      itemsByCategory.putIfAbsent(catId, () => []).add(item);
    }

    // 4. Every recorded score for this section's items, keyed by
    // student -> item -> score, so category totals can be built in memory.
    final scoreRows = await db.rawQuery(
      '''
      SELECT sg.student_id, sg.item_id, sg.score_achieved
      FROM student_grades sg
      INNER JOIN grade_items gi ON gi.id = sg.item_id
      WHERE gi.section_id = ?
      ''',
      [sectionId],
    );
    final scoresByStudent = <String, Map<String, double>>{};
    for (final row in scoreRows) {
      final sid = row['student_id'] as String;
      final iid = row['item_id'] as String;
      final score = (row['score_achieved'] as num).toDouble();
      scoresByStudent.putIfAbsent(sid, () => {})[iid] = score;
    }

    // 5. Attendance totals per student, scoped to this section only (a
    // student's attendance in a different class shouldn't affect their
    // standing here).
    final attendanceRows = await db.rawQuery(
      '''
      SELECT
        student_id,
        COUNT(*) AS total,
        COUNT(CASE WHEN UPPER(TRIM(status)) = 'PRESENT' THEN 1 END) AS present
      FROM attendance
      WHERE section_id = ?
      GROUP BY student_id
      ''',
      [sectionId],
    );
    final attendanceByStudent = <String, Map<String, Object?>>{
      for (final row in attendanceRows) row['student_id'] as String: row,
    };

    // 6. Build each student's standing.
    final standings = <StudentStanding>[];
    for (final student in students) {
      final studentId = student['id'] as String;
      final studentScores = scoresByStudent[studentId] ?? {};

      final breakdown = <CategoryBreakdown>[];
      double weightedSum = 0; // sum of earnedPct * weight/100, graded cats only
      double gradedWeight =
          0; // sum of weight for categories with >=1 graded item

      for (final cat in categories) {
        final catId = cat['id'] as String;
        final catName = cat['name'] as String;
        final weight = (cat['weight_percentage'] as num).toDouble();
        final catItems = itemsByCategory[catId] ?? const [];

        double earned = 0;
        double possible = 0;
        var gradedCount = 0;
        for (final item in catItems) {
          final itemId = item['id'] as String;
          final maxPts = (item['max_points'] as num).toDouble();
          final score = studentScores[itemId];
          if (score != null) {
            earned += score;
            possible += maxPts;
            gradedCount++;
          }
        }

        final earnedPct = (gradedCount > 0 && possible > 0)
            ? (earned / possible) * 100
            : null;
        final weightedContribution = earnedPct != null
            ? earnedPct * weight / 100
            : 0.0;

        if (earnedPct != null) {
          weightedSum += weightedContribution;
          gradedWeight += weight;
        }

        breakdown.add(
          CategoryBreakdown(
            categoryId: catId,
            categoryName: catName,
            weightPercentage: weight,
            earnedPercentage: earnedPct,
            gradedItemCount: gradedCount,
            totalItemCount: catItems.length,
            weightedContribution: weightedContribution,
          ),
        );
      }

      // Normalize against only the weight of categories actually graded so
      // far, so an as-yet-ungraded category (e.g. Quarterly Assessment
      // before the quarter ends) doesn't drag every student toward 0.
      final hasAnyGrades = gradedWeight > 0;
      final overallGrade = hasAnyGrades
          ? (weightedSum * 100 / gradedWeight)
          : 0.0;

      final att = attendanceByStudent[studentId];
      final totalAtt = (att?['total'] as int?) ?? 0;
      final presentAtt = (att?['present'] as int?) ?? 0;
      final attendanceRate = totalAtt > 0
          ? (presentAtt / totalAtt) * 100
          : null;

      standings.add(
        StudentStanding(
          studentId: studentId,
          fullName: student['full_name'] as String,
          gender: student['gender'] as String?,
          rank: 0, // placeholder, assigned after sorting below
          overallGrade: overallGrade,
          hasAnyGrades: hasAnyGrades,
          categoryBreakdown: breakdown,
          attendanceRate: attendanceRate,
          presentCount: presentAtt,
          totalAttendanceRecords: totalAtt,
        ),
      );
    }

    // 7. Rank: highest overall grade first; students with no grades yet
    // sort to the bottom rather than tying with a real 0%; ties broken
    // alphabetically for a stable, deterministic order.
    standings.sort((a, b) {
      if (a.hasAnyGrades != b.hasAnyGrades) {
        return a.hasAnyGrades ? -1 : 1;
      }
      final gradeCompare = b.overallGrade.compareTo(a.overallGrade);
      if (gradeCompare != 0) return gradeCompare;
      return a.fullName.compareTo(b.fullName);
    });

    return [
      for (var i = 0; i < standings.length; i++)
        standings[i].copyWithRank(i + 1),
    ];
  }
}
