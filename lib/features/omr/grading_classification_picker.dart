// lib/features/omr/grading_classification_picker.dart
//
// Reusable "what kind of grading is this?" form section: category ->
// optional subcategory -> grading period. Meant to be embedded directly
// into AnswerKeySetupScreen's create/edit form, so a sheet declares its
// classification once at creation time instead of a teacher being asked
// again on every single scan (see GradingClassificationValue.isComplete
// for the required-field check to gate the Save/Create button on).
//
// Every DropdownButtonFormField here is keyed by a plain String id, never
// by the raw Map/model object itself. DropdownButtonFormField matches its
// `value` against `items` using `==`, and Map (and most plain model
// classes here) don't override `==` -- it falls back to identity. Two
// "term1" maps with identical fields are still != to each other if they
// came from separate query calls, which throws "There should be exactly
// one item with [DropdownButton]'s value" the moment the underlying data
// gets re-fetched into new object instances. Strings compare by value, so
// keying on ids sidesteps that entirely.

import 'package:flutter/material.dart';
import '../grading/repository/gradebook_repository.dart';
import '../grading/repository/framework_repository.dart';
import '../assignments/repository/assignment_repository.dart';

class GradingClassificationValue {
  final String? categoryId;
  final String? subcategoryId;
  final String? periodId;

  const GradingClassificationValue({
    this.categoryId,
    this.subcategoryId,
    this.periodId,
  });

  bool get isComplete => categoryId != null && periodId != null;
}

class GradingClassificationPicker extends StatefulWidget {
  /// Section whose framework supplies the category/subcategory/period
  /// choices. Category and period ids are framework-scoped (not tied to
  /// this one section), so a sheet classified here can still be scanned
  /// against any other active class that shares the same framework.
  final String sectionId;
  final GradingClassificationValue? initialValue;
  final ValueChanged<GradingClassificationValue> onChanged;

  const GradingClassificationPicker({
    super.key,
    required this.sectionId,
    this.initialValue,
    required this.onChanged,
  });

  @override
  State<GradingClassificationPicker> createState() =>
      _GradingClassificationPickerState();
}

class _GradingClassificationPickerState
    extends State<GradingClassificationPicker> {
  final _gradeRepo = GradebookRepository();
  final _assignRepo = AssignmentRepository();

  List<CategoryWithSubcategories> _structure = [];
  List<Map<String, dynamic>> _periods = [];

  // Selection state is the id (a plain String), never the object itself --
  // see file header for why. Lookups by id below resolve the current
  // category back to its full object when needed (e.g. to list its
  // subcategories, or to check membership).
  String? _categoryId;
  String? _subcategoryId;
  String? _periodId;
  bool _loading = true;

  CategoryWithSubcategories? get _selectedCategory {
    if (_categoryId == null) return null;
    for (final c in _structure) {
      if (c.category.id == _categoryId) return c;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant GradingClassificationPicker old) {
    super.didUpdateWidget(old);
    if (old.sectionId != widget.sectionId) _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final structure = await _gradeRepo.getGradeStructure(widget.sectionId);
    final periods = await _assignRepo.getAvailablePeriods(widget.sectionId);
    if (!mounted) return;

    final initial = widget.initialValue;
    setState(() {
      _structure = structure;
      _periods = periods;
      _categoryId = initial?.categoryId;
      _subcategoryId = initial?.subcategoryId;
      _periodId = initial?.periodId;
      _loading = false;
    });
  }

  void _emit() {
    widget.onChanged(
      GradingClassificationValue(
        categoryId: _categoryId,
        subcategoryId: _subcategoryId,
        periodId: _periodId,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    if (_structure.isEmpty || _periods.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.orange.shade50,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.orange.shade200),
        ),
        child: Text(
          _structure.isEmpty
              ? 'This class has no grading categories set up yet. Set up '
                    'the grading framework first.'
              : 'This class has no grading periods set up yet.',
          style: TextStyle(fontSize: 12, color: Colors.orange.shade800),
        ),
      );
    }

    // Guard against a stale selected id that no longer matches any current
    // item (e.g. the framework changed underneath us) -- same defensive
    // idea as keying by id in the first place: never hand
    // DropdownButtonFormField a `value` that isn't in `items`.
    final categoryIds = _structure.map((c) => c.category.id).toSet();
    if (_categoryId != null && !categoryIds.contains(_categoryId)) {
      _categoryId = null;
      _subcategoryId = null;
    }
    final periodIds = _periods.map((p) => p['id'] as String).toSet();
    if (_periodId != null && !periodIds.contains(_periodId)) {
      _periodId = null;
    }
    final subcategoryIds =
        _selectedCategory?.subcategories.map((s) => s.id as String).toSet() ??
        <String>{};
    if (_subcategoryId != null && !subcategoryIds.contains(_subcategoryId)) {
      _subcategoryId = null;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Grading Category',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _categoryId,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: _structure
              .map(
                (c) => DropdownMenuItem(
                  value: c.category.id,
                  child: Text(c.category.name),
                ),
              )
              .toList(),
          onChanged: (v) {
            setState(() {
              _categoryId = v;
              _subcategoryId = null;
            });
            _emit();
          },
        ),
        if (_selectedCategory != null &&
            _selectedCategory!.subcategories.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text(
            'Subcategory',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String?>(
            value: _subcategoryId,
            decoration: const InputDecoration(
              border: OutlineInputBorder(),
              hintText: 'None (combined)',
            ),
            items: [
              const DropdownMenuItem<String?>(
                value: null,
                child: Text('None (combined)'),
              ),
              ..._selectedCategory!.subcategories.map(
                (s) => DropdownMenuItem<String?>(
                  value: s.id as String,
                  child: Text(s.name as String),
                ),
              ),
            ],
            onChanged: (v) {
              setState(() => _subcategoryId = v);
              _emit();
            },
          ),
        ],
        const SizedBox(height: 16),
        const Text(
          'Grading Period',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: _periodId,
          decoration: const InputDecoration(border: OutlineInputBorder()),
          items: _periods
              .map(
                (p) => DropdownMenuItem(
                  value: p['id'] as String,
                  child: Text(p['name'] as String),
                ),
              )
              .toList(),
          onChanged: (v) {
            setState(() => _periodId = v);
            _emit();
          },
        ),
      ],
    );
  }
}
