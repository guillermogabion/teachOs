import 'package:sqflite_sqlcipher/sqflite.dart';

/// Adds the two Lesson Planner tables. Slot this into the existing
/// migration chain as version 17 (following the v13→v16 OMR migrations) —
/// call `runMigrationV17(db)` from the app's onUpgrade handler when
/// oldVersion < 17.
///
/// Design notes:
///   - Multi-select fields (teachingStrategies, resources, etc.) are
///     stored as JSON-encoded TEXT rather than junction tables. They're
///     small, fixed-vocabulary lists that are never queried/filtered on
///     independently, so a join table would add complexity with no
///     real benefit here.
///   - lesson_sections.content_json is also JSON-encoded TEXT for the
///     same reason — the shape varies per section_type and is only ever
///     read/written as a whole object, never queried by sub-field.
///   - ON DELETE CASCADE means deleting a lesson_plan row automatically
///     removes its 9 lesson_sections rows.
const String createLessonPlansTable = '''
CREATE TABLE lesson_plans (
  id TEXT PRIMARY KEY,
  subject TEXT NOT NULL,
  grade_level TEXT NOT NULL,
  quarter TEXT NOT NULL DEFAULT '',
  topic TEXT NOT NULL,
  lesson_title TEXT NOT NULL DEFAULT '',
  learning_competency TEXT NOT NULL,
  lesson_duration_minutes INTEGER NOT NULL,
  objectives TEXT NOT NULL DEFAULT '[]',
  teaching_strategies TEXT NOT NULL DEFAULT '[]',
  learning_styles TEXT NOT NULL DEFAULT '[]',
  resources TEXT NOT NULL DEFAULT '[]',
  assessment_types TEXT NOT NULL DEFAULT '[]',
  blooms_levels TEXT NOT NULL DEFAULT '[]',
  class_size INTEGER,
  student_ability TEXT,
  differentiated_instruction INTEGER NOT NULL DEFAULT 0,
  language TEXT NOT NULL DEFAULT 'english',
  special_instructions TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
)
''';

const String createLessonSectionsTable = '''
CREATE TABLE lesson_sections (
  id TEXT PRIMARY KEY,
  lesson_plan_id TEXT NOT NULL,
  section_type TEXT NOT NULL,
  content_json TEXT NOT NULL DEFAULT '{}',
  generated_at TEXT,
  is_edited INTEGER NOT NULL DEFAULT 0,
  FOREIGN KEY (lesson_plan_id) REFERENCES lesson_plans (id) ON DELETE CASCADE
)
''';

const String createLessonSectionsIndex = '''
CREATE INDEX idx_lesson_sections_plan_id ON lesson_sections (lesson_plan_id)
''';

Future<void> runMigrationV17(Database db) async {
  await db.execute(createLessonPlansTable);
  await db.execute(createLessonSectionsTable);
  await db.execute(createLessonSectionsIndex);
}
