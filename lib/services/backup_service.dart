import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import 'package:sqflite_sqlcipher/sqflite.dart';
import '../../../core/database/database_service.dart';
import '../../../core/database/encryption_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;

const _storage = FlutterSecureStorage();
const _deviceIdKey = 'teacheros_device_id';
bool _isExporting = false;
bool _isRestoring = false;

// ─── HELPERS ──────────────────────────────────────────────────────────────────

/// Fully wipes a database file AND any WAL/SHM/journal sidecar files that
/// may be sitting next to it. In WAL mode, SQLite can leave uncommitted
/// data in `<path>-wal` / `<path>-shm`. If those sidecars survive a
/// `deleteDatabase()` call (which isn't guaranteed to remove them), the
/// next `openDatabase()` on that path will silently replay the leftover
/// WAL into what looks like a "fresh" database — resurrecting old tables
/// and causing "table X already exists" errors on the next export/restore.
Future<void> _wipeDatabaseCompletely(String path) async {
  await deleteDatabase(path);
  for (final suffix in ['-wal', '-shm', '-journal']) {
    final sidecar = File('$path$suffix');
    if (await sidecar.exists()) {
      await sidecar.delete();
    }
  }
}

// ─── DEVICE BACKUP KEY ────────────────────────────────────────────────────────
Future<String> _getDeviceBackupKey() async {
  String? deviceId = await _storage.read(key: _deviceIdKey);
  if (deviceId == null) {
    deviceId = const Uuid().v4();
    await _storage.write(key: _deviceIdKey, value: deviceId);
  }
  return 'backup_$deviceId.db';
}

Future<bool> hasExistingBackup() async {
  final deviceId = await _storage.read(key: _deviceIdKey);
  return deviceId != null;
}

// ─── AUTO SYNC ────────────────────────────────────────────────────────────────
Future<void> autoSyncIfBackupExists() async {
  try {
    final exists = await hasExistingBackup();
    if (!exists) return;

    debugPrint('Auto-sync: backup detected, syncing to cloud...');
    final url = await exportAndGetUniqueLink();
    if (url != null) {
      debugPrint('Auto-sync: success → $url');
    } else {
      debugPrint('Auto-sync: failed silently (no internet?)');
    }
  } catch (e) {
    debugPrint('Auto-sync error (non-fatal): $e');
  }
}

// ─── EXPORT ──────────────────────────────────────────────────────────────────
Future<String?> exportAndGetUniqueLink() async {
  if (_isExporting) {
    debugPrint('Export already in progress — skipping duplicate call.');
    return null;
  }
  _isExporting = true;

  Database? destDb;
  try {
    final dbDir = await getApplicationDocumentsDirectory();
    final exportPath = join(dbDir.path, 'teacher_os_export.db');

    // ✅ Wipe the path AND any stale WAL/SHM sidecars before reopening it,
    // so we never accidentally replay a previous run's leftover data.
    await _wipeDatabaseCompletely(exportPath);

    final sourceDb = await DatabaseService.instance.database;

    destDb = await openDatabase(exportPath, password: '', version: 1);

    final tables = await sourceDb.rawQuery(
      "SELECT name, sql FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%'",
    );

    for (final table in tables) {
      final tableName = table['name'] as String;
      final createSql = table['sql'] as String;
      await destDb.execute(createSql);
      final rows = await sourceDb.query(tableName);
      for (final row in rows) {
        await destDb.insert(tableName, row);
      }
    }

    // ✅ Force everything out of the WAL and into the main file before
    // closing, so no leftover -wal file can be replayed by a later run.
    // Note: PRAGMA wal_checkpoint returns a result row (busy/log/checkpointed
    // counts), so it MUST go through rawQuery — execute() is for statements
    // with no result set and throws "Queries can be performed using
    // SQLiteDatabase query or rawQuery methods only" on Android otherwise.
    await destDb.rawQuery('PRAGMA wal_checkpoint(TRUNCATE);');
    await destDb.close();
    destDb = null;

    final exportFile = File(exportPath);
    if (!await exportFile.exists()) return null;

    final supabase = Supabase.instance.client;
    final fileName = await _getDeviceBackupKey();

    await supabase.storage
        .from('backups_teachos')
        .upload(
          fileName,
          exportFile,
          fileOptions: const FileOptions(upsert: true),
        );

    await exportFile.delete();

    return supabase.storage.from('backups_teachos').getPublicUrl(fileName);
  } catch (e) {
    debugPrint('Export failed: $e');
    return null;
  } finally {
    if (destDb != null) {
      try {
        await destDb.close();
      } catch (_) {}
    }
    _isExporting = false;
  }
}

// ─── RESTORE ─────────────────────────────────────────────────────────────────
Future<bool> restoreDatabaseFromBytes(Uint8List downloadedBytes) async {
  if (_isRestoring) {
    debugPrint('Restore already in progress — ignoring duplicate call.');
    return false;
  }
  _isRestoring = true;

  Database? plainDb;
  Database? encDb;
  bool success = false;

  try {
    final dbDir = await getApplicationDocumentsDirectory();
    final dbPath = join(dbDir.path, 'teacher_os.db');
    final tempPath = join(dbDir.path, 'teacher_os_plain_temp.db');
    final newEncPath = join(dbDir.path, 'teacher_os_new.db');

    // 1. Close the singleton
    await DatabaseService.instance.close();

    // 2. Wipe both scratch paths, including any WAL/SHM/journal sidecars
    // left behind by a previous export/restore run — these are what
    // caused "table already exists" to resurface even after a clean run.
    await _wipeDatabaseCompletely(tempPath);
    await _wipeDatabaseCompletely(newEncPath);

    // 3. Write the downloaded plain SQLite to a temp file
    final tempFile = File(tempPath);
    await tempFile.writeAsBytes(downloadedBytes, flush: true);

    // 4. Open the plain temp db
    plainDb = await openDatabase(tempPath, password: '');

    // 5. Get this device's password and create a new encrypted db
    final password = await EncryptionService.getDatabasePassword();
    encDb = await openDatabase(newEncPath, password: password);

    // 6. Copy schema and data from plain → encrypted, in one transaction
    final tables = await plainDb.rawQuery(
      "SELECT name, sql FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name NOT LIKE 'android_%'",
    );

    await encDb.transaction((txn) async {
      for (final table in tables) {
        final tableName = table['name'] as String;
        final createSql = table['sql'] as String;
        await txn.execute(createSql);
        final rows = await plainDb!.query(tableName);
        for (final row in rows) {
          await txn.insert(tableName, row);
        }
      }
    });

    // ✅ This was previously hardcoded to `2`, a stale leftover from early
    // development. Since the live schema is now at DatabaseService.
    // currentVersion (22) and this restored db was copied wholesale from
    // an already-current source, stamping it as "2" made resetAndReinit()
    // (which opens with version: currentVersion) think 20 migrations were
    // still pending. It replayed all of them, including the v17 lesson
    // planner migration -- which tried to CREATE TABLE lesson_plans again
    // on a db that already had it, producing "table lesson_plans already
    // exists" right after every successful restore.
    await encDb.execute(
      'PRAGMA user_version = ${DatabaseService.currentVersion};',
    );

    // ✅ Checkpoint before closing so nothing is left in -wal for the
    // rename step (or a future run) to trip over.
    // Note: must use rawQuery, not execute — see comment in export function.
    await encDb.rawQuery('PRAGMA wal_checkpoint(TRUNCATE);');
    await plainDb.close();
    plainDb = null;
    await encDb.close();
    encDb = null;

    // 7. Replace the real db with the new encrypted one
    await tempFile.delete();

    // ✅ Wipe the old real db AND its own stale WAL/SHM sidecars (left by
    // the previous DatabaseService session) before renaming the new file
    // into place — otherwise a leftover -wal from the OLD db can get
    // matched up against the NEW db file and replayed on next open.
    await _wipeDatabaseCompletely(dbPath);
    final newEncFile = File(newEncPath);
    await newEncFile.rename(dbPath);

    debugPrint('Database restored and re-encrypted successfully.');
    success = true;
    return true;
  } catch (e) {
    debugPrint('Critical failure during database restoration: $e');
    return false;
  } finally {
    if (plainDb != null) {
      try {
        await plainDb.close();
      } catch (_) {}
    }
    if (encDb != null) {
      try {
        await encDb.close();
      } catch (_) {}
    }
    // ✅ Critical: no matter how this failed, the app's main database
    // singleton MUST come back online. Without this, a failed restore
    // leaves DatabaseService permanently closed until the app is killed.
    await DatabaseService.instance.resetAndReinit();
    if (!success) {
      debugPrint(
        'Restore did not complete — reopened existing/original database.',
      );
    }
    _isRestoring = false;
  }
}

// ─── IMPORT ──────────────────────────────────────────────────────────────────
Future<bool> importFromLink(String url) async {
  try {
    final response = await http.get(Uri.parse(url));
    if (response.statusCode == 200) {
      return await restoreDatabaseFromBytes(response.bodyBytes);
    }
    debugPrint('Download failed with status: ${response.statusCode}');
    return false;
  } catch (e) {
    debugPrint('Import failed: $e');
    return false;
  }
}
