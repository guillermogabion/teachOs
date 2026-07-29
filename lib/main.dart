import 'dart:async';
import 'dart:developer' as developer;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:teacheros/ai/ai_service.dart';
import 'package:teacheros/core/database/database_service.dart';
import 'package:teacheros/features/dashboard/dashboard_screen.dart';
import 'package:teacheros/services/backup_service.dart';
import 'package:teacheros/ai/ai_engine_test_screen.dart';
import 'package:teacheros/layout/main_layout.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    _logError('FlutterError', details.exception, details.stack);
  };

  PlatformDispatcher.instance.onError = (error, stack) {
    _logError('PlatformDispatcher', error, stack);
    return true;
  };

  await runZonedGuarded(
    () async {
      _log('Starting TeacherOS...');

      // Initialize Supabase with error handling
      try {
        await Future.any([
          Supabase.initialize(
            url: 'https://elzeaiveldahaoquolmz.supabase.co',
            publishableKey: 'sb_publishable_FV9a7dWbHdOa65wlC6LEOA_cxbFWoEd',
          ),
          Future.delayed(
            const Duration(seconds: 10),
            () => throw TimeoutException('Supabase init timeout'),
          ),
        ]);
      } catch (e) {
        _logError('Supabase init', e, null);
      }

      // Initialize database with error handling
      try {
        await Future.any([
          DatabaseService.instance.database,
          Future.delayed(
            const Duration(seconds: 10),
            () => throw TimeoutException('Database init timeout'),
          ),
        ]);
      } catch (e) {
        _logError('Database init', e, null);
      }

      unawaited(AIService.instance.initialize());
      runApp(const MyApp());
    },
    (error, stack) {
      _logError('Uncaught zone error', error, stack);
    },
  );
}

void _log(String message) {
  debugPrint('[TeacherOS] $message');
  developer.log(message, name: 'TeacherOS');
}

void _logError(String source, Object error, StackTrace? stack) {
  final stackText = stack?.toString();
  debugPrint('[TeacherOS][$source] $error');
  if (stackText != null && stackText.isNotEmpty) {
    debugPrint(stackText);
  }
  developer.log('$source: $error', name: 'TeacherOS', stackTrace: stack);
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TeacherOS',
      restorationScopeId: 'root',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const AutoSyncWrapper(),
      // home: const AIEngineTestScreen(),
    );
  }
}

class _AutoSyncWrapperState extends State<AutoSyncWrapper>
    with WidgetsBindingObserver {
  Timer? _syncTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTimer();

    // Don't block rendering — do sync in background
    _initializeAsync();
  }

  Future<void> _initializeAsync() async {
    try {
      debugPrint('🔄 Starting background initialization...');
      await _syncAfterDbReady();
      debugPrint('✅ Background initialization complete');
    } catch (e) {
      debugPrint('⚠️ Background init error (non-fatal): $e');
    }
  }

  // ✅ Always await DB before syncing
  Future<void> _syncAfterDbReady() async {
    try {
      await DatabaseService.instance.database.timeout(
        const Duration(seconds: 10),
      );
      await autoSyncIfBackupExists();
    } catch (e) {
      debugPrint('⚠️ Sync error: $e');
    }
  }

  void _startTimer() {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(const Duration(minutes: 15), (_) async {
      try {
        debugPrint('Auto-upload: 15-min tick — uploading...');
        await DatabaseService.instance.database;
        await autoSyncIfBackupExists();
      } catch (e) {
        debugPrint('⚠️ 15-min sync error: $e');
      }
    });
  }

  void _stopTimer() {
    _syncTimer?.cancel();
    _syncTimer = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      debugPrint('App foregrounded — resuming auto-upload timer');
      _initializeAsync();
      _startTimer();
    } else if (state == AppLifecycleState.paused) {
      debugPrint('App backgrounded — pausing auto-upload timer');
      _stopTimer();
    }
  }

  @override
  void dispose() {
    _stopTimer();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const MainLayout();
}

// ✅ Don't forget to keep the StatefulWidget class itself
class AutoSyncWrapper extends StatefulWidget {
  const AutoSyncWrapper({super.key});

  @override
  State<AutoSyncWrapper> createState() => _AutoSyncWrapperState();
}
