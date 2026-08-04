// lib/features/omr/scan_sheet_screen.dart

import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/database/database_service.dart';
import '../../features/class_management/models/section_model.dart';
import '../grading/repository/gradebook_repository.dart';
import '../assignments/repository/assignment_repository.dart';
import 'models/omr_models.dart';
import 'repository/omr_repository.dart';
import 'services/bubble_scanner_service.dart';

class _Brand {
  static const primary = Color(0xFF5352ED); // Vibrant Indigo/Purple
  static const primaryLight = Color(0xFFEEEDFE); // Soft purple surface
  static const background = Color(0xFFF8F9FC); // Modern off-white background
  static const surface = Colors.white;
  static const textPrimary = Color(0xFF1F2937);
  static const textSecondary = Color(0xFF6B7280);

  // Semantic Colors for Scanning Status
  static const success = Color(0xFF10B981); // Emerald
  static const successSurf = Color(0xFFECFDF5);
  static const error = Color(0xFFEF4444); // Red
  static const errorSurf = Color(0xFFFEF2F2);
  static const warning = Color(0xFFF59E0B); // Amber
  static const warningSurf = Color(0xFFFFFBEB);

  static final subtleShadow = BoxShadow(
    color: Colors.black.withOpacity(0.04),
    blurRadius: 12,
    offset: const Offset(0, 4),
  );
}

class _RosterEntry {
  final String id;
  final String name;
  const _RosterEntry(this.id, this.name);
}

class _QuadPainter extends CustomPainter {
  final List<Offset>? points;
  final Color color;
  final double strokeWidth;
  final bool isReady;

  const _QuadPainter({
    required this.points,
    required this.color,
    this.strokeWidth = 3,
    this.isReady = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pts = points;
    if (pts == null || pts.length != 4) return;

    final path = Path()..addPolygon(pts, true);

    if (isReady) {
      final fillPaint = Paint()
        ..color = color.withOpacity(0.15)
        ..style = PaintingStyle.fill;
      canvas.drawPath(path, fillPaint);
    }

    final linePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    final dotPaint = Paint()..color = color;
    for (final p in pts) {
      canvas.drawCircle(p, strokeWidth * 1.5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _QuadPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth ||
      oldDelegate.isReady != isReady;
}

class ScanSheetScreen extends StatefulWidget {
  final AnswerKeySheet sheet;
  final Section section;
  const ScanSheetScreen({
    super.key,
    required this.sheet,
    required this.section,
  });

  @override
  State<ScanSheetScreen> createState() => _ScanSheetScreenState();
}

class _ScanSheetScreenState extends State<ScanSheetScreen> {
  final _repo = OmrRepository();
  final _scanner = BubbleScannerService();
  final _picker = ImagePicker();

  CameraController? _cameraController;
  Future<void>? _initFuture;

  bool _streaming = false;
  bool _checkingFrame = false;
  bool _capturing = false;
  bool _autoCapturing = false;
  DateTime? _lastFrameCheckAt;
  FramingCheck? _lastFraming;
  int _readyStreak = 0;
  static const _frameCheckInterval = Duration(milliseconds: 500);
  static const _readyStreakNeeded = 3;

  List<_RosterEntry> _roster = [];
  bool _rosterLoading = true;
  String? _rosterError;
  _RosterEntry? _selectedStudent;

  late String? _gradeItemId = widget.sheet.gradeItemId;
  String? _assessmentLabel;

  bool _busy = false;
  ScanOutcome? _lastOutcome;
  int? _lastScore;
  int? _lastTotal;

  List<ScanResultDetail>? _pendingDetails;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _loadRoster();
    _loadAssessmentLabel();
    _initCamera();
  }

  Future<void> _loadAssessmentLabel() async {
    final categoryId = widget.sheet.categoryId;
    final periodId = widget.sheet.periodId;
    if (categoryId == null || periodId == null) return;

    final structure = await GradebookRepository().getGradeStructure(
      widget.section.id,
    );
    final periods = await AssignmentRepository().getAvailablePeriods(
      widget.section.id,
    );

    String? categoryName;
    String? subcategoryName;
    for (final entry in structure) {
      if (entry.category.id == categoryId) {
        categoryName = entry.category.name;
        if (widget.sheet.subcategoryId != null) {
          for (final sub in entry.subcategories) {
            if (sub.id == widget.sheet.subcategoryId) {
              subcategoryName = sub.name as String;
              break;
            }
          }
        }
        break;
      }
    }

    String? periodName;
    for (final p in periods) {
      if (p['id'] == periodId) {
        periodName = p['name'] as String;
        break;
      }
    }

    if (!mounted || categoryName == null || periodName == null) return;
    setState(() {
      _assessmentLabel = [
        categoryName,
        if (subcategoryName != null) subcategoryName,
        periodName,
      ].join(' · ');
    });
  }

  Future<void> _loadRoster() async {
    try {
      final db = await DatabaseService.instance.database;
      final rows = await db.rawQuery(
        '''
        SELECT s.id as id, s.full_name as full_name
        FROM students s
        JOIN enrollments e ON e.student_id = s.id
        WHERE e.section_id = ?
        ORDER BY s.full_name ASC
      ''',
        [widget.section.id],
      );
      if (!mounted) return;
      setState(() {
        _roster = rows
            .map(
              (r) => _RosterEntry(r['id'].toString(), r['full_name'] as String),
            )
            .toList();
        _rosterLoading = false;
      });
    } catch (e) {
      debugPrint('OMR roster load failed for section ${widget.section.id}: $e');
      if (!mounted) return;
      setState(() {
        _rosterLoading = false;
        _rosterError = e.toString();
      });
    }
  }

  Future<void> _initCamera() async {
    final cameras = await availableCameras();
    if (cameras.isEmpty) return;
    final back = cameras.firstWhere(
      (c) => c.lensDirection == CameraLensDirection.back,
      orElse: () => cameras.first,
    );
    _cameraController = CameraController(
      back,
      ResolutionPreset.max,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );
    _initFuture = _cameraController!.initialize().then((_) async {
      await _cameraController!.setFocusMode(FocusMode.auto);
      await _cameraController!.setExposureMode(ExposureMode.auto);
      _startFramingStream();
    });
    if (mounted) setState(() {});
  }

  void _startFramingStream() {
    if (_cameraController == null || _streaming) return;
    _streaming = true;
    _cameraController!.startImageStream(_onCameraFrame);
  }

  Future<void> _stopFramingStream() async {
    if (_cameraController == null || !_streaming) return;
    _streaming = false;
    try {
      await _cameraController!.stopImageStream();
    } catch (_) {}
  }

  void _onCameraFrame(CameraImage image) {
    if (_busy || _autoCapturing || _capturing || _checkingFrame) return;
    final now = DateTime.now();
    if (_lastFrameCheckAt != null &&
        now.difference(_lastFrameCheckAt!) < _frameCheckInterval) {
      return;
    }
    _lastFrameCheckAt = now;
    _checkingFrame = true;

    final plane = image.planes.first;
    _scanner
        .checkFraming(plane.bytes, image.width, image.height, plane.bytesPerRow)
        .then((check) {
          _checkingFrame = false;
          if (!mounted || check == null) return;
          setState(() {
            _lastFraming = check;
            _readyStreak = check.ready ? _readyStreak + 1 : 0;
          });
          if (_readyStreak >= _readyStreakNeeded &&
              !_autoCapturing &&
              !_capturing &&
              !_busy) {
            _triggerAutoCapture();
          }
        })
        .catchError((_) {
          _checkingFrame = false;
        });
  }

  Future<void> _triggerAutoCapture() async {
    _autoCapturing = true;
    await _stopFramingStream();
    await _captureAndScan();
    _autoCapturing = false;
    _readyStreak = 0;
    if (mounted) setState(() => _lastFraming = null);
  }

  List<Offset>? _mappedQuad(FramingCheck? framing, Size displaySize) {
    final corners = framing?.corners;
    if (framing == null ||
        corners == null ||
        corners.length != 8 ||
        framing.frameWidth == 0 ||
        framing.frameHeight == 0 ||
        displaySize.width == 0 ||
        displaySize.height == 0) {
      return null;
    }
    final fw = framing.frameWidth.toDouble();
    final fh = framing.frameHeight.toDouble();
    final sensorOrientation =
        _cameraController?.description.sensorOrientation ?? 0;

    final points = <Offset>[];
    for (var i = 0; i < 8; i += 2) {
      final nx = corners[i] / fw;
      final ny = corners[i + 1] / fh;
      double rx, ry;
      switch (sensorOrientation) {
        case 90:
          rx = ny;
          ry = 1 - nx;
        case 180:
          rx = 1 - nx;
          ry = 1 - ny;
        case 270:
          rx = 1 - ny;
          ry = nx;
        default:
          rx = nx;
          ry = ny;
      }
      points.add(Offset(rx * displaySize.width, ry * displaySize.height));
    }
    return points;
  }

  @override
  void dispose() {
    _streaming = false;
    _cameraController?.stopImageStream().catchError((_) {});
    _cameraController?.dispose();
    super.dispose();
  }

  Future<void> _captureAndScan() async {
    if (_cameraController == null || _busy || _capturing) return;
    _capturing = true;

    XFile? shot;
    try {
      await _cameraController!.setFocusPoint(const Offset(0.5, 0.5));
      await _cameraController!.setExposurePoint(const Offset(0.5, 0.5));
      await Future.delayed(const Duration(milliseconds: 400));

      shot = await _cameraController!.takePicture();

      if (kDebugMode) {
        final debugDir = await getApplicationDocumentsDirectory();
        final debugPath =
            '${debugDir.path}/omr_debug_capture_${DateTime.now().millisecondsSinceEpoch}.jpg';
        await File(shot.path).copy(debugPath);
        debugPrint('OMR debug capture saved to: $debugPath');
      }

      await _runScan(File(shot.path));
    } catch (e) {
      if (shot != null) {
        final leftover = File(shot.path);
        if (await leftover.exists()) await leftover.delete();
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Scan failed: $e')));
      }
    } finally {
      _capturing = false;
    }
  }

  Future<void> _pickAndScan() async {
    if (_busy) return;

    final picked = await _picker.pickImage(
      source: ImageSource.gallery,
      requestFullMetadata: false,
    );
    if (picked == null) return;

    await _runScan(File(picked.path));
  }

  Future<void> _runScan(File imageFile) async {
    setState(() {
      _busy = true;
      _lastOutcome = null;
      _pendingDetails = null;
      _saved = false;
    });

    try {
      final outcome = await _scanner.scanAndDelete(
        imageFile,
        numQuestions: widget.sheet.numQuestions,
        choiceLabels: widget.sheet.choiceLabels,
      );

      final items = await _repo.getItems(widget.sheet.id);
      final keyByQuestion = {
        for (final i in items) i.questionNumber: i.correctAnswer,
      };

      var score = 0;
      final details = <ScanResultDetail>[];
      for (final a in outcome.answers) {
        final correctAnswer = keyByQuestion[a.questionNumber];
        final isCorrect = a.answer != null && a.answer == correctAnswer;
        if (isCorrect) score++;
        details.add(
          ScanResultDetail(
            questionNumber: a.questionNumber,
            detectedAnswer: a.answer,
            isCorrect: isCorrect,
            confidence: a.confidence,
          ),
        );
      }

      setState(() {
        _lastOutcome = outcome;
        _lastScore = score;
        _lastTotal = widget.sheet.numQuestions;
        _pendingDetails = details;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Scan failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmSave() async {
    final outcome = _lastOutcome;
    final details = _pendingDetails;
    final student = _selectedStudent;
    if (outcome == null || details == null) return;

    if (student == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select who this score belongs to.')),
      );
      return;
    }

    if (widget.sheet.categoryId == null || widget.sheet.periodId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'This sheet has no grading type set. Edit the sheet to choose '
            'one before saving scans.',
          ),
        ),
      );
      return;
    }

    if (outcome.needsReview) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Scan flagged for review'),
          content: Text(
            (outcome.warning ??
                    'This scan looks unreliable and may contain incorrect '
                        'answers.') +
                '\n\nSave anyway, or retake the photo?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Retake instead'),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: _Brand.error),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Save anyway'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() => _busy = true);
    try {
      final gradeItemId = await _repo.syncScoreToGradebook(
        sectionId: widget.section.id,
        categoryId: widget.sheet.categoryId!,
        subcategoryId: widget.sheet.subcategoryId,
        periodId: widget.sheet.periodId!,
        existingItemId: _gradeItemId,
        itemTitle: widget.sheet.title,
        maxPoints: widget.sheet.numQuestions,
        studentId: student.id,
        score: _lastScore!,
      );

      await _repo.saveScanResult(
        sheetId: widget.sheet.id,
        studentId: student.id,
        score: _lastScore!,
        total: _lastTotal!,
        needsReview: outcome.needsReview,
        gradeItemId: gradeItemId,
        details: details,
      );

      if (_gradeItemId == null) {
        await _repo.setSheetGradeItemId(widget.sheet.id, gradeItemId);
        _gradeItemId = gradeItemId;
      }

      if (mounted) {
        setState(() => _saved = true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Scan saved to gradebook.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Save failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _rejectScan() {
    setState(() {
      _lastOutcome = null;
      _lastScore = null;
      _lastTotal = null;
      _pendingDetails = null;
      _saved = false;
    });
    _startFramingStream();
  }

  void _scanNext() {
    setState(() {
      _lastOutcome = null;
      _lastScore = null;
      _lastTotal = null;
      _pendingDetails = null;
      _saved = false;
      _selectedStudent = null;
    });
    _startFramingStream();
  }

  @override
  Widget build(BuildContext context) {
    final inResultView = _lastOutcome != null;

    return Scaffold(
      backgroundColor: inResultView ? _Brand.background : Colors.black,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.sheet.title,
              style: TextStyle(
                color: inResultView ? _Brand.textPrimary : Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            Text(
              widget.section.name,
              style: TextStyle(
                color: inResultView ? _Brand.textSecondary : Colors.white60,
                fontSize: 12,
              ),
            ),
          ],
        ),
        backgroundColor: inResultView ? _Brand.background : Colors.black,
        elevation: 0,
        iconTheme: IconThemeData(
          color: inResultView ? _Brand.textPrimary : Colors.white,
        ),
        actions: [
          if (!inResultView)
            IconButton(
              tooltip: 'Upload photo (testing)',
              icon: const Icon(Icons.upload_file_rounded),
              onPressed: _busy ? null : _pickAndScan,
            ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          inResultView ? _buildResultView() : _buildCameraView(),
          if (_busy || _capturing) _buildLoadingOverlay(),
        ],
      ),
    );
  }

  Widget _buildLoadingOverlay() {
    String message = 'Processing...';

    if (_capturing) {
      message = 'Capturing high-res frame...\nKeep the sheet steady.';
    } else if (_lastOutcome != null && _busy) {
      message = 'Persisting score records...';
    } else if (_busy) {
      message =
          'Running OpenCV alignment & CNN pipeline...\nAnalyzing sheet bubbles.';
    }

    return Container(
      color: Colors.black.withOpacity(0.82),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
              color: _Brand.primaryLight,
              strokeWidth: 3.5,
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.2,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraView() {
    return Column(
      children: [
        Expanded(
          child: _cameraController == null
              ? const Center(
                  child: CircularProgressIndicator(color: _Brand.primary),
                )
              : FutureBuilder(
                  future: _initFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(
                        child: CircularProgressIndicator(color: _Brand.primary),
                      );
                    }
                    final framing = _lastFraming;
                    final ready = framing?.ready ?? false;

                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final displaySize = constraints.biggest;
                        final quad = _mappedQuad(framing, displaySize);

                        final isLocked = ready || _autoCapturing;

                        final boxColor = isLocked
                            ? Colors.greenAccent.shade400
                            : framing == null
                            ? Colors.white54
                            : Colors.redAccent.shade400;

                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            CameraPreview(_cameraController!),
                            if (quad != null)
                              CustomPaint(
                                painter: _QuadPainter(
                                  points: quad,
                                  color: boxColor,
                                  strokeWidth: isLocked ? 4.0 : 2.5,
                                  isReady: isLocked,
                                ),
                              )
                            else
                              Center(
                                child: FractionallySizedBox(
                                  widthFactor: 0.85,
                                  heightFactor: 0.85,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      border: Border.all(
                                        color: boxColor,
                                        width: 3,
                                      ),
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                  ),
                                ),
                              ),
                            Positioned(
                              top: 12,
                              left: 24,
                              right: 24,
                              child: Column(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.65),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: isLocked
                                            ? Colors.greenAccent.withOpacity(
                                                0.4,
                                              )
                                            : Colors.transparent,
                                      ),
                                    ),
                                    child: Text(
                                      _autoCapturing
                                          ? 'Scanning...'
                                          : framing == null
                                          ? 'Fit the sheet inside the frame — all 4 corner markers visible'
                                          : framing.message,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: isLocked
                                            ? Colors.greenAccent.shade400
                                            : Colors.white,
                                        fontSize: 13,
                                        fontWeight: isLocked
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (!_autoCapturing &&
                                      _readyStreak > 0 &&
                                      _readyStreak < _readyStreakNeeded) ...[
                                    const SizedBox(height: 8),
                                    SizedBox(
                                      width: 120,
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(4),
                                        child: LinearProgressIndicator(
                                          value:
                                              _readyStreak / _readyStreakNeeded,
                                          color: Colors.greenAccent.shade400,
                                          backgroundColor: Colors.black45,
                                          minHeight: 6,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                ),
        ),
        Container(
          color: Colors.black,
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Center(
            child: GestureDetector(
              onTap: _captureAndScan,
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                ),
                child: const Icon(Icons.circle, color: Colors.white, size: 54),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildResultView() {
    final outcome = _lastOutcome!;
    final pct = _lastTotal! > 0 ? (_lastScore! / _lastTotal! * 100) : 0.0;

    return Container(
      color: _Brand.background,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                if (outcome.warpedImageJpeg != null) ...[
                  Container(
                    decoration: BoxDecoration(
                      color: _Brand.surface,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [_Brand.subtleShadow],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Image.memory(
                        outcome.warpedImageJpeg!,
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // Score Header Card
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: _Brand.surface,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [_Brand.subtleShadow],
                  ),
                  child: Column(
                    children: [
                      if (_selectedStudent != null)
                        Text(
                          _selectedStudent!.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: _Brand.textSecondary,
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        '$_lastScore / $_lastTotal',
                        style: const TextStyle(
                          fontSize: 40,
                          fontWeight: FontWeight.w700,
                          color: _Brand.textPrimary,
                        ),
                      ),
                      Text(
                        '${pct.toStringAsFixed(1)}%',
                        style: const TextStyle(
                          fontSize: 15,
                          color: _Brand.textSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: _saved
                              ? _Brand.successSurf
                              : _Brand.warningSurf,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              _saved
                                  ? Icons.check_circle_rounded
                                  : Icons.visibility_outlined,
                              size: 20,
                              color: _saved ? _Brand.success : _Brand.warning,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                _saved
                                    ? "Saved to this sheet's results."
                                    : 'Review the answers below — nothing is '
                                          'saved until you confirm.',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: _saved
                                      ? _Brand.success
                                      : _Brand.warning,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (outcome.warning != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: _Brand.warningSurf,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                size: 20,
                                color: _Brand.warning,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  outcome.warning!,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: _Brand.warning,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                if (!_saved) ...[
                  const SizedBox(height: 16),
                  // Gradebook Settings Card
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: _Brand.surface,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [_Brand.subtleShadow],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Save To Gradebook',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                            color: _Brand.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Select who this score belongs to.',
                          style: TextStyle(
                            fontSize: 13,
                            color: _Brand.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (_rosterLoading)
                          const Center(
                            child: Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: SizedBox(
                                height: 24,
                                width: 24,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: _Brand.primary,
                                ),
                              ),
                            ),
                          )
                        else if (_rosterError != null)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: _Brand.errorSurf,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _Brand.error.withOpacity(0.3),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Couldn\'t load students for this class: '
                                  '$_rosterError',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: _Brand.error,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                TextButton(
                                  onPressed: () {
                                    setState(() {
                                      _rosterLoading = true;
                                      _rosterError = null;
                                    });
                                    _loadRoster();
                                  },
                                  style: TextButton.styleFrom(
                                    foregroundColor: _Brand.error,
                                    padding: EdgeInsets.zero,
                                    minimumSize: const Size(50, 30),
                                  ),
                                  child: const Text('Retry'),
                                ),
                              ],
                            ),
                          )
                        else if (_roster.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: _Brand.warningSurf,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: _Brand.warning.withOpacity(0.3),
                              ),
                            ),
                            child: const Text(
                              'No students are enrolled in this class. '
                              'Add students before saving scans.',
                              style: TextStyle(
                                fontSize: 13,
                                color: _Brand.warning,
                              ),
                            ),
                          )
                        else
                          DropdownButtonFormField<_RosterEntry>(
                            value: _selectedStudent,
                            decoration: InputDecoration(
                              labelText: 'Student',
                              labelStyle: const TextStyle(
                                color: _Brand.textSecondary,
                              ),
                              filled: true,
                              fillColor: _Brand.background,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                            ),
                            icon: const Icon(
                              Icons.expand_more_rounded,
                              color: _Brand.textSecondary,
                            ),
                            items: _roster
                                .map(
                                  (r) => DropdownMenuItem(
                                    value: r,
                                    child: Text(
                                      r.name,
                                      style: const TextStyle(
                                        color: _Brand.textPrimary,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) =>
                                setState(() => _selectedStudent = v),
                          ),
                        const SizedBox(height: 16),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: _Brand.background,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.assignment_outlined,
                                size: 20,
                                color: _assessmentLabel == null
                                    ? _Brand.textSecondary
                                    : _Brand.primary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  _assessmentLabel ??
                                      (widget.sheet.categoryId == null
                                          ? 'No grading type set on this sheet'
                                          : 'Resolving assessment type…'),
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: _assessmentLabel == null
                                        ? FontWeight.normal
                                        : FontWeight.w600,
                                    color: _assessmentLabel == null
                                        ? _Brand.textSecondary
                                        : _Brand.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 16),

                // Question Review Container
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: _Brand.surface,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [_Brand.subtleShadow],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Question Review',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                          color: _Brand.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      ...outcome.answers.map(_answerReviewRow),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _Brand.surface,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.05),
                  blurRadius: 10,
                  offset: const Offset(0, -4),
                ),
              ],
            ),
            child: SafeArea(
              top: false,
              child: _saved ? _buildSavedActions() : _buildPendingActions(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingActions() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _busy ? null : _rejectScan,
            style: OutlinedButton.styleFrom(
              foregroundColor: _Brand.error,
              side: const BorderSide(color: _Brand.error),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            icon: const Icon(Icons.close_rounded, size: 20),
            label: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Reject & Retake',
                maxLines: 1,
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _Brand.primary,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed:
                (_busy ||
                    _selectedStudent == null ||
                    widget.sheet.categoryId == null ||
                    widget.sheet.periodId == null)
                ? null
                : _confirmSave,
            icon: const Icon(Icons.check_rounded, size: 20),
            label: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Confirm & Save',
                maxLines: 1,
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSavedActions() {
    return Row(
      children: [
        Expanded(
          child: OutlinedButton(
            onPressed: () => Navigator.pop(context),
            style: OutlinedButton.styleFrom(
              foregroundColor: _Brand.textPrimary,
              side: const BorderSide(color: _Brand.textSecondary),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            child: const Text(
              'Done',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _Brand.primary,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: _scanNext,
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'Scan Next Student',
                maxLines: 1,
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _answerReviewRow(DetectedAnswer a) {
    Color bg, fg;
    String label;
    switch (a.confidence) {
      case ScanConfidence.high:
        bg = a.answer == null ? _Brand.background : _Brand.successSurf;
        fg = a.answer == null ? _Brand.textSecondary : _Brand.success;
        label = a.answer ?? 'blank';
      case ScanConfidence.blank:
        bg = _Brand.background;
        fg = _Brand.textSecondary;
        label = 'blank';
      case ScanConfidence.low:
        bg = _Brand.errorSurf;
        fg = _Brand.error;
        label = '${a.answer} (needs review)';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(
              'Q${a.questionNumber}',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: _Brand.textPrimary.withOpacity(0.7),
              ),
            ),
          ),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w600,
                fontSize: 15,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
