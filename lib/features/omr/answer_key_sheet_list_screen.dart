// lib/features/omr/answer_key_sheet_list_screen.dart

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'models/omr_models.dart';
import 'repository/omr_repository.dart';
import 'answer_key_setup_screen.dart';
import 'select_scan_class_screen.dart';
import 'item_analysis_screen.dart';
import 'print_answer_sheets_screen.dart';

// 1. Updated TeachOS Brand Palette
class _Brand {
  static const primary = Color(0xFF5A52FF);
  static const primaryDark = Color(0xFF4338CA);
  static const primarySurf = Color(0xFFEEEDFE);

  static const background = Color(0xFFF9FAFB);
  static const surface = Colors.white;
  static const textPrimary = Color(0xFF111827);
  static const textSecondary = Color(0xFF6B7280);
  static const border = Color(0xFFE5E7EB);

  static const redSurf = Color(0xFFFEF2F2);
  static const redText = Color(0xFFDC2626);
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
        backgroundColor: _Brand.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Delete this sheet?',
          style: TextStyle(
            color: _Brand.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        content: Text(
          '"${sheet.title}" and all of its saved scan results will be '
          "permanently deleted. This can't be undone.",
          style: const TextStyle(color: _Brand.textSecondary),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: _Brand.textSecondary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: _Brand.redText,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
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
      backgroundColor: _Brand.background,
      appBar: AppBar(
        title: const Text(
          'Answer Key Sheets',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        backgroundColor: _Brand.surface,
        foregroundColor: _Brand.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createSheet,
        backgroundColor: _Brand.primary,
        icon: const Icon(Icons.add_rounded),
        foregroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        label: const Text(
          'New Sheet',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      body: FutureBuilder<List<AnswerKeySheet>>(
        future: _sheetsFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: _Brand.primary),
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
                      color: _Brand.textSecondary.withOpacity(0.5),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'No answer key sheets yet.\nCreate one to start scanning quizzes.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: _Brand.textSecondary),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
            itemCount: sheets.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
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
        color: _Brand.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _Brand.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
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
                    fontSize: 16,
                    color: _Brand.textPrimary,
                  ),
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  color: _Brand.redSurf,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: IconButton(
                  tooltip: 'Delete sheet',
                  icon: const Icon(Icons.delete_outline_rounded, size: 20),
                  color: _Brand.redText,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(8),
                  constraints: const BoxConstraints(),
                  onPressed: () => _confirmDelete(sheet),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${sheet.numQuestions} questions · ${sheet.choiceLabels.join('/')} · '
            'created ${DateFormat('MMM d, yyyy').format(sheet.createdAt)}',
            style: const TextStyle(fontSize: 13, color: _Brand.textSecondary),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: _Brand.textPrimary,
                    side: const BorderSide(color: _Brand.border),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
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
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _Brand.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 12),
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
                  style: TextButton.styleFrom(
                    foregroundColor: _Brand.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ItemAnalysisScreen(sheet: sheet),
                    ),
                  ),
                  icon: const Icon(Icons.insights_rounded, size: 16),
                  label: const Text('Item Analysis'),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: _Brand.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => PrintAnswerSheetsScreen(sheet: sheet),
                    ),
                  ),
                  icon: const Icon(Icons.print_rounded, size: 16),
                  label: const Text('Print Sheets'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
