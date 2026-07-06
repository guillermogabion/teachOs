// android/app/src/main/kotlin/com/example/teacheros/omr/BubbleCnnClassifier.kt

package com.example.teacheros.omr

import android.content.Context
import org.opencv.core.Mat
import org.opencv.core.Size
import org.opencv.imgproc.Imgproc
import org.tensorflow.lite.Interpreter
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Loads bubble_classifier.tflite (produced by train_bubble_classifier.py)
 * from Android assets and scores a single cropped bubble image as
 * P(filled).
 *
 * ONLY meant to be called from OmrBubbleScanner.resolveQuestion() when the
 * classical fill-ratio gap check is already ambiguous -- this is a
 * tie-breaker for genuinely hard cases (light shading, partial erasure,
 * double marks), not a replacement for the fill-ratio scoring that already
 * handles clear marks reliably and cheaply. Every clearly-filled or
 * clearly-blank bubble on a scan never reaches this class at all.
 *
 * If bubble_classifier.tflite isn't bundled under
 * android/app/src/main/assets/ (e.g. you haven't run
 * train_bubble_classifier.py / copied its output over yet), construction
 * still succeeds but [isAvailable] is false -- OmrBubbleScanner checks that
 * and falls back to its previous behavior. A missing model is a lost
 * tie-breaker, not a scan failure.
 */
class BubbleCnnClassifier(context: Context) {

    companion object {
        private const val MODEL_ASSET = "bubble_classifier.tflite"

        /** Must match IMG_SIZE in train_bubble_classifier.py. */
        private const val INPUT_SIZE = 32
    }

    // Loaded via AssetManager.open() (a plain InputStream) rather than
    // openFd()/mmap, specifically so this doesn't depend on the model
    // asset being marked noCompress in build.gradle.kts -- open() works
    // whether or not the APK's asset-packaging step compressed the file.
    // The model is a few hundred KB, so reading it fully into memory once
    // at startup is not worth optimizing away.
    private val interpreter: Interpreter? = runCatching {
        Interpreter(loadModelBuffer(context))
    }.getOrNull()

    val isAvailable: Boolean get() = interpreter != null

    private fun loadModelBuffer(context: Context): ByteBuffer {
        val bytes = context.assets.open(MODEL_ASSET).use { it.readBytes() }
        val buffer = ByteBuffer.allocateDirect(bytes.size).order(ByteOrder.nativeOrder())
        buffer.put(bytes)
        buffer.rewind()
        return buffer
    }

    /**
     * [bubbleCrop] should be a single-channel (CV_8UC1) grayscale Mat,
     * cropped tightly around one bubble from the original (non-binary)
     * grayscale image -- see cropBubble() in OmrBubbleScanner.kt. Returns
     * P(filled) in [0, 1], or null if the model isn't loaded or scoring
     * failed for any reason (caller falls back to the classical result).
     */
    fun scoreFilled(bubbleCrop: Mat): Float? {
        val interp = interpreter ?: return null
        return runCatching {
            val resized = Mat()
            Imgproc.resize(
                bubbleCrop, resized,
                Size(INPUT_SIZE.toDouble(), INPUT_SIZE.toDouble()),
            )

            val pixels = ByteArray(INPUT_SIZE * INPUT_SIZE)
            resized.get(0, 0, pixels)
            resized.release()

            val input = ByteBuffer.allocateDirect(4 * INPUT_SIZE * INPUT_SIZE)
                .order(ByteOrder.nativeOrder())
            for (p in pixels) {
                // Same normalization used in training: raw byte -> [0,255]
                // -> [0,1]. `p` is a signed Kotlin Byte, hence the mask.
                input.putFloat((p.toInt() and 0xFF) / 255.0f)
            }
            input.rewind()

            // Output shape [1, 2]: [P(unfilled), P(filled)] -- matches the
            // softmax(2) head in train_bubble_classifier.py.
            val output = Array(1) { FloatArray(2) }
            interp.run(input, output)
            output[0][1]
        }.getOrNull()
    }

    fun close() {
        interpreter?.close()
    }
}   