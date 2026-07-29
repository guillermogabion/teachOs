import 'dart:convert';

import 'package:sqflite_sqlcipher/sqflite.dart';

import '../models/lesson_plan_enums.dart';
import '../models/lesson_plan_model.dart';
import '../models/lesson_section_model.dart';

/// Handles all reads/writes for LessonPlan + LessonSection.
/// Keeps the JSON-encoding/decoding and enum<->string conversion
/// contained here, so nothing above this layer (domain, UI) ever
/// deals with raw DB rows.
class LessonPlannerDao {
  final Database db;
  const LessonPlannerDao(this.db);

  // ---------------------------------------------------------------------
  // LessonPlan
  // ---------------------------------------------------------------------

  /// Inserts a new plan AND its 9 empty sections in one transaction,
  /// so a plan never briefly exists without its full set of sections.
  Future<void> createPlanWithEmptySections(
    LessonPlan plan,
    List<LessonSection> emptySections,
  ) async {
    await db.transaction((txn) async {
      await txn.insert('lesson_plans', _planToRow(plan));
      for (final section in emptySections) {
        await txn.insert('lesson_sections', _sectionToRow(section));
      }
    });
  }

  Future<void> updatePlan(LessonPlan plan) async {
    await db.update(
      'lesson_plans',
      _planToRow(plan),
      where: 'id = ?',
      whereArgs: [plan.id],
    );
  }

  Future<LessonPlan?> getPlan(String id) async {
    final rows = await db.query(
      'lesson_plans',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) return null;
    return _planFromRow(rows.first);
  }

  Future<List<LessonPlan>> getAllPlans() async {
    final rows = await db.query('lesson_plans', orderBy: 'updated_at DESC');
    return rows.map(_planFromRow).toList();
  }

  /// Deletes the plan; its sections go with it via ON DELETE CASCADE.
  Future<void> deletePlan(String id) async {
    await db.delete('lesson_plans', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------------
  // LessonSection
  // ---------------------------------------------------------------------

  Future<List<LessonSection>> getSectionsForPlan(String lessonPlanId) async {
    final rows = await db.query(
      'lesson_sections',
      where: 'lesson_plan_id = ?',
      whereArgs: [lessonPlanId],
    );
    final sections = rows.map(_sectionFromRow).toList();
    // Keep the fixed template order regardless of insertion/row order.
    sections.sort(
      (a, b) => LessonSectionType.values
          .indexOf(a.sectionType)
          .compareTo(LessonSectionType.values.indexOf(b.sectionType)),
    );
    return sections;
  }

  /// Updates ONLY the given section's row. This is the method the
  /// regenerate flow calls — it never touches any other section.
  Future<void> updateSection(LessonSection section) async {
    await db.update(
      'lesson_sections',
      _sectionToRow(section),
      where: 'id = ?',
      whereArgs: [section.id],
    );
  }

  // ---------------------------------------------------------------------
  // Row <-> Model conversion
  // ---------------------------------------------------------------------

  Map<String, dynamic> _planToRow(LessonPlan plan) {
    final json = plan.toJson();
    return {
      'id': json['id'],
      'subject': json['subject'],
      'grade_level': json['gradeLevel'],
      'quarter': json['quarter'],
      'topic': json['topic'],
      'lesson_title': json['lessonTitle'],
      'learning_competency': json['learningCompetency'],
      'lesson_duration_minutes': json['lessonDurationMinutes'],
      'objectives': jsonEncode(json['objectives']),
      'teaching_strategies': jsonEncode(json['teachingStrategies']),
      'learning_styles': jsonEncode(json['learningStyles']),
      'resources': jsonEncode(json['resources']),
      'assessment_types': jsonEncode(json['assessmentTypes']),
      'blooms_levels': jsonEncode(json['bloomsLevels']),
      'class_size': json['classSize'],
      'student_ability': json['studentAbility'],
      'differentiated_instruction': (json['differentiatedInstruction'] as bool)
          ? 1
          : 0,
      'language': json['language'],
      'special_instructions': json['specialInstructions'],
      'created_at': json['createdAt'],
      'updated_at': json['updatedAt'],
    };
  }

  LessonPlan _planFromRow(Map<String, dynamic> row) {
    return LessonPlan.fromJson({
      'id': row['id'],
      'subject': row['subject'],
      'gradeLevel': row['grade_level'],
      'quarter': row['quarter'],
      'topic': row['topic'],
      'lessonTitle': row['lesson_title'],
      'learningCompetency': row['learning_competency'],
      'lessonDurationMinutes': row['lesson_duration_minutes'],
      'objectives': jsonDecode(row['objectives'] as String),
      'teachingStrategies': jsonDecode(row['teaching_strategies'] as String),
      'learningStyles': jsonDecode(row['learning_styles'] as String),
      'resources': jsonDecode(row['resources'] as String),
      'assessmentTypes': jsonDecode(row['assessment_types'] as String),
      'bloomsLevels': jsonDecode(row['blooms_levels'] as String),
      'classSize': row['class_size'],
      'studentAbility': row['student_ability'],
      'differentiatedInstruction': row['differentiated_instruction'] == 1,
      'language': row['language'],
      'specialInstructions': row['special_instructions'],
      'createdAt': row['created_at'],
      'updatedAt': row['updated_at'],
    });
  }

  Map<String, dynamic> _sectionToRow(LessonSection section) {
    final json = section.toJson();
    return {
      'id': json['id'],
      'lesson_plan_id': json['lessonPlanId'],
      'section_type': json['sectionType'],
      'content_json': jsonEncode(json['contentJson']),
      'generated_at': json['generatedAt'],
      'is_edited': (json['isEdited'] as bool) ? 1 : 0,
    };
  }

  LessonSection _sectionFromRow(Map<String, dynamic> row) {
    return LessonSection.fromJson({
      'id': row['id'],
      'lessonPlanId': row['lesson_plan_id'],
      'sectionType': row['section_type'],
      'contentJson': jsonDecode(row['content_json'] as String),
      'generatedAt': row['generated_at'],
      'isEdited': row['is_edited'] == 1,
    });
  }
}
