// android/app/src/main/kotlin/com/example/teacheros/omr/OmrBubbleScanner.kt
//
// Kotlin port of the OpenCV bubble-sheet pipeline previously implemented in
// Dart against opencv_dart (bubble_scanner_service.dart) and, before that,
// validated in the Python prototype (bubble_sheet_scanner.py). Same
// corner-marker design, same rotation-invariant squareness check, same
// post-warp sliver crop, and the same column-alignment filter that keeps a
// stray digit/letter from taking out an entire question row.
//
// Runs on the official OpenCV Android SDK (Maven Central artifact
// org.opencv:opencv), not opencv_dart -- see SETUP_NOTES.md for the Gradle
// dependency.
//
// Tuned against 900x1500-1700px source images (same scale as the earlier
// prototypes). scan() normalizes every incoming photo to that same width
// before doing anything else (see normalizeScale) -- without that step,
// devices whose camera captures at a different resolution than the
// prototype silently push contour areas outside MARKER_MIN/MAX_AREA and
// MIN/MAX_BUBBLE_AREA, and corner detection fails regardless of how well
// the sheet was printed.
//
// The printed answer sheet's corner markers (see answer_sheet_pdf_service.dart)
// must be physically large enough that, once a photo of it is normalized to
// NORMALIZE_TARGET_WIDTH, their contour area still lands inside
// [MARKER_MIN_AREA, MARKER_MAX_AREA]. As of this version that's ~25mm
// (71pt) squares -- if either side of that relationship changes, the other
// needs to change with it.
package com.example.teacheros.omr

import android.content.Context
import org.opencv.core.Core
import org.opencv.core.CvType
import org.opencv.core.Mat
import org.opencv.core.MatOfByte
import org.opencv.core.MatOfDouble
import org.opencv.core.MatOfPoint
import org.opencv.core.MatOfPoint2f
import org.opencv.core.Point
import org.opencv.core.Rect
import org.opencv.core.Scalar
import org.opencv.core.Size
import org.opencv.imgcodecs.Imgcodecs
import org.opencv.imgproc.Imgproc
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * [context], if provided, is used to load bubble_classifier.tflite (see
 * train_bubble_classifier.py) as an optional CNN tie-breaker for questions
 * the classical fill-ratio scoring can't confidently call -- see
 * resolveQuestion()'s "low" confidence branch below. Pass null (the
 * default) to run with the classical pipeline only, e.g. if the model
 * asset isn't bundled yet.
 */
class OmrBubbleScanner(context: Context? = null) {

    // Loaded once and reused for the life of this scanner instance (which
    // itself lives for the life of the app process -- see
    // OmrMethodChannelHandler). If the asset is missing or fails to load
    // for any reason, this is simply null and resolveQuestion() falls back
    // to exactly its previous behavior -- a missing/broken model is not a
    // scan failure, just a lost tie-breaker.
    private val cnnClassifier: BubbleCnnClassifier? by lazy {
        context?.let { ctx ->
            runCatching { BubbleCnnClassifier(ctx.applicationContext) }
                .getOrNull()
                ?.takeIf { it.isAvailable }
        }
    }

    companion object {
        private const val MIN_BUBBLE_AREA = 150.0
        private const val MAX_BUBBLE_AREA = 4000.0
        private const val MIN_CIRCULARITY = 0.55
        private const val FILL_THRESHOLD = 0.35
        private const val CONFIDENCE_GAP = 0.15

        // Tuned for a printed marker side of ~71pt (~25mm) -- see the
        // _markerSize constant in answer_sheet_pdf_service.dart, which MUST
        // stay matched to this. Widened from the original [4500, 15000]
        // window to give more slack for how far/close a teacher happens to
        // hold the phone above the sheet -- normalizeScale() only fixes the
        // photo's pixel *resolution*, not how much of the frame the sheet
        // fills, so some real-world variance here is expected even with a
        // correctly-sized printed marker.
        private const val MARKER_MIN_AREA = 3000.0
        private const val MARKER_MAX_AREA = 20000.0
        // Widened from 0.8 -- a crease or a dirt-shadow eating into part
        // of a marker's square reduces its filled area a bit without it
        // stopping being recognizably a marker.
        private const val MARKER_MIN_EXTENT = 0.75

        /** Every fixed-pixel threshold above was tuned at this scale. See
         * normalizeScale(). */
        private const val NORMALIZE_TARGET_WIDTH = 900.0

        // ── checkFraming() thresholds ──────────────────────────────────
        // Starting values, not yet validated against real device frames
        // the way the detection thresholds above were -- this is the
        // first thing to adjust if the live guide box reads "ready" on
        // frames that then fail a real scan(), or never reads "ready" on
        // frames that would have scanned fine.
        //
        // Variance of the Laplacian as a blur proxy: a sharp image has
        // lots of high-frequency edge content (large variance in the
        // second derivative); a blurry/motion-smeared one is locally flat
        // almost everywhere (low variance). Standard cheap technique, not
        // OMR-specific.
        private const val MIN_FRAMING_SHARPNESS = 60.0
        private const val MIN_FRAMING_BRIGHTNESS = 50.0
        private const val MAX_FRAMING_BRIGHTNESS = 215.0
    }

    /** Thrown only for genuine failures (undecodable file, etc.) -- "no
     * bubbles found" is NOT one of these, it's a normal [ScanOutcome]. */
    class ImageDecodeException(message: String) : Exception(message)

    data class Box(val x: Int, val y: Int, val w: Int, val h: Int) {
        val cx: Double get() = x + w / 2.0
        val cy: Double get() = y + h / 2.0
    }

    data class DetectedAnswer(
        val questionNumber: Int,
        val answer: String?,
        /** "high" | "low" | "blank" -- mirrors ScanConfidence.dbValue on the Dart side. */
        val confidence: String,
        val fillRatios: List<Double>,
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "questionNumber" to questionNumber,
            "answer" to answer,
            "confidence" to confidence,
            "fillRatios" to fillRatios,
        )
    }

    data class ScanOutcome(
        val answers: List<DetectedAnswer>,
        val needsReview: Boolean,
        val warning: String?,
        /** JPEG bytes of the flattened (perspective-corrected, corner-
         * cropped) sheet -- the same `warped` Mat the rest of scan() reads
         * bubbles from, just re-encoded for display. Lets the review
         * screen show the teacher exactly what got scanned (bubbles
         * visible, sheet squared-up) rather than the original tilted
         * photo. Null only if encoding itself fails -- never withheld just
         * because bubble detection also failed. */
        val warpedImageJpeg: ByteArray?,
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "answers" to answers.map { it.toMap() },
            "needsReview" to needsReview,
            "warning" to warning,
            "warpedImageJpeg" to warpedImageJpeg,
        )
    }

    /** Result of [checkFraming] -- a cheap "would a real scan() probably
     * work on this frame?" check meant to run continuously off live
     * camera preview frames, NOT a scan result itself. */
    data class FramingCheck(
        val ready: Boolean,
        val cornersFound: Boolean,
        val sharpness: Double,
        val brightness: Double,
        /** Human-readable, e.g. "Align all 4 corner markers; Hold steady"
         * -- shown directly in the live guide-box UI. */
        val message: String,
        /** [tl.x, tl.y, tr.x, tr.y, br.x, br.y, bl.x, bl.y] of the four
         * detected corner markers, in the pixel space of the analyzed
         * (normalized) frame -- i.e. [0, frameWidth] x [0, frameHeight],
         * NOT the original camera-sensor resolution. Null if fewer than
         * four markers were found this frame. The Flutter side maps these
         * onto the live preview using frameWidth/frameHeight below, so the
         * on-screen quad tracks the actual sheet instead of sitting in a
         * fixed spot. */
        val corners: List<Double>?,
        val frameWidth: Int,
        val frameHeight: Int,
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "ready" to ready,
            "cornersFound" to cornersFound,
            "sharpness" to sharpness,
            "brightness" to brightness,
            "message" to message,
            "corners" to corners,
            "frameWidth" to frameWidth,
            "frameHeight" to frameHeight,
        )
    }

    /**
     * Scans the image at [imagePath] against a [numQuestions]-question key
     * using [choiceLabels] (e.g. ["A","B","C","D"]). Does NOT touch the
     * file on disk -- deletion is the Dart side's responsibility
     * (BubbleScannerService.scanAndDelete), same as before.
     */
    fun scan(imagePath: String, numQuestions: Int, choiceLabels: List<String>): ScanOutcome {
        val original = Imgcodecs.imread(imagePath)
        if (original.empty()) {
            throw ImageDecodeException("Could not decode image at $imagePath")
        }

        // Normalize to the scale every threshold in this class was tuned
        // against. Without this, a phone whose camera captures at, say,
        // 3000x4000 (common for ResolutionPreset.high and up) will produce
        // marker/bubble contour areas many times larger than
        // MARKER_MAX_AREA / MAX_BUBBLE_AREA, and corner detection fails
        // silently -- independent of how the sheet itself was printed.
        val image = normalizeScale(original, NORMALIZE_TARGET_WIDTH)
        if (image !== original) original.release()

        val warped = detectAndWarpPaper(image)
        // Encode now, immediately after the warp -- `warped` is released in
        // this function's own `finally` block below regardless of outcome,
        // so this is the only safe window to grab bytes for display.
        val warpedImageJpeg: ByteArray? = runCatching {
            val buf = MatOfByte()
            Imgcodecs.imencode(".jpg", warped, buf)
            val bytes = buf.toArray()
            buf.release()
            bytes
        }.getOrNull()
        val grayRaw = Mat()
        Imgproc.cvtColor(warped, grayRaw, Imgproc.COLOR_BGR2GRAY)
        val gray = enhanceContrast(grayRaw)
        grayRaw.release()

        val (bubbles, thresh) = findBubbleContours(gray)
        try {
            if (bubbles.isEmpty()) {
                return ScanOutcome(
                    answers = emptyList(),
                    needsReview = true,
                    warning = "No bubbles detected. Check lighting/framing and retake.",
                    warpedImageJpeg = warpedImageJpeg,
                )
            }

            // filterByColumnAlignment()/groupIntoRows() only ever look at
            // ONE physical column of questions -- groupIntoRows() clusters
            // purely by Y-position, so on a sheet with more than one
            // physical page-column (see expectedLayoutColumns() /
            // _bubbleGrid() in answer_sheet_pdf_service.dart), question 1
            // (top of column 1) and e.g. question 19 (top of column 2)
            // sit at the SAME height but different X -- groupIntoRows()
            // would merge both questions' bubbles into one 8-box "row,"
            // which the `size == choiceLabels.size` filter below then
            // silently discards entirely, losing both questions. Below
            // ~18 questions this never came up because the PDF only ever
            // used one physical column at that size; it starts biting
            // exactly once a sheet needs a second column.
            val layoutColumns = expectedLayoutColumns(numQuestions)
            // Keep the pre-size-filter rows too (allRowsDiag) purely for
            // diagnostics -- when cleanRows comes back short (or empty),
            // the *sizes* of the rows that got discarded tell us whether
            // filterByColumnAlignment is dropping real bubbles (rows come
            // out smaller than choiceLabels.size) or groupIntoRows is
            // merging distinct rows together (rows come out larger).
            // Without this we're guessing at which stage is actually
            // broken.
            val allRowsDiag = mutableListOf<List<Box>>()
            val cleanRows: List<List<Box>> = if (layoutColumns <= 1) {
                val filtered = filterByColumnAlignment(bubbles, choiceLabels.size)
                val rows = groupIntoRows(filtered)
                allRowsDiag.addAll(rows)
                rows.filter { it.size == choiceLabels.size }
            } else {
                val perColumnBoxes = splitIntoLayoutColumns(bubbles, layoutColumns)
                perColumnBoxes.flatMap { colBoxes ->
                    val filtered = filterByColumnAlignment(colBoxes, choiceLabels.size)
                    val rows = groupIntoRows(filtered)
                    allRowsDiag.addAll(rows)
                    rows.filter { it.size == choiceLabels.size }
                }
            }

            var warning: String? = null
            var needsReview = false
            if (cleanRows.size != numQuestions) {
                needsReview = true
                val sizeHistogram = allRowsDiag.map { it.size }
                    .groupingBy { it }.eachCount()
                    .toSortedMap()
                    .entries.joinToString(", ") { "${it.value}x${it.key}" }
                warning = "Detected ${cleanRows.size} answer rows but the key has " +
                    "$numQuestions questions. [diag: ${bubbles.size} raw bubbles, " +
                    "${allRowsDiag.size} rows formed, sizes(count x size)=[$sizeHistogram], " +
                    "expected size=${choiceLabels.size}, layoutColumns=$layoutColumns] " +
                    "Retake the photo (flatter angle, better lighting) or review manually."
            }

            val answers = mutableListOf<DetectedAnswer>()
            for (i in cleanRows.indices) {
                if (i >= numQuestions) break
                answers.add(resolveQuestion(gray, cleanRows[i], i + 1, choiceLabels))
            }

            return ScanOutcome(
                answers = answers,
                needsReview = needsReview,
                warning = warning,
                warpedImageJpeg = warpedImageJpeg,
            )
        } finally {
            image.release()
            if (warped !== image) warped.release()
            gray.release()
            thresh.release()
        }
    }

    /**
     * Cheap, fast "is this frame worth a real scan?" check for driving a
     * live camera guide box + auto-capture, called many times per second
     * off live preview frames -- NOT the full scan() pipeline. Reuses
     * detectCornerMarkers() (the same corner-marker logic scan() itself
     * relies on -- if this says corners are found, scan()'s own paper-warp
     * step will find the same thing) but never runs bubble detection,
     * contrast enhancement, or row/column grouping, since none of that is
     * needed just to know "is the sheet framed, sharp, and lit enough."
     *
     * [jpegBytes] comes straight from the `camera` plugin's
     * startImageStream() -- the controller in scan_sheet_screen.dart is
     * configured with ImageFormatGroup.jpeg, so each streamed frame
     * arrives already JPEG-encoded (planes[0].bytes) and can be decoded
     * directly here with no manual YUV->RGB conversion on either side.
     */
    fun checkFraming(jpegBytes: ByteArray): FramingCheck {
        val encoded = MatOfByte(*jpegBytes)
        val original = Imgcodecs.imdecode(encoded, Imgcodecs.IMREAD_COLOR)
        encoded.release()
        if (original.empty()) {
            return FramingCheck(
                ready = false, cornersFound = false, sharpness = 0.0, brightness = 0.0,
                message = "Camera frame unreadable.", corners = null,
                frameWidth = 0, frameHeight = 0,
            )
        }

        val image = normalizeScale(original, NORMALIZE_TARGET_WIDTH)
        if (image !== original) original.release()
        val frameWidth = image.cols()
        val frameHeight = image.rows()

        val gray = Mat()
        Imgproc.cvtColor(image, gray, Imgproc.COLOR_BGR2GRAY)

        val brightness = Core.mean(gray).`val`[0]

        val lap = Mat()
        Imgproc.Laplacian(gray, lap, CvType.CV_64F)
        val mean = MatOfDouble()
        val stddev = MatOfDouble()
        Core.meanStdDev(lap, mean, stddev)
        val stdDevVal = stddev.toArray().getOrElse(0) { 0.0 }
        val sharpness = stdDevVal * stdDevVal // variance of the Laplacian
        lap.release(); mean.release(); stddev.release()

        // Reject on brightness first: Laplacian variance on a too-dark or
        // blown-out frame is meaningless noise, not a real sharpness
        // signal, so a bad exposure shouldn't get to "sharp enough" at all.
        val markerResult = if (brightness in MIN_FRAMING_BRIGHTNESS..MAX_FRAMING_BRIGHTNESS) {
            detectCornerMarkers(image, lenient = true)
        } else {
            null
        }
        val corners = markerResult?.first?.flatMap { listOf(it.x, it.y) }
        val cornersFound = corners != null

        image.release()
        gray.release()

        val reasons = mutableListOf<String>()
        if (brightness < MIN_FRAMING_BRIGHTNESS) reasons.add("Too dark")
        if (brightness > MAX_FRAMING_BRIGHTNESS) reasons.add("Too bright / glare")
        if (reasons.isEmpty() && !cornersFound) reasons.add("Align all 4 corner markers")
        if (reasons.isEmpty() && sharpness < MIN_FRAMING_SHARPNESS) reasons.add("Hold steady")

        return FramingCheck(
            ready = reasons.isEmpty(),
            cornersFound = cornersFound,
            sharpness = sharpness,
            brightness = brightness,
            message = if (reasons.isEmpty()) "Ready" else reasons.joinToString("; "),
            corners = corners,
            frameWidth = frameWidth,
            frameHeight = frameHeight,
        )
    }

    /** Downscales [src] so its width is [targetWidth], preserving aspect
     * ratio -- a no-op if the image is already at or below that width.
     * Returns [src] itself in that no-op case (caller checks reference
     * equality before releasing). */
    private fun normalizeScale(src: Mat, targetWidth: Double): Mat {
        if (src.cols() <= targetWidth) return src
        val scale = targetWidth / src.cols()
        val resized = Mat()
        Imgproc.resize(src, resized, Size(), scale, scale, Imgproc.INTER_AREA)
        return resized
    }

    // ── Perspective correction via corner markers ─────────────────────────

    private fun detectAndWarpPaper(image: Mat): Mat {
        val markerResult = detectCornerMarkers(image)
        if (markerResult != null) {
            val (points, avgMarkerSize) = markerResult
            var warped = fourPointTransform(image, points)

            // Roughly half of each marker is still physically inside the
            // warped image at its four corners (the warp maps marker
            // CENTERS to output corners). Crop that sliver off -- otherwise
            // it gets picked up as a fake bubble and corrupts row
            // grouping. See the original Python prototype for the initial
            // diagnosis of this failure mode.
            val margin = (avgMarkerSize * 0.65).roundToInt()
            val h = warped.rows()
            val w = warped.cols()
            if (margin > 0 && 2 * margin < min(h, w)) {
                val roi = Rect(margin, margin, w - 2 * margin, h - 2 * margin)
                val cropped = Mat(warped, roi).clone()
                warped.release()
                warped = cropped
            }
            return warped
        }

        // Fallback: generic Canny-edge paper-outline detection. Meaningfully
        // less reliable under rotation/lighting than the marker path -- if
        // this path triggers often in practice, the printed markers
        // probably aren't dark/solid enough, or the photo is taken in poor
        // light.
        val grayRaw = Mat()
        Imgproc.cvtColor(image, grayRaw, Imgproc.COLOR_BGR2GRAY)
        val gray = enhanceContrast(grayRaw)
        grayRaw.release()
        val blurred = Mat()
        Imgproc.GaussianBlur(gray, blurred, Size(5.0, 5.0), 0.0)
        val edged = Mat()
        Imgproc.Canny(blurred, edged, 50.0, 150.0)
        val dilated = Mat()
        val kernel = Imgproc.getStructuringElement(Imgproc.MORPH_RECT, Size(3.0, 3.0))
        Imgproc.dilate(edged, dilated, kernel)

        val contours = mutableListOf<MatOfPoint>()
        val hierarchy = Mat()
        Imgproc.findContours(
            dilated, contours, hierarchy,
            Imgproc.RETR_EXTERNAL, Imgproc.CHAIN_APPROX_SIMPLE,
        )

        gray.release(); blurred.release(); edged.release(); dilated.release()
        kernel.release(); hierarchy.release()

        val sorted = contours.sortedByDescending { Imgproc.contourArea(it) }
        for (c in sorted.take(5)) {
            val c2f = MatOfPoint2f(*c.toArray())
            val peri = Imgproc.arcLength(c2f, true)
            val approx = MatOfPoint2f()
            Imgproc.approxPolyDP(c2f, approx, 0.02 * peri, true)
            val approxPoints = approx.toArray()
            if (approxPoints.size == 4) {
                return fourPointTransform(image, approxPoints.toList())
            }
        }

        return image // last resort: process the raw frame as-is
    }

    /** Returns (marker center points in tl/tr/br/bl order, average marker
     * side length) or null if fewer than four solid, roughly-square
     * candidates were found. */
    /** [lenient] widens every tolerance below -- meant ONLY for
     * checkFraming()'s live preview-frame check, never for the real
     * scan() pipeline. Preview-stream frames are typically more
     * compressed/lower quality than a full takePicture() capture, so the
     * same thresholds that are appropriately strict for an actual saved
     * scan can be too strict to ever succeed on a live frame -- which is
     * exactly what an always-invisible tracking quad looks like from the
     * UI side. Being wrong here costs nothing but firing auto-capture a
     * touch earlier than ideal; the real scan() still re-applies its own
     * strict, unmodified detection to whatever photo actually gets
     * captured, so a slightly-too-eager live hint can't itself corrupt a
     * saved result. */
    private fun detectCornerMarkers(image: Mat, lenient: Boolean = false): Pair<List<Point>, Double>? {
        val grayRaw = Mat()
        Imgproc.cvtColor(image, grayRaw, Imgproc.COLOR_BGR2GRAY)
        val gray = enhanceContrast(grayRaw)
        grayRaw.release()

        val thresh = Mat()
        Imgproc.threshold(
            gray, thresh, 0.0, 255.0,
            Imgproc.THRESH_BINARY_INV + Imgproc.THRESH_OTSU,
        )

        // Bridges a crease or a dirt/shadow patch that splits one marker's
        // solid square into two disconnected blobs -- same idea as the
        // bubble-level gap-closing in findBubbleContours, sized up since
        // markers are physically much bigger (~71pt vs a ~16pt bubble).
        val gapKernel = Imgproc.getStructuringElement(Imgproc.MORPH_RECT, Size(5.0, 5.0))
        Imgproc.morphologyEx(thresh, thresh, Imgproc.MORPH_CLOSE, gapKernel)
        gapKernel.release()

        val contours = mutableListOf<MatOfPoint>()
        val hierarchy = Mat()
        Imgproc.findContours(
            thresh, contours, hierarchy,
            Imgproc.RETR_LIST, Imgproc.CHAIN_APPROX_SIMPLE,
        )
        gray.release(); thresh.release(); hierarchy.release()

        val minArea = if (lenient) MARKER_MIN_AREA * 0.4 else MARKER_MIN_AREA
        val maxArea = if (lenient) MARKER_MAX_AREA * 1.5 else MARKER_MAX_AREA
        val maxAspect = if (lenient) 1.8 else 1.5
        val minExtent = if (lenient) MARKER_MIN_EXTENT * 0.85 else MARKER_MIN_EXTENT

        data class Candidate(val cx: Double, val cy: Double, val side: Double)
        val candidates = mutableListOf<Candidate>()

        for (c in contours) {
            val area = Imgproc.contourArea(c)
            if (area < minArea || area > maxArea) continue

            // Rotation-invariant squareness check via the minimum-area
            // (rotated) rectangle, NOT the axis-aligned bounding box. A
            // square marker photographed at even a few degrees of tilt has
            // a wider axis-aligned bbox than it is tall, which would
            // otherwise fail a naive aspect/extent check for the exact
            // case markers exist to handle.
            val c2f = MatOfPoint2f(*c.toArray())
            val rotRect = Imgproc.minAreaRect(c2f)
            val rw = rotRect.size.width
            val rh = rotRect.size.height
            if (rw <= 0 || rh <= 0) continue
            val aspect = max(rw, rh) / min(rw, rh)
            // Widened from 1.35 -- combined tilt + a slight crease/dirt
            // shadow along one edge can foreshorten a square marker's
            // rotated bounding box a bit more than tilt alone.
            if (aspect > maxAspect) continue
            val extent = area / (rw * rh)
            if (extent < minExtent) continue

            val peri = Imgproc.arcLength(c2f, true)
            val approx = MatOfPoint2f()
            Imgproc.approxPolyDP(c2f, approx, 0.04 * peri, true)
            val approxCount = approx.toArray().size
            // Widened upper bound from 6 -- a crease or dirt-shadow eating
            // into one corner of the square can add an extra vertex or two
            // to the polygon approximation without it stopping being
            // recognizably a (distorted) square.
            if (approxCount < 4 || approxCount > 8) continue

            candidates.add(Candidate(rotRect.center.x, rotRect.center.y, (rw + rh) / 2.0))
        }

        if (candidates.size < 4) return null

        val h = image.rows().toDouble()
        val w = image.cols().toDouble()
        val corners = linkedMapOf(
            "tl" to Pair(0.0, 0.0),
            "tr" to Pair(w, 0.0),
            "br" to Pair(w, h),
            "bl" to Pair(0.0, h),
        )

        val picked = mutableMapOf<String, Candidate>()
        for ((key, target) in corners) {
            val (rx, ry) = target
            picked[key] = candidates.minByOrNull { cand ->
                (cand.cx - rx).pow(2) + (cand.cy - ry).pow(2)
            }!!
        }

        val uniqueCenters = picked.values.map { "${it.cx},${it.cy}" }.toSet()
        if (uniqueCenters.size < 4) return null // two corners grabbed the same marker

        val points = listOf(
            Point(picked["tl"]!!.cx, picked["tl"]!!.cy),
            Point(picked["tr"]!!.cx, picked["tr"]!!.cy),
            Point(picked["br"]!!.cx, picked["br"]!!.cy),
            Point(picked["bl"]!!.cx, picked["bl"]!!.cy),
        )
        val avgSize = picked.values.map { it.side }.average()
        return Pair(points, avgSize)
    }

    private fun fourPointTransform(image: Mat, pts: List<Point>): Mat {
        // pts already in tl/tr/br/bl order from detectCornerMarkers; the
        // generic-fallback path passes an arbitrary quad, so order
        // defensively.
        val (tl, tr, br, bl) = orderPoints(pts)

        val widthA = dist(br, bl); val widthB = dist(tr, tl)
        val maxWidth = max(widthA, widthB).roundToInt()
        val heightA = dist(tr, br); val heightB = dist(tl, bl)
        val maxHeight = max(heightA, heightB).roundToInt()

        val src = MatOfPoint2f(tl, tr, br, bl)
        val dst = MatOfPoint2f(
            Point(0.0, 0.0),
            Point((maxWidth - 1).toDouble(), 0.0),
            Point((maxWidth - 1).toDouble(), (maxHeight - 1).toDouble()),
            Point(0.0, (maxHeight - 1).toDouble()),
        )

        val m = Imgproc.getPerspectiveTransform(src, dst)
        val warped = Mat()
        Imgproc.warpPerspective(image, warped, m, Size(maxWidth.toDouble(), maxHeight.toDouble()))
        m.release(); src.release(); dst.release()
        return warped
    }

    private fun orderPoints(pts: List<Point>): List<Point> {
        val sums = pts.map { it.x + it.y }
        val diffs = pts.map { it.y - it.x }
        val tl = pts[sums.indexOf(sums.min())]
        val br = pts[sums.indexOf(sums.max())]
        val tr = pts[diffs.indexOf(diffs.min())]
        val bl = pts[diffs.indexOf(diffs.max())]
        return listOf(tl, tr, br, bl)
    }

    private fun dist(a: Point, b: Point): Double =
        sqrt((a.x - b.x).pow(2) + (a.y - b.y).pow(2))

    // ── Bubble detection ───────────────────────────────────────────────────

    private fun findBubbleContours(gray: Mat): Pair<List<Box>, Mat> {
        val thresh = Mat()
        // Global Otsu binarization assumes uniform lighting across the
        // whole warped sheet. A phone held above a paper sheet very
        // commonly casts a soft shadow gradient across the page (the
        // phone itself, or the photographer's arm/head, blocking part of
        // the light source), which makes one side of the page read darker
        // than the other under a single global threshold -- producing
        // exactly the "clearly filled but not detected" / "blank but
        // reads as filled" errors that don't show up as marker or row
        // detection failures, so they're easy to miss when debugging.
        // Adaptive thresholding computes a local threshold per
        // neighborhood instead, which tolerates that kind of gradient far
        // better. blockSize scales with image width so it stays a
        // sensible neighborhood size regardless of exact warp dimensions;
        // it must be odd and >1.
        val blockSize = (gray.cols() / 12).let { if (it % 2 == 0) it + 1 else it }
            .coerceAtLeast(15)
        Imgproc.adaptiveThreshold(
            gray, thresh, 255.0,
            Imgproc.ADAPTIVE_THRESH_GAUSSIAN_C, Imgproc.THRESH_BINARY_INV,
            blockSize, 10.0,
        )

        // Small morphological close -- same purpose as the marker-level
        // gap-closing in detectCornerMarkers, sized way down: a crease or
        // a dirt/shadow patch can split a single bubble's own outline
        // into two disconnected arcs just as easily as it can a corner
        // marker's. Kept small on purpose -- a kernel much bigger than
        // this risks bridging the actual gap between two adjacent
        // answer-choice bubbles (they sit roughly half a bubble-width
        // apart -- see _choiceGap in answer_sheet_pdf_service.dart),
        // which would merge two real, distinct bubbles into one blob.
        val gapKernel = Imgproc.getStructuringElement(Imgproc.MORPH_RECT, Size(3.0, 3.0))
        Imgproc.morphologyEx(thresh, thresh, Imgproc.MORPH_CLOSE, gapKernel)
        gapKernel.release()

        val contours = mutableListOf<MatOfPoint>()
        val hierarchy = Mat()
        Imgproc.findContours(
            thresh, contours, hierarchy,
            Imgproc.RETR_LIST, Imgproc.CHAIN_APPROX_SIMPLE,
        )
        hierarchy.release()

        val boxes = mutableListOf<Box>()
        for (c in contours) {
            val area = Imgproc.contourArea(c)
            if (area < MIN_BUBBLE_AREA || area > MAX_BUBBLE_AREA) continue
            val c2f = MatOfPoint2f(*c.toArray())
            val peri = Imgproc.arcLength(c2f, true)
            if (peri == 0.0) continue
            val circularity = 4 * PI * area / (peri * peri)
            if (circularity < MIN_CIRCULARITY) continue

            val rect = Imgproc.boundingRect(c)
            val aspect = rect.width / rect.height.toDouble()
            // Widened from 0.7-1.3 -- a crumple or slight residual tilt
            // can foreshorten an individual bubble's outline into a mild
            // ellipse, same reasoning as MIN_CIRCULARITY above.
            if (aspect < 0.65 || aspect > 1.4) continue

            boxes.add(Box(rect.x, rect.y, rect.width, rect.height))
        }

        // thresh is returned (not released here) so the caller's `finally`
        // block can release it -- it's not used for anything past this
        // function anymore. Fill-ratio scoring uses its own fresh,
        // per-bubble threshold instead (see bubbleFillRatio()); reusing
        // this shared, page-wide one for scoring was a real bug, not a
        // style choice -- see bubbleFillRatio()'s comment for why.
        return Pair(deduplicateBubbles(boxes), thresh)
    }

    private fun deduplicateBubbles(boxes: List<Box>): List<Box> {
        if (boxes.isEmpty()) return boxes
        val sorted = boxes.sortedByDescending { it.w * it.h }
        val kept = mutableListOf<Box>()
        for (b in sorted) {
            val r = max(b.w, b.h) / 2.0
            val overlaps = kept.any { k ->
                val d = sqrt((b.cx - k.cx).pow(2) + (b.cy - k.cy).pow(2))
                d < 0.5 * max(r, max(k.w, k.h) / 2.0)
            }
            if (!overlaps) kept.add(b)
        }
        return kept
    }

    /** Keeps only bubbles that fall in one of [nColumns] real answer
     * columns. Drops stray circular glyphs (question numbers, header
     * letters) that land at the same row-height as real bubbles --
     * without this, one misplaced digit merges into a row and gets the
     * whole row (including its genuine, correctly-marked bubbles)
     * discarded downstream. */
    private fun filterByColumnAlignment(boxes: List<Box>, nColumns: Int): List<Box> {
        if (boxes.size <= nColumns) return boxes

        val avgW = median(boxes.map { it.w.toDouble() })
        val centers = boxes.map { it.cx }.sorted()

        val clusters = mutableListOf(mutableListOf(centers.first()))
        for (c in centers.drop(1)) {
            // Widened from 0.5x -- same non-planar-warping reasoning as
            // groupIntoRows' rowGapRatio, applied to horizontal alignment
            // instead. Stays under the ~1.5x (bubble-width + choice-gap)/
            // bubble-width ratio the printed layout guarantees between
            // distinct answer choices (see _choiceGap in
            // answer_sheet_pdf_service.dart), so real choices still can't
            // merge under normal printing.
            if (c - clusters.last().last() <= avgW * 0.6) {
                clusters.last().add(c)
            } else {
                clusters.add(mutableListOf(c))
            }
        }

        if (clusters.size <= nColumns) return boxes

        val goodClusters = clusters.sortedByDescending { it.size }.take(nColumns)
        val colRanges = goodClusters.map { c -> Pair(c.min() - avgW, c.max() + avgW) }

        fun inColumn(cx: Double) = colRanges.any { (lo, hi) -> cx in lo..hi }
        return boxes.filter { inColumn(it.cx) }
    }

    private fun median(values: List<Double>): Double {
        val sorted = values.sorted()
        val mid = sorted.size / 2
        return if (sorted.size % 2 == 1) sorted[mid] else (sorted[mid - 1] + sorted[mid]) / 2.0
    }

    /** Boosts LOCAL contrast via CLAHE before any thresholding step. This
     * one change is what makes tilt, dirt, and low light all more
     * tolerable at once, because they all show up as the same underlying
     * problem: uneven local contrast rather than a single, uniform
     * brightness level across the page. A tilted sheet catches light
     * unevenly across its surface; a smudge or dirt spot is a small,
     * local darkening that isn't ink; a dim room lowers contrast
     * everywhere and unevenly. A single global threshold (or even one
     * global contrast stretch) can't adapt to any of that -- CLAHE
     * computes the adjustment per tile instead.
     *
     * The mild blur first matters specifically for low light and for
     * dirt: a phone camera forced to a higher ISO in a dim room produces
     * visibly more sensor grain, and a dust speck or paper-fiber texture
     * is itself a small amount of noise -- CLAHE's local contrast boost
     * would otherwise amplify either right along with real edges. A 3x3
     * kernel is small enough that it doesn't meaningfully soften anything
     * at the scale of a printed circle or corner marker. clipLimit=2.0
     * and an 8x8 tile grid are standard starting values, not something
     * tuned against real captures from this specific pipeline -- if
     * results are still inconsistent, that's the first place to adjust.
     */
    private fun enhanceContrast(gray: Mat): Mat {
        val denoised = Mat()
        Imgproc.GaussianBlur(gray, denoised, Size(3.0, 3.0), 0.0)

        val enhanced = Mat()
        val clahe = Imgproc.createCLAHE(2.0, Size(8.0, 8.0))
        clahe.apply(denoised, enhanced)
        clahe.collectGarbage()
        denoised.release()
        return enhanced
    }

    /** MUST mirror _bubbleGrid()'s column-count thresholds in
     * answer_sheet_pdf_service.dart exactly -- the scanner needs to know
     * how many physical page-columns of questions to expect so it can
     * split bubbles by column before grouping them into rows. If you
     * change the thresholds in one file, change them in the other. */
    private fun expectedLayoutColumns(numQuestions: Int): Int = when {
        numQuestions <= 18 -> 1
        numQuestions <= 36 -> 2
        numQuestions <= 54 -> 3
        else -> 4
    }

    /** Splits corner-detected bubble candidates into [layoutColumns]
     * left-to-right physical page-columns of questions before row
     * grouping -- see the comment at the scan() call site for why this is
     * necessary once a sheet uses more than one physical column.
     *
     * Finds the (layoutColumns - 1) LARGEST gaps in sorted X-centers and
     * splits there, rather than first trying to identify exactly
     * choicesPerRow * layoutColumns individual choice-position clusters
     * and chunking them by count. That earlier design was fragile in a
     * specific, deterministic way: it required finding EXACTLY the right
     * cluster count, and fell back to treating the WHOLE sheet as one
     * physical column the moment it found even one fewer cluster than
     * expected (a choice position splitting into two sub-clusters from
     * print/scan drift, one row missing a bubble, a stray glyph -- any of
     * these could trip it). That fallback is exactly the original
     * cross-column bug: groupIntoRows() merges every column's same-height
     * rows together, and the downstream `size == choiceLabels.size`
     * filter then discards nearly everything -- consistent with
     * higher-question-count (multi-column) scans coming back with almost
     * no answers at all.
     *
     * The gap between physical page-columns is, by construction of the
     * printed layout, reliably the largest kind of horizontal gap on the
     * page -- bigger than the gap between adjacent answer choices within
     * one row, and bigger than the row-to-row jitter within one choice's
     * own column of dots. Finding the biggest gaps directly needs no
     * tuned ratio constant and degrades gracefully with imperfect
     * detection instead of failing outright on an exact-count mismatch.
     *
     * filterByColumnAlignment() still runs on each resulting column
     * separately afterward (see the scan() call site) to strip stray
     * glyphs within that column -- this function only handles the
     * page-column split itself.
     */
    private fun splitIntoLayoutColumns(boxes: List<Box>, layoutColumns: Int): List<List<Box>> {
        if (layoutColumns <= 1) return listOf(boxes)

        val sortedCenters = boxes.map { it.cx }.sorted()
        if (sortedCenters.size <= layoutColumns) return listOf(boxes)

        val gaps = (1 until sortedCenters.size).map { i ->
            Triple(sortedCenters[i] - sortedCenters[i - 1], sortedCenters[i - 1], sortedCenters[i])
        }
        val splitPoints = gaps.sortedByDescending { it.first }
            .take(layoutColumns - 1)
            .map { (it.second + it.third) / 2.0 }
            .sorted()

        val columnBoxLists = List(layoutColumns) { mutableListOf<Box>() }
        for (b in boxes) {
            val colIdx = splitPoints.count { it < b.cx }.coerceAtMost(layoutColumns - 1)
            columnBoxLists[colIdx].add(b)
        }
        return columnBoxLists
    }

    // Widened from 0.6 -- a 4-corner perspective warp assumes the paper
    // is perfectly flat, which a crumple/fold violates locally even after
    // correcting for overall tilt/rotation. This gives each row's
    // detected Y-center some slack to drift a little without splitting
    // into two rows or merging into a neighbor. Stays well short of the
    // ~1.375x (bubble-height + row-gap)/bubble-height ratio baked into
    // the printed layout (see answer_sheet_pdf_service.dart's
    // _bubbleDiameter/_rowGap), so genuinely distinct rows still can't
    // merge under normal printing -- only real, page-shaped warping this
    // tolerance is meant for eats into that margin.
    private fun groupIntoRows(boxes: List<Box>, rowGapRatio: Double = 0.7): List<List<Box>> {
        if (boxes.isEmpty()) return emptyList()
        val sorted = boxes.sortedBy { it.y }
        val avgH = median(sorted.map { it.h.toDouble() })
        val rowGap = rowGapRatio * avgH

        val rows = mutableListOf(mutableListOf(sorted.first()))
        for (b in sorted.drop(1)) {
            val prevCenter = rows.last().map { it.y + it.h / 2.0 }.average()
            val curCenter = b.y + b.h / 2.0
            if (abs(curCenter - prevCenter) <= rowGap) {
                rows.last().add(b)
            } else {
                rows.add(mutableListOf(b))
            }
        }

        return rows.map { r -> r.sortedBy { it.x } }
    }

    // ── Resolve + score ────────────────────────────────────────────────────

    /** Computes how much of one bubble's interior is shaded, using a FRESH
     * Otsu threshold computed on just this bubble's own small crop from
     * [gray] -- NOT the single page-wide adaptive-threshold image used
     * for contour-finding (see findBubbleContours()).
     *
     * Reusing that shared image for fill scoring is a real regression,
     * not a style choice: a fully-shaded bubble is a large, roughly
     * uniform dark blob, and a pixel well inside it can end up with a
     * neighborhood window that's almost entirely uniform darkness --
     * exactly the condition adaptive thresholding handles badly, since it
     * needs local contrast (both dark and light) to compute a meaningful
     * threshold at all. The practical effect is clearly-shaded bubbles
     * intermittently failing to register as filled.
     *
     * A fresh Otsu split on just this bubble's own crop doesn't have that
     * problem: it's directly separating the two classes that actually
     * exist in this small region (ink vs paper), which is exactly what
     * Otsu is for, and it's immune to whatever lighting gradient is
     * happening elsewhere on the page since it never looks past this
     * bubble's own pixels. Locating bubbles (contour-finding) and scoring
     * how filled each one is are different problems -- this decouples
     * them instead of reusing one threshold pass for both. This still
     * works fine alongside enhanceContrast(): that step improves the
     * source `gray` everything else is derived from, it doesn't replace
     * the need for a properly-scoped threshold at scoring time.
     *
     * The small morphological open (erosion then dilation) after
     * thresholding strips out small noise specks -- a fleck of dirt, a
     * bit of paper texture -- without meaningfully shrinking a genuine,
     * much larger pencil/pen fill. Skipping this would let a stray dark
     * speck nudge an actually-blank bubble's fill ratio up, which is
     * exactly what "dirt, not too obvious" would otherwise look like to
     * this function. */
    private fun bubbleFillRatio(gray: Mat, box: Box): Double {
        val roi = Rect(box.x, box.y, box.w, box.h)
        val crop = Mat(gray, roi)
        val localThresh = Mat()
        Imgproc.threshold(
            crop, localThresh, 0.0, 255.0,
            Imgproc.THRESH_BINARY_INV + Imgproc.THRESH_OTSU,
        )
        val noiseKernel = Imgproc.getStructuringElement(Imgproc.MORPH_ELLIPSE, Size(2.0, 2.0))
        Imgproc.morphologyEx(localThresh, localThresh, Imgproc.MORPH_OPEN, noiseKernel)
        noiseKernel.release()

        val mask = Mat.zeros(box.h, box.w, CvType.CV_8UC1)
        Imgproc.ellipse(
            mask,
            Point(box.w / 2.0, box.h / 2.0),
            Size(box.w / 2.0, box.h / 2.0),
            0.0, 0.0, 360.0,
            Scalar(255.0), -1,
        )
        val masked = Mat()
        Core.bitwise_and(localThresh, mask, masked)
        val filled = Core.countNonZero(masked)
        val total = Core.countNonZero(mask)

        // Called once per bubble (tens of times per scan) -- release
        // eagerly so native memory doesn't accumulate across a long
        // scanning session.
        crop.release(); localThresh.release(); mask.release(); masked.release()

        return if (total > 0) filled.toDouble() / total else 0.0
    }

    private fun resolveQuestion(
        gray: Mat,
        rowBoxes: List<Box>,
        questionNumber: Int,
        choiceLabels: List<String>,
    ): DetectedAnswer {
        val ratios = rowBoxes.map { bubbleFillRatio(gray, it) }
        val sortedRatios = ratios.sortedDescending()
        val top = sortedRatios[0]
        val second = if (sortedRatios.size > 1) sortedRatios[1] else 0.0
        val gap = top - second
        var bestIdx = 0
        for (i in ratios.indices) {
            if (ratios[i] > ratios[bestIdx]) bestIdx = i
        }

        if (top < FILL_THRESHOLD) {
            return DetectedAnswer(questionNumber, null, "blank", ratios)
        }
        if (gap >= CONFIDENCE_GAP) {
            return DetectedAnswer(questionNumber, choiceLabels[bestIdx], "high", ratios)
        }

        // Ambiguous by the classical fill-ratio gap check (light shading,
        // partial erasure, double mark). If the CNN tie-breaker is
        // available, let it score the top two candidates using the
        // original grayscale detail -- `thresh` has already thrown away
        // everything but "above/below the local threshold," which is
        // exactly the detail that distinguishes "lightly but genuinely
        // shaded" from "a smudge." Still labeled "low" either way -- a
        // better guess on a genuinely ambiguous mark is still worth a
        // teacher's glance.
        val classifier = cnnClassifier
        if (classifier != null) {
            val order = ratios.indices.sortedByDescending { ratios[it] }
            val a = order[0]
            val b = if (order.size > 1) order[1] else a

            val cropA = cropBubble(gray, rowBoxes[a])
            val scoreA = classifier.scoreFilled(cropA)
            cropA.release()

            val scoreB = if (b != a) {
                val cropB = cropBubble(gray, rowBoxes[b])
                val s = classifier.scoreFilled(cropB)
                cropB.release()
                s
            } else scoreA

            if (scoreA != null && scoreB != null) {
                val cnnBestIdx = if (scoreA >= scoreB) a else b
                return DetectedAnswer(questionNumber, choiceLabels[cnnBestIdx], "low", ratios)
            }
        }

        // No classifier available (or it failed to score) -- exactly the
        // previous behavior: flag for manual review rather than guessing.
        return DetectedAnswer(questionNumber, choiceLabels[bestIdx], "low", ratios)
    }

    /** Crops [box]'s region out of [gray] as a standalone Mat the caller
     * must release. Used to hand the CNN tie-breaker real grayscale detail
     * rather than the binary threshold mask. */
    private fun cropBubble(gray: Mat, box: Box): Mat {
        val roi = Rect(box.x, box.y, box.w, box.h)
        return Mat(gray, roi).clone()
    }
}