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
        private const val MIN_CIRCULARITY = 0.6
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
        private const val MARKER_MIN_EXTENT = 0.8

        /** Every fixed-pixel threshold above was tuned at this scale. See
         * normalizeScale(). */
        private const val NORMALIZE_TARGET_WIDTH = 900.0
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
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "answers" to answers.map { it.toMap() },
            "needsReview" to needsReview,
            "warning" to warning,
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
        val gray = Mat()
        Imgproc.cvtColor(warped, gray, Imgproc.COLOR_BGR2GRAY)

        val (bubbles, thresh) = findBubbleContours(gray)
        try {
            if (bubbles.isEmpty()) {
                return ScanOutcome(
                    answers = emptyList(),
                    needsReview = true,
                    warning = "No bubbles detected. Check lighting/framing and retake.",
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
            val cleanRows: List<List<Box>> = if (layoutColumns <= 1) {
                val filtered = filterByColumnAlignment(bubbles, choiceLabels.size)
                groupIntoRows(filtered).filter { it.size == choiceLabels.size }
            } else {
                val perColumnBoxes = splitIntoLayoutColumns(bubbles, choiceLabels.size, layoutColumns)
                perColumnBoxes.flatMap { colBoxes ->
                    groupIntoRows(colBoxes).filter { it.size == choiceLabels.size }
                }
            }

            var warning: String? = null
            var needsReview = false
            if (cleanRows.size != numQuestions) {
                needsReview = true
                warning = "Detected ${cleanRows.size} answer rows but the key has " +
                    "$numQuestions questions. Retake the photo (flatter angle, better " +
                    "lighting) or review manually."
            }

            val answers = mutableListOf<DetectedAnswer>()
            for (i in cleanRows.indices) {
                if (i >= numQuestions) break
                answers.add(resolveQuestion(thresh, gray, cleanRows[i], i + 1, choiceLabels))
            }

            return ScanOutcome(answers = answers, needsReview = needsReview, warning = warning)
        } finally {
            image.release()
            if (warped !== image) warped.release()
            gray.release()
            thresh.release()
        }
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
        val gray = Mat()
        Imgproc.cvtColor(image, gray, Imgproc.COLOR_BGR2GRAY)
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
    private fun detectCornerMarkers(image: Mat): Pair<List<Point>, Double>? {
        val gray = Mat()
        Imgproc.cvtColor(image, gray, Imgproc.COLOR_BGR2GRAY)
        val thresh = Mat()
        Imgproc.threshold(
            gray, thresh, 0.0, 255.0,
            Imgproc.THRESH_BINARY_INV + Imgproc.THRESH_OTSU,
        )

        val contours = mutableListOf<MatOfPoint>()
        val hierarchy = Mat()
        Imgproc.findContours(
            thresh, contours, hierarchy,
            Imgproc.RETR_LIST, Imgproc.CHAIN_APPROX_SIMPLE,
        )
        gray.release(); thresh.release(); hierarchy.release()

        data class Candidate(val cx: Double, val cy: Double, val side: Double)
        val candidates = mutableListOf<Candidate>()

        for (c in contours) {
            val area = Imgproc.contourArea(c)
            if (area < MARKER_MIN_AREA || area > MARKER_MAX_AREA) continue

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
            if (aspect > 1.35) continue
            val extent = area / (rw * rh)
            if (extent < MARKER_MIN_EXTENT) continue

            val peri = Imgproc.arcLength(c2f, true)
            val approx = MatOfPoint2f()
            Imgproc.approxPolyDP(c2f, approx, 0.04 * peri, true)
            val approxCount = approx.toArray().size
            if (approxCount < 4 || approxCount > 6) continue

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
            if (aspect < 0.7 || aspect > 1.3) continue

            boxes.add(Box(rect.x, rect.y, rect.width, rect.height))
        }

        // thresh is returned (not released here) -- the caller needs it
        // later for per-bubble fill-ratio scoring in resolveQuestion().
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
            if (c - clusters.last().last() <= avgW * 0.5) {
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
     * [choicesPerRow] (choiceLabels.size) is how many distinct X-clusters
     * exist WITHIN one physical column (one per answer choice); this
     * function expects choicesPerRow * layoutColumns total clusters
     * across the whole sheet and partitions them left-to-right into
     * [layoutColumns] groups of [choicesPerRow], matching the left-to-
     * right column order _bubbleGrid() assigns question ranges in.
     */
    private fun splitIntoLayoutColumns(
        boxes: List<Box>,
        choicesPerRow: Int,
        layoutColumns: Int,
    ): List<List<Box>> {
        if (layoutColumns <= 1 || boxes.size <= choicesPerRow) return listOf(boxes)

        val avgW = median(boxes.map { it.w.toDouble() })
        val centers = boxes.map { it.cx }.sorted()

        // Same small-gap clustering filterByColumnAlignment() uses to find
        // individual choice-bubble X-positions -- but here we expect
        // choicesPerRow * layoutColumns of them (one per choice, per page
        // column), not just choicesPerRow.
        val clusters = mutableListOf(mutableListOf(centers.first()))
        for (c in centers.drop(1)) {
            if (c - clusters.last().last() <= avgW * 0.5) {
                clusters.last().add(c)
            } else {
                clusters.add(mutableListOf(c))
            }
        }

        val expectedSlots = choicesPerRow * layoutColumns
        if (clusters.size < expectedSlots) {
            // Fewer distinct X-positions than expected (e.g. a mostly
            // blank or badly warped sheet) -- fall back to one group
            // rather than guessing a split that isn't really there. The
            // existing needsReview mismatch check downstream still
            // catches this case safely.
            return listOf(boxes)
        }

        val goodClusters = clusters.sortedByDescending { it.size }.take(expectedSlots)
            .sortedBy { it.average() }

        val colRanges = (0 until layoutColumns).map { colIdx ->
            val slotClusters = goodClusters.subList(colIdx * choicesPerRow, (colIdx + 1) * choicesPerRow)
            Pair(slotClusters.minOf { it.min() } - avgW, slotClusters.maxOf { it.max() } + avgW)
        }

        val columnBoxLists = List(layoutColumns) { mutableListOf<Box>() }
        for (b in boxes) {
            val colIdx = colRanges.indexOfFirst { (lo, hi) -> b.cx in lo..hi }
            if (colIdx >= 0) columnBoxLists[colIdx].add(b)
        }
        return columnBoxLists
    }

    private fun groupIntoRows(boxes: List<Box>, rowGapRatio: Double = 0.6): List<List<Box>> {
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

    private fun bubbleFillRatio(thresh: Mat, box: Box): Double {
        val roi = Rect(box.x, box.y, box.w, box.h)
        val crop = Mat(thresh, roi)
        val mask = Mat.zeros(box.h, box.w, CvType.CV_8UC1)
        Imgproc.ellipse(
            mask,
            Point(box.w / 2.0, box.h / 2.0),
            Size(box.w / 2.0, box.h / 2.0),
            0.0, 0.0, 360.0,
            Scalar(255.0), -1,
        )
        val masked = Mat()
        Core.bitwise_and(crop, mask, masked)
        val filled = Core.countNonZero(masked)
        val total = Core.countNonZero(mask)

        // These are called once per bubble (tens of times per scan) --
        // release eagerly so native memory doesn't accumulate across a
        // long scanning session. `crop` is a view onto `thresh`'s data, so
        // releasing it only drops this Mat header, not the shared buffer.
        crop.release(); mask.release(); masked.release()

        return if (total > 0) filled.toDouble() / total else 0.0
    }

    private fun resolveQuestion(
        thresh: Mat,
        gray: Mat,
        rowBoxes: List<Box>,
        questionNumber: Int,
        choiceLabels: List<String>,
    ): DetectedAnswer {
        val ratios = rowBoxes.map { bubbleFillRatio(thresh, it) }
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