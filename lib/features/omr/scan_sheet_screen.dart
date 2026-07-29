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
  static const tealDark = Color(0xFF085041);
  static const tealMid = Color(0xFF0F6E56);
  static const teal = Color(0xFF1D9E75);
  static const tealSurf = Color(0xFFEAF8F3);
  static const redSurf = Color(0xFFFCEBEB);
  static const redText = Color(0xFFA32D2D);
  static const amberSurf = Color(0xFFFAEEDA);
  static const amberText = Color(0xFF854F0B);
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

  // The sheet's own fixed grading classification resolves to a real
  // grade_items row lazily, on its first confirmed scan -- every scan
  // after that (this session or a later one) reuses the same id instead
  // of creating a duplicate gradebook task. Starts from whatever the
  // sheet already has recorded (a prior scan in an earlier session).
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

  /// Resolves the sheet's fixed category/subcategory/period ids into a
  /// display string, e.g. "Written Works · Quizzes · Quarter 1". Purely
  /// informational -- classification itself was already decided when the
  /// sheet was created and isn't editable here.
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
      // Fail loud, not silent: without this, a query error leaves _roster
      // at its default empty list forever, and the only visible symptom
      // is a Student dropdown that looks mysteriously disabled (Flutter
      // greys out DropdownButtonFormField whenever items is empty) with no
      // indication why.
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
      // FIX: Force YUV420 so we get raw grayscale sensor bytes reliably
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

    // FIX: Extract the raw Y-plane (grayscale) and pass dimensions explicitly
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

    // Belt-and-suspenders: the Confirm & Save button is already disabled
    // until a student is picked, but guard here too in case this is ever
    // called from somewhere else.
    if (student == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select who this score belongs to.')),
      );
      return;
    }

    // The sheet was created without a grading classification (e.g. one
    // made before this feature existed). There's nowhere in the gradebook
    // to file the score, so send the teacher to fix that instead of
    // silently dropping it or guessing.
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

    // If the scanner itself flagged this result (e.g. a row-count
    // mismatch caused by a bad crop/warp), don't let a routine tap on
    // "Confirm & Save" silently persist it -- the amber warning banner
    // above is easy to miss while scrolling through the answer review
    // list. Force an explicit second confirmation naming the problem.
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
              style: TextButton.styleFrom(foregroundColor: _Brand.redText),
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
      // Write the score into the real gradebook first -- creating the
      // task (grade_items row) on this sheet's very first confirmed scan,
      // reusing it (via _gradeItemId) on every scan after that -- so it's
      // visible in Class Gradebook / Grade Category immediately, not just
      // in this sheet's own OMR history.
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

      // First time this sheet has ever been scored: persist the newly
      // created task back onto the sheet so every later scan -- this
      // session or a future one -- reuses it instead of creating a
      // duplicate gradebook entry.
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
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.sheet.title,
              style: const TextStyle(color: Colors.white, fontSize: 16),
            ),
            Text(
              widget.section.name,
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
          ],
        ),
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          if (_lastOutcome == null)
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
          _lastOutcome != null ? _buildResultView() : _buildCameraView(),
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
              color: _Brand.teal,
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
                  child: CircularProgressIndicator(color: _Brand.teal),
                )
              : FutureBuilder(
                  future: _initFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(
                        child: CircularProgressIndicator(color: _Brand.teal),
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
                                      borderRadius: BorderRadius.circular(12),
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
                                      vertical: 8,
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
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      width: 120,
                                      child: LinearProgressIndicator(
                                        value:
                                            _readyStreak / _readyStreakNeeded,
                                        color: Colors.greenAccent.shade400,
                                        backgroundColor: Colors.black45,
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
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: GestureDetector(
              onTap: _captureAndScan,
              child: Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 4),
                ),
                child: const Icon(Icons.circle, color: Colors.white, size: 50),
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
      color: Colors.white,
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                if (outcome.warpedImageJpeg != null) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.memory(
                      outcome.warpedImageJpeg!,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                if (_selectedStudent != null)
                  Text(
                    _selectedStudent!.name,
                    style: const TextStyle(fontSize: 14, color: Colors.black54),
                  ),
                const SizedBox(height: 4),
                Text(
                  '$_lastScore / $_lastTotal',
                  style: const TextStyle(
                    fontSize: 36,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '${pct.toStringAsFixed(1)}%',
                  style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _saved ? _Brand.tealSurf : _Brand.amberSurf,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _saved
                            ? Icons.check_circle_rounded
                            : Icons.visibility_outlined,
                        size: 18,
                        color: _saved ? _Brand.tealDark : _Brand.amberText,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _saved
                              ? "Saved to this sheet's results."
                              : 'Review the answers below — nothing is '
                                    'saved until you confirm.',
                          style: TextStyle(
                            fontSize: 12,
                            color: _saved ? _Brand.tealDark : _Brand.amberText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (outcome.warning != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _Brand.amberSurf,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.warning_amber_rounded,
                          size: 18,
                          color: _Brand.amberText,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            outcome.warning!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: _Brand.amberText,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (!_saved) ...[
                  const SizedBox(height: 20),
                  const Text(
                    'Save To Gradebook',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Select who this score belongs to.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 10),
                  if (_rosterLoading)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else if (_rosterError != null)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: _Brand.redSurf,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: _Brand.redText),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Couldn\'t load students for this class: '
                            '$_rosterError',
                            style: const TextStyle(
                              fontSize: 12,
                              color: _Brand.redText,
                            ),
                          ),
                          const SizedBox(height: 6),
                          TextButton(
                            onPressed: () {
                              setState(() {
                                _rosterLoading = true;
                                _rosterError = null;
                              });
                              _loadRoster();
                            },
                            child: const Text('Retry'),
                          ),
                        ],
                      ),
                    )
                  else if (_roster.isEmpty)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.orange.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.orange.shade200),
                      ),
                      child: Text(
                        'No students are enrolled in ${widget.section.name}. '
                        'Add students to this class before saving scans.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Colors.orange.shade800,
                        ),
                      ),
                    )
                  else
                    DropdownButtonFormField<_RosterEntry>(
                      value: _selectedStudent,
                      decoration: InputDecoration(
                        labelText: 'Student',
                        filled: true,
                        fillColor: Colors.grey.shade50,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: _roster
                          .map(
                            (r) =>
                                DropdownMenuItem(value: r, child: Text(r.name)),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _selectedStudent = v),
                    ),
                  const SizedBox(height: 10),
                  // Assessment type was fixed when this sheet was created --
                  // shown here for confirmation only, not editable per scan.
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.assignment_outlined,
                          size: 18,
                          color: _assessmentLabel == null
                              ? Colors.grey.shade600
                              : _Brand.tealDark,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _assessmentLabel ??
                                (widget.sheet.categoryId == null
                                    ? 'No grading type set on this sheet'
                                    : 'Resolving assessment type…'),
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: _assessmentLabel == null
                                  ? FontWeight.normal
                                  : FontWeight.w600,
                              color: _assessmentLabel == null
                                  ? Colors.grey.shade600
                                  : Colors.black87,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                const Text(
                  'Question Review',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
                const SizedBox(height: 8),
                ...outcome.answers.map(_answerReviewRow),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: _saved ? _buildSavedActions() : _buildPendingActions(),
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
              foregroundColor: _Brand.redText,
              side: const BorderSide(color: _Brand.redText),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            icon: const Icon(Icons.close_rounded, size: 18),
            label: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Reject & Retake', maxLines: 1),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _Brand.tealMid,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed:
                (_busy ||
                    _selectedStudent == null ||
                    widget.sheet.categoryId == null ||
                    widget.sheet.periodId == null)
                ? null
                : _confirmSave,
            icon: const Icon(Icons.check_rounded, size: 18),
            label: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Confirm & Save', maxLines: 1),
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
            child: const Text('Done'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _Brand.tealMid,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            onPressed: _scanNext,
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Scan Next Student', maxLines: 1),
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
        bg = a.answer == null ? Colors.grey.shade100 : _Brand.tealSurf;
        fg = a.answer == null ? Colors.grey.shade600 : _Brand.tealDark;
        label = a.answer ?? 'blank';
      case ScanConfidence.blank:
        bg = Colors.grey.shade100;
        fg = Colors.grey.shade600;
        label = 'blank';
      case ScanConfidence.low:
        bg = _Brand.redSurf;
        fg = _Brand.redText;
        label = '${a.answer} (needs review)';
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          SizedBox(width: 28, child: Text('Q${a.questionNumber}')),
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: fg, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
