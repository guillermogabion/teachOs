// android/app/src/main/kotlin/com/example/teacheros/omr/OmrBubbleScanner.kt

package com.example.teacheros.omr

import android.content.Context
import android.media.ExifInterface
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

class OmrBubbleScanner(context: Context? = null) {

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

        // The paper itself -- not the printed corner squares -- is now the
        // basis for locating the sheet in the photo. The squares stay on
        // the PDF purely as a visual framing guide for the person taking
        // the photo; they're never read by OpenCV. Detecting the actual
        // page edge is more robust than depending on the markers coming
        // out a specific size/shape/darkness in a given photo.
        private const val MIN_PAPER_AREA_RATIO = 0.15
        private const val MAX_SIDE_RATIO = 1.5

        // Once the page is warped flat, the actual answer content is
        // inset from the physical page edge by a fixed, known fraction of
        // the page -- AnswerSheetPdfService reserves this band for the
        // corner-marker guides, header fields, and instructions (see its
        // _verticalClearance / _horizontalClearance, defined in points
        // against an A4 page: 595 x 842 pt). Expressing that inset as a
        // fraction of the page means the crop is exact regardless of the
        // pixel size the detected page quad happens to warp to. MUST stay
        // in lock-step with AnswerSheetPdfService's _markerInset/_markerSize
        // constants.
        private const val HORIZONTAL_CLEARANCE_FRACTION = 36.0 / 595.0
        private const val VERTICAL_CLEARANCE_FRACTION = 91.0 / 842.0

        private const val NORMALIZE_TARGET_WIDTH = 900.0

        private const val MIN_FRAMING_SHARPNESS = 60.0
        private const val MIN_FRAMING_BRIGHTNESS = 50.0
        private const val MAX_FRAMING_BRIGHTNESS = 215.0
    }

    class ImageDecodeException(message: String) : Exception(message)

    data class Box(val x: Int, val y: Int, val w: Int, val h: Int) {
        val cx: Double get() = x + w / 2.0
        val cy: Double get() = y + h / 2.0
    }

    data class DetectedAnswer(
        val questionNumber: Int,
        val answer: String?,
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
        val warpedImageJpeg: ByteArray?,
    ) {
        fun toMap(): Map<String, Any?> = mapOf(
            "answers" to answers.map { it.toMap() },
            "needsReview" to needsReview,
            "warning" to warning,
            "warpedImageJpeg" to warpedImageJpeg,
        )
    }

    data class FramingCheck(
        val ready: Boolean,
        val cornersFound: Boolean,
        val sharpness: Double,
        val brightness: Double,
        val message: String,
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

    fun scan(imagePath: String, numQuestions: Int, choiceLabels: List<String>): ScanOutcome {
        var original = Imgcodecs.imread(imagePath)
        if (original.empty()) {
            throw ImageDecodeException("Could not decode image at $imagePath")
        }

        // FIX: Extract EXIF rotation natively. Without this, OpenCV reads portrait 
        // photos sideways, which completely breaks the orderPoints math and squishes the sheet.
        val exif = ExifInterface(imagePath)
        val orientation = exif.getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        val rotated = Mat()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> Core.rotate(original, rotated, Core.ROTATE_90_CLOCKWISE)
            ExifInterface.ORIENTATION_ROTATE_180 -> Core.rotate(original, rotated, Core.ROTATE_180)
            ExifInterface.ORIENTATION_ROTATE_270 -> Core.rotate(original, rotated, Core.ROTATE_90_COUNTERCLOCKWISE)
            else -> original.copyTo(rotated)
        }
        original.release()
        original = rotated

        val image = normalizeScale(original, NORMALIZE_TARGET_WIDTH)
        if (image !== original) original.release()

        val warped = detectAndWarpPaper(image)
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

            val layoutColumns = expectedLayoutColumns(numQuestions)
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
                warning = "Detected ${cleanRows.size} answer rows but the key has " +
                    "$numQuestions questions. Retake the photo (flatter angle, better lighting)."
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

    // FIX: Bypasses JPEG decoding completely. Takes the raw grayscale Y-plane from Flutter.
    fun checkFraming(yPlaneBytes: ByteArray, width: Int, height: Int, bytesPerRow: Int): FramingCheck {
        if (yPlaneBytes.isEmpty() || width == 0 || height == 0) {
            return FramingCheck(
                ready = false, cornersFound = false, sharpness = 0.0, brightness = 0.0,
                message = "Camera frame empty.", corners = null,
                frameWidth = 0, frameHeight = 0,
            )
        }

        // Construct a grayscale Mat directly from the Y-plane array
        val grayRaw = Mat(height, bytesPerRow, CvType.CV_8UC1)
        grayRaw.put(0, 0, yPlaneBytes)
        val originalGray = if (bytesPerRow > width) {
            Mat(grayRaw, Rect(0, 0, width, height)).clone()
        } else {
            grayRaw.clone()
        }
        grayRaw.release()

        val gray = normalizeScale(originalGray, NORMALIZE_TARGET_WIDTH)
        if (gray !== originalGray) originalGray.release()

        val frameWidth = gray.cols()
        val frameHeight = gray.rows()

        val brightness = Core.mean(gray).`val`[0]

        val lap = Mat()
        Imgproc.Laplacian(gray, lap, CvType.CV_64F)
        val mean = MatOfDouble()
        val stddev = MatOfDouble()
        Core.meanStdDev(lap, mean, stddev)
        val stdDevVal = stddev.toArray().getOrElse(0) { 0.0 }
        val sharpness = stdDevVal * stdDevVal
        lap.release(); mean.release(); stddev.release()

        val quad = if (brightness in MIN_FRAMING_BRIGHTNESS..MAX_FRAMING_BRIGHTNESS) {
            // Because we pass a 1-channel Mat directly now, detectPaperContour natively supports it.
            detectPaperContour(gray)
        } else {
            null
        }
        val corners = quad?.flatMap { listOf(it.x, it.y) }
        val cornersFound = corners != null

        gray.release()

        val reasons = mutableListOf<String>()
        if (brightness < MIN_FRAMING_BRIGHTNESS) reasons.add("Too dark")
        if (brightness > MAX_FRAMING_BRIGHTNESS) reasons.add("Too bright / glare")
        if (reasons.isEmpty() && !cornersFound) reasons.add("Fit the whole sheet in frame")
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

    private fun normalizeScale(src: Mat, targetWidth: Double): Mat {
        if (src.cols() <= targetWidth) return src
        val scale = targetWidth / src.cols()
        val resized = Mat()
        Imgproc.resize(src, resized, Size(), scale, scale, Imgproc.INTER_AREA)
        return resized
    }

    private fun detectAndWarpPaper(image: Mat): Mat {
        val quad = detectPaperContour(image)
        if (quad != null) {
            var warped = fourPointTransform(image, quad)

            val w = warped.cols()
            val h = warped.rows()
            val marginX = (w * HORIZONTAL_CLEARANCE_FRACTION).roundToInt()
            val marginY = (h * VERTICAL_CLEARANCE_FRACTION).roundToInt()
            if (marginX > 0 && marginY > 0 && 2 * marginX < w && 2 * marginY < h) {
                val roi = Rect(marginX, marginY, w - 2 * marginX, h - 2 * marginY)
                val cropped = Mat(warped, roi).clone()
                warped.release()
                warped = cropped
            }
            return warped
        }

        // No confident page-edge quad at all -- e.g. the background is
        // nearly the same brightness as the page, or the page doesn't have
        // clean edges in frame. Scan the un-warped image as a last resort
        // rather than fail outright; findBubbleContours()'s row/column
        // checks downstream will still catch a badly-skewed result and
        // flag it for review instead of silently returning wrong answers.
        return image
    }

    /**
     * Locates the sheet's own physical page edge in [image] and returns its
     * four corners, ordered arbitrarily (fourPointTransform re-orders them).
     * Returns null if no quadrilateral can be found with reasonable
     * confidence. Tries brightness segmentation first (the page is almost
     * always the brightest, largest object in a classroom photo), then
     * falls back to edge-based segmentation, which doesn't depend on the
     * page/background brightness separating cleanly (e.g. a white desk, or
     * heavy shadow across part of the page).
     */
    private fun detectPaperContour(image: Mat): List<Point>? {
        findPageQuadByBrightness(image)?.let { return it }
        return findPageQuadByEdges(image)
    }

    private fun findPageQuadByBrightness(image: Mat): List<Point>? {
        val grayRaw = Mat()
        if (image.channels() == 1) image.copyTo(grayRaw) else Imgproc.cvtColor(image, grayRaw, Imgproc.COLOR_BGR2GRAY)
        val gray = enhanceContrast(grayRaw)
        grayRaw.release()

        val blurred = Mat()
        Imgproc.GaussianBlur(gray, blurred, Size(5.0, 5.0), 0.0)

        val thresh = Mat()
        Imgproc.threshold(blurred, thresh, 0.0, 255.0, Imgproc.THRESH_BINARY + Imgproc.THRESH_OTSU)
        val closeKernel = Imgproc.getStructuringElement(Imgproc.MORPH_RECT, Size(9.0, 9.0))
        Imgproc.morphologyEx(thresh, thresh, Imgproc.MORPH_CLOSE, closeKernel)
        closeKernel.release()

        val contours = mutableListOf<MatOfPoint>()
        val hierarchy = Mat()
        Imgproc.findContours(thresh, contours, hierarchy, Imgproc.RETR_EXTERNAL, Imgproc.CHAIN_APPROX_SIMPLE)
        gray.release(); blurred.release(); thresh.release(); hierarchy.release()

        return bestPageQuad(contours, image)
    }

    private fun findPageQuadByEdges(image: Mat): List<Point>? {
        val grayRaw = Mat()
        if (image.channels() == 1) image.copyTo(grayRaw) else Imgproc.cvtColor(image, grayRaw, Imgproc.COLOR_BGR2GRAY)
        val gray = enhanceContrast(grayRaw)
        grayRaw.release()

        val blurred = Mat()
        Imgproc.GaussianBlur(gray, blurred, Size(5.0, 5.0), 0.0)
        val edged = Mat()
        Imgproc.Canny(blurred, edged, 50.0, 150.0)
        val dilated = Mat()
        val kernel = Imgproc.getStructuringElement(Imgproc.MORPH_RECT, Size(5.0, 5.0))
        Imgproc.dilate(edged, dilated, kernel)

        val contours = mutableListOf<MatOfPoint>()
        val hierarchy = Mat()
        Imgproc.findContours(dilated, contours, hierarchy, Imgproc.RETR_EXTERNAL, Imgproc.CHAIN_APPROX_SIMPLE)
        gray.release(); blurred.release(); edged.release(); dilated.release()
        kernel.release(); hierarchy.release()

        return bestPageQuad(contours, image)
    }

    private fun bestPageQuad(contours: List<MatOfPoint>, image: Mat): List<Point>? {
        val frameArea = image.rows().toDouble() * image.cols().toDouble()
        val ranked = contours
            .map { it to Imgproc.contourArea(it) }
            .filter { (_, area) -> area >= frameArea * MIN_PAPER_AREA_RATIO }
            .sortedByDescending { it.second }

        for ((c, _) in ranked) {
            val quad = quadFromContour(c) ?: continue
            if (isPlausiblePageQuad(quad, image)) return quad
        }
        return null
    }

    /** Reduces a contour to 4 corner points, or null if it doesn't look like one quadrilateral. */
    private fun quadFromContour(c: MatOfPoint): List<Point>? {
        val c2f = MatOfPoint2f(*c.toArray())
        val peri = Imgproc.arcLength(c2f, true)
        if (peri <= 0) return null

        val approx = MatOfPoint2f()
        Imgproc.approxPolyDP(c2f, approx, 0.02 * peri, true)
        var points = approx.toArray().toList()

        // Rounded page corners, a slightly bent sheet, or JPEG noise can
        // make approxPolyDP return more or fewer than 4 points even though
        // the underlying shape is clearly rectangular. The rotated bounding
        // box recovers a clean quad in that case instead of discarding an
        // otherwise-good page detection.
        if (points.size != 4) {
            val rot = Imgproc.minAreaRect(c2f)
            val boxPoints = MatOfPoint2f()
            Imgproc.boxPoints(rot, boxPoints)
            points = boxPoints.toArray().toList()
        }
        return if (points.size == 4) points else null
    }

    /** Rejects quads that are too skewed or run off-frame to plausibly be the photographed page. */
    private fun isPlausiblePageQuad(pts: List<Point>, image: Mat): Boolean {
        val (tl, tr, br, bl) = orderPoints(pts)
        val topW = dist(tl, tr); val botW = dist(bl, br)
        val leftH = dist(tl, bl); val rightH = dist(tr, br)
        if (min(topW, botW) <= 0 || min(leftH, rightH) <= 0) return false

        val widthRatio = max(topW, botW) / min(topW, botW)
        val heightRatio = max(leftH, rightH) / min(leftH, rightH)
        if (widthRatio > MAX_SIDE_RATIO || heightRatio > MAX_SIDE_RATIO) return false

        val w = image.cols().toDouble(); val h = image.rows().toDouble()
        for (p in listOf(tl, tr, br, bl)) {
            if (p.x < 0 || p.y < 0 || p.x > w || p.y > h) return false
        }
        return true
    }

    private fun fourPointTransform(image: Mat, pts: List<Point>): Mat {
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

    private fun findBubbleContours(gray: Mat): Pair<List<Box>, Mat> {
        val thresh = Mat()
        val blockSize = (gray.cols() / 12).let { if (it % 2 == 0) it + 1 else it }
            .coerceAtLeast(15)
        Imgproc.adaptiveThreshold(
            gray, thresh, 255.0,
            Imgproc.ADAPTIVE_THRESH_GAUSSIAN_C, Imgproc.THRESH_BINARY_INV,
            blockSize, 10.0,
        )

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
            if (aspect < 0.65 || aspect > 1.4) continue

            boxes.add(Box(rect.x, rect.y, rect.width, rect.height))
        }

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

    private fun filterByColumnAlignment(boxes: List<Box>, nColumns: Int): List<Box> {
        if (boxes.size <= nColumns) return boxes

        val avgW = median(boxes.map { it.w.toDouble() })
        val centers = boxes.map { it.cx }.sorted()

        val clusters = mutableListOf(mutableListOf(centers.first()))
        for (c in centers.drop(1)) {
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

    private fun expectedLayoutColumns(numQuestions: Int): Int = when {
        numQuestions <= 18 -> 1
        numQuestions <= 36 -> 2
        numQuestions <= 54 -> 3
        else -> 4
    }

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

        return DetectedAnswer(questionNumber, choiceLabels[bestIdx], "low", ratios)
    }

    private fun cropBubble(gray: Mat, box: Box): Mat {
        val roi = Rect(box.x, box.y, box.w, box.h)
        return Mat(gray, roi).clone()
    }
}