import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../attendance/repository/attendance_repository.dart';
import 'models/section_model.dart';

// ─── Reference Design Palette ────────────────────────────────────────────────
class _AppTheme {
  static const primary = Color(0xFF2563EB); // Primary Indigo/Purple
  static const primaryLight = Color(0xFFEEECFF);

  static const background = Color(0xFFF8F9FB);
  static const surface = Colors.white;

  static const textDark = Color(0xFF1E293B);
  static const textGrey = Color(0xFF64748B);

  static const presentBg = Color(0xFFF0FDF4);
  static const presentText = Color(0xFF22C55E);

  static const absentBg = Color(0xFFFEF2F2);
  static const absentText = Color(0xFFEF4444);
}
// ─────────────────────────────────────────────────────────────────────────────

class ClassAttendanceScreen extends StatefulWidget {
  final Section section;

  const ClassAttendanceScreen({super.key, required this.section});

  @override
  State<ClassAttendanceScreen> createState() => _ClassAttendanceScreenState();
}

class _ClassAttendanceScreenState extends State<ClassAttendanceScreen>
    with RestorationMixin<ClassAttendanceScreen> {
  final RestorableString _classAttendanceScreen = RestorableString('');
  final _attendanceRepo = AttendanceRepository();
  DateTime _selectedDate = DateTime.now();

  final Map<int, String> _localAttendanceState = {};
  final Map<int, String> _studentNames = {};

  final List<int> _maleStudentIds = [];
  final List<int> _femaleStudentIds = [];

  String _activeFilter = 'All'; // Matches the pill tabs in the design

  bool _isLoading = true;
  bool _hasExistingData = false;

  @override
  String? get restorationId => 'class_attendance_screen';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_classAttendanceScreen, 'class_attendance_screen');
  }

  @override
  void initState() {
    super.initState();
    _loadClassRoster();
  }

  void _loadClassRoster() async {
    setState(() => _isLoading = true);
    _localAttendanceState.clear();
    _studentNames.clear();
    _maleStudentIds.clear();
    _femaleStudentIds.clear();

    final dateKey = _selectedDate.toIso8601String().split('T')[0];

    try {
      final dbData = await _attendanceRepo.getSectionAttendanceRoster(
        widget.section.id,
        dateKey,
      );

      bool historicalRecordsFound = false;
      for (var row in dbData) {
        final int studentId = row['student_id'] as int;
        final existingStatus = row['status'] as String?;

        _studentNames[studentId] =
            row['full_name'] as String? ?? 'Unknown Student';

        dynamic rawGenderValue = row['gender'] ?? row['sex'];
        final String rawGender = (rawGenderValue?.toString() ?? '')
            .trim()
            .toUpperCase();

        if (['FEMALE', 'F', '2', '0'].contains(rawGender)) {
          _femaleStudentIds.add(studentId);
        } else {
          _maleStudentIds.add(studentId);
        }

        if (existingStatus != null) {
          historicalRecordsFound = true;
          _localAttendanceState[studentId] = existingStatus;
        } else {
          _localAttendanceState[studentId] = 'PRESENT';
        }
      }

      setState(() {
        _hasExistingData = historicalRecordsFound;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint("Failed to load class roster: $e");
      setState(() => _isLoading = false);
    }
  }

  void _commitToDatabase() async {
    final dateKey = _selectedDate.toIso8601String().split('T')[0];

    List<Map<String, dynamic>> recordsToSave = [];
    _localAttendanceState.forEach((studentId, status) {
      recordsToSave.add({
        'id': 'ATT_${studentId}_SEC_${widget.section.id}_$dateKey',
        'student_id': studentId,
        'date': dateKey,
        'status': status,
      });
    });

    try {
      await _attendanceRepo.saveClassAttendance(
        sectionId: widget.section.id,
        date: dateKey,
        studentStatuses: recordsToSave,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Attendance saved successfully.'),
            backgroundColor: _AppTheme.primary,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
          ),
        );
        _loadClassRoster();
      }
    } catch (e) {
      debugPrint("Database write failed: $e");
    }
  }

  int get _presentCount =>
      _localAttendanceState.values.where((s) => s == 'PRESENT').length;
  int get _absentCount =>
      _localAttendanceState.values.where((s) => s == 'ABSENT').length;

  List<int> get _displayedStudents {
    List<int> all = [..._maleStudentIds, ..._femaleStudentIds];
    if (_activeFilter == 'Male') return _maleStudentIds;
    if (_activeFilter == 'Female') return _femaleStudentIds;
    return all;
  }

  @override
  Widget build(BuildContext context) {
    String formattedDate = DateFormat('MMMM d, yyyy').format(_selectedDate);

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
        title: const Text(
          'Attendance',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _AppTheme.textDark,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.more_vert, color: _AppTheme.textDark),
            onPressed: () {},
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: _AppTheme.primary),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Grade ${widget.section.gradeLevel} - ${widget.section.name}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: _AppTheme.textDark,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            '$formattedDate • 8:00 AM', // Simulated time matching design
                            style: const TextStyle(
                              fontSize: 13,
                              color: _AppTheme.textGrey,
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: _selectedDate,
                                firstDate: DateTime(2025),
                                lastDate: DateTime(2030),
                              );
                              if (picked != null) {
                                setState(() => _selectedDate = picked);
                                _loadClassRoster();
                              }
                            },
                            child: const Icon(
                              Icons.calendar_today,
                              size: 16,
                              color: _AppTheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Top Summary Cards
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      _buildSummaryCard(
                        'Present',
                        _presentCount.toString(),
                        _AppTheme.presentBg,
                        _AppTheme.presentText,
                      ),
                      const SizedBox(width: 12),
                      _buildSummaryCard(
                        'Absent',
                        _absentCount.toString(),
                        _AppTheme.absentBg,
                        _AppTheme.absentText,
                      ),
                    ],
                  ),
                ),

                // Pill Tabs
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      _buildPillTab('All'),
                      _buildPillTab('Male'),
                      _buildPillTab('Female'),
                    ],
                  ),
                ),

                const SizedBox(height: 8),

                // Student List
                Expanded(
                  child: Container(
                    decoration: const BoxDecoration(
                      color: _AppTheme.surface,
                      borderRadius: BorderRadius.only(
                        topLeft: Radius.circular(24),
                        topRight: Radius.circular(24),
                      ),
                    ),
                    child: ListView.builder(
                      padding: const EdgeInsets.fromLTRB(24, 24, 24, 100),
                      itemCount: _displayedStudents.length,
                      itemBuilder: (context, index) {
                        final studentId = _displayedStudents[index];
                        final name = _studentNames[studentId] ?? 'Unknown';
                        final status =
                            _localAttendanceState[studentId] ?? 'PRESENT';

                        return Padding(
                          padding: const EdgeInsets.only(bottom: 20),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 24,
                                child: Text(
                                  '${index + 1}',
                                  style: const TextStyle(
                                    color: _AppTheme.textGrey,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  name,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: _AppTheme.textDark,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              Row(
                                children: [
                                  _buildStatusIcon(
                                    isActive: status == 'PRESENT',
                                    icon: Icons.check_circle,
                                    color: _AppTheme.presentText,
                                    onTap: () => setState(
                                      () => _localAttendanceState[studentId] =
                                          'PRESENT',
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  _buildStatusIcon(
                                    isActive: status == 'ABSENT',
                                    icon: Icons.cancel,
                                    color: _AppTheme.absentText,
                                    onTap: () => setState(
                                      () => _localAttendanceState[studentId] =
                                          'ABSENT',
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            onPressed: _commitToDatabase,
            style: ElevatedButton.styleFrom(
              backgroundColor: _AppTheme.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              elevation: 0,
            ),
            child: const Text(
              'Save Attendance',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryCard(
    String label,
    String value,
    Color bgColor,
    Color textColor,
  ) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: textColor.withOpacity(0.8),
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                color: textColor,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPillTab(String title) {
    final isSelected = _activeFilter == title;
    return GestureDetector(
      onTap: () => setState(() => _activeFilter = title),
      child: Container(
        margin: const EdgeInsets.only(right: 12),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? _AppTheme.primary : _AppTheme.surface,
          borderRadius: BorderRadius.circular(20),
          border: isSelected ? null : Border.all(color: Colors.grey.shade200),
        ),
        child: Text(
          title,
          style: TextStyle(
            color: isSelected ? Colors.white : _AppTheme.textGrey,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  Widget _buildStatusIcon({
    required bool isActive,
    required IconData icon,
    required Color color,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Icon(
        icon,
        size: 24,
        color: isActive ? color : Colors.grey.shade300,
      ),
    );
  }
}
