// lib/features/omr/services/answer_sheet_pdf_service.dart
//
// Generates printable, UNSHADED bubble answer sheets for a given
// AnswerKeySheet -- the "master copy" (or one personalized copy per
// student) that gets photocopied/printed and handed out before a quiz.
// This is the counterpart to BubbleScannerService, which later reads the
// *filled-in* version of this exact same layout back in.
//
// IMPORTANT: the four corner registration markers below (_markerSize /
// _markerInset) exist purely so BubbleScannerService's OpenCV corner
// detection has something reliable to lock onto in the scanned photo. If
// bubble_scanner_service.dart's expected marker size/position/inset ever
// changes, update the constants here to match, or corner detection on
// freshly printed sheets will silently drift.

import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/omr_models.dart';

class AnswerSheetPdfService {
  // Registration markers ---------------------------------------------------
  // MUST stay in lock-step with OmrBubbleScanner.kt's MARKER_MIN_AREA /
  // MARKER_MAX_AREA, which were tuned assuming a printed marker side of
  // ~71pt (~25mm) once the photo is normalized to NORMALIZE_TARGET_WIDTH
  // (900px). The previous value here (14pt / ~4.9mm) was ~25x smaller in
  // *area* than that, so detectCornerMarkers() was almost certainly
  // missing real markers on most photos and silently falling back to the
  // much less reliable generic Canny-edge path -- the most likely single
  // cause of inaccurate scans. If you change this, update
  // MARKER_MIN_AREA/MARKER_MAX_AREA in OmrBubbleScanner.kt to match.
  static const double _markerSize = 71;
  static const double _markerInset = 20;

  // Bubble grid -------------------------------------------------------------
  static const double _bubbleDiameter = 16;
  static const double _rowGap = 6;
  static const double _columnGap = 18;

  // Bubble rows only ever sit in the vertical band strictly BETWEEN the
  // top and bottom markers -- they never share a marker's Y-range. So
  // vertical padding has to clear the marker's full footprint (header/
  // footer text passes directly through that band), but horizontal
  // padding only needs to clear the inset for a clean look, not the
  // marker's full size. Applying the same large padding to all four sides
  // (as this used to) silently strangles the width available to 3-4
  // column layouts -- not just visually cramped, but arithmetically too
  // narrow to fit a row of bubbles at all once you account for it. See
  // _bubbleGrid()'s column thresholds below, which assume this split.
  static const double _verticalClearance = _markerInset + _markerSize + 8;
  static const double _horizontalClearance = _markerInset + 16;

  /// A single blank page: every header field (Name / Grade-Year / Section)
  /// is left empty for the student to fill in by hand. Good for a single
  /// photocopy master handed to a whole class.
  Future<Uint8List> buildBlankSheet({
    required AnswerKeySheet sheet,
    String? examName,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      _buildPage(
        sheet: sheet,
        examName: examName ?? sheet.title,
        studentName: null,
        gradeYear: null,
        section: null,
        dateLabel: _today(),
      ),
    );
    return doc.save();
  }

  /// One personalized page per student: Name is pre-filled from the
  /// roster, Grade/Year and Section apply to the whole batch (it's one
  /// class), and Date defaults to today unless overridden.
  Future<Uint8List> buildForRoster({
    required AnswerKeySheet sheet,
    required List<RosterStudent> roster,
    String? examName,
    String? gradeYear,
    String? section,
    String? dateLabel,
  }) async {
    final doc = pw.Document();
    for (final student in roster) {
      doc.addPage(
        _buildPage(
          sheet: sheet,
          examName: examName ?? sheet.title,
          studentName: student.fullName,
          gradeYear: gradeYear,
          section: section,
          dateLabel: dateLabel ?? _today(),
        ),
      );
    }
    return doc.save();
  }

  /// A single personalized page, e.g. re-printing one student's sheet.
  Future<Uint8List> buildForStudent({
    required AnswerKeySheet sheet,
    required String studentName,
    String? examName,
    String? gradeYear,
    String? section,
    String? dateLabel,
  }) async {
    final doc = pw.Document();
    doc.addPage(
      _buildPage(
        sheet: sheet,
        examName: examName ?? sheet.title,
        studentName: studentName,
        gradeYear: gradeYear,
        section: section,
        dateLabel: dateLabel ?? _today(),
      ),
    );
    return doc.save();
  }

  String _today() => DateFormat('MMMM d, yyyy').format(DateTime.now());

  // ── Page layout ──────────────────────────────────────────────────────────

  pw.Page _buildPage({
    required AnswerKeySheet sheet,
    required String examName,
    required String? studentName,
    required String? gradeYear,
    required String? section,
    required String dateLabel,
  }) {
    return pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (context) => pw.Stack(
        children: [
          ..._cornerMarkers(),
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(
              horizontal: _horizontalClearance,
              vertical: _verticalClearance,
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                // Name of exam -- very top, centered.
                pw.Center(
                  child: pw.Text(
                    examName.toUpperCase(),
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 15,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                ),
                pw.SizedBox(height: 16),
                _fieldLine('Name', studentName),
                pw.SizedBox(height: 10),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      flex: 3,
                      child: _fieldLine('Grade / Year', gradeYear),
                    ),
                    pw.SizedBox(width: 14),
                    pw.Expanded(flex: 3, child: _fieldLine('Section', section)),
                    pw.SizedBox(width: 14),
                    pw.Expanded(flex: 2, child: _fieldLine('Date', dateLabel)),
                  ],
                ),
                pw.SizedBox(height: 10),
                pw.Divider(thickness: 0.8, color: PdfColors.grey400),
                pw.SizedBox(height: 6),
                pw.Text(
                  'Shade the circle that corresponds to your answer '
                  'completely using a pencil or ballpen. No erasures.',
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontStyle: pw.FontStyle.italic,
                    color: PdfColors.grey700,
                  ),
                ),
                pw.SizedBox(height: 14),
                pw.Expanded(child: _bubbleGrid(sheet)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<pw.Widget> _cornerMarkers() {
    pw.Widget square({
      double? top,
      double? bottom,
      double? left,
      double? right,
    }) {
      return pw.Positioned(
        top: top,
        bottom: bottom,
        left: left,
        right: right,
        child: pw.Container(
          width: _markerSize,
          height: _markerSize,
          color: PdfColors.black,
        ),
      );
    }

    return [
      square(top: _markerInset, left: _markerInset),
      square(top: _markerInset, right: _markerInset),
      square(bottom: _markerInset, left: _markerInset),
      square(bottom: _markerInset, right: _markerInset),
    ];
  }

  pw.Widget _fieldLine(String label, String? value) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          label,
          style: pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
        ),
        pw.SizedBox(height: 3),
        pw.Container(
          decoration: const pw.BoxDecoration(
            border: pw.Border(bottom: pw.BorderSide(width: 0.7)),
          ),
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.Text(value ?? '', style: const pw.TextStyle(fontSize: 11)),
        ),
      ],
    );
  }

  pw.Widget _bubbleGrid(AnswerKeySheet sheet) {
    final n = sheet.numQuestions;
    final labels = sheet.choiceLabels;
    // Cap of ~18 rows per column is not a stylistic choice -- it's the
    // actual vertical limit given the marker size above (see the
    // 71pt-marker calculation this was tuned against). A single column
    // stops fitting on the page well before 25 rows despite that number
    // appearing safe at a glance; MUST stay in lock-step with
    // expectedLayoutColumns() in OmrBubbleScanner.kt, which needs to know
    // the same thresholds to correctly split bubbles by physical column
    // before grouping them into rows.
    final columns = n <= 18
        ? 1
        : n <= 36
        ? 2
        : n <= 54
        ? 3
        : 4;
    final perColumn = (n / columns).ceil();

    final columnChildren = <pw.Widget>[];
    for (var c = 0; c < columns; c++) {
      final start = c * perColumn + 1;
      if (start > n) break;
      final end = ((c + 1) * perColumn).clamp(0, n);

      final rows = <pw.Widget>[];
      for (var q = start; q <= end; q++) {
        rows.add(_bubbleRow(q, labels));
        if (q != end) rows.add(pw.SizedBox(height: _rowGap));
      }

      if (c > 0) columnChildren.add(pw.SizedBox(width: _columnGap));
      columnChildren.add(
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: rows,
          ),
        ),
      );
    }

    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: columnChildren,
    );
  }

  pw.Widget _bubbleRow(int questionNumber, List<String> labels) {
    return pw.Row(
      children: [
        pw.SizedBox(
          width: 20,
          child: pw.Text(
            '$questionNumber.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        ),
        ...labels.map(
          (label) => pw.Padding(
            padding: const pw.EdgeInsets.only(right: 5),
            child: _bubble(label),
          ),
        ),
      ],
    );
  }

  /// One unshaded answer bubble. Single-character labels (A/B/C/D/E) get a
  /// plain circle; longer labels (e.g. "True"/"False") get a pill shape so
  /// the text isn't cramped -- the scanner side just needs a closed outline
  /// it can test for fill, the exact shape doesn't matter to it.
  pw.Widget _bubble(String label) {
    final isShort = label.length <= 2;
    final width = isShort ? _bubbleDiameter : _bubbleDiameter * 2.4;
    return pw.Container(
      width: width,
      height: _bubbleDiameter,
      alignment: pw.Alignment.center,
      decoration: pw.BoxDecoration(
        shape: isShort ? pw.BoxShape.circle : pw.BoxShape.rectangle,
        borderRadius: isShort
            ? null
            : pw.BorderRadius.circular(_bubbleDiameter / 2),
        border: pw.Border.all(width: 0.8, color: PdfColors.black),
      ),
      child: pw.Text(label, style: const pw.TextStyle(fontSize: 7)),
    );
  }
}
