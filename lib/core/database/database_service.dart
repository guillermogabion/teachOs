import 'package:path/path.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as sqflite_ffi;
import 'package:teacheros/core/database/encryption_service.dart';
import 'package:teacheros/features/lesson_planner/data/local/lesson_planner_db.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService._init();
  static Database? _database;

  // ✅ Single source of truth for the schema version. Referenced by both
  // openDatabase() calls below AND by backup_service.dart when stamping a
  // restored database's user_version. Previously the restore path hardcoded
  // "2" independently of this number, which drifted as the schema evolved —
  // a restored db got tagged as version 2, then reopening it here at
  // version 22 replayed every migration 3->22 against data that already had
  // that schema, causing "table X already exists" (e.g. lesson_plans from
  // the v17 migration) right after every successful restore.
  static const int currentVersion = 22;

  DatabaseService._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('teacher_os.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbDir = await getApplicationDocumentsDirectory();
    final path = join(dbDir.path, filePath);

    final isDesktop =
        defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS;

    if (isDesktop) {
      sqflite_ffi.sqfliteFfiInit();
      return await sqflite_ffi.databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version:
              currentVersion, // v11: topic-based QB  v12: choices column  v14: OMR answer keys / scan results  v15: scan_results.grade_item_id  v16: answer_key_sheets grading classification  v17: AI Lesson Planner tables  v18: sections.start_time/end_time (optional class schedule)  v19: sections.schedule_days (which days a class meets)  v20: derive active school year  v21: grading_frameworks.custom_template_path (teacher-supplied Excel Class Record template)  v22: license_state table (DB-backed licensing incl. beta trial)
          onCreate: _createDB,
          onConfigure: _onConfigure,
          onUpgrade: _onUpgrade,
        ),
      );
    }

    final password = await EncryptionService.getDatabasePassword();
    return await openDatabase(
      path,
      version:
          currentVersion, // v11: topic-based QB  v12: choices column  v14: OMR answer keys / scan results  v15: scan_results.grade_item_id  v16: answer_key_sheets grading classification  v17: AI Lesson Planner tables  v18: sections.start_time/end_time (optional class schedule)  v19: sections.schedule_days (which days a class meets)  v20: derive active school year  v21: grading_frameworks.custom_template_path (teacher-supplied Excel Class Record template)  v22: license_state table (DB-backed licensing incl. beta trial)
      password: password,
      onCreate: _createDB,
      onConfigure: _onConfigure,
      onUpgrade: _onUpgrade,
    );
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // Migration from Version 1 -> 2
    if (oldVersion < 2) {
      final columns = await db.rawQuery('PRAGMA table_info(students)');
      final columnNames = columns.map((c) => c['name'] as String).toList();

      if (!columnNames.contains('middle_name')) {
        await db.execute('ALTER TABLE students ADD COLUMN middle_name TEXT;');
      }
      if (!columnNames.contains('birthdate')) {
        await db.execute('ALTER TABLE students ADD COLUMN birthdate TEXT;');
      }
    }

    // Migration from Version 2 -> 3
    if (oldVersion < 3) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS grading_frameworks (
          id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, is_default INTEGER DEFAULT 0
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS academic_periods (
          id TEXT PRIMARY KEY, framework_id TEXT NOT NULL, name TEXT NOT NULL, order_index INTEGER NOT NULL,
          FOREIGN KEY (framework_id) REFERENCES grading_frameworks (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS transmutation_rules (
          id TEXT PRIMARY KEY, framework_id TEXT NOT NULL, min_grade REAL NOT NULL, max_grade REAL NOT NULL,
          transmuted_value REAL NOT NULL, descriptor TEXT,
          FOREIGN KEY (framework_id) REFERENCES grading_frameworks (id) ON DELETE CASCADE
        )
      ''');

      await db.execute('''
        INSERT OR IGNORE INTO grading_frameworks (id, name, description, is_default) 
        VALUES ('default_framework', 'Legacy Config', 'Auto-generated during update', 1)
      ''');

      var cols = await db.rawQuery('PRAGMA table_info(sections)');
      var colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('framework_id')) {
        await db.execute(
          "ALTER TABLE sections ADD COLUMN framework_id TEXT NOT NULL DEFAULT 'default_framework';",
        );
      }

      cols = await db.rawQuery('PRAGMA table_info(grade_categories)');
      colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('framework_id')) {
        await db.execute(
          "ALTER TABLE grade_categories ADD COLUMN framework_id TEXT NOT NULL DEFAULT 'default_framework';",
        );
      }

      cols = await db.rawQuery('PRAGMA table_info(assessments)');
      colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('period_id')) {
        await db.execute(
          "ALTER TABLE assessments ADD COLUMN period_id TEXT NOT NULL DEFAULT 'default_period';",
        );
      }
      if (!colNames.contains('category_id')) {
        await db.execute(
          "ALTER TABLE assessments ADD COLUMN category_id TEXT NOT NULL DEFAULT 'default_category';",
        );
      }
      if (!colNames.contains('order_index')) {
        await db.execute(
          "ALTER TABLE assessments ADD COLUMN order_index INTEGER NOT NULL DEFAULT 0;",
        );
      }
    }

    // Migration from Version 3 -> 4
    if (oldVersion < 4) {
      final cols = await db.rawQuery('PRAGMA table_info(grade_categories)');
      final colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('order_index')) {
        await db.execute(
          "ALTER TABLE grade_categories ADD COLUMN order_index INTEGER NOT NULL DEFAULT 0;",
        );
      }
      if (!colNames.contains('weight_percentage')) {
        await db.execute(
          "ALTER TABLE grade_categories ADD COLUMN weight_percentage REAL NOT NULL DEFAULT 0.0;",
        );
        if (colNames.contains('weight')) {
          await db.execute(
            "UPDATE grade_categories SET weight_percentage = weight;",
          );
        }
      }
    }

    // Migration from Version 4 -> 5
    if (oldVersion < 5) {
      await db.execute('''
        CREATE TABLE grade_categories_new (
          id TEXT PRIMARY KEY, framework_id TEXT NOT NULL, name TEXT NOT NULL,
          weight_percentage REAL NOT NULL, order_index INTEGER NOT NULL,
          FOREIGN KEY (framework_id) REFERENCES grading_frameworks (id) ON DELETE CASCADE
        )
      ''');
      await db.execute('''
        INSERT INTO grade_categories_new (id, framework_id, name, weight_percentage, order_index)
        SELECT id, framework_id, name, weight_percentage, order_index FROM grade_categories
      ''');
      await db.execute('DROP TABLE grade_categories');
      await db.execute(
        'ALTER TABLE grade_categories_new RENAME TO grade_categories',
      );
    }

    // Migration from Version 5 -> 6
    if (oldVersion < 6) {
      final cols = await db.rawQuery('PRAGMA table_info(grade_items)');
      final colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('section_id')) {
        await db.execute(
          "ALTER TABLE grade_items ADD COLUMN section_id TEXT NOT NULL DEFAULT ''",
        );
      }
    }

    // Migration from Version 6 -> 7
    if (oldVersion < 7) {
      final cols = await db.rawQuery('PRAGMA table_info(assignments)');
      final colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('period_id')) {
        await db.execute(
          "ALTER TABLE assignments ADD COLUMN period_id TEXT DEFAULT NULL",
        );
        final sections = await db.rawQuery(
          'SELECT DISTINCT s.id, s.framework_id FROM assignments a JOIN sections s ON a.section_id = s.id',
        );
        for (var section in sections) {
          final sectionId = section['id'] as String;
          final frameworkId = section['framework_id'] as String;
          final assignments = await db.rawQuery(
            'SELECT id, quarter_number FROM assignments WHERE section_id = ?',
            [sectionId],
          );
          for (var assignment in assignments) {
            final assignmentId = assignment['id'] as String;
            final quarterNum = assignment['quarter_number'] as int?;
            if (quarterNum != null && quarterNum > 0) {
              final period = await db.rawQuery(
                'SELECT id FROM academic_periods WHERE framework_id = ? AND order_index = ?',
                [frameworkId, quarterNum - 1],
              );
              if (period.isNotEmpty) {
                await db.update(
                  'assignments',
                  {'period_id': period.first['id'] as String},
                  where: 'id = ?',
                  whereArgs: [assignmentId],
                );
              }
            }
          }
        }
      }
    }

    // Migration from Version 7 -> 8
    if (oldVersion < 8) {
      await db.execute('''
        CREATE TABLE submissions_new (
          id TEXT PRIMARY KEY, assignment_id TEXT NOT NULL, student_id TEXT NOT NULL, status TEXT NOT NULL, score REAL,
          FOREIGN KEY (assignment_id) REFERENCES assignments (id) ON DELETE CASCADE,
          FOREIGN KEY (student_id) REFERENCES students (id) ON DELETE CASCADE
        )
      ''');
      final cols = await db.rawQuery('PRAGMA table_info(submissions)');
      final colNames = cols.map((c) => c['name'] as String).toList();
      if (colNames.contains('assessment_id')) {
        await db.execute(
          'INSERT INTO submissions_new (id, assignment_id, student_id, status, score) SELECT id, assessment_id, student_id, status, score FROM submissions',
        );
      } else if (colNames.contains('assignment_id')) {
        await db.execute(
          'INSERT INTO submissions_new (id, assignment_id, student_id, status, score) SELECT id, assignment_id, student_id, status, score FROM submissions',
        );
      }
      await db.execute('DROP TABLE submissions');
      await db.execute('ALTER TABLE submissions_new RENAME TO submissions');
    }

    // Migration from Version 8 -> 9
    if (oldVersion < 9) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS grade_subcategories (
          id TEXT PRIMARY KEY, category_id TEXT NOT NULL, name TEXT NOT NULL, weight_percentage REAL, order_index INTEGER NOT NULL,
          FOREIGN KEY (category_id) REFERENCES grade_categories (id) ON DELETE CASCADE
        )
      ''');
      final itemCols = await db.rawQuery('PRAGMA table_info(grade_items)');
      final itemColNames = itemCols.map((c) => c['name'] as String).toList();
      if (!itemColNames.contains('subcategory_id')) {
        await db.execute(
          'ALTER TABLE grade_items ADD COLUMN subcategory_id TEXT;',
        );
      }
      await _seedDepEdDefaultsIfNeeded(db);
    }

    // MIGRATION TRACK 9 -> 10: Append missing period_id field to grade_items
    if (oldVersion < 10) {
      final cols = await db.rawQuery('PRAGMA table_info(grade_items)');
      final colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('period_id')) {
        await db.execute('ALTER TABLE grade_items ADD COLUMN period_id TEXT;');
      }
    }

    // MIGRATION 10 -> 11: Topic-based question bank (school-year-independent)
    if (oldVersion < 11) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS question_topics (
          id         TEXT PRIMARY KEY,
          title      TEXT NOT NULL,
          created_at TEXT NOT NULL
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS question_bank_v2 (
          id            TEXT PRIMARY KEY,
          topic_id      TEXT NOT NULL,
          type          TEXT NOT NULL,
          question_text TEXT NOT NULL,
          metadata_tags TEXT,
          choices       TEXT,
          FOREIGN KEY (topic_id) REFERENCES question_topics (id) ON DELETE CASCADE
        )
      ''');
      // Migrate any existing rows from the old assessment-bound table
      final oldRows = await db.rawQuery(
        'SELECT COUNT(*) as c FROM question_bank',
      );
      final oldCount = (oldRows.first['c'] as int?) ?? 0;
      if (oldCount > 0) {
        const migId = 'topic_migrated_legacy';
        await db.execute(
          "INSERT OR IGNORE INTO question_topics (id, title, created_at) "
          "VALUES ('$migId', 'Migrated Questions', '${DateTime.now().toIso8601String()}')",
        );
        await db.rawInsert(
          'INSERT OR IGNORE INTO question_bank_v2 '
          '(id, topic_id, type, question_text, metadata_tags) '
          "SELECT id, '$migId', type, question_text, metadata_tags FROM question_bank",
        );
      }
    }

    // MIGRATION 11 -> 12: Add choices column to question_bank_v2
    if (oldVersion < 12) {
      final cols = await db.rawQuery('PRAGMA table_info(question_bank_v2)');
      final colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('choices')) {
        await db.execute(
          'ALTER TABLE question_bank_v2 ADD COLUMN choices TEXT;',
        );
      }
    }

    if (oldVersion < 13) {
      await db.execute('''
        UPDATE question_bank_v2
        SET choices = '["True","False"]'
        WHERE type = 'True/False' AND (choices IS NULL OR choices = '')
      ''');
    }

    // MIGRATION 13 -> 14: OMR camera-scanned answer sheets, competency-tagged
    // item analysis, and per-student scan results.
    if (oldVersion < 14) {
      await _createOmrTables(db);
    }

    // MIGRATION 14 -> 15: link a scan result back to the real gradebook
    // entry (grade_items row) it was recorded against, once the OMR scan
    // flow started writing student_grades directly instead of only
    // keeping its own isolated scan_results history. Nullable -- older
    // scans, or scans never attached to an assessment, simply have no
    // link.
    if (oldVersion < 15) {
      final columns = await db.rawQuery('PRAGMA table_info(scan_results)');
      final columnNames = columns.map((c) => c['name'] as String).toList();
      if (!columnNames.contains('grade_item_id')) {
        await db.execute(
          'ALTER TABLE scan_results ADD COLUMN grade_item_id TEXT REFERENCES grade_items (id) ON DELETE SET NULL',
        );
      }
    }

    // MIGRATION 15 -> 16: an answer key sheet now declares up front which
    // "kind of grading" it belongs to -- category, optional subcategory,
    // and grading period -- instead of that being picked over again on
    // every single scan. grade_item_id is the actual grade_items row,
    // created lazily on the sheet's first confirmed scan and reused for
    // every scan after that, so repeated scans of the same sheet don't
    // create duplicate gradebook tasks. All nullable: existing sheets
    // created before this migration have no classification until a
    // teacher edits them to set one.
    if (oldVersion < 16) {
      final columns = await db.rawQuery('PRAGMA table_info(answer_key_sheets)');
      final columnNames = columns.map((c) => c['name'] as String).toList();
      if (!columnNames.contains('category_id')) {
        await db.execute(
          'ALTER TABLE answer_key_sheets ADD COLUMN category_id TEXT REFERENCES grade_categories (id) ON DELETE SET NULL',
        );
      }
      if (!columnNames.contains('subcategory_id')) {
        await db.execute(
          'ALTER TABLE answer_key_sheets ADD COLUMN subcategory_id TEXT REFERENCES grade_subcategories (id) ON DELETE SET NULL',
        );
      }
      if (!columnNames.contains('period_id')) {
        await db.execute(
          'ALTER TABLE answer_key_sheets ADD COLUMN period_id TEXT REFERENCES academic_periods (id) ON DELETE SET NULL',
        );
      }
      if (!columnNames.contains('grade_item_id')) {
        await db.execute(
          'ALTER TABLE answer_key_sheets ADD COLUMN grade_item_id TEXT REFERENCES grade_items (id) ON DELETE SET NULL',
        );
      }
    }

    // MIGRATION 16 -> 17: AI Lesson Planner — adds lesson_plans and
    // lesson_sections. This was previously written (lesson_planner_db.dart)
    // but never actually wired into onUpgrade/onCreate, so the tables
    // never existed on any real device.
    if (oldVersion < 17) {
      await runMigrationV17(db);
    }

    // MIGRATION 17 -> 18: optional per-class schedule. A class (a
    // `sections` row) can now carry a start_time/end_time so the
    // dashboard can show "In Progress"/"Upcoming" for today's classes.
    // Both columns are nullable -- existing classes simply have no
    // schedule until a teacher sets one via the edit screen.
    if (oldVersion < 18) {
      final cols = await db.rawQuery('PRAGMA table_info(sections)');
      final colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('start_time')) {
        await db.execute('ALTER TABLE sections ADD COLUMN start_time TEXT;');
      }
      if (!colNames.contains('end_time')) {
        await db.execute('ALTER TABLE sections ADD COLUMN end_time TEXT;');
      }
    }

    // MIGRATION 18 -> 19: which days a class meets (whole week, MWF,
    // T/TH, or a custom set), stored as a comma-separated list of ISO
    // weekday ints (1=Mon..7=Sun). Empty/NULL means "every day", so
    // existing classes keep showing up daily until a teacher sets days.
    if (oldVersion < 19) {
      final cols = await db.rawQuery('PRAGMA table_info(sections)');
      final colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('schedule_days')) {
        await db.execute('ALTER TABLE sections ADD COLUMN schedule_days TEXT;');
      }
    }

    // MIGRATION 19 -> 20: is_active was added to school_years but
    // nothing has ever actually set it -- every row sits at its
    // DEFAULT 0 forever, breaking any query that filters on the active
    // year (e.g. enrollment gender distribution). Derive the correct
    // active year from whichever non-archived sections/classes
    // actually reference it, since that's the only reliable signal
    // for "which year is really in use" that already exists.
    if (oldVersion < 20) {
      final referencedYears = await db.rawQuery(
        'SELECT DISTINCT school_year_id FROM sections WHERE is_archived = 0',
      );

      if (referencedYears.isNotEmpty) {
        // If more than one year is somehow referenced, prefer the most
        // recent one (ids sort as "2026-2027" etc., so max = latest)
        // rather than guessing which the user actually wants active.
        final yearIds =
            referencedYears.map((r) => r['school_year_id'] as String).toList()
              ..sort();
        final activeYearId = yearIds.last;

        await db.update('school_years', {'is_active': 0});
        await db.update(
          'school_years',
          {'is_active': 1},
          where: 'id = ?',
          whereArgs: [activeYearId],
        );
      }
    }

    // MIGRATION 20 -> 21: grading_frameworks.custom_template_path. Lets a
    // framework point at a teacher-supplied Excel Class Record template
    // (the DepEd form changes from time to time, e.g. per school year or
    // curriculum revision) instead of the one bundled with the app. NULL
    // means "use the bundled default template", so every existing
    // framework keeps exporting exactly as before until a teacher
    // explicitly attaches one.
    if (oldVersion < 21) {
      final cols = await db.rawQuery('PRAGMA table_info(grading_frameworks)');
      final colNames = cols.map((c) => c['name'] as String).toList();
      if (!colNames.contains('custom_template_path')) {
        await db.execute(
          'ALTER TABLE grading_frameworks ADD COLUMN custom_template_path TEXT;',
        );
      }
    }

    // MIGRATION 21 -> 22: license_state. Moves licensing (including the
    // beta trial grant) off SharedPreferences and into the same database
    // as everything else -- a single row (id = 1) holding the whole
    // license snapshot LicenseService used to keep in prefs.
    if (oldVersion < 22) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS license_state (
          id INTEGER PRIMARY KEY CHECK (id = 1),
          device_id TEXT,
          is_activated INTEGER NOT NULL DEFAULT 0,
          is_beta INTEGER NOT NULL DEFAULT 0,
          license_key TEXT,
          email TEXT,
          status TEXT,
          plan_name TEXT,
          max_devices INTEGER,
          activated_at TEXT,
          expires_at TEXT,
          last_validated_at TEXT
        )
      ''');
    }
  }

  Future<void> _createOmrTables(Database db) async {
    // One answer_key_sheets row = one printed bubble-sheet template/answer
    // key a teacher builds once and reuses across a class. Deliberately not
    // tied to `assessments` (assessment-bound) or `question_bank_v2`
    // (topic-bound) -- an OMR sheet may cover neither, e.g. a quick quiz
    // scored on the fly, so it gets its own top-level identity and can
    // optionally reference either.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS answer_key_sheets (
        id                    TEXT PRIMARY KEY,
        title                 TEXT NOT NULL,
        section_id            TEXT,
        subject_id            TEXT,
        num_questions         INTEGER NOT NULL,
        choices_per_question  INTEGER NOT NULL DEFAULT 4,
        choice_labels         TEXT NOT NULL DEFAULT '["A","B","C","D"]',
        created_at            TEXT NOT NULL,
        is_archived           INTEGER NOT NULL DEFAULT 0,
        category_id           TEXT,
        subcategory_id        TEXT,
        period_id             TEXT,
        grade_item_id         TEXT,
        FOREIGN KEY (section_id) REFERENCES sections (id) ON DELETE SET NULL,
        FOREIGN KEY (subject_id) REFERENCES subjects (id) ON DELETE SET NULL,
        FOREIGN KEY (category_id) REFERENCES grade_categories (id) ON DELETE SET NULL,
        FOREIGN KEY (subcategory_id) REFERENCES grade_subcategories (id) ON DELETE SET NULL,
        FOREIGN KEY (period_id) REFERENCES academic_periods (id) ON DELETE SET NULL,
        FOREIGN KEY (grade_item_id) REFERENCES grade_items (id) ON DELETE SET NULL
      )
    ''');

    // A competency is just a named grouping of question numbers within one
    // sheet ("Addition of Fractions" = Q1-5). Kept per-sheet rather than
    // global so the same competency name can mean different question
    // ranges on different quizzes without cross-contamination.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS competencies (
        id          TEXT PRIMARY KEY,
        sheet_id    TEXT NOT NULL,
        name        TEXT NOT NULL,
        order_index INTEGER NOT NULL,
        FOREIGN KEY (sheet_id) REFERENCES answer_key_sheets (id) ON DELETE CASCADE
      )
    ''');

    // One row per question in the key. competency_id is nullable -- a
    // teacher can tag competencies incrementally and leave the rest
    // untagged without breaking scoring.
    await db.execute('''
      CREATE TABLE IF NOT EXISTS answer_key_items (
        sheet_id         TEXT NOT NULL,
        question_number  INTEGER NOT NULL,
        correct_answer   TEXT NOT NULL,
        competency_id    TEXT,
        PRIMARY KEY (sheet_id, question_number),
        FOREIGN KEY (sheet_id) REFERENCES answer_key_sheets (id) ON DELETE CASCADE,
        FOREIGN KEY (competency_id) REFERENCES competencies (id) ON DELETE SET NULL
      )
    ''');

    // One row per camera scan of one student's sheet. The captured photo
    // itself is never stored here or on disk past the scan -- only the
    // derived score and per-question detections, by design (see
    // BubbleScannerService.scanAndDelete).
    await db.execute('''
      CREATE TABLE IF NOT EXISTS scan_results (
        id            TEXT PRIMARY KEY,
        sheet_id      TEXT NOT NULL,
        student_id    TEXT,
        scanned_at    TEXT NOT NULL,
        score         INTEGER NOT NULL,
        total         INTEGER NOT NULL,
        needs_review  INTEGER NOT NULL DEFAULT 0,
        grade_item_id TEXT,
        FOREIGN KEY (sheet_id) REFERENCES answer_key_sheets (id) ON DELETE CASCADE,
        FOREIGN KEY (student_id) REFERENCES students (id) ON DELETE SET NULL,
        FOREIGN KEY (grade_item_id) REFERENCES grade_items (id) ON DELETE SET NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS scan_result_details (
        result_id        TEXT NOT NULL,
        question_number  INTEGER NOT NULL,
        detected_answer  TEXT,
        is_correct       INTEGER NOT NULL,
        confidence       TEXT NOT NULL,
        PRIMARY KEY (result_id, question_number),
        FOREIGN KEY (result_id) REFERENCES scan_results (id) ON DELETE CASCADE
      )
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_scan_results_sheet ON scan_results (sheet_id)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_answer_key_items_competency ON answer_key_items (competency_id)',
    );
  }

  Future<void> _seedDepEdDefaultsIfNeeded(
    Database db, {
    String frameworkId = 'default_framework',
  }) async {
    final existing = await db.query(
      'grade_categories',
      where: 'framework_id = ?',
      whereArgs: [frameworkId],
      limit: 1,
    );
    if (existing.isNotEmpty) return;

    const wwId = 'cat_ww_default';
    const ptId = 'cat_pt_default';
    const qaId = 'cat_qa_default';

    await db.insert('grade_categories', {
      'id': wwId,
      'framework_id': frameworkId,
      'name': 'Written Works',
      'weight_percentage': 25.0,
      'order_index': 0,
    });
    await db.insert('grade_categories', {
      'id': ptId,
      'framework_id': frameworkId,
      'name': 'Performance Tasks',
      'weight_percentage': 50.0,
      'order_index': 1,
    });
    await db.insert('grade_categories', {
      'id': qaId,
      'framework_id': frameworkId,
      'name': 'Quarterly Assessment',
      'weight_percentage': 25.0,
      'order_index': 2,
    });

    const wwSubs = [
      'Quizzes',
      'Unit Tests',
      'Seatworks',
      'Assignments',
      'Written Examinations',
    ];
    for (var i = 0; i < wwSubs.length; i++) {
      await db.insert('grade_subcategories', {
        'id': 'sub_ww_default_$i',
        'category_id': wwId,
        'name': wwSubs[i],
        'weight_percentage': null,
        'order_index': i,
      });
    }
    const ptSubs = [
      'Projects',
      'Presentations',
      'Demonstrations',
      'Experiments',
      'Portfolios',
      'Role-Playing Activities',
    ];
    for (var i = 0; i < ptSubs.length; i++) {
      await db.insert('grade_subcategories', {
        'id': 'sub_pt_default_$i',
        'category_id': ptId,
        'name': ptSubs[i],
        'weight_percentage': null,
        'order_index': i,
      });
    }
  }

  Future _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS license_state (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        device_id TEXT,
        is_activated INTEGER NOT NULL DEFAULT 0,
        is_beta INTEGER NOT NULL DEFAULT 0,
        license_key TEXT,
        email TEXT,
        status TEXT,
        plan_name TEXT,
        max_devices INTEGER,
        activated_at TEXT,
        expires_at TEXT,
        last_validated_at TEXT
      )
    ''');
    await db.execute(
      'CREATE TABLE school_years (id TEXT PRIMARY KEY, name TEXT NOT NULL, is_active INTEGER NOT NULL DEFAULT 0)',
    );
    await db.execute(
      'CREATE TABLE grading_frameworks (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, is_default INTEGER DEFAULT 0, custom_template_path TEXT)',
    );
    await db.insert('grading_frameworks', {
      'id': 'default_framework',
      'name': 'DepEd MATATAG Curriculum Framework',
      'description':
          'Default Philippine K-12 grading structure — Written Works 25%, Performance Tasks 50%, Quarterly Assessment 25%.',
      'is_default': 1,
    });
    await db.execute('''
      CREATE TABLE sections (
        id TEXT PRIMARY KEY, school_year_id TEXT NOT NULL, framework_id TEXT NOT NULL, grade_level INTEGER NOT NULL, name TEXT NOT NULL, adviser_name TEXT, is_archived INTEGER DEFAULT 0, start_time TEXT, end_time TEXT, schedule_days TEXT,
        FOREIGN KEY (school_year_id) REFERENCES school_years (id) ON DELETE CASCADE,
        FOREIGN KEY (framework_id) REFERENCES grading_frameworks (id) ON DELETE RESTRICT
      )
    ''');
    await db.execute(
      'CREATE TABLE academic_periods (id TEXT PRIMARY KEY, framework_id TEXT NOT NULL, name TEXT NOT NULL, order_index INTEGER NOT NULL, FOREIGN KEY (framework_id) REFERENCES grading_frameworks (id) ON DELETE CASCADE)',
    );
    await db.execute(
      'CREATE TABLE subjects (id TEXT PRIMARY KEY, section_id TEXT NOT NULL, name TEXT NOT NULL, schedule_time TEXT, FOREIGN KEY (section_id) REFERENCES sections (id) ON DELETE CASCADE)',
    );
    await db.execute(
      'CREATE TABLE students (id INTEGER PRIMARY KEY AUTOINCREMENT, full_name TEXT NOT NULL, middle_name TEXT, birthdate TEXT, gender TEXT, photo_path TEXT, parent_contact TEXT, emergency_contact TEXT, address TEXT, notes TEXT)',
    );
    await db.execute(
      'CREATE TABLE enrollments (student_id TEXT NOT NULL, section_id TEXT NOT NULL, PRIMARY KEY (student_id, section_id), FOREIGN KEY (student_id) REFERENCES students (id) ON DELETE CASCADE, FOREIGN KEY (section_id) REFERENCES sections (id) ON DELETE CASCADE)',
    );
    await db.execute(
      'CREATE TABLE attendance (id TEXT PRIMARY KEY, student_id TEXT NOT NULL, section_id TEXT NOT NULL, date TEXT NOT NULL, status TEXT NOT NULL, FOREIGN KEY (student_id) REFERENCES students (id) ON DELETE CASCADE, FOREIGN KEY (section_id) REFERENCES sections (id) ON DELETE CASCADE, UNIQUE(student_id, section_id, date))',
    );
    await db.execute(
      'CREATE TABLE grade_categories (id TEXT PRIMARY KEY, framework_id TEXT NOT NULL, name TEXT NOT NULL, weight_percentage REAL NOT NULL, order_index INTEGER NOT NULL, FOREIGN KEY (framework_id) REFERENCES grading_frameworks (id) ON DELETE CASCADE)',
    );
    await db.execute(
      'CREATE TABLE grade_subcategories (id TEXT PRIMARY KEY, category_id TEXT NOT NULL, name TEXT NOT NULL, weight_percentage REAL, order_index INTEGER NOT NULL, FOREIGN KEY (category_id) REFERENCES grade_categories (id) ON DELETE CASCADE)',
    );
    await db.execute(
      'CREATE TABLE transmutation_rules (id TEXT PRIMARY KEY, framework_id TEXT NOT NULL, min_grade REAL NOT NULL, max_grade REAL NOT NULL, transmuted_value REAL NOT NULL, descriptor TEXT, FOREIGN KEY (framework_id) REFERENCES grading_frameworks (id) ON DELETE CASCADE)',
    );

    // Fresh installs support period_id configuration directly
    await db.execute('''
      CREATE TABLE grade_items (
        id TEXT PRIMARY KEY, section_id TEXT NOT NULL, category_id TEXT NOT NULL, subcategory_id TEXT, period_id TEXT, title TEXT NOT NULL, max_points INTEGER NOT NULL, date_created TEXT NOT NULL,
        FOREIGN KEY (section_id) REFERENCES sections (id) ON DELETE CASCADE,
        FOREIGN KEY (category_id) REFERENCES grade_categories (id) ON DELETE CASCADE,
        FOREIGN KEY (subcategory_id) REFERENCES grade_subcategories (id) ON DELETE SET NULL,
        FOREIGN KEY (period_id) REFERENCES academic_periods (id) ON DELETE SET NULL
      )
    ''');
    await db.execute(
      'CREATE TABLE student_grades (student_id TEXT NOT NULL, item_id TEXT NOT NULL, score_achieved REAL NOT NULL, PRIMARY KEY (student_id, item_id), FOREIGN KEY (student_id) REFERENCES students (id) ON DELETE CASCADE, FOREIGN KEY (item_id) REFERENCES grade_items (id) ON DELETE CASCADE)',
    );
    await db.execute(
      'CREATE TABLE assessments (id TEXT PRIMARY KEY, section_id TEXT NOT NULL, period_id TEXT NOT NULL, category_id TEXT NOT NULL, title TEXT NOT NULL, due_date TEXT NOT NULL, max_score INTEGER NOT NULL, order_index INTEGER NOT NULL, FOREIGN KEY (section_id) REFERENCES sections (id) ON DELETE CASCADE, FOREIGN KEY (period_id) REFERENCES academic_periods (id) ON DELETE RESTRICT, FOREIGN KEY (category_id) REFERENCES grade_categories (id) ON DELETE RESTRICT)',
    );
    await db.execute(
      'CREATE TABLE question_bank (id TEXT PRIMARY KEY, assessment_id TEXT NOT NULL, type TEXT NOT NULL, question_text TEXT NOT NULL, metadata_tags TEXT, FOREIGN KEY (assessment_id) REFERENCES assessments (id) ON DELETE CASCADE)',
    );
    await db.execute(
      'CREATE TABLE question_topics (id TEXT PRIMARY KEY, title TEXT NOT NULL, created_at TEXT NOT NULL)',
    );
    await db.execute(
      'CREATE TABLE question_bank_v2 (id TEXT PRIMARY KEY, topic_id TEXT NOT NULL, type TEXT NOT NULL, question_text TEXT NOT NULL, metadata_tags TEXT, choices TEXT, FOREIGN KEY (topic_id) REFERENCES question_topics (id) ON DELETE CASCADE)',
    );
    await db.execute(
      'CREATE TABLE calendar_events (id TEXT PRIMARY KEY, title TEXT NOT NULL, type TEXT NOT NULL, event_date TEXT NOT NULL, description TEXT)',
    );
    await db.execute(
      'CREATE TABLE assignments (id TEXT PRIMARY KEY, section_id TEXT NOT NULL, title TEXT NOT NULL, type TEXT NOT NULL, due_date TEXT NOT NULL, max_score INTEGER NOT NULL, period_id TEXT, FOREIGN KEY (section_id) REFERENCES sections (id) ON DELETE CASCADE, FOREIGN KEY (period_id) REFERENCES academic_periods (id) ON DELETE SET NULL)',
    );
    await db.execute(
      'CREATE TABLE submissions (id TEXT PRIMARY KEY, assignment_id TEXT NOT NULL, student_id TEXT NOT NULL, status TEXT NOT NULL, score REAL, FOREIGN KEY (assignment_id) REFERENCES assignments (id) ON DELETE CASCADE, FOREIGN KEY (student_id) REFERENCES students (id) ON DELETE CASCADE)',
    );

    await _createOmrTables(db);
    await _seedDepEdDefaultsIfNeeded(db);

    // Fresh installs get the AI Lesson Planner tables directly instead
    // of waiting for an onUpgrade pass that will never come.
    await runMigrationV17(db);
  }

  Future close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }

  Future<void> resetAndReinit() async {
    await close();
    _database = await _initDB('teacher_os.db');
  }
}
