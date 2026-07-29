import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Ensures the GGUF model is available as a real file in writable app
/// storage — llama_cpp_dart needs a filesystem path, it can't read
/// straight out of the APK/AAB asset bundle.
///
/// The model ships bundled at `assets/models/teachos.gguf` (already
/// declared under `flutter: assets:` in pubspec.yaml). The actual copy
/// out of the APK happens natively (see ModelAssetChannelHandler.kt),
/// not through Dart's `rootBundle`. `rootBundle.load()` has to carry the
/// whole asset across the Flutter engine's binary messenger in one
/// call — for a 500MB–2GB model that's either extremely slow or
/// effectively hangs, especially in debug/JIT builds. Reading it
/// natively via AssetManager and streaming straight to disk skips that
/// boundary entirely.
///
/// On first launch this copies the model into the app's documents
/// directory once; every later launch just reuses that copy.
class ModelLoader {
  ModelLoader._();

  static const String _assetPath = 'assets/models/teachos.gguf';
  static const String _modelFileName = 'teachos.gguf';

  static const MethodChannel _methodChannel = MethodChannel(
    'teachos/model_asset',
  );
  static const EventChannel _progressChannel = EventChannel(
    'teachos/model_asset_progress',
  );

  /// Returns the absolute path to the model file in writable storage,
  /// copying it out of assets on first run.
  ///
  /// [onProgress] is called as the copy proceeds:
  /// - `null` only very briefly at the very start, before the native
  ///   side has reported its first chunk — callers should show an
  ///   indeterminate spinner for this, not a bar frozen at 0%.
  /// - a `double` from 0.0 to 1.0 is real byte-level progress from the
  ///   native copy, reported continuously the whole way through (unlike
  ///   the old rootBundle-based version, there's no separate untracked
  ///   "read phase" here).
  ///
  /// If the model already exists, `onProgress` is called once with 1.0
  /// and returns immediately — no copy work happens.
  static Future<String> ensureModel({
    void Function(double? progress)? onProgress,
  }) async {
    final docsDir = await getApplicationDocumentsDirectory();
    final modelPath = '${docsDir.path}/$_modelFileName';
    final modelFile = File(modelPath);

    if (await modelFile.exists()) {
      developer.log('Model already present at $modelPath', name: 'ModelLoader');
      onProgress?.call(1.0);
      return modelPath;
    }

    developer.log('Copying model natively from assets...', name: 'ModelLoader');
    onProgress?.call(null);

    StreamSubscription<dynamic>? progressSub;
    try {
      // Subscribe before invoking the copy so no early progress events
      // from the native side are missed.
      progressSub = _progressChannel.receiveBroadcastStream().listen((event) {
        if (event is num) {
          onProgress?.call(event.toDouble());
        }
      });

      final resultPath = await _methodChannel.invokeMethod<String>(
        'copyAsset',
        {'assetPath': _assetPath, 'destPath': modelPath},
      );

      if (resultPath == null) {
        throw StateError('Native model copy returned no path.');
      }

      developer.log(
        'Model copied successfully.\nPath: $resultPath',
        name: 'ModelLoader',
      );
      onProgress?.call(1.0);
      return resultPath;
    } on PlatformException catch (e) {
      throw StateError(
        'Native model copy failed: ${e.message ?? e.code}. '
        'Check that teachos.gguf is excluded from APK compression '
        '(noCompress "gguf" in build.gradle) — a compressed asset '
        'entry causes AssetManager.openFd() to throw on the native side.',
      );
    } finally {
      await progressSub?.cancel();
    }
  }
}
