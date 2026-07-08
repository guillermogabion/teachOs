// android/app/src/main/kotlin/com/example/teacheros/omr/OmrMethodChannelHandler.kt

package com.example.teacheros.omr

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.opencv.android.OpenCVLoader

/**
 * Bridges Flutter's MethodChannel calls to OmrBubbleScanner. Register this
 * from MainActivity.configureFlutterEngine (see MainActivity.kt).
 *
 * Channel: com.xientech.teacheros/omr
 * Method:  scanSheet(imagePath: String, numQuestions: Int, choiceLabels: List<String>)
 *   -> { "answers": [ { "questionNumber", "answer", "confidence", "fillRatios" }, ... ],
 *        "needsReview": Boolean, "warning": String? }
 *
 * This handler does NOT delete the image file -- that stays a Dart-side
 * responsibility (see bubble_scanner_service.dart's scanAndDelete), so the
 * "delete no matter what happens" guarantee lives in one place regardless
 * of which platform channel or native implementation is behind it.
 *
 * [context] is passed through to OmrBubbleScanner so it can load
 * bubble_classifier.tflite from assets for the CNN tie-breaker (see
 * BubbleCnnClassifier.kt) -- this handler doesn't use it for anything else.
 */
class OmrMethodChannelHandler(context: Context) : MethodChannel.MethodCallHandler {

    // OmrBubbleScanner is a plain class (not a singleton object), so it
    // gets instantiated once here and reused across calls.
    private val scanner = OmrBubbleScanner(context.applicationContext)

    companion object {
        const val CHANNEL_NAME = "com.xientech.teacheros/omr"
        private var openCvReady = false

        private fun ensureOpenCvLoaded() {
            if (!openCvReady) {
                openCvReady = OpenCVLoader.initLocal()
                if (!openCvReady) {
                    throw IllegalStateException(
                        "OpenCV native library failed to load. Check that " +
                            "org.opencv:opencv is declared as a dependency in " +
                            "app/build.gradle.kts."
                    )
                }
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "scanSheet" -> {
                try {
                    ensureOpenCvLoaded()

                    val imagePath = call.argument<String>("imagePath")
                        ?: return result.error("BAD_ARGS", "imagePath is required", null)
                    val numQuestions = call.argument<Int>("numQuestions")
                        ?: return result.error("BAD_ARGS", "numQuestions is required", null)
                    @Suppress("UNCHECKED_CAST")
                    val choiceLabels = call.argument<List<String>>("choiceLabels")
                        ?: return result.error("BAD_ARGS", "choiceLabels is required", null)

                    val outcome = scanner.scan(imagePath, numQuestions, choiceLabels)

                    // ScanOutcome already knows how to shape itself for the
                    // channel (see OmrBubbleScanner.kt) -- no need to
                    // rebuild the map by hand here.
                    result.success(outcome.toMap())
                } catch (e: OmrBubbleScanner.ImageDecodeException) {
                    result.error("IMAGE_DECODE_FAILED", e.message, null)
                } catch (e: Exception) {
                    result.error("SCAN_FAILED", e.message, null)
                }
            }
            // Called many times per second off live camera preview frames
            // (see scan_sheet_screen.dart's image stream) to drive the
            // live guide-box color and auto-capture -- deliberately a
            // separate, much cheaper call than "scanSheet" above, which
            // only ever runs once per actual capture.
            "checkFraming" -> {
                try {
                    ensureOpenCvLoaded()
                    val imageBytes = call.argument<ByteArray>("imageBytes")
                        ?: return result.error("BAD_ARGS", "imageBytes is required", null)
                    result.success(scanner.checkFraming(imageBytes).toMap())
                } catch (e: Exception) {
                    result.error("FRAMING_CHECK_FAILED", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }
}