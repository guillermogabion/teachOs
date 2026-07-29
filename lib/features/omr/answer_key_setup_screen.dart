// lib/features/omr/answer_key_setup_screen.dart

import 'package:flutter/material.dart';
import '../../features/class_management/models/section_model.dart';
import '../../features/class_management/repositories/section_repository.dart';
import 'grading_classification_picker.dart';
import 'models/omr_models.dart';
import 'repository/omr_repository.dart';

class _Brand {
  static const tealDark = Color(0xFF085041);
  static const tealMid = Color(0xFF0F6E56);
  static const teal = Color(0xFF1D9E75);
  static const tealSurf = Color(0xFFEAF8F3);
  static const tealBorder = Color(0xFF9FE1CB);
  static const purpleSurf = Color(0xFFEEEDFE);
  static const purpleText = Color(0xFF534AB7);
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

  // Which class this sheet is for, and what kind of grading it counts
  // toward -- both decided once here at creation, not re-asked on every
  // scan. The class also supplies which framework's categories/periods
  // the classification picker below shows.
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

  Future<void> _addCompetencyDialog() async {
    final nameController = TextEditingController();
    final startController = TextEditingController();
    final endController = TextEditingController();

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.45,
        minChildSize: 0.3,
        maxChildSize: 0.8,
        expand: false,
        builder: (context, scrollController) => Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: const EdgeInsets.all(20),
          child: ListView(
            controller: scrollController,
            children: [
              const Text(
                'Add Competency',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: nameController,
                decoration: const InputDecoration(
                  labelText: 'Competency name',
                  hintText: 'e.g. Addition of Fractions',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: startController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'From Q#',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: endController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'To Q#',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: _Brand.tealMid),
                onPressed: () => Navigator.pop(context, true),
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Save Competency'),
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
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: Text(_sheetId == null ? 'New Answer Key' : 'Edit Answer Key'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: _Brand.teal))
          : (_sheetId == null ? _buildCreationForm() : _buildEditView()),
    );
  }

  // ── Creation form ──────────────────────────────────────────────────────

  Widget _buildCreationForm() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text('Title', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextField(
          controller: _titleController,
          decoration: const InputDecoration(
            hintText: 'e.g. Grade 6 Math - Quarter 1 Quiz',
            border: OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 20),
        const Text('Class', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(
          'Only active classes can be picked. This also decides which '
          'grading categories and periods show up below.',
          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
        ),
        const SizedBox(height: 8),
        _sectionsLoading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              )
            : DropdownButtonFormField<String>(
                value: _selectedSectionId,
                decoration: const InputDecoration(border: OutlineInputBorder()),
                hint: const Text('Select a class'),
                items: _activeSections
                    .map(
                      (s) => DropdownMenuItem(value: s.id, child: Text(s.name)),
                    )
                    .toList(),
                onChanged: (v) {
                  setState(() {
                    _selectedSectionId = v;
                    _classification = null; // framework may differ
                  });
                },
              ),
        if (!_sectionsLoading && _activeSections.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'No active classes for this school year. Add one before '
              'creating an answer key sheet.',
              style: TextStyle(fontSize: 12, color: Colors.orange.shade800),
            ),
          ),
        if (_selectedSectionId != null) ...[
          const SizedBox(height: 20),
          const Text(
            'What kind of grading is this?',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Decided once here -- scanning this sheet later will only ask '
            'who the score belongs to.',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
          ),
          const SizedBox(height: 8),
          GradingClassificationPicker(
            key: ValueKey(_selectedSectionId),
            sectionId: _selectedSectionId!,
            onChanged: (v) => setState(() => _classification = v),
          ),
        ],
        const SizedBox(height: 20),
        const Text(
          'Number of questions',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton.filledTonal(
              onPressed: () => setState(
                () => _newNumQuestions = (_newNumQuestions - 1).clamp(1, 100),
              ),
              icon: const Icon(Icons.remove),
            ),
            const SizedBox(width: 12),
            Text(
              '$_newNumQuestions',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(width: 12),
            IconButton.filledTonal(
              onPressed: () => setState(
                () => _newNumQuestions = (_newNumQuestions + 1).clamp(1, 100),
              ),
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: 20),
        const Text(
          'Choices per question',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final labels in [
              ['A', 'B', 'C', 'D'],
              ['A', 'B', 'C'],
              ['A', 'B', 'C', 'D', 'E'],
              ['True', 'False'],
            ])
              ChoiceChip(
                label: Text(labels.join('/')),
                selected: _newChoiceLabels.join(',') == labels.join(','),
                selectedColor: _Brand.tealSurf,
                onSelected: (_) => setState(() => _newChoiceLabels = labels),
              ),
          ],
        ),
        const SizedBox(height: 32),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: _Brand.tealMid,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          onPressed: _canCreate ? _createSheet : null,
          child: const Text('Create Sheet'),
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
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: _Brand.tealSurf,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _Brand.tealBorder, width: 0.8),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: _Brand.tealMid,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tap a letter to set the correct answer for each question.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Answer Key',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
          ),
          const SizedBox(height: 10),
          ..._items.map(_answerRow),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Competencies',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              TextButton.icon(
                onPressed: _addCompetencyDialog,
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_competencies.isEmpty)
            Text(
              'No competencies tagged yet. Tag question ranges (e.g. Q1-5) to break down Item Analysis by skill.',
              style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
            ),
          ..._competencies.map(_competencyRow),
        ],
      ),
    );
  }

  Widget _answerRow(AnswerKeyItem item) {
    final choiceLabels = _sheet!.choiceLabels;
    final competencyName = _competencyNameFor(item.questionNumber);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            child: Text(
              '${item.questionNumber}.',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: Wrap(
              spacing: 6,
              children: choiceLabels.map((label) {
                final selected = item.correctAnswer == label;
                return ChoiceChip(
                  label: Text(label, style: const TextStyle(fontSize: 12)),
                  selected: selected,
                  selectedColor: _Brand.tealMid,
                  labelStyle: TextStyle(
                    color: selected ? Colors.white : Colors.black87,
                  ),
                  onSelected: (_) => _setAnswer(item.questionNumber, label),
                );
              }).toList(),
            ),
          ),
          if (competencyName != null)
            Container(
              margin: const EdgeInsets.only(left: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: _Brand.purpleSurf,
                borderRadius: BorderRadius.circular(99),
              ),
              child: Text(
                competencyName,
                style: const TextStyle(fontSize: 10, color: _Brand.purpleText),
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
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.name,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  rangeLabel,
                  style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => _deleteCompetency(c.id),
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: Colors.redAccent,
            ),
          ),
        ],
      ),
    );
  }
}
