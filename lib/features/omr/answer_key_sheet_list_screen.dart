// lib/features/omr/answer_key_sheet_list_screen.dart

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'models/omr_models.dart';
import 'repository/omr_repository.dart';
import 'answer_key_setup_screen.dart';
import 'select_scan_class_screen.dart';
import 'item_analysis_screen.dart';
import 'print_answer_sheets_screen.dart';

class _Brand {
  static const tealDark = Color(0xFF085041);
  static const tealMid = Color(0xFF0F6E56);
  static const teal = Color(0xFF1D9E75);
  static const tealSurf = Color(0xFFEAF8F3);
  static const tealBorder = Color(0xFF9FE1CB);
  static const redSurf = Color(0xFFFCEBEB);
  static const redText = Color(0xFFA32D2D);
}

class AnswerKeySheetListScreen extends StatefulWidget {
  const AnswerKeySheetListScreen({super.key});

  @override
  State<AnswerKeySheetListScreen> createState() =>
      _AnswerKeySheetListScreenState();
}

class _AnswerKeySheetListScreenState extends State<AnswerKeySheetListScreen> {
  final _repo = OmrRepository();
  late Future<List<AnswerKeySheet>> _sheetsFuture;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _sheetsFuture = _repo.getSheets();
    });
  }

  Future<void> _createSheet() async {
    final created = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const AnswerKeySetupScreen()),
    );
    if (created == true) _reload();
  }

  /// Confirms with the teacher (destructive, permanent, and wipes any
  /// scan results recorded against this sheet) before actually deleting --
  /// _repo.deleteSheet() already existed but nothing in the UI called it.
  Future<void> _confirmDelete(AnswerKeySheet sheet) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Delete this sheet?'),
        content: Text(
          '"${sheet.title}" and all of its saved scan results will be '
          "permanently deleted. This can't be undone.",
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _Brand.redText),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await _repo.deleteSheet(sheet.id);
    if (!mounted) return;
    _reload();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Deleted "${sheet.title}".')));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Answer Key Sheets'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createSheet,
        backgroundColor: _Brand.tealMid,
        icon: const Icon(Icons.add_rounded),
        foregroundColor: Colors.white,
        label: const Text('New Sheet'),
      ),
      body: FutureBuilder<List<AnswerKeySheet>>(
        future: _sheetsFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: _Brand.teal),
            );
          }
          final sheets = snapshot.data!;
          if (sheets.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 48,
                      color: Colors.grey.shade300,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No answer key sheets yet.\nCreate one to start scanning quizzes.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade500),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
            itemCount: sheets.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) => _sheetCard(sheets[i]),
          );
        },
      ),
    );
  }

  Widget _sheetCard(AnswerKeySheet sheet) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  sheet.title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Delete sheet',
                icon: const Icon(Icons.delete_outline_rounded, size: 20),
                color: _Brand.redText,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _confirmDelete(sheet),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${sheet.numQuestions} questions · ${sheet.choiceLabels.join('/')} · '
            'created ${DateFormat('MMM d, yyyy').format(sheet.createdAt)}',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          AnswerKeySetupScreen(existingSheetId: sheet.id),
                    ),
                  ).then((_) => _reload()),
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: const Text('Edit Key'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _Brand.tealMid,
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => SelectScanClassScreen(sheet: sheet),
                    ),
                  ),
                  icon: const Icon(Icons.camera_alt_rounded, size: 16),
                  label: const Text('Scan'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ItemAnalysisScreen(sheet: sheet),
                    ),
                  ),
                  icon: const Icon(
                    Icons.insights_rounded,
                    size: 16,
                    color: _Brand.tealDark,
                  ),
                  label: const Text(
                    'Item Analysis',
                    style: TextStyle(color: _Brand.tealDark),
                  ),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PrintAnswerSheetsScreen(sheet: sheet),
                    ),
                  ),
                  icon: const Icon(
                    Icons.print_rounded,
                    size: 16,
                    color: _Brand.tealDark,
                  ),
                  label: const Text(
                    'Print Sheets',
                    style: TextStyle(color: _Brand.tealDark),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
