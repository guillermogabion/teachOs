// lib/features/omr/services/bubble_scanner_service.dart

import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart';

import '../models/omr_models.dart';

class FramingCheck {
  final bool ready;
  final bool cornersFound;
  final double sharpness;
  final double brightness;
  final String message;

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

  // FIX: Passing explicit frame width, height, and row bytes to Kotlin
  Future<FramingCheck?> checkFraming(
    Uint8List yPlaneBytes,
    int width,
    int height,
    int bytesPerRow,
  ) async {
    try {
      final result = await _channel
          .invokeMethod<Map<dynamic, dynamic>>('checkFraming', {
            'imageBytes': yPlaneBytes,
            'width': width,
            'height': height,
            'bytesPerRow': bytesPerRow,
          });
      if (result == null) return null;
      return FramingCheck.fromMap(result);
    } on PlatformException {
      return null;
    }
  }
}
