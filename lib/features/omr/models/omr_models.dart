// lib/features/omr/models/omr_models.dart
//
// Plain data models for the camera-scanned bubble-sheet feature: answer key
// sheets, competency tags on individual questions, and the results of
// scanning a student's filled-in sheet against the key.

class Competency {
  final String id;
  final String sheetId;
  final String name;
  final int orderIndex;

  const Competency({
    required this.id,
    required this.sheetId,
    required this.name,
    required this.orderIndex,
  });

  factory Competency.fromMap(Map<String, dynamic> map) => Competency(
    id: map['id'] as String,
    sheetId: map['sheet_id'] as String,
    name: map['name'] as String,
    orderIndex: map['order_index'] as int,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'sheet_id': sheetId,
    'name': name,
    'order_index': orderIndex,
  };
}

class AnswerKeyItem {
  final int questionNumber;
  final String correctAnswer;
  final String? competencyId;

  const AnswerKeyItem({
    required this.questionNumber,
    required this.correctAnswer,
    this.competencyId,
  });

  factory AnswerKeyItem.fromMap(Map<String, dynamic> map) => AnswerKeyItem(
    questionNumber: map['question_number'] as int,
    correctAnswer: map['correct_answer'] as String,
    competencyId: map['competency_id'] as String?,
  );

  Map<String, dynamic> toMap(String sheetId) => {
    'sheet_id': sheetId,
    'question_number': questionNumber,
    'correct_answer': correctAnswer,
    'competency_id': competencyId,
  };

  AnswerKeyItem copyWith({String? correctAnswer, String? competencyId}) {
    return AnswerKeyItem(
      questionNumber: questionNumber,
      correctAnswer: correctAnswer ?? this.correctAnswer,
      competencyId: competencyId ?? this.competencyId,
    );
  }
}

class AnswerKeySheet {
  final String id;
  final String title;
  final String? sectionId;
  final String? subjectId;
  final int numQuestions;
  final int choicesPerQuestion;
  final List<String> choiceLabels;
  final DateTime createdAt;
  final bool isArchived;

  /// What kind of grading this sheet counts toward -- set once when the
  /// sheet is created rather than re-picked on every scan. [categoryId]
  /// and [periodId] are effectively required for any newly-created sheet
  /// (enforced in AnswerKeySetupScreen, not at the DB level, so sheets
  /// created before this field existed don't break). [subcategoryId] is
  /// only set if the category has subcategories.
  final String? categoryId;
  final String? subcategoryId;
  final String? periodId;

  /// The actual grade_items row this sheet's scores are recorded under.
  /// Null until the sheet's first confirmed scan, which creates it lazily
  /// (see OmrRepository.syncScoreToGradebook /
  /// OmrRepository.setSheetGradeItemId) -- every scan after that reuses
  /// the same task instead of creating a duplicate one.
  final String? gradeItemId;

  const AnswerKeySheet({
    required this.id,
    required this.title,
    this.sectionId,
    this.subjectId,
    required this.numQuestions,
    required this.choicesPerQuestion,
    required this.choiceLabels,
    required this.createdAt,
    this.isArchived = false,
    this.categoryId,
    this.subcategoryId,
    this.periodId,
    this.gradeItemId,
  });

  factory AnswerKeySheet.fromMap(Map<String, dynamic> map) {
    final rawLabels = map['choice_labels'] as String? ?? '["A","B","C","D"]';
    final labels = (rawLabels.startsWith('['))
        ? List<String>.from(
            (rawLabels
                    .replaceAll('[', '')
                    .replaceAll(']', '')
                    .replaceAll('"', ''))
                .split(',')
                .map((s) => s.trim()),
          )
        : const ['A', 'B', 'C', 'D'];

    return AnswerKeySheet(
      id: map['id'] as String,
      title: map['title'] as String,
      sectionId: map['section_id'] as String?,
      subjectId: map['subject_id'] as String?,
      numQuestions: map['num_questions'] as int,
      choicesPerQuestion: map['choices_per_question'] as int,
      choiceLabels: labels,
      createdAt: DateTime.parse(map['created_at'] as String),
      isArchived: (map['is_archived'] as int? ?? 0) == 1,
      categoryId: map['category_id'] as String?,
      subcategoryId: map['subcategory_id'] as String?,
      periodId: map['period_id'] as String?,
      gradeItemId: map['grade_item_id'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'section_id': sectionId,
    'subject_id': subjectId,
    'num_questions': numQuestions,
    'choices_per_question': choicesPerQuestion,
    'choice_labels': '[${choiceLabels.map((l) => '"$l"').join(',')}]',
    'created_at': createdAt.toIso8601String(),
    'is_archived': isArchived ? 1 : 0,
    'category_id': categoryId,
    'subcategory_id': subcategoryId,
    'period_id': periodId,
    'grade_item_id': gradeItemId,
  };

  AnswerKeySheet copyWith({String? gradeItemId}) => AnswerKeySheet(
    id: id,
    title: title,
    sectionId: sectionId,
    subjectId: subjectId,
    numQuestions: numQuestions,
    choicesPerQuestion: choicesPerQuestion,
    choiceLabels: choiceLabels,
    createdAt: createdAt,
    isArchived: isArchived,
    categoryId: categoryId,
    subcategoryId: subcategoryId,
    periodId: periodId,
    gradeItemId: gradeItemId ?? this.gradeItemId,
  );
}

/// Confidence the scanner had in a single detected answer. Mirrors the
/// levels used in the OpenCV prototype (bubble_sheet_scanner.py) so the two
/// pipelines stay conceptually aligned.
enum ScanConfidence { high, low, blank }

extension ScanConfidenceX on ScanConfidence {
  String get dbValue => switch (this) {
    ScanConfidence.high => 'high',
    ScanConfidence.low => 'low',
    ScanConfidence.blank => 'blank',
  };

  static ScanConfidence fromDb(String value) => switch (value) {
    'high' => ScanConfidence.high,
    'blank' => ScanConfidence.blank,
    _ => ScanConfidence.low,
  };
}

class ScanResultDetail {
  final int questionNumber;
  final String? detectedAnswer;
  final bool isCorrect;
  final ScanConfidence confidence;

  const ScanResultDetail({
    required this.questionNumber,
    required this.detectedAnswer,
    required this.isCorrect,
    required this.confidence,
  });

  factory ScanResultDetail.fromMap(Map<String, dynamic> map) =>
      ScanResultDetail(
        questionNumber: map['question_number'] as int,
        detectedAnswer: map['detected_answer'] as String?,
        isCorrect: (map['is_correct'] as int) == 1,
        confidence: ScanConfidenceX.fromDb(map['confidence'] as String),
      );

  Map<String, dynamic> toMap(String resultId) => {
    'result_id': resultId,
    'question_number': questionNumber,
    'detected_answer': detectedAnswer,
    'is_correct': isCorrect ? 1 : 0,
    'confidence': confidence.dbValue,
  };
}

class ScanResult {
  final String id;
  final String sheetId;
  final String? studentId;
  final DateTime scannedAt;
  final int score;
  final int total;
  final bool needsReview;
  final String? gradeItemId;
  final List<ScanResultDetail> details;

  const ScanResult({
    required this.id,
    required this.sheetId,
    required this.studentId,
    required this.scannedAt,
    required this.score,
    required this.total,
    required this.needsReview,
    this.gradeItemId,
    required this.details,
  });

  factory ScanResult.fromMap(
    Map<String, dynamic> map,
    List<ScanResultDetail> details,
  ) => ScanResult(
    id: map['id'] as String,
    sheetId: map['sheet_id'] as String,
    studentId: map['student_id'] as String?,
    scannedAt: DateTime.parse(map['scanned_at'] as String),
    score: map['score'] as int,
    total: map['total'] as int,
    needsReview: (map['needs_review'] as int? ?? 0) == 1,
    gradeItemId: map['grade_item_id'] as String?,
    details: details,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'sheet_id': sheetId,
    'student_id': studentId,
    'scanned_at': scannedAt.toIso8601String(),
    'score': score,
    'total': total,
    'needs_review': needsReview ? 1 : 0,
    'grade_item_id': gradeItemId,
  };
}

/// Aggregated view for the Item Analysis screen: for one question across
/// every scan recorded for a sheet, how many students got it right, and
/// which competency (if any) it belongs to.
class QuestionAnalysis {
  final int questionNumber;
  final String correctAnswer;
  final String? competencyName;
  final int correctCount;
  final int attemptCount;

  const QuestionAnalysis({
    required this.questionNumber,
    required this.correctAnswer,
    required this.competencyName,
    required this.correctCount,
    required this.attemptCount,
  });

  /// "Difficulty index" in classical item analysis: fraction of students
  /// who answered correctly. Despite the name, LOW values mean the
  /// question was hard, not easy.
  double get difficultyIndex =>
      attemptCount == 0 ? 0.0 : correctCount / attemptCount;
}

/// Aggregated per-competency mastery across all scans for a sheet.
class CompetencyAnalysis {
  final String? competencyId;
  final String competencyName; // "Untagged" if competencyId == null
  final List<QuestionAnalysis> questions;

  const CompetencyAnalysis({
    required this.competencyId,
    required this.competencyName,
    required this.questions,
  });

  double get masteryRate {
    if (questions.isEmpty) return 0.0;
    final totalCorrect = questions.fold<int>(
      0,
      (sum, q) => sum + q.correctCount,
    );
    final totalAttempts = questions.fold<int>(
      0,
      (sum, q) => sum + q.attemptCount,
    );
    return totalAttempts == 0 ? 0.0 : totalCorrect / totalAttempts;
  }
}

/// A single student pulled from a section's active roster. Used by
/// [OmrRepository.getRoster] to drive personalized, one-per-student
/// printable answer sheets (see AnswerSheetPdfService.buildForRoster).
class RosterStudent {
  final String id;
  final String fullName;

  const RosterStudent({required this.id, required this.fullName});

  factory RosterStudent.fromMap(Map<String, dynamic> map) => RosterStudent(
    id: map['id'].toString(),
    fullName: map['full_name'] as String,
  );
}
