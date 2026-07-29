// lib/features/omr/repository/omr_repository.dart

import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../core/database/database_service.dart';
import '../../grading/repository/gradebook_repository.dart';
import '../models/omr_models.dart';

class OmrRepository {
  final _db = DatabaseService.instance;
  final _uuid = const Uuid();

  // ── Answer key sheets ──────────────────────────────────────────────────

  Future<String> createSheet({
    required String title,
    String? sectionId,
    String? subjectId,
    required int numQuestions,
    required List<String> choiceLabels,
    required String categoryId,
    String? subcategoryId,
    required String periodId,
  }) async {
    final db = await _db.database;
    final id = _uuid.v4();
    final sheet = AnswerKeySheet(
      id: id,
      title: title,
      sectionId: sectionId,
      subjectId: subjectId,
      numQuestions: numQuestions,
      choicesPerQuestion: choiceLabels.length,
      choiceLabels: choiceLabels,
      createdAt: DateTime.now(),
      categoryId: categoryId,
      subcategoryId: subcategoryId,
      periodId: periodId,
    );
    await db.insert('answer_key_sheets', sheet.toMap());

    // Seed one answer_key_items row per question so the setup screen always
    // has something to edit, defaulting to the first choice until the
    // teacher fills in the real key.
    final batch = db.batch();
    for (var q = 1; q <= numQuestions; q++) {
      batch.insert(
        'answer_key_items',
        AnswerKeyItem(
          questionNumber: q,
          correctAnswer: choiceLabels.first,
        ).toMap(id),
      );
    }
    await batch.commit(noResult: true);
    return id;
  }

  /// Persists the grade_items id created on a sheet's first confirmed scan
  /// back onto the sheet itself, so every later scan of the same sheet
  /// (even in a different app session) reuses that same gradebook task
  /// instead of creating a duplicate one.
  Future<void> setSheetGradeItemId(String sheetId, String gradeItemId) async {
    final db = await _db.database;
    await db.update(
      'answer_key_sheets',
      {'grade_item_id': gradeItemId},
      where: 'id = ?',
      whereArgs: [sheetId],
    );
  }

  Future<List<AnswerKeySheet>> getSheets({bool includeArchived = false}) async {
    final db = await _db.database;
    final rows = await db.query(
      'answer_key_sheets',
      where: includeArchived ? null : 'is_archived = 0',
      orderBy: 'created_at DESC',
    );
    return rows.map(AnswerKeySheet.fromMap).toList();
  }

  Future<AnswerKeySheet?> getSheet(String sheetId) async {
    final db = await _db.database;
    final rows = await db.query(
      'answer_key_sheets',
      where: 'id = ?',
      whereArgs: [sheetId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AnswerKeySheet.fromMap(rows.first);
  }

  Future<void> archiveSheet(String sheetId) async {
    final db = await _db.database;
    await db.update(
      'answer_key_sheets',
      {'is_archived': 1},
      where: 'id = ?',
      whereArgs: [sheetId],
    );
  }

  Future<void> deleteSheet(String sheetId) async {
    final db = await _db.database;
    await db.delete('answer_key_sheets', where: 'id = ?', whereArgs: [sheetId]);
  }

  // ── Answer key items ───────────────────────────────────────────────────

  Future<List<AnswerKeyItem>> getItems(String sheetId) async {
    final db = await _db.database;
    final rows = await db.query(
      'answer_key_items',
      where: 'sheet_id = ?',
      whereArgs: [sheetId],
      orderBy: 'question_number ASC',
    );
    return rows.map(AnswerKeyItem.fromMap).toList();
  }

  Future<void> setCorrectAnswer(
    String sheetId,
    int questionNumber,
    String answer,
  ) async {
    final db = await _db.database;
    await db.update(
      'answer_key_items',
      {'correct_answer': answer},
      where: 'sheet_id = ? AND question_number = ?',
      whereArgs: [sheetId, questionNumber],
    );
  }

  /// Bulk-sets the correct answer for every question at once, e.g. pasted
  /// in from an existing key ("ACBDA...").
  Future<void> setAllAnswers(String sheetId, List<String> answers) async {
    final db = await _db.database;
    final batch = db.batch();
    for (var i = 0; i < answers.length; i++) {
      batch.update(
        'answer_key_items',
        {'correct_answer': answers[i]},
        where: 'sheet_id = ? AND question_number = ?',
        whereArgs: [sheetId, i + 1],
      );
    }
    await batch.commit(noResult: true);
  }

  // ── Competencies ───────────────────────────────────────────────────────

  Future<List<Competency>> getCompetencies(String sheetId) async {
    final db = await _db.database;
    final rows = await db.query(
      'competencies',
      where: 'sheet_id = ?',
      whereArgs: [sheetId],
      orderBy: 'order_index ASC',
    );
    return rows.map(Competency.fromMap).toList();
  }

  /// Creates a competency and tags every question in [questionRange]
  /// (inclusive, 1-based) with it in one step -- this is the "Q1-5 is
  /// Addition of Fractions" workflow from the teacher's point of view.
  Future<String> addCompetencyForRange({
    required String sheetId,
    required String name,
    required int startQuestion,
    required int endQuestion,
  }) async {
    final db = await _db.database;
    final id = _uuid.v4();
    final existing = await getCompetencies(sheetId);

    await db.insert(
      'competencies',
      Competency(
        id: id,
        sheetId: sheetId,
        name: name,
        orderIndex: existing.length,
      ).toMap(),
    );

    await db.update(
      'answer_key_items',
      {'competency_id': id},
      where: 'sheet_id = ? AND question_number >= ? AND question_number <= ?',
      whereArgs: [sheetId, startQuestion, endQuestion],
    );
    return id;
  }

  Future<void> deleteCompetency(String competencyId) async {
    final db = await _db.database;
    // FK is ON DELETE SET NULL, so affected questions simply become
    // untagged rather than orphaned or cascaded away.
    await db.delete('competencies', where: 'id = ?', whereArgs: [competencyId]);
  }

  // ── Roster (for personalized printable sheets) ──────────────────────────

  /// Students currently enrolled in [sectionId], ordered alphabetically.
  /// Same join ScanSheetScreen uses to build its student picker, pulled
  /// into the repository so PrintAnswerSheetsScreen can reuse it when
  /// generating one bubble sheet per student.
  Future<List<RosterStudent>> getRoster(String sectionId) async {
    final db = await _db.database;
    final rows = await db.rawQuery(
      '''
      SELECT s.id as id, s.full_name as full_name
      FROM students s
      JOIN enrollments e ON e.student_id = s.id
      WHERE e.section_id = ?
      ORDER BY s.full_name ASC
    ''',
      [sectionId],
    );
    return rows.map(RosterStudent.fromMap).toList();
  }

  // ── Scan results ───────────────────────────────────────────────────────

  Future<String> saveScanResult({
    required String sheetId,
    String? studentId,
    required int score,
    required int total,
    required bool needsReview,
    String? gradeItemId,
    required List<ScanResultDetail> details,
  }) async {
    final db = await _db.database;
    final id = _uuid.v4();
    final result = ScanResult(
      id: id,
      sheetId: sheetId,
      studentId: studentId,
      scannedAt: DateTime.now(),
      score: score,
      total: total,
      needsReview: needsReview,
      gradeItemId: gradeItemId,
      details: details,
    );

    await db.transaction((txn) async {
      await txn.insert('scan_results', result.toMap());
      final batch = txn.batch();
      for (final d in details) {
        batch.insert('scan_result_details', d.toMap(id));
      }
      await batch.commit(noResult: true);
    });
    return id;
  }

  /// Records a scan's score directly into the real gradebook -- a
  /// `grade_items` row (creating one on first use of a given
  /// category/subcategory/period combination, reusing it on subsequent
  /// scans against the same assessment) plus the student's
  /// `student_grades` entry -- so the score shows up in Class Gradebook /
  /// Grade Category screens immediately, not just in OMR's own scan
  /// history. Returns the grade_items id the score was recorded against,
  /// for saveScanResult()'s gradeItemId to point back to.
  Future<String> syncScoreToGradebook({
    required String sectionId,
    required String categoryId,
    String? subcategoryId,
    required String periodId,
    String? existingItemId,
    required String itemTitle,
    required int maxPoints,
    required String studentId,
    required int score,
  }) async {
    final gradeRepo = GradebookRepository();
    final itemId = existingItemId ?? _uuid.v4();

    if (existingItemId == null) {
      await gradeRepo.createGradeItem(
        id: itemId,
        sectionId: sectionId,
        categoryId: categoryId,
        subcategoryId: subcategoryId,
        periodId: periodId,
        title: itemTitle,
        maxPoints: maxPoints,
        dateCreated: DateTime.now().toIso8601String(),
      );
    }

    await gradeRepo.saveStudentScores([
      {'student_id': studentId, 'item_id': itemId, 'score_achieved': score},
    ]);

    return itemId;
  }

  Future<List<ScanResult>> getResultsForSheet(String sheetId) async {
    final db = await _db.database;
    final resultRows = await db.query(
      'scan_results',
      where: 'sheet_id = ?',
      whereArgs: [sheetId],
      orderBy: 'scanned_at DESC',
    );

    final results = <ScanResult>[];
    for (final row in resultRows) {
      final detailRows = await db.query(
        'scan_result_details',
        where: 'result_id = ?',
        whereArgs: [row['id']],
        orderBy: 'question_number ASC',
      );
      results.add(
        ScanResult.fromMap(
          row,
          detailRows.map(ScanResultDetail.fromMap).toList(),
        ),
      );
    }
    return results;
  }

  Future<void> deleteScanResult(String resultId) async {
    final db = await _db.database;
    await db.delete('scan_results', where: 'id = ?', whereArgs: [resultId]);
  }

  // ── Item analysis ──────────────────────────────────────────────────────

  /// Builds the full item-analysis breakdown for a sheet: per-question
  /// difficulty index, grouped by competency, from every scan on record.
  /// Pure aggregation over already-saved detail rows -- no image work here.
  Future<List<CompetencyAnalysis>> getItemAnalysis(String sheetId) async {
    final db = await _db.database;

    final items = await getItems(sheetId);
    final competencies = await getCompetencies(sheetId);
    final competencyNameById = {for (final c in competencies) c.id: c.name};

    // One aggregate query per question keeps this simple and readable;
    // sheets are small (tens of questions) so N+1 here is not a real cost.
    final questionAnalyses = <QuestionAnalysis>[];
    for (final item in items) {
      final rows = await db.rawQuery(
        '''
        SELECT
          COUNT(*) AS attempts,
          SUM(is_correct) AS correct
        FROM scan_result_details srd
        JOIN scan_results sr ON sr.id = srd.result_id
        WHERE sr.sheet_id = ? AND srd.question_number = ?
      ''',
        [sheetId, item.questionNumber],
      );

      final attempts = (rows.first['attempts'] as int?) ?? 0;
      final correct = (rows.first['correct'] as int?) ?? 0;

      questionAnalyses.add(
        QuestionAnalysis(
          questionNumber: item.questionNumber,
          correctAnswer: item.correctAnswer,
          competencyName: item.competencyId != null
              ? competencyNameById[item.competencyId]
              : null,
          correctCount: correct,
          attemptCount: attempts,
        ),
      );
    }

    // Group by competency (nulls bucketed under "Untagged") preserving
    // competency order_index, with untagged questions last.
    final byCompetency = <String?, List<QuestionAnalysis>>{};
    for (final item in items) {
      final qa = questionAnalyses.firstWhere(
        (q) => q.questionNumber == item.questionNumber,
      );
      byCompetency.putIfAbsent(item.competencyId, () => []).add(qa);
    }

    final result = <CompetencyAnalysis>[];
    for (final c in competencies) {
      if (byCompetency.containsKey(c.id)) {
        result.add(
          CompetencyAnalysis(
            competencyId: c.id,
            competencyName: c.name,
            questions: byCompetency[c.id]!,
          ),
        );
      }
    }
    if (byCompetency.containsKey(null)) {
      result.add(
        CompetencyAnalysis(
          competencyId: null,
          competencyName: 'Untagged',
          questions: byCompetency[null]!,
        ),
      );
    }
    return result;
  }
}
