// android/app/src/main/kotlin/com/example/teacheros/omr/OmrMethodChannelHandler.kt

package com.example.teacheros.omr

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.opencv.android.OpenCVLoader

class OmrMethodChannelHandler(context: Context) : MethodChannel.MethodCallHandler {

    private val scanner = OmrBubbleScanner(context.applicationContext)

    companion object {
        const val CHANNEL_NAME = "com.xientech.teacheros/omr"
        private var openCvReady = false

        private fun ensureOpenCvLoaded() {
            if (!openCvReady) {
                openCvReady = OpenCVLoader.initLocal()
                if (!openCvReady) {
                    throw IllegalStateException(
                        "OpenCV native library failed to load."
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
                    result.success(outcome.toMap())
                } catch (e: OmrBubbleScanner.ImageDecodeException) {
                    result.error("IMAGE_DECODE_FAILED", e.message, null)
                } catch (e: Exception) {
                    result.error("SCAN_FAILED", e.message, null)
                }
            }
            "checkFraming" -> {
                try {
                    ensureOpenCvLoaded()
                    val imageBytes = call.argument<ByteArray>("imageBytes")
                        ?: return result.error("BAD_ARGS", "imageBytes is required", null)
                    
                    // FIX: Extract the raw dimensions passed from Flutter
                    val width = call.argument<Int>("width") ?: 0
                    val height = call.argument<Int>("height") ?: 0
                    val bytesPerRow = call.argument<Int>("bytesPerRow") ?: width
                    
                    result.success(scanner.checkFraming(imageBytes, width, height, bytesPerRow).toMap())
                } catch (e: Exception) {
                    result.error("FRAMING_CHECK_FAILED", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }
}