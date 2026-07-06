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
