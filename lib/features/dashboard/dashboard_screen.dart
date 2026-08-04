import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
// import 'package:teacheros/features/demographics/demographic_screen.dart';
import 'package:teacheros/features/demographics/presentation/demographic_screen.dart';
import '../attendance/repository/attendance_repository.dart';
import '../class_management/class_management_screen.dart';
import '../class_management/class_roster_screen.dart';
import '../class_management/models/section_model.dart';
import '../class_management/repositories/section_repository.dart';
import '../student_sis/student_list_screen.dart';
import '../attendance/attendance_records_screen.dart';
import '../grading/gradebook_screen.dart';
import '../assessment/question_bank_screen.dart';
import '../calendar/school_calendar_screen.dart';
import '../assignments/assignment_dashboard_screen.dart';
import '../toolkit/random_student_picker_screen.dart';
import '../settings/screens/settings_screen.dart';
import '../calendar/repository/calendar_repository.dart';
import '../assignments/legacy_assignments_screen.dart';
import '../omr/answer_key_sheet_list_screen.dart';
import '../licensing/license_service.dart';
import '../licensing/license_required_dialog.dart';
import '../licensing/offline_lock_screen.dart';
import '../lesson_planner/presentation/form/lesson_planner_form_screen.dart';
import '../lesson_planner/presentation/form/lesson_planner_entry.dart';
import 'package:teacheros/ai/generation/llm_runner.dart';
import 'package:teacheros/ai/ai_service.dart';
import 'package:teacheros/ai/ai_test_screen.dart';
import '../question_builder/presentation/lesson_question_gen_screen.dart';
import '../question_builder/presentation/question_list_screen.dart';

// ─── Updated Brand Palette (Pastels) ──────────────────────────────────────────
class _Brand {
  static const greenSurf = Color(0xFFEAF5EF);
  static const greenText = Color(0xFF1D7846);

  static const redSurf = Color(0xFFFCEFEF);
  static const redText = Color(0xFFBD3838);

  static const blueSurf = Color(0xFFF2F4FB);
  static const blueText = Color(0xFF3358A6);

  static const purpleSurf = Color(0xFFF3EFFF);
  static const purpleText = Color(0xFF6B4EE6);

  static const amberSurf = Color(0xFFFFF7E6);
  static const amberText = Color(0xFFD97706);

  static const graySurf = Color(0xFFF1EFE8);
  static const grayText = Color(0xFF444441);

  static const textPrimary = Color(0xFF2C3241);
  static const textSecondary = Color(0xFF7A8294);
  static const background = Color(0xFFF9FAFB); // Slightly off-white for depth
}
// ─────────────────────────────────────────────────────────────────────────────

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with RestorationMixin<DashboardScreen>, TickerProviderStateMixin {
  final RestorableString _dashboardScreen = RestorableString('');
  final _attendanceRepo = AttendanceRepository();
  int _presentCount = 0;
  int _absentCount = 0;
  bool _loading = true;

  final _sectionRepo = SectionRepository();
  List<Section> _todaysSections = [];
  bool _sectionsLoading = true;

  DateTime _currentDate = DateTime.now();
  final OnDeviceLlmRunner _aiTestRunner = LlamaCppLlmRunner();

  bool _showAllActions = false;

  @override
  String? get restorationId => 'dashboard_screen';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_dashboardScreen, 'dashboard_screen');
  }

  @override
  void initState() {
    super.initState();
    _fetchStats();
    _loadSections();
    LicenseService.instance.load();
    LicenseService.instance.addListener(_onLicenseChanged);
  }

  @override
  void dispose() {
    LicenseService.instance.removeListener(_onLicenseChanged);
    _aiTestRunner.unloadModel();
    super.dispose();
  }

  void _onLicenseChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadSections() async {
    try {
      final sections = await _sectionRepo.getActiveSectionsSortedByTime();
      // Only keep classes actually scheduled for today's weekday. A class
      // with no days set (scheduleDays empty) is unrestricted and always
      // passes -- that's what keeps pre-existing classes showing up daily
      // until a teacher sets Whole Week / MWF / T-TH / Custom on them.
      final weekday = _currentDate.weekday;
      final scheduled = sections
          .where((s) => s.isScheduledOn(weekday))
          .toList();
      if (mounted) {
        setState(() {
          _todaysSections = scheduled;
          _sectionsLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading sections for dashboard: $e');
      if (mounted) setState(() => _sectionsLoading = false);
    }
  }

  Future<void> _fetchStats() async {
    final targetDateStr = _currentDate.toIso8601String().split('T')[0];
    try {
      final stats = await _attendanceRepo.getDailyAttendanceStats(
        targetDateStr,
      );
      if (mounted) {
        setState(() {
          _presentCount = stats['PRESENT'] ?? 0;
          _absentCount = stats['ABSENT'] ?? 0;
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('Error loading dashboard metrics: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  List<_QAItem> get _quickAccessItems => [
    _QAItem(
      title: 'Students',
      icon: Icons.groups_outlined,
      iconBg: _Brand.blueSurf,
      iconColor: _Brand.blueText,
      screen: const StudentListScreen(),
    ),
    _QAItem(
      title: 'AI Quiz',
      icon: Icons.psychology_outlined,
      iconBg: _Brand.purpleSurf,
      iconColor: _Brand.purpleText,
      // screen: GeneratedQuestionsListPage(runner: _aiTestRunner),
      screen: QuizListScreen(runner: _aiTestRunner),
    ),
    _QAItem(
      title: 'Lesson Plan',
      icon: Icons.edit_note_outlined,
      iconBg: _Brand.blueSurf,
      iconColor: const Color(0xFF2563EB),
      screen: const LessonPlannerEntry(),
      feature: 'lesson_planner',
    ),
    _QAItem(
      title: 'Grades',
      icon: Icons.analytics_outlined,
      iconBg: _Brand.amberSurf,
      iconColor: _Brand.amberText,
      screen: const GradebookScreen(),
      feature: 'gradebook',
    ),
    _QAItem(
      title: 'Classes',
      icon: Icons.school_outlined,
      iconBg: _Brand.amberSurf,
      iconColor: _Brand.amberText,
      screen: const ClassManagementScreen(),
    ),
    _QAItem(
      title: 'Attendance',
      icon: Icons.fact_check_outlined,
      iconBg: _Brand.greenSurf,
      iconColor: _Brand.greenText,
      screen: const AttendanceRecordsScreen(),
    ),
    _QAItem(
      title: 'Assessments',
      icon: Icons.task_outlined,
      iconBg: _Brand.redSurf,
      iconColor: _Brand.redText,
      screen: const QuestionBankScreen(),
      feature: 'assessment',
    ),
    _QAItem(
      title: 'Scanner',
      icon: Icons.document_scanner_outlined,
      iconBg: _Brand.greenSurf,
      iconColor: _Brand.greenText,
      screen: const AnswerKeySheetListScreen(),
      feature: 'omr',
    ),
    _QAItem(
      title: 'Calendar',
      icon: Icons.edit_calendar_outlined,
      iconBg: _Brand.blueSurf,
      iconColor: _Brand.blueText,
      screen: const SchoolCalendarScreen(),
      feature: 'calendar',
    ),
    _QAItem(
      title: 'Picker',
      icon: Icons.touch_app_outlined,
      iconBg: _Brand.greenSurf,
      iconColor: _Brand.greenText,
      screen: const RandomStudentPickerScreen(),
    ),
    _QAItem(
      title: 'Demographics',
      icon: Icons.donut_large_outlined,
      iconBg: _Brand.purpleSurf,
      iconColor: _Brand.purpleText,
      screen: const StudentDemographicsScreen(),
    ),
    _QAItem(
      title: 'Settings',
      icon: Icons.tune_outlined,
      iconBg: _Brand.graySurf,
      iconColor: _Brand.grayText,
      screen: const SettingsScreen(),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    if (LicenseService.instance.isOfflineLocked) {
      return const OfflineLockScreen();
    }

    if (_loading) {
      return const Scaffold(
        backgroundColor: _Brand.background,
        body: Center(child: CircularProgressIndicator(color: _Brand.greenText)),
      );
    }

    return Scaffold(
      backgroundColor: _Brand.background,
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            setState(() => _currentDate = DateTime.now());
            await _fetchStats();
            await _loadSections();
          },
          color: _Brand.greenText,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(),
                const SizedBox(height: 28),
                _buildStatsRow(),
                const SizedBox(height: 36),
                _buildSectionTitle(
                  'Quick Actions',
                  actionText: _showAllActions ? 'View less' : 'View all',
                  actionColor: const Color(0xFF2563EB),
                  onActionTap: () =>
                      setState(() => _showAllActions = !_showAllActions),
                ),
                const SizedBox(height: 20),
                _buildQuickActionsList(),
                const SizedBox(height: 36),
                _buildSectionTitle('Today\'s Classes'),
                const SizedBox(height: 20),
                _buildTodayClassesList(),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final String dateLabel = DateFormat('MMMM d, yyyy').format(_currentDate);

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RichText(
              text: const TextSpan(
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: _Brand.textPrimary,
                  fontFamily: 'Roboto',
                ),
                children: [
                  TextSpan(text: 'teach'),
                  TextSpan(
                    text: 'OS',
                    style: TextStyle(
                      color: Color(0xFF2563EB),
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Today • $dateLabel',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: _Brand.textSecondary,
              ),
            ),
          ],
        ),
        Material(
          color: Colors.white,
          shape: const CircleBorder(),
          elevation: 2,
          shadowColor: Colors.black.withOpacity(0.05),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('No new notifications')),
            ),
            child: Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.grey.shade100),
              ),
              child: const Icon(
                Icons.notifications_outlined,
                color: _Brand.textPrimary,
                size: 24,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatsRow() {
    return Row(
      children: [
        Expanded(
          child: _statCard(
            'Present',
            '$_presentCount',
            _Brand.greenSurf,
            _Brand.greenText,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _statCard(
            'Absent',
            '$_absentCount',
            _Brand.redSurf,
            _Brand.redText,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: _statCard(
            'Classes',
            _sectionsLoading ? '-' : '${_todaysSections.length}',
            _Brand.blueSurf,
            _Brand.blueText,
          ),
        ),
      ],
    );
  }

  Widget _statCard(String label, String value, Color bg, Color text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: bg.withOpacity(0.4),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: text.withOpacity(0.85),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.w800,
              color: text,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionTitle(
    String title, {
    String? actionText,
    Color? actionColor,
    VoidCallback? onActionTap,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: _Brand.textPrimary,
            letterSpacing: -0.3,
          ),
        ),
        if (actionText != null && onActionTap != null)
          GestureDetector(
            onTap: onActionTap,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 2.0),
              child: Text(
                actionText,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: actionColor ?? const Color(0xFF2563EB),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildQuickActionsList() {
    final allItems = _quickAccessItems;
    final itemsToDisplay = _showAllActions
        ? allItems
        : allItems.take(4).toList();

    return AnimatedSize(
      duration: const Duration(milliseconds: 350),
      curve: Curves.fastOutSlowIn,
      alignment: Alignment.topCenter,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(
          spacing: 12,
          runSpacing: 24,
          alignment: WrapAlignment.start,
          children: itemsToDisplay.map((item) {
            return LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth =
                    (MediaQuery.of(context).size.width - 48 - 36) / 4;
                return SizedBox(
                  width: itemWidth,
                  child: _buildQuickActionCard(item),
                );
              },
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildQuickActionCard(_QAItem item) {
    return Column(
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => item.screen),
            ),
            child: Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                color: item.iconBg,
                borderRadius: BorderRadius.circular(18),
                boxShadow: [
                  BoxShadow(
                    color: item.iconBg.withOpacity(0.5),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(item.icon, color: item.iconColor, size: 30),
            ),
          ),
        ),
        const SizedBox(height: 10),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            item.title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _Brand.textPrimary,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTodayClassesList() {
    if (_sectionsLoading)
      return const Center(child: CircularProgressIndicator());
    if (_todaysSections.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: const Text(
          'No classes scheduled for today.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _Brand.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.grey.shade100),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 12,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _todaysSections.length,
          separatorBuilder: (context, index) => Divider(
            height: 1,
            thickness: 1,
            color: Colors.grey.shade100,
            indent: 20,
            endIndent: 20,
          ),
          itemBuilder: (context, index) =>
              _buildClassListItem(_todaysSections[index]),
        ),
      ),
    );
  }

  Widget _buildClassListItem(Section section) {
    final status = section.scheduleStatus;
    final timeLabel = _formatTimeRange(section.startTime, section.endTime);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ClassRosterScreen(section: section),
            ),
          ).then((_) => _loadSections());
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 18.0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                width: 4,
                height: 48,
                decoration: BoxDecoration(
                  color: _statusVisual(status).text,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Grade ${section.gradeLevel} - ${section.name}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: _Brand.textPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(
                          Icons.schedule_outlined,
                          size: 14,
                          color: _Brand.textSecondary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          timeLabel,
                          style: const TextStyle(
                            fontSize: 13,
                            color: _Brand.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                    ),
                  ],
                ),
              ),
              _statusPill(status),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTimeRange(String? start, String? end) {
    if (start == null || end == null) return 'No time set';
    return '${_formatHHmmTo12Hour(start)} - ${_formatHHmmTo12Hour(end)}';
  }

  String _formatHHmmTo12Hour(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return hhmm;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = int.tryParse(parts[1]) ?? 0;
    final period = h >= 12 ? 'PM' : 'AM';
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:${m.toString().padLeft(2, '0')} $period';
  }

  /// Label + colors for each [ScheduleStatus]. Shared by the pill and the
  /// list item's left accent bar so they never disagree. This used to only
  /// branch on inProgress-vs-not, which silently mislabeled Ended and
  /// No-time-set classes as "Upcoming" -- defeating the point of having a
  /// distinct default indicator for classes with no schedule set.
  _StatusVisual _statusVisual(ScheduleStatus status) {
    switch (status) {
      case ScheduleStatus.inProgress:
        return _StatusVisual('In Progress', _Brand.greenSurf, _Brand.greenText);
      case ScheduleStatus.upcoming:
        return _StatusVisual('Upcoming', _Brand.purpleSurf, _Brand.purpleText);
      case ScheduleStatus.ended:
        return _StatusVisual(
          'Ended',
          Colors.grey.shade100,
          _Brand.textSecondary,
        );
      case ScheduleStatus.noSchedule:
        return _StatusVisual('No time set', _Brand.amberSurf, _Brand.amberText);
    }
  }

  Widget _statusPill(ScheduleStatus status) {
    final visual = _statusVisual(status);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: visual.bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        visual.label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: visual.text,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _StatusVisual {
  final String label;
  final Color bg;
  final Color text;

  const _StatusVisual(this.label, this.bg, this.text);
}

class _QAItem {
  final String title;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final Widget screen;
  final String? feature;

  const _QAItem({
    required this.title,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.screen,
    this.feature,
  });
}
