// android/app/src/main/kotlin/com/example/teacheros/modelasset/ModelAssetChannelHandler.kt
//
// New file — place it under the modelasset/ subpackage as shown in the
// path above (matching how omr/OmrMethodChannelHandler.kt is organized).

package com.example.teacheros.modelasset

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.util.concurrent.Executors

/**
 * Copies a Flutter-bundled asset straight to a destination file using
 * Android's native AssetManager, reporting real byte progress along the
 * way — NOT via Dart's rootBundle.
 *
 * Why this exists: rootBundle.load() has to carry the whole asset across
 * the Flutter engine's binary messenger in one call. That's fine for
 * small assets, but for something in the hundreds of MB to multi-GB
 * range (teachos.gguf) it's either extremely slow or effectively hangs,
 * especially in debug/JIT builds with no AOT optimizations. Reading the
 * asset natively and writing straight to disk skips that boundary
 * entirely — this is a plain, native-speed file copy.
 *
 * REQUIRES: the asset's file extension must be excluded from APK
 * compression (see the noCompress build.gradle note) — openFd() throws
 * on a compressed zip entry, since compressed entries have no fixed
 * byte offset/length to return.
 */
class ModelAssetChannelHandler(private val context: Context) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL_NAME = "teachos/model_asset"
        const val EVENT_CHANNEL_NAME = "teachos/model_asset_progress"

        // Read/write buffer size. 1 MB gives reasonably frequent progress
        // updates without excessive per-chunk overhead. Independent of
        // the old Dart-side chunk size — this is a different code path.
        private const val BUFFER_SIZE = 1 * 1024 * 1024
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor()
    private var eventSink: EventChannel.EventSink? = null

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
        eventSink = sink
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "copyAsset" -> {
                val assetPath = call.argument<String>("assetPath")
                val destPath = call.argument<String>("destPath")
                if (assetPath == null || destPath == null) {
                    result.error("bad_args", "assetPath and destPath are required", null)
                    return
                }
                copyAsset(assetPath, destPath, result)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Runs off the platform thread (this can take a while for a 2GB
     * file) and hops back to the main thread only to emit progress /
     * the final result, since Flutter channel calls must happen there.
     */
    private fun copyAsset(assetPath: String, destPath: String, result: MethodChannel.Result) {
        executor.execute {
            try {
                // Flutter nests its own asset bundle under flutter_assets/
                // inside the APK's assets/ folder — assetPath here is the
                // path as declared in pubspec.yaml (e.g.
                // "assets/models/teachos.gguf"), so prefix it to reach the
                // real entry inside the APK.
                val fullAssetPath = "flutter_assets/$assetPath"

                val afd = context.assets.openFd(fullAssetPath)
                val totalBytes = afd.length
                val input = afd.createInputStream()

                val destFile = File(destPath)
                destFile.parentFile?.mkdirs()
                // Write to a temp file first so a killed app mid-copy
                // never leaves a corrupt, "exists but truncated" model
                // file behind — mirrors the old Dart-side safety pattern.
                val tempFile = File("$destPath.tmp")
                val output = FileOutputStream(tempFile)

                val buffer = ByteArray(BUFFER_SIZE)
                var copied = 0L

                input.use { inStream ->
                    output.use { outStream ->
                        while (true) {
                            val read = inStream.read(buffer)
                            if (read == -1) break
                            outStream.write(buffer, 0, read)
                            copied += read
                            val progress = copied.toDouble() / totalBytes.toDouble()
                            mainHandler.post { eventSink?.success(progress) }
                        }
                        outStream.flush()
                    }
                }
                afd.close()

                if (!tempFile.renameTo(destFile)) {
                    throw IOException("Failed to rename temp file to $destPath")
                }

                mainHandler.post { result.success(destPath) }
            } catch (e: Exception) {
                mainHandler.post { result.error("copy_failed", e.message, null) }
            }
        }
    }
}