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
    });
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    super.dispose();
  }

  Future<void> _captureAndScan() async {
    if (_cameraController == null || _busy) return;
    if (widget.sheet.sectionId != null && _selectedStudent == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Select a student before scanning.')),
      );
      return;
    }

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
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        CameraPreview(_cameraController!),
                        // Framing guide: real answer sheets should fill the
                        // frame with all four corner markers visible.
                        Center(
                          child: FractionallySizedBox(
                            widthFactor: 0.85,
                            heightFactor: 0.85,
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border.all(
                                  color: Colors.white54,
                                  width: 2,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                          ),
                        ),
                        const Positioned(
                          top: 12,
                          left: 0,
                          right: 0,
                          child: Text(
                            'Fit the sheet inside the frame — all 4 corner markers visible',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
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
