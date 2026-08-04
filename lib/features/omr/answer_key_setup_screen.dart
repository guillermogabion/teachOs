// lib/features/omr/answer_key_setup_screen.dart

import 'package:flutter/material.dart';
import '../../features/class_management/models/section_model.dart';
import '../../features/class_management/repositories/section_repository.dart';
import 'grading_classification_picker.dart';
import 'models/omr_models.dart';
import 'repository/omr_repository.dart';

class _Brand {
  static const primary = Color(0xFF5352ED); // Vibrant Indigo/Purple
  static const primaryLight = Color(0xFFEEEDFE); // Soft purple surface
  static const primaryBorder = Color(0xFFC6C4F1);
  static const background = Color(0xFFF8F9FC); // Modern off-white background
  static const surface = Colors.white;
  static const textPrimary = Color(0xFF1F2937);
  static const textSecondary = Color(0xFF6B7280);

  static final subtleShadow = BoxShadow(
    color: Colors.black.withOpacity(0.04),
    blurRadius: 12,
    offset: const Offset(0, 4),
  );
}

/// Two modes in one screen: pass no [existingSheetId] to create a brand new
/// sheet (title / question count / choice labels), or pass one to jump
/// straight into editing its answer key and competencies.
class AnswerKeySetupScreen extends StatefulWidget {
  final String? existingSheetId;
  const AnswerKeySetupScreen({super.key, this.existingSheetId});

  @override
  State<AnswerKeySetupScreen> createState() => _AnswerKeySetupScreenState();
}

class _AnswerKeySetupScreenState extends State<AnswerKeySetupScreen> {
  final _repo = OmrRepository();
  final _sectionRepo = SectionRepository();

  String? _sheetId;
  AnswerKeySheet? _sheet;
  List<AnswerKeyItem> _items = [];
  List<Competency> _competencies = [];
  bool _loading = true;
  bool _dirty = false;

  // Creation-form-only state
  final _titleController = TextEditingController();
  int _newNumQuestions = 20;
  List<String> _newChoiceLabels = ['A', 'B', 'C', 'D'];

  // Which class this sheet is for, and what kind of grading it counts toward
  List<Section> _activeSections = [];
  String? _selectedSectionId;
  GradingClassificationValue? _classification;
  bool _sectionsLoading = true;

  bool get _canCreate =>
      _titleController.text.trim().isNotEmpty &&
      _selectedSectionId != null &&
      (_classification?.isComplete ?? false);

  @override
  void initState() {
    super.initState();
    _sheetId = widget.existingSheetId;
    if (_sheetId != null) {
      _loadSheet();
    } else {
      _loading = false;
      _loadActiveSections();
    }
  }

  Future<void> _loadActiveSections() async {
    final sections = await _sectionRepo.getActiveSections();
    if (!mounted) return;
    setState(() {
      _activeSections = sections;
      _sectionsLoading = false;
    });
  }

  Future<void> _loadSheet() async {
    setState(() => _loading = true);
    final sheet = await _repo.getSheet(_sheetId!);
    final items = await _repo.getItems(_sheetId!);
    final comps = await _repo.getCompetencies(_sheetId!);
    setState(() {
      _sheet = sheet;
      _items = items;
      _competencies = comps;
      _loading = false;
    });
  }

  Future<void> _createSheet() async {
    if (!_canCreate) return;
    final classification = _classification!;
    final id = await _repo.createSheet(
      title: _titleController.text.trim(),
      sectionId: _selectedSectionId!,
      numQuestions: _newNumQuestions,
      choiceLabels: _newChoiceLabels,
      categoryId: classification.categoryId!,
      subcategoryId: classification.subcategoryId,
      periodId: classification.periodId!,
    );
    setState(() => _sheetId = id);
    await _loadSheet();
  }

  Future<void> _setAnswer(int questionNumber, String answer) async {
    await _repo.setCorrectAnswer(_sheetId!, questionNumber, answer);
    setState(() {
      final idx = _items.indexWhere((i) => i.questionNumber == questionNumber);
      _items[idx] = _items[idx].copyWith(correctAnswer: answer);
      _dirty = true;
    });
  }

  InputDecoration _inputDecoration({required String hint, String? label}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      hintStyle: const TextStyle(color: _Brand.textSecondary),
      filled: true,
      fillColor: Colors.grey.shade50,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey.shade200),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _Brand.primary, width: 2),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    );
  }

  Future<void> _addCompetencyDialog() async {
    final nameController = TextEditingController();
    final startController = TextEditingController();
    final endController = TextEditingController();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.5,
        minChildSize: 0.4,
        maxChildSize: 0.8,
        expand: false,
        builder: (context, scrollController) => Container(
          decoration: const BoxDecoration(
            color: _Brand.background,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.all(24),
          child: ListView(
            controller: scrollController,
            children: [
              const Text(
                'Add Competency',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 18,
                  color: _Brand.textPrimary,
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: nameController,
                decoration: _inputDecoration(
                  hint: 'e.g. Addition of Fractions',
                  label: 'Competency name',
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: startController,
                      keyboardType: TextInputType.number,
                      decoration: _inputDecoration(hint: '1', label: 'From Q#'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: endController,
                      keyboardType: TextInputType.number,
                      decoration: _inputDecoration(hint: '5', label: 'To Q#'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: _Brand.primary,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
                onPressed: () => Navigator.pop(context, true),
                child: const Text(
                  'Save Competency',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (confirmed != true) return;
    final name = nameController.text.trim();
    final start = int.tryParse(startController.text.trim());
    final end = int.tryParse(endController.text.trim());
    if (name.isEmpty || start == null || end == null || start > end) return;

    await _repo.addCompetencyForRange(
      sheetId: _sheetId!,
      name: name,
      startQuestion: start,
      endQuestion: end,
    );
    await _loadSheet();
  }

  Future<void> _deleteCompetency(String id) async {
    await _repo.deleteCompetency(id);
    await _loadSheet();
  }

  String? _competencyNameFor(int questionNumber) {
    final item = _items.firstWhere((i) => i.questionNumber == questionNumber);
    if (item.competencyId == null) return null;
    return _competencies
        .firstWhere(
          (c) => c.id == item.competencyId,
          orElse: () =>
              Competency(id: '', sheetId: '', name: '?', orderIndex: 0),
        )
        .name;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _Brand.background,
      appBar: AppBar(
        title: Text(
          _sheetId == null ? 'New Answer Key' : 'Edit Answer Key',
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            color: _Brand.textPrimary,
          ),
        ),
        backgroundColor: _Brand.background,
        foregroundColor: _Brand.textPrimary,
        elevation: 0,
        centerTitle: true,
      ),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: _Brand.primary),
            )
          : (_sheetId == null ? _buildCreationForm() : _buildEditView()),
    );
  }

  // ── Creation form ──────────────────────────────────────────────────────

  Widget _buildCreationForm() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: _Brand.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [_Brand.subtleShadow],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Title',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: _Brand.textPrimary,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _titleController,
                decoration: _inputDecoration(
                  hint: 'e.g. Grade 6 Math - Quarter 1 Quiz',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 24),
              const Text(
                'Class',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: _Brand.textPrimary,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Only active classes can be picked. This also decides which grading categories and periods show up below.',
                style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
              ),
              const SizedBox(height: 12),
              _sectionsLoading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Center(
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _Brand.primary,
                          ),
                        ),
                      ),
                    )
                  : DropdownButtonFormField<String>(
                      value: _selectedSectionId,
                      decoration: _inputDecoration(hint: 'Select a class'),
                      items: _activeSections
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(s.name),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        setState(() {
                          _selectedSectionId = v;
                          _classification = null;
                        });
                      },
                    ),
              if (!_sectionsLoading && _activeSections.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'No active classes for this school year. Add one before creating an answer key sheet.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.orange.shade800,
                    ),
                  ),
                ),
              if (_selectedSectionId != null) ...[
                const SizedBox(height: 24),
                const Text(
                  'What kind of grading is this?',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _Brand.textPrimary,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Decided once here -- scanning this sheet later will only ask who the score belongs to.',
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
                ),
                const SizedBox(height: 12),
                GradingClassificationPicker(
                  key: ValueKey(_selectedSectionId),
                  sectionId: _selectedSectionId!,
                  onChanged: (v) => setState(() => _classification = v),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 20),
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: _Brand.surface,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [_Brand.subtleShadow],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Number of questions',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: _Brand.textPrimary,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  IconButton.filled(
                    onPressed: () => setState(
                      () => _newNumQuestions = (_newNumQuestions - 1).clamp(
                        1,
                        100,
                      ),
                    ),
                    icon: const Icon(Icons.remove, color: _Brand.primary),
                    style: IconButton.styleFrom(
                      backgroundColor: _Brand.primaryLight,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    '$_newNumQuestions',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: _Brand.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 16),
                  IconButton.filled(
                    onPressed: () => setState(
                      () => _newNumQuestions = (_newNumQuestions + 1).clamp(
                        1,
                        100,
                      ),
                    ),
                    icon: const Icon(Icons.add, color: _Brand.primary),
                    style: IconButton.styleFrom(
                      backgroundColor: _Brand.primaryLight,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const Text(
                'Choices per question',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  color: _Brand.textPrimary,
                  fontSize: 15,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final labels in [
                    ['A', 'B', 'C', 'D'],
                    ['A', 'B', 'C'],
                    ['A', 'B', 'C', 'D', 'E'],
                    ['True', 'False'],
                  ])
                    ChoiceChip(
                      label: Text(
                        labels.join('/'),
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                      selected: _newChoiceLabels.join(',') == labels.join(','),
                      selectedColor: _Brand.primaryLight,
                      backgroundColor: _Brand.surface,
                      showCheckmark: false,
                      side: BorderSide(
                        color: _newChoiceLabels.join(',') == labels.join(',')
                            ? _Brand.primary
                            : Colors.grey.shade300,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(99),
                      ),
                      labelStyle: TextStyle(
                        color: _newChoiceLabels.join(',') == labels.join(',')
                            ? _Brand.primary
                            : _Brand.textSecondary,
                      ),
                      onSelected: (_) =>
                          setState(() => _newChoiceLabels = labels),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 32),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: _Brand.primary,
            minimumSize: const Size.fromHeight(56),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          onPressed: _canCreate ? _createSheet : null,
          child: const Text(
            'Create Sheet',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  // ── Edit view ──────────────────────────────────────────────────────────

  Widget _buildEditView() {
    return WillPopScope(
      onWillPop: () async {
        Navigator.pop(context, _dirty);
        return false;
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _Brand.primaryLight,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _Brand.primaryBorder, width: 1),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 20,
                  color: _Brand.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Tap a letter to set the correct answer for each question.',
                    style: TextStyle(
                      fontSize: 13,
                      color: _Brand.primary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'Answer Key',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: _Brand.textPrimary,
            ),
          ),
          const SizedBox(height: 12),
          ..._items.map(_answerRow),
          const SizedBox(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Competencies',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: _Brand.textPrimary,
                ),
              ),
              TextButton.icon(
                onPressed: _addCompetencyDialog,
                icon: const Icon(Icons.add, size: 18, color: _Brand.primary),
                label: const Text(
                  'Add',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _Brand.primary,
                  ),
                ),
                style: TextButton.styleFrom(
                  backgroundColor: _Brand.primaryLight,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_competencies.isEmpty)
            Text(
              'No competencies tagged yet. Tag question ranges (e.g. Q1-5) to break down Item Analysis by skill.',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade500),
            ),
          ..._competencies.map(_competencyRow),
        ],
      ),
    );
  }

  Widget _answerRow(AnswerKeyItem item) {
    final choiceLabels = _sheet!.choiceLabels;
    final competencyName = _competencyNameFor(item.questionNumber);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: _Brand.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [_Brand.subtleShadow],
      ),
      child: Row(
        children: [
          SizedBox(
            width: 36,
            child: Text(
              '${item.questionNumber}.',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: _Brand.textPrimary,
                fontSize: 15,
              ),
            ),
          ),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: choiceLabels.map((label) {
                final selected = item.correctAnswer == label;
                return ChoiceChip(
                  label: Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: _Brand.primary,
                  backgroundColor: Colors.grey.shade50,
                  side: BorderSide(
                    color: selected ? _Brand.primary : Colors.grey.shade200,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(99),
                  ),
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : _Brand.textSecondary,
                  ),
                  onSelected: (_) => _setAnswer(item.questionNumber, label),
                );
              }).toList(),
            ),
          ),
          if (competencyName != null)
            Container(
              margin: const EdgeInsets.only(left: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: _Brand.primaryLight,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                competencyName,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: _Brand.primary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _competencyRow(Competency c) {
    final questionNumbers =
        _items
            .where((i) => i.competencyId == c.id)
            .map((i) => i.questionNumber)
            .toList()
          ..sort();
    final rangeLabel = questionNumbers.isEmpty
        ? 'no questions'
        : 'Q${questionNumbers.first}-${questionNumbers.last}';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: _Brand.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [_Brand.subtleShadow],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: _Brand.primaryLight,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.bookmark_outline,
              color: _Brand.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _Brand.textPrimary,
                    fontSize: 15,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  rangeLabel,
                  style: const TextStyle(
                    fontSize: 13,
                    color: _Brand.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => _deleteCompetency(c.id),
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 22,
              color: Colors.redAccent,
            ),
            style: IconButton.styleFrom(
              backgroundColor: Colors.red.shade50,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
