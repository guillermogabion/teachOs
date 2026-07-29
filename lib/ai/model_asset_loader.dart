import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Copies `assets/models/teachos.gguf` into the app documents directory
/// exactly once. llama.cpp must not load the model directly from APK
/// assets -- it needs a real filesystem path it can mmap.
///
/// The actual copy happens natively via AssetManager (see
/// ModelAssetChannelHandler.kt / the "teachos/model_asset" channel
/// already registered in MainActivity.kt), not through Dart's
/// rootBundle. rootBundle.load() has to carry the whole asset across
/// the Flutter engine's binary messenger in one call, which throws
/// ("NewExternalTypedData ... range [0..1073741823]") for any asset
/// over ~1GB -- teachos.gguf is well past that. Same fix as
/// ModelLoader (used by AIEngineTestScreen), reusing the same channel
/// rather than duplicating the native side.
class ModelAssetLoader {
  static const String _assetPath = 'assets/models/teachos.gguf';
  static const String _fileName = 'teachos.gguf';

  static const MethodChannel _methodChannel = MethodChannel(
    'teachos/model_asset',
  );

  /// Returns the writable path to the model, copying it from assets
  /// on the very first call. Safe to call on every app launch.
  static Future<String> ensureModelOnDisk() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final modelsDir = Directory(p.join(docsDir.path, 'models'));
    if (!await modelsDir.exists()) {
      await modelsDir.create(recursive: true);
    }

    final destFile = File(p.join(modelsDir.path, _fileName));
    if (await destFile.exists() && await destFile.length() > 0) {
      return destFile.path;
    }

    try {
      final resultPath = await _methodChannel.invokeMethod<String>(
        'copyAsset',
        {'assetPath': _assetPath, 'destPath': destFile.path},
      );
      if (resultPath == null) {
        throw StateError('Native model copy returned no path.');
      }
      return resultPath;
    } on PlatformException catch (e) {
      throw StateError(
        'Native model copy failed: ${e.message ?? e.code}. '
        'Check that teachos.gguf is excluded from APK compression '
        '(noCompress "gguf" in build.gradle).',
      );
    }
  }
}
