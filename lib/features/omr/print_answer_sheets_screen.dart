// lib/features/omr/print_answer_sheets_screen.dart

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'models/omr_models.dart';
import 'repository/omr_repository.dart';
import 'services/answer_sheet_pdf_service.dart';

class _Brand {
  static const tealDark = Color(0xFF085041);
  static const tealMid = Color(0xFF0F6E56);
  static const teal = Color(0xFF1D9E75);
}

enum _SheetMode { blank, roster }

/// Lets the teacher generate the unshaded bubble answer sheet for a given
/// [AnswerKeySheet] -- either a single blank master (for photocopying) or
/// one personalized page per student pulled from the section roster --
/// then hands the resulting PDF to Printing.layoutPdf for preview /
/// print / share / save.
class PrintAnswerSheetsScreen extends StatefulWidget {
  final AnswerKeySheet sheet;
  const PrintAnswerSheetsScreen({super.key, required this.sheet});

  @override
  State<PrintAnswerSheetsScreen> createState() =>
      _PrintAnswerSheetsScreenState();
}

class _PrintAnswerSheetsScreenState extends State<PrintAnswerSheetsScreen> {
  final _repo = OmrRepository();
  final _pdfService = AnswerSheetPdfService();

  final _examNameController = TextEditingController();
  final _gradeYearController = TextEditingController();
  final _sectionController = TextEditingController();

  DateTime _date = DateTime.now();
  _SheetMode _mode = _SheetMode.blank;

  List<RosterStudent> _roster = [];
  bool _loadingRoster = false;
  bool _generating = false;

  bool get _hasSection => widget.sheet.sectionId != null;

  @override
  void initState() {
    super.initState();
    _examNameController.text = widget.sheet.title;
    if (_hasSection) {
      _mode = _SheetMode.roster;
      _loadRoster();
    }
  }

  @override
  void dispose() {
    _examNameController.dispose();
    _gradeYearController.dispose();
    _sectionController.dispose();
    super.dispose();
  }

  Future<void> _loadRoster() async {
    setState(() => _loadingRoster = true);
    final roster = await _repo.getRoster(widget.sheet.sectionId!);
    setState(() {
      _roster = roster;
      _loadingRoster = false;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = picked);
  }

  String get _dateLabel => '${_date.month}/${_date.day}/${_date.year}';

  bool get _willUseRoster =>
      _mode == _SheetMode.roster && _hasSection && _roster.isNotEmpty;

  Future<void> _generate() async {
    setState(() => _generating = true);
    try {
      final examName = _examNameController.text.trim().isEmpty
          ? widget.sheet.title
          : _examNameController.text.trim();
      final gradeYear = _gradeYearController.text.trim().isEmpty
          ? null
          : _gradeYearController.text.trim();
      final section = _sectionController.text.trim().isEmpty
          ? null
          : _sectionController.text.trim();

      final bytes = _willUseRoster
          ? await _pdfService.buildForRoster(
              sheet: widget.sheet,
              roster: _roster,
              examName: examName,
              gradeYear: gradeYear,
              section: section,
              dateLabel: _dateLabel,
            )
          : await _pdfService.buildBlankSheet(
              sheet: widget.sheet,
              examName: examName,
            );

      await Printing.layoutPdf(onLayout: (format) async => bytes);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Print Answer Sheets'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            widget.sheet.title,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          Text(
            '${widget.sheet.numQuestions} questions · '
            '${widget.sheet.choiceLabels.join('/')}',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 20),

          if (_hasSection) ...[
            const Text(
              'Sheet Type',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            SegmentedButton<_SheetMode>(
              segments: const [
                ButtonSegment(
                  value: _SheetMode.roster,
                  label: Text('One per student'),
                  icon: Icon(Icons.people_outline_rounded, size: 16),
                ),
                ButtonSegment(
                  value: _SheetMode.blank,
                  label: Text('Blank master'),
                  icon: Icon(Icons.description_outlined, size: 16),
                ),
              ],
              selected: {_mode},
              onSelectionChanged: (s) => setState(() => _mode = s.first),
            ),
            const SizedBox(height: 8),
            if (_mode == _SheetMode.roster)
              Text(
                _loadingRoster
                    ? 'Loading roster…'
                    : _roster.isEmpty
                    ? 'No students found in this class -- a blank '
                          'master sheet will be generated instead.'
                    : '${_roster.length} student(s) in this class.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
              ),
            const SizedBox(height: 20),
          ],

          const Text(
            'Exam Name',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _examNameController,
            decoration: const InputDecoration(
              hintText: 'e.g. Grade 6 Math - Quarter 1 Quiz',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),

          const Text(
            'Grade / Year',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _gradeYearController,
            decoration: const InputDecoration(
              hintText: 'e.g. Grade 6',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),

          const Text('Section', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          TextField(
            controller: _sectionController,
            decoration: const InputDecoration(
              hintText: 'e.g. Narra',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),

          const Text('Date', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          InkWell(
            onTap: _pickDate,
            child: InputDecorator(
              decoration: const InputDecoration(border: OutlineInputBorder()),
              child: Text(_dateLabel),
            ),
          ),

          const SizedBox(height: 32),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: _Brand.tealMid,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _generating ? null : _generate,
            icon: _generating
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.picture_as_pdf_rounded),
            label: Text(
              _willUseRoster
                  ? 'Generate ${_roster.length} Sheets'
                  : 'Generate PDF',
            ),
          ),
        ],
      ),
    );
  }
}
