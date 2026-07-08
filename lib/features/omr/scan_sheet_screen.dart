// lib/features/omr/scan_sheet_screen.dart

import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/database/database_service.dart';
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
  const ScanSheetScreen({super.key, required this.sheet});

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
  _RosterEntry? _selectedStudent;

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
    _initCamera();
  }

  Future<void> _loadRoster() async {
    if (widget.sheet.sectionId == null) return;
    final db = await DatabaseService.instance.database;
    final rows = await db.rawQuery(
      '''
      SELECT s.id as id, s.full_name as full_name
      FROM students s
      JOIN enrollments e ON e.student_id = s.id
      WHERE e.section_id = ?
      ORDER BY s.full_name ASC
    ''',
      [widget.sheet.sectionId],
    );
    setState(() {
      _roster = rows
          .map(
            (r) => _RosterEntry(r['id'].toString(), r['full_name'] as String),
          )
          .toList();
    });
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
    if (widget.sheet.sectionId != null && _selectedStudent == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a student before scanning.')),
      );
      return;
    }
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
    if (widget.sheet.sectionId != null && _selectedStudent == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a student before scanning.')),
      );
      return;
    }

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
    if (outcome == null || details == null) return;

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
      await _repo.saveScanResult(
        sheetId: widget.sheet.id,
        studentId: _selectedStudent?.id,
        score: _lastScore!,
        total: _lastTotal!,
        needsReview: outcome.needsReview,
        details: details,
      );
      if (mounted) {
        setState(() => _saved = true);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Scan saved.')));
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
        title: Text(
          widget.sheet.title,
          style: const TextStyle(color: Colors.white),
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
        if (widget.sheet.sectionId != null) _buildStudentPicker(),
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

  Widget _buildStudentPicker() {
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: DropdownButtonFormField<_RosterEntry>(
        value: _selectedStudent,
        dropdownColor: Colors.grey.shade900,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          filled: true,
          fillColor: Colors.grey.shade900,
          hintText: 'Select student',
          hintStyle: const TextStyle(color: Colors.white54),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide.none,
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 4,
          ),
        ),
        items: _roster
            .map((r) => DropdownMenuItem(value: r, child: Text(r.name)))
            .toList(),
        onChanged: (v) => setState(() => _selectedStudent = v),
      ),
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
            onPressed: _busy ? null : _confirmSave,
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
