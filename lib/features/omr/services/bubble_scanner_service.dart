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
import 'package:flutter/services.dart';

import '../models/omr_models.dart';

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

  const ScanOutcome({
    required this.answers,
    required this.needsReview,
    this.warning,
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
}
