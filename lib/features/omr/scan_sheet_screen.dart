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

/// Draws the live "found the sheet" quadrilateral -- 4 points, already
/// mapped to display coordinates by _mappedQuad() below -- as a stroked
/// polygon with a small dot at each corner. Deliberately dumb: all the
/// actual geometry/orientation work happens before this ever sees a point.
class _QuadPainter extends CustomPainter {
  final List<Offset>? points;
  final Color color;
  final double strokeWidth;

  const _QuadPainter({
    required this.points,
    required this.color,
    this.strokeWidth = 3,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pts = points;
    if (pts == null || pts.length != 4) return;

    final linePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(Path()..addPolygon(pts, true), linePaint);

    final dotPaint = Paint()..color = color;
    for (final p in pts) {
      canvas.drawCircle(p, 5, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _QuadPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.color != color ||
      oldDelegate.strokeWidth != strokeWidth;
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

  // ── Live framing check / auto-capture ─────────────────────────────────
  // See checkFraming() in OmrBubbleScanner.kt. This never runs the real
  // scan pipeline -- it only asks "is the sheet framed, lit, and sharp
  // enough that a real scan would likely work," on a throttled stream of
  // live preview frames, and drives the guide box + auto-capture below.
  bool _streaming = false;
  bool _checkingFrame = false;
  bool _capturing = false;
  bool _autoCapturing = false;
  DateTime? _lastFrameCheckAt;
  FramingCheck? _lastFraming;
  int _readyStreak = 0;
  static const _frameCheckInterval = Duration(milliseconds: 500);
  // ~1.5s of continuously "ready" frames before auto-firing the shutter --
  // long enough to not trigger on a single lucky frame mid-motion, short
  // enough not to feel laggy once the sheet is actually well-framed.
  static const _readyStreakNeeded = 3;

  List<_RosterEntry> _roster = [];
  _RosterEntry? _selectedStudent;

  bool _busy = false;
  ScanOutcome? _lastOutcome;
  int? _lastScore;
  int? _lastTotal;

  /// Computed by _runScan() but NOT written to the database until
  /// _confirmSave() runs -- see the note there for why.
  List<ScanResultDetail>? _pendingDetails;

  /// True only after _confirmSave() has actually persisted this result.
  /// Everything shown before that point is a preview the teacher can
  /// still reject.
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
      // ResolutionPreset.high caps out well below most phones' actual
      // sensor resolution (often ~1280x720-1920x1080 depending on
      // device/platform). At that resolution, small printed bubbles can
      // fall below the scanner's MIN_BUBBLE_AREA and simply disappear from
      // detection -- which is the most likely reason camera captures
      // underperform an already-full-resolution gallery photo. .max uses
      // whatever the sensor actually supports.
      ResolutionPreset.max,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.jpeg,
    );
    _initFuture = _cameraController!.initialize().then((_) async {
      // Continuous autofocus/auto-exposure need a moment to converge after
      // initialization, and again after framing changes -- capturing the
      // instant the shutter is tapped can catch the lens mid-focus-hunt,
      // producing exactly the "bubbles aren't sharp enough to detect"
      // symptom on close-up document shots. Locking here just pins
      // whatever the camera has already converged on; see the short
      // settle delay in _captureAndScan for the per-shot version of this.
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
    } catch (_) {
      // Already stopped/disposed -- nothing to clean up.
    }
  }

  /// Called on (up to) every live preview frame -- throttled hard, since
  /// we only need a handful of checks per second, not every frame, and
  /// each check is a real (if cheap) native call.
  void _onCameraFrame(CameraImage image) {
    if (_busy || _autoCapturing || _capturing || _checkingFrame) return;
    final now = DateTime.now();
    if (_lastFrameCheckAt != null &&
        now.difference(_lastFrameCheckAt!) < _frameCheckInterval) {
      return;
    }
    _lastFrameCheckAt = now;
    _checkingFrame = true;

    // planes[0].bytes is already a complete JPEG-encoded frame -- the
    // controller below is configured with ImageFormatGroup.jpeg, so no
    // manual YUV conversion is needed here or on the native side.
    final bytes = image.planes.first.bytes;
    _scanner
        .checkFraming(bytes)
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

  /// Maps [framing]'s corner points -- given in the pixel space of the
  /// analyzed (normalized) frame -- onto [displaySize] (the actual
  /// rendered size of the camera preview area), so the on-screen quad
  /// tracks the physical sheet instead of sitting in a fixed spot.
  ///
  /// Two things this has to account for:
  /// 1. CameraPreview here sits inside a Stack(fit: StackFit.expand),
  ///    which forces it to fill the available area rather than preserving
  ///    its natural aspect ratio -- i.e. the texture is already stretched
  ///    non-uniformly to fit. Scaling each axis independently by
  ///    (displaySize / frameSize) matches that same stretch, rather than
  ///    trying to preserve aspect ratio ourselves and ending up off.
  /// 2. Raw checkFraming() frames come straight off the image stream in
  ///    the sensor's native orientation, NOT already rotated for display
  ///    the way CameraPreview's texture is -- so the same
  ///    sensorOrientation compensation CameraPreview applies internally
  ///    has to be applied here too, or the quad will appear rotated
  ///    relative to what the user actually sees. This is the standard
  ///    90/180/270 cases; verify against the actual test device (back
  ///    camera sensorOrientation is usually 90 on Android, but isn't
  ///    guaranteed across OEMs).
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
      // Force a fresh focus/exposure pass centered on the sheet right
      // before capturing, then give it a moment to converge. Tapping the
      // shutter the instant it's pressed (the default behavior) can catch
      // continuous AF mid-adjustment on a close-up document shot, which
      // reads to the scanner as "the bubbles aren't sharp enough to
      // detect" even though the same physical sheet photographs fine once
      // focus has actually settled (e.g. via the stock camera app, which
      // naturally has more time to converge before the user taps the
      // shutter themselves).
      await _cameraController!.setFocusPoint(const Offset(0.5, 0.5));
      await _cameraController!.setExposurePoint(const Offset(0.5, 0.5));
      await Future.delayed(const Duration(milliseconds: 400));

      shot = await _cameraController!.takePicture();

      if (kDebugMode) {
        // Debug builds only: keep a copy of exactly what the camera
        // captured, before scanAndDelete removes the original. Pull it via
        // `adb pull` (path printed below) to check focus/resolution/
        // lighting directly -- this separates "the photo itself is bad"
        // from "the OMR pipeline misread a good photo," which otherwise
        // look identical from the score alone. Never runs in release
        // builds, so production still deletes the only copy as intended.
        final debugDir = await getApplicationDocumentsDirectory();
        final debugPath =
            '${debugDir.path}/omr_debug_capture_${DateTime.now().millisecondsSinceEpoch}.jpg';
        await File(shot.path).copy(debugPath);
        debugPrint('OMR debug capture saved to: $debugPath');
      }

      await _runScan(File(shot.path));
    } catch (e) {
      // Even on a thrown error, _runScan's scanAndDelete call already
      // removed the photo if it got that far; takePicture() failures leave
      // nothing to clean up. Surface the error rather than silently
      // discarding it.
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

  /// TESTING AID: lets you scan an existing photo (from the gallery or
  /// files) instead of the live camera -- useful for iterating on a single
  /// printed-and-photographed test sheet without re-taking a picture every
  /// time. Goes through the exact same _runScan pipeline as the camera
  /// path, including the delete-after-scan guarantee, so it's a faithful
  /// stand-in for "what would happen if this photo came from the camera."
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
      // Full resolution -- bubble detection needs real detail, same
      // reasoning as ResolutionPreset.high on the camera path. Picking a
      // pre-compressed/downscaled copy would understate real-world camera
      // accuracy during testing.
      requestFullMetadata: false,
    );
    if (picked == null) return; // user cancelled the picker

    await _runScan(File(picked.path));
  }

  /// Shared pipeline for both capture paths: run the scanner, score
  /// against the key, and hold the result for review. [imageFile] is
  /// deleted by scanAndDelete's own guarantee regardless of outcome.
  ///
  /// Does NOT save to the database -- see _confirmSave(). The teacher
  /// reviews the detected answers first (Question Review list below) and
  /// explicitly confirms or rejects before anything is written to
  /// scan_results, so a bad photo (misread bubbles, glare, wrong student
  /// selected, etc.) never has to be found and cleaned up after the fact.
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

  /// Writes the currently-previewed scan to the database. Only reachable
  /// from the review screen's "Confirm & Save" button -- see
  /// _buildPendingActions().
  Future<void> _confirmSave() async {
    final outcome = _lastOutcome;
    final details = _pendingDetails;
    if (outcome == null || details == null) return;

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

  /// Discards the pending (unsaved) scan and returns to the camera to
  /// retake the photo for the SAME student -- unlike _scanNext(), which is
  /// only reachable after a successful save and moves on to a new
  /// student. Nothing was ever written to the database, so there's
  /// nothing to undo here beyond clearing local state.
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
      body: _lastOutcome != null ? _buildResultView() : _buildCameraView(),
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
                    final boxColor = _autoCapturing
                        ? _Brand.teal
                        : ready
                        ? _Brand.teal
                        : framing == null
                        ? Colors.white54
                        : const Color(0xFFE0A030); // amber: getting closer

                    return LayoutBuilder(
                      builder: (context, constraints) {
                        final displaySize = constraints.biggest;
                        final quad = _mappedQuad(framing, displaySize);

                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            CameraPreview(_cameraController!),
                            // Framing guide: tracks the actual detected
                            // sheet corners once found (see _mappedQuad
                            // above), so a tilted/skewed sheet still gets
                            // outlined correctly instead of needing to sit
                            // inside a fixed rectangle. Falls back to a
                            // hint box until the first corners are
                            // detected -- made deliberately high-contrast
                            // (thick stroke, near-opaque, colored by the
                            // same brightness/sharpness signal the message
                            // text uses) rather than a faint static line,
                            // since a barely-visible fallback is easy to
                            // mistake for "there's no tracking at all" when
                            // corners just haven't been found yet.
                            if (quad != null)
                              CustomPaint(
                                painter: _QuadPainter(
                                  points: quad,
                                  color: boxColor,
                                  strokeWidth: ready ? 3.5 : 2.5,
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
                                      // Solid-ish dark scrim behind the text
                                      // so it stays legible over any camera
                                      // content, not just a dark background.
                                      color: Colors.black.withOpacity(0.55),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      _autoCapturing
                                          ? 'Capturing…'
                                          : framing == null
                                          ? 'Fit the sheet inside the frame — all 4 corner markers visible'
                                          : framing.message,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: ready
                                            ? _Brand.teal
                                            : Colors.white,
                                        fontSize: 13,
                                        fontWeight: ready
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
                                        color: _Brand.teal,
                                        backgroundColor: Colors.white24,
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
            child: _busy
                ? const CircularProgressIndicator(color: Colors.white)
                : GestureDetector(
                    onTap: _captureAndScan,
                    child: Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 4),
                      ),
                      child: const Icon(
                        Icons.circle,
                        color: Colors.white,
                        size: 50,
                      ),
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
              // Optional: reduce default padding slightly for very small screens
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
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.check_rounded, size: 18),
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
              // Optional: reduce padding slightly to give the text more room on small screens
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
