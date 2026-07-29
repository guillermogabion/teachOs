import 'package:flutter/material.dart';
import 'models/section_model.dart';
import 'repositories/section_repository.dart';
import '../grading/repository/framework_repository.dart';

// ─── Reference Design Palette ────────────────────────────────────────────────
class _AppTheme {
  static const primary = Color(0xFF2563EB);
  static const primaryLight = Color(0xFFEEECFF);
  static const background = Color(0xFFF8F9FB);
  static const surface = Colors.white;
  static const textDark = Color(0xFF1E293B);
  static const textGrey = Color(0xFF64748B);
  static const warning = Color(0xFFF59E0B);
  static const warningLight = Color(0xFFFFFBEB);
  static const error = Color(0xFFEF4444);
  static const errorLight = Color(0xFFFEF2F2);
}
// ─────────────────────────────────────────────────────────────────────────────

class AddSectionScreen extends StatefulWidget {
  final Section? sectionToEdit;

  const AddSectionScreen({super.key, this.sectionToEdit});

  @override
  State<AddSectionScreen> createState() => _AddSectionScreenState();
}

class _AddSectionScreenState extends State<AddSectionScreen>
    with RestorationMixin<AddSectionScreen> {
  final RestorableString _addSectionScreen = RestorableString('');
  final _formKey = GlobalKey<FormState>();
  final _repo = SectionRepository();
  final _frameworkRepo = FrameworkRepository();

  String _selectedFrameworkId = 'default_framework';
  List<GradingFramework> _frameworks = [];

  late TextEditingController _nameController;
  late TextEditingController _adviserController;
  late TextEditingController _syController;
  int _selectedGradeLevel = 7;

  TimeOfDay? _startTime;
  TimeOfDay? _endTime;

  ScheduleDayPreset _dayPreset = ScheduleDayPreset.wholeWeek;
  List<int> _selectedDays = ScheduleDayPreset.wholeWeek.days;

  bool get isEditMode => widget.sectionToEdit != null;

  @override
  String? get restorationId => 'add_section_screen';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_addSectionScreen, 'add_section_screen');
  }

  @override
  void initState() {
    super.initState();

    _nameController = TextEditingController(
      text: widget.sectionToEdit?.name ?? '',
    );
    _adviserController = TextEditingController(
      text: widget.sectionToEdit?.adviserName ?? '',
    );
    _syController = TextEditingController(
      text: widget.sectionToEdit?.schoolYearId ?? _calculateCurrentSchoolYear(),
    );

    if (isEditMode) {
      _selectedGradeLevel = widget.sectionToEdit!.gradeLevel;
      _selectedFrameworkId = widget.sectionToEdit!.frameworkId;
      _startTime = _parseTimeOfDay(widget.sectionToEdit!.startTime);
      _endTime = _parseTimeOfDay(widget.sectionToEdit!.endTime);

      final existingDays = widget.sectionToEdit!.scheduleDays;
      if (existingDays.isEmpty) {
        _selectedDays = ScheduleDayPreset.wholeWeek.days;
        _dayPreset = ScheduleDayPreset.wholeWeek;
      } else {
        _selectedDays = List<int>.from(existingDays);
        _dayPreset = _detectPreset(_selectedDays);
      }
    }

    _loadFrameworks();
  }

  Future<void> _loadFrameworks() async {
    final list = await _frameworkRepo.getFrameworks();
    if (mounted) setState(() => _frameworks = list);
  }

  String _calculateCurrentSchoolYear() {
    final now = DateTime.now();
    final year = now.year;

    if (now.month >= 6) {
      return '$year-${year + 1}';
    } else {
      return '${year - 1}-$year';
    }
  }

  TimeOfDay? _parseTimeOfDay(String? hhmm) {
    if (hhmm == null) return null;
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return TimeOfDay(hour: h, minute: m);
  }

  String? _formatTimeOfDay(TimeOfDay? t) {
    if (t == null) return null;
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  ScheduleDayPreset _detectPreset(List<int> days) {
    final sorted = [...days]..sort();
    bool matches(List<int> preset) {
      final p = [...preset]..sort();
      if (sorted.length != p.length) return false;
      for (var i = 0; i < sorted.length; i++) {
        if (sorted[i] != p[i]) return false;
      }
      return true;
    }

    if (matches(ScheduleDayPreset.wholeWeek.days)) {
      return ScheduleDayPreset.wholeWeek;
    }
    if (matches(ScheduleDayPreset.mwf.days)) return ScheduleDayPreset.mwf;
    if (matches(ScheduleDayPreset.tth.days)) return ScheduleDayPreset.tth;
    return ScheduleDayPreset.custom;
  }

  void _selectPreset(ScheduleDayPreset preset) {
    setState(() {
      _dayPreset = preset;
      if (preset != ScheduleDayPreset.custom) {
        _selectedDays = preset.days;
      }
    });
  }

  void _toggleDay(int day) {
    setState(() {
      final days = [..._selectedDays];
      if (days.contains(day)) {
        days.remove(day);
      } else {
        days.add(day);
      }
      _selectedDays = days;
      _dayPreset = ScheduleDayPreset.custom;
    });
  }

  Future<void> _pickTime({required bool isStart}) async {
    final initial = (isStart ? _startTime : _endTime) ?? TimeOfDay.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: _AppTheme.primary,
            onPrimary: Colors.white,
            onSurface: _AppTheme.textDark,
          ),
        ),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startTime = picked;
      } else {
        _endTime = picked;
      }
    });
  }

  void _saveSection() async {
    if (_formKey.currentState == null) return;
    bool isValid = _formKey.currentState!.validate();

    if (isValid && _selectedDays.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Select at least one day, or choose Whole Week.',
            style: TextStyle(fontSize: 14),
          ),
          backgroundColor: _AppTheme.error,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        ),
      );
      return;
    }

    if (isValid) {
      final section = Section(
        id: isEditMode ? widget.sectionToEdit!.id : '',
        name: _nameController.text.trim(),
        gradeLevel: _selectedGradeLevel,
        adviserName: _adviserController.text.trim().isEmpty
            ? null
            : _adviserController.text.trim(),
        schoolYearId: _syController.text.trim(),
        frameworkId: _selectedFrameworkId,
        startTime: _formatTimeOfDay(_startTime),
        endTime: _formatTimeOfDay(_endTime),
        scheduleDays: _selectedDays,
      );

      try {
        if (isEditMode) {
          await _repo.updateSection(section);
        } else {
          await _repo.insertSection(section);
        }

        if (mounted) Navigator.pop(context, true);
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Could not save: $e',
                style: const TextStyle(fontSize: 14),
              ),
              backgroundColor: _AppTheme.error,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              margin: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            ),
          );
        }
      }
    }
  }

  InputDecoration _buildInputDecoration({
    required String label,
    required IconData icon,
  }) {
    return InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, size: 20, color: _AppTheme.textGrey),
      labelStyle: const TextStyle(
        fontSize: 14,
        color: _AppTheme.textGrey,
        fontWeight: FontWeight.w500,
      ),
      floatingLabelStyle: const TextStyle(
        color: _AppTheme.primary,
        fontWeight: FontWeight.w600,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      fillColor: _AppTheme.surface,
      filled: true,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: Colors.grey.shade200, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: _AppTheme.primary, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: _AppTheme.error, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(color: _AppTheme.error, width: 1.5),
      ),
    );
  }

  Widget _buildTimeField({
    required String label,
    required TimeOfDay? value,
    required VoidCallback onTap,
    required VoidCallback onClear,
  }) {
    final display = value == null ? 'Not set' : value.format(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: _AppTheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade200, width: 1),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.access_time_rounded,
              size: 20,
              color: _AppTheme.textGrey,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Added maxLines and overflow to prevent horizontal breakage
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: _AppTheme.textGrey,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    display,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: value == null
                          ? _AppTheme.textGrey
                          : _AppTheme.textDark,
                    ),
                  ),
                ],
              ),
            ),
            if (value != null)
              InkWell(
                onTap: onClear,
                borderRadius: BorderRadius.circular(20),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: _AppTheme.textGrey,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDayPresetSelector() {
    Widget presetChip(String label, ScheduleDayPreset preset) {
      final selected = _dayPreset == preset;
      return Expanded(
        child: GestureDetector(
          onTap: () => _selectPreset(preset),
          child: Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(vertical: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? _AppTheme.primaryLight : _AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? _AppTheme.primary : Colors.grey.shade200,
                width: selected ? 1.5 : 1,
              ),
            ),
            // Wrapped in FittedBox to gracefully shrink if the screen is tight
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: selected ? _AppTheme.primary : _AppTheme.textGrey,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final customSelected = _dayPreset == ScheduleDayPreset.custom;

    return Row(
      children: [
        presetChip('M - F', ScheduleDayPreset.wholeWeek),
        presetChip('MWF', ScheduleDayPreset.mwf),
        presetChip('T/TH', ScheduleDayPreset.tth),
        Expanded(
          child: GestureDetector(
            onTap: () => _selectPreset(ScheduleDayPreset.custom),
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: customSelected
                    ? _AppTheme.primaryLight
                    : _AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: customSelected
                      ? _AppTheme.primary
                      : Colors.grey.shade200,
                  width: customSelected ? 1.5 : 1,
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Custom',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: customSelected
                        ? _AppTheme.primary
                        : _AppTheme.textGrey,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCustomDayChips() {
    const labels = {1: 'M', 2: 'T', 3: 'W', 4: 'Th', 5: 'F', 6: 'Sa', 7: 'Su'};
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: labels.entries.map((e) {
        final day = e.key;
        final selected = _selectedDays.contains(day);
        return GestureDetector(
          onTap: () => _toggleDay(day),
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? _AppTheme.primary : _AppTheme.surface,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? _AppTheme.primary : Colors.grey.shade200,
                width: 1.5,
              ),
            ),
            child: Text(
              e.value,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: selected ? Colors.white : _AppTheme.textGrey,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _AppTheme.background,
      appBar: AppBar(
        backgroundColor: _AppTheme.background,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: _AppTheme.textDark),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          isEditMode ? 'Edit Class Configurations' : 'Create New Class',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _AppTheme.textDark,
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
          children: [
            TextFormField(
              controller: _nameController,
              style: const TextStyle(fontSize: 14, color: _AppTheme.textDark),
              decoration: _buildInputDecoration(
                label: 'Section / Class Name (e.g., Diamond, Ruby)',
                icon: Icons.class_outlined,
              ),
              validator: (v) =>
                  v == null || v.isEmpty ? 'Section name is required' : null,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              isExpanded: true, // Prevents overflow if options are too long
              value: _selectedGradeLevel,
              style: const TextStyle(fontSize: 14, color: _AppTheme.textDark),
              icon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: _AppTheme.textGrey,
              ),
              decoration: _buildInputDecoration(
                label: 'Grade Level Mapping',
                icon: Icons.layers_outlined,
              ),
              items: List.generate(12, (index) => index + 1)
                  .map(
                    (grade) => DropdownMenuItem(
                      value: grade,
                      child: Text(
                        'Grade $grade',
                        style: const TextStyle(
                          fontWeight: FontWeight.w500,
                          color: _AppTheme.textDark,
                        ),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                if (val != null) setState(() => _selectedGradeLevel = val);
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _adviserController,
              style: const TextStyle(fontSize: 14, color: _AppTheme.textDark),
              decoration: _buildInputDecoration(
                label: 'Assigned Adviser Teacher (Optional)',
                icon: Icons.person_outline_rounded,
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _syController,
              style: const TextStyle(fontSize: 14, color: _AppTheme.textDark),
              decoration: _buildInputDecoration(
                label: 'School Year Reference',
                icon: Icons.date_range_rounded,
              ),
              validator: (v) => v == null || v.isEmpty
                  ? 'School year identifier is required'
                  : null,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              isExpanded: true, // Prevents overflow if a framework name is long
              value: _frameworks.any((f) => f.id == _selectedFrameworkId)
                  ? _selectedFrameworkId
                  : null,
              hint: const Text(
                'Loading frameworks…',
                style: TextStyle(fontSize: 14, color: _AppTheme.textGrey),
              ),
              icon: const Icon(
                Icons.keyboard_arrow_down_rounded,
                color: _AppTheme.textGrey,
              ),
              decoration: _buildInputDecoration(
                label: 'Grading Framework',
                icon: Icons.rule_rounded,
              ),
              items: _frameworks
                  .map(
                    (f) => DropdownMenuItem(
                      value: f.id,
                      child: Text(
                        f.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: _AppTheme.textDark),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) setState(() => _selectedFrameworkId = v);
              },
            ),
            const SizedBox(height: 24),
            const Text(
              'Class Schedule (Optional)',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _AppTheme.textDark,
              ),
            ),
            const SizedBox(height: 12),
            _buildDayPresetSelector(),
            if (_dayPreset == ScheduleDayPreset.custom) ...[
              const SizedBox(height: 12),
              _buildCustomDayChips(),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _buildTimeField(
                    label: 'Start Time',
                    value: _startTime,
                    onTap: () => _pickTime(isStart: true),
                    onClear: () => setState(() => _startTime = null),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildTimeField(
                    label: 'End Time',
                    value: _endTime,
                    onTap: () => _pickTime(isStart: false),
                    onClear: () => setState(() => _endTime = null),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Leave the time blank if this class doesn\'t run on a fixed '
              'schedule — the dashboard will show "No time set" instead of '
              'a status.',
              style: TextStyle(fontSize: 12, color: _AppTheme.textGrey),
            ),
            const SizedBox(height: 32),
            SizedBox(
              width: double.infinity,
              height: 56,
              child: ElevatedButton(
                onPressed: _saveSection,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _AppTheme.primary,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  textStyle: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(
                  isEditMode
                      ? 'Save Class Configurations'
                      : 'Create Class Block',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
