// lib/features/omr/services/bubble_scanner_service.dart
//
// Calls into native Kotlin (BubbleSheetScanner.kt, via
// OmrMethodChannelHandler.kt) which does the actual OpenCV work using the
// official OpenCV Android AAR (org.opencv:opencv from Maven Central).
//
// This replaces the earlier opencv_dart/FFI-based version. Same public API
// (ScanOutcome, DetectedAnswer, ScanConfidence, scanAndDelete) so nothing
// else in the app (scan_sheet_screen.dart) needs to change -- only this
// file's internals swapped from FFI calls to a MethodChannel call.
//
// No native-assets build, no CMake, no NDK requirement for this feature:
// the OpenCV .so files ship prebuilt inside the AAR that Gradle downloads
// as an ordinary dependency.

import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';

import '../models/omr_models.dart';

/// Result of a cheap, frequent live-preview check -- NOT a scan result.
/// Drives the guide-box color/message and auto-capture timing in
/// scan_sheet_screen.dart; see OmrBubbleScanner.kt's checkFraming().
class FramingCheck {
  final bool ready;
  final bool cornersFound;
  final double sharpness;
  final double brightness;
  final String message;

  /// [tl.x, tl.y, tr.x, tr.y, br.x, br.y, bl.x, bl.y] in the pixel space of
  /// the analyzed (normalized) frame -- [0, frameWidth] x [0, frameHeight].
  /// Null if fewer than four markers were found this frame.
  final List<double>? corners;
  final int frameWidth;
  final int frameHeight;

  const FramingCheck({
    required this.ready,
    required this.cornersFound,
    required this.sharpness,
    required this.brightness,
    required this.message,
    required this.corners,
    required this.frameWidth,
    required this.frameHeight,
  });

  factory FramingCheck.fromMap(Map<dynamic, dynamic> map) => FramingCheck(
    ready: map['ready'] as bool? ?? false,
    cornersFound: map['cornersFound'] as bool? ?? false,
    sharpness: (map['sharpness'] as num?)?.toDouble() ?? 0.0,
    brightness: (map['brightness'] as num?)?.toDouble() ?? 0.0,
    message: map['message'] as String? ?? '',
    corners: (map['corners'] as List?)
        ?.map((v) => (v as num).toDouble())
        .toList(),
    frameWidth: map['frameWidth'] as int? ?? 0,
    frameHeight: map['frameHeight'] as int? ?? 0,
  );
}

class DetectedAnswer {
  final int questionNumber;
  final String? answer;
  final ScanConfidence confidence;
  final List<double> fillRatios;

  const DetectedAnswer({
    required this.questionNumber,
    required this.answer,
    required this.confidence,
    required this.fillRatios,
  });

  factory DetectedAnswer.fromMap(Map<dynamic, dynamic> map) => DetectedAnswer(
    questionNumber: map['questionNumber'] as int,
    answer: map['answer'] as String?,
    confidence: ScanConfidenceX.fromDb(map['confidence'] as String),
    fillRatios: (map['fillRatios'] as List)
        .map((v) => (v as num).toDouble())
        .toList(),
  );
}

class ScanOutcome {
  final List<DetectedAnswer> answers;
  final bool needsReview;
  final String? warning;

  /// JPEG bytes of the flattened, perspective-corrected sheet -- the exact
  /// image bubbles were read from. Null only if the native side couldn't
  /// encode it; that's independent of whether bubble detection itself
  /// succeeded, so it can be present even alongside a warning.
  final Uint8List? warpedImageJpeg;

  const ScanOutcome({
    required this.answers,
    required this.needsReview,
    this.warning,
    this.warpedImageJpeg,
  });
}

class BubbleScannerService {
  static const MethodChannel _channel = MethodChannel(
    'com.xientech.teacheros/omr',
  );

  /// Scans [imageFile] against a [numQuestions]-question key using
  /// [choiceLabels] (e.g. ["A","B","C","D"]), and unconditionally deletes
  /// the source image afterward -- success, failure, or exception. The
  /// photo only ever exists transiently on disk to be processed; nothing
  /// about a student's handwriting or photo is meant to persist. This
  /// guarantee lives here in Dart regardless of what the native side does,
  /// so it holds even if the platform channel call throws.
  Future<ScanOutcome> scanAndDelete(
    File imageFile, {
    required int numQuestions,
    required List<String> choiceLabels,
  }) async {
    try {
      final result = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('scanSheet', {
            'imagePath': imageFile.path,
            'numQuestions': numQuestions,
            'choiceLabels': choiceLabels,
          });

      if (result == null) {
        return const ScanOutcome(
          answers: [],
          needsReview: true,
          warning: 'Native scanner returned no result.',
        );
      }

      final answersRaw = result['answers'] as List? ?? [];
      final answers = answersRaw
          .map((a) => DetectedAnswer.fromMap(a as Map<dynamic, dynamic>))
          .toList();

      return ScanOutcome(
        answers: answers,
        needsReview: result['needsReview'] as bool? ?? false,
        warning: result['warning'] as String?,
        warpedImageJpeg: result['warpedImageJpeg'] as Uint8List?,
      );
    } on PlatformException catch (e) {
      return ScanOutcome(
        answers: const [],
        needsReview: true,
        warning: 'Scan failed: ${e.message ?? e.code}',
      );
    } finally {
      if (await imageFile.exists()) {
        await imageFile.delete();
      }
    }
  }

  /// Cheap live-preview check -- call this frequently (e.g. every few
  /// hundred ms) with raw JPEG bytes straight from a camera image stream
  /// frame. Returns null on any failure so the caller can just treat that
  /// as "can't tell yet" and keep waiting rather than surfacing an error
  /// for what's meant to be a silent, continuous background check.
  Future<FramingCheck?> checkFraming(Uint8List jpegBytes) async {
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'checkFraming',
        {'imageBytes': jpegBytes},
      );
      if (result == null) return null;
      return FramingCheck.fromMap(result);
    } on PlatformException {
      return null;
    }
  }
}
