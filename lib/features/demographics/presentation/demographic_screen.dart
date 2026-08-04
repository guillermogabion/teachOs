import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import '../../attendance/repository/attendance_repository.dart';
import '../data/teacher_insights_repository.dart';
import 'dart:math' as math;

// ─── Unified Brand Palette ───────────────────────────────────────────────────
class _Brand {
  static const primaryDark = Color(0xFF5352ED);
  static const primaryMid = Color(0xFF4F46E5);
  static const primary = Color(0xFF5A52FF);
  static const primarySurf = Color(0xFFEEEDFE);
  static const charcoal = Color(0xFF1F2937);
  static const mutedText = Color(0xFF6B7280);
  static const bgSurface = Color(0xFFF9FAFB);
  static const emerald = Color(0xFF10B981);
  static const emeraldSurf = Color(0xFFD1FAE5);
  static const redText = Color(0xFFDC2626);
  static const redSurf = Color(0xFFFEE2E2);
  static const blueAccent = Color(0xFF2563EB);
  static const pinkAccent = Color(0xFFEC4899);
  static const blueSurf = Color(0xFFDBEAFE);
}

class StudentDemographicsScreen extends StatefulWidget {
  const StudentDemographicsScreen({super.key});

  @override
  State<StudentDemographicsScreen> createState() =>
      _StudentDemographicsScreenState();
}

class _StudentDemographicsScreenState extends State<StudentDemographicsScreen>
    with RestorationMixin<StudentDemographicsScreen> {
  final RestorableString _demographicsScreen = RestorableString('');
  final _attendanceRepo = AttendanceRepository();
  final _insightsRepo = TeacherInsightsRepository();
  bool _isLoading = true;

  // Integrated Metric States
  int _totalEnrolled = 0;
  int _males = 0;
  int _females = 0;
  List<Map<String, dynamic>> _classMetrics = [];

  // Students: enrolled-distribution (active class + active school year)
  Map<String, int> _enrollmentDistribution = {
    'total': 0,
    'males': 0,
    'females': 0,
  };

  // Attendance
  double _monthlyAttendanceRate = 0;
  List<Map<String, dynamic>> _attendanceTrend = [];
  List<Map<String, dynamic>> _chronicAbsentees = [];

  // Assessment
  Map<String, dynamic> _assessmentStats = {
    'average': 0.0,
    'highest': 0.0,
    'lowest': 0.0,
    'distribution': <int>[0, 0, 0, 0, 0],
  };

  // Teacher Planner + AI
  Map<String, int> _lessonPlannerStats = {
    'lessonsPlanned': 0,
    'completedLessons': 0,
  };
  Map<String, int> _aiStats = {
    'lessonPlansGenerated': 0,
    'quizzesGenerated': 0,
  };

  // Active Cross-Filter Targets
  String _selectedGender = 'All';
  String _selectedSchoolYear = 'All';
  DateTime? _selectedDate = DateTime.now();
  String _selectedMonth = 'All';
  String _selectedYear = 'All';

  final List<Map<String, String>> _monthsList = [
    {'value': 'All', 'label': 'All Months'},
    {'value': '01', 'label': 'January'},
    {'value': '02', 'label': 'February'},
    {'value': '03', 'label': 'March'},
    {'value': '04', 'label': 'April'},
    {'value': '05', 'label': 'May'},
    {'value': '06', 'label': 'June'},
    {'value': '07', 'label': 'July'},
    {'value': '08', 'label': 'August'},
    {'value': '09', 'label': 'September'},
    {'value': '10', 'label': 'October'},
    {'value': '11', 'label': 'November'},
    {'value': '12', 'label': 'December'},
  ];

  @override
  String? get restorationId => 'demographics_screen';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_demographicsScreen, 'demographics_screen');
  }

  @override
  void initState() {
    super.initState();
    _fetchUnifiedAnalytics();
  }

  Future<void> _fetchUnifiedAnalytics() async {
    setState(() => _isLoading = true);

    String? formattedDate = _selectedDate != null
        ? DateFormat('yyyy-MM-dd').format(_selectedDate!)
        : null;

    // Default values
    Map<String, dynamic> data = {};
    Map<String, int> enrollmentDistribution = {
      'total': 0,
      'males': 0,
      'females': 0,
    };
    double monthlyRate = 0;
    List<Map<String, dynamic>> trend = [];
    List<Map<String, dynamic>> absentees = [];
    Map<String, dynamic> assessment = {};
    Map<String, int> plannerStats = {
      'lessonsPlanned': 0,
      'completedLessons': 0,
    };
    Map<String, int> aiStats = {
      'lessonPlansGenerated': 0,
      'quizzesGenerated': 0,
    };

    try {
      data = await _attendanceRepo.getAdvancedAnalytics(
        schoolYear: _selectedSchoolYear,
        gender: _selectedGender,
        targetDate: formattedDate,
        targetMonth: _selectedMonth == 'All' ? null : _selectedMonth,
        targetYear: _selectedYear == 'All' ? null : _selectedYear,
      );
    } catch (e) {
      debugPrint("Advanced analytics failed: $e");
    }

    try {
      enrollmentDistribution = await _attendanceRepo
          .getEnrollmentGenderDistribution();
    } catch (e) {
      debugPrint("Enrollment distribution failed: $e");
    }

    try {
      monthlyRate = await _attendanceRepo.getMonthlyAttendanceRate(
        month: _selectedMonth == 'All' ? null : _selectedMonth,
        year: _selectedYear == 'All' ? null : _selectedYear,
      );
    } catch (e) {
      debugPrint("Monthly attendance failed: $e");
    }

    try {
      trend = await _attendanceRepo.getAttendanceTrend();
    } catch (e) {
      debugPrint("Attendance trend failed: $e");
    }

    try {
      absentees = await _attendanceRepo.getChronicAbsentees();

      debugPrint("Chronic absentees:");
      debugPrint(absentees.toString());
      debugPrint("Count: ${absentees.length}");
    } catch (e) {
      debugPrint("Chronic absentee query failed: $e");
    }

    try {
      assessment = await _insightsRepo.getAssessmentStats();
    } catch (e) {
      debugPrint("Assessment failed: $e");
    }

    try {
      plannerStats = await _insightsRepo.getLessonPlannerStats();
    } catch (e) {
      debugPrint("Planner failed: $e");
    }

    try {
      aiStats = await _insightsRepo.getAiGenerationStats();
    } catch (e) {
      debugPrint("AI stats failed: $e");
    }

    if (!mounted) return;

    setState(() {
      _totalEnrolled = data['totalEnrolled'] ?? 0;
      _males = data['males'] ?? 0;
      _females = data['females'] ?? 0;
      _classMetrics = List<Map<String, dynamic>>.from(data['classes'] ?? []);

      _enrollmentDistribution = enrollmentDistribution;
      _monthlyAttendanceRate = monthlyRate;
      _attendanceTrend = trend;
      _chronicAbsentees = absentees;
      _assessmentStats = assessment;
      _lessonPlannerStats = plannerStats;
      _aiStats = aiStats;

      _isLoading = false;
    });
  }

  // --- UI CONSTANTS ---
  final _borderRadius = BorderRadius.circular(20);
  final _inputDecoration = InputDecoration(
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: Colors.grey.shade200, width: 1),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: Colors.grey.shade200, width: 1),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: _Brand.primary, width: 1.5),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    labelStyle: const TextStyle(fontSize: 13, color: _Brand.mutedText),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _Brand.bgSurface,
      appBar: AppBar(
        title: const Text(
          'Analytics & Insights',
          style: TextStyle(fontWeight: FontWeight.w800, color: _Brand.charcoal),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: _Brand.primary),
            )
          : RefreshIndicator(
              color: _Brand.primary,
              backgroundColor: Colors.white,
              onRefresh: _fetchUnifiedAnalytics,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(18),
                children: [
                  _buildControlFilteringMatrix(),
                  const SizedBox(height: 24),
                  _buildStudentsSection(),
                  const SizedBox(height: 32),
                  _buildAttendanceSection(),
                  const SizedBox(height: 32),
                  _buildAssessmentSection(),
                  const SizedBox(height: 32),
                  _buildTeacherPlannerSection(),
                  const SizedBox(height: 32),
                  _buildAiSection(),
                  const SizedBox(height: 32),
                  _buildClassDistributionBarChart(),
                  const SizedBox(height: 40),
                ],
              ),
            ),
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 18, color: _Brand.primaryDark),
          const SizedBox(width: 8),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 15,
              color: _Brand.charcoal,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildControlFilteringMatrix() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: _borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade100),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: true,
          iconColor: _Brand.primaryDark,
          collapsedIconColor: _Brand.mutedText,
          title: const Text(
            "Filter Parameters",
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: _Brand.charcoal,
              fontSize: 15,
            ),
          ),
          leading: Container(
            padding: const EdgeInsets.all(8),
            decoration: const BoxDecoration(
              color: _Brand.primarySurf,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.tune_rounded,
              color: _Brand.primaryDark,
              size: 20,
            ),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedGender,
                    decoration: _inputDecoration.copyWith(labelText: 'Gender'),
                    style: const TextStyle(
                      color: _Brand.charcoal,
                      fontWeight: FontWeight.w600,
                    ),
                    items: ['All', 'Male', 'Female']
                        .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                        .toList(),
                    onChanged: (val) => setState(() {
                      _selectedGender = val!;
                      _fetchUnifiedAnalytics();
                    }),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedSchoolYear,
                    decoration: _inputDecoration.copyWith(
                      labelText: 'School Year',
                    ),
                    style: const TextStyle(
                      color: _Brand.charcoal,
                      fontWeight: FontWeight.w600,
                    ),
                    items: ['All', '2024-2025', '2025-2026']
                        .map(
                          (sy) => DropdownMenuItem(value: sy, child: Text(sy)),
                        )
                        .toList(),
                    onChanged: (val) => setState(() {
                      _selectedSchoolYear = val!;
                      _fetchUnifiedAnalytics();
                    }),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedMonth,
                    decoration: _inputDecoration.copyWith(labelText: 'Month'),
                    style: const TextStyle(
                      color: _Brand.charcoal,
                      fontWeight: FontWeight.w600,
                    ),
                    items: _monthsList
                        .map(
                          (m) => DropdownMenuItem(
                            value: m['value'],
                            child: Text(m['label']!),
                          ),
                        )
                        .toList(),
                    onChanged: (val) => setState(() {
                      _selectedMonth = val!;
                      _selectedDate = null;
                      _fetchUnifiedAnalytics();
                    }),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _selectedYear,
                    decoration: _inputDecoration.copyWith(labelText: 'Year'),
                    style: const TextStyle(
                      color: _Brand.charcoal,
                      fontWeight: FontWeight.w600,
                    ),
                    items: ['All', '2025', '2026']
                        .map((y) => DropdownMenuItem(value: y, child: Text(y)))
                        .toList(),
                    onChanged: (val) => setState(() {
                      _selectedYear = val!;
                      _selectedDate = null;
                      _fetchUnifiedAnalytics();
                    }),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Students ───────────────────────────────────────────────────────────────

  Widget _buildStudentsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Students', Icons.groups_rounded),
        _buildDemographicSummaryCard(),
        const SizedBox(height: 16),
        _buildEnrollmentDistributionChart(),
      ],
    );
  }

  Widget _buildMetricTile({
    required String title,
    required String value,
    required Color color,
    required Color surfaceColor,
    required IconData icon,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: _borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade100),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: surfaceColor,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(height: 16),
          Text(
            value,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
              color: _Brand.charcoal,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _Brand.mutedText,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDemographicSummaryCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: _Brand.primaryDark,
        borderRadius: _borderRadius,
        boxShadow: [
          BoxShadow(
            color: _Brand.primaryDark.withOpacity(0.3),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.groups_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'Enrollment Overview',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: Colors.white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildStatSubColumn(
                'Total Students',
                '$_totalEnrolled',
                Colors.white,
                isHero: true,
              ),
              Container(
                width: 1,
                height: 40,
                color: Colors.white.withOpacity(0.2),
              ),
              _buildStatSubColumn('Males', '$_males', _Brand.blueSurf),
              Container(
                width: 1,
                height: 40,
                color: Colors.white.withOpacity(0.2),
              ),
              _buildStatSubColumn(
                'Females',
                '$_females',
                const Color(0xFFFBCFE8),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatSubColumn(
    String label,
    String value,
    Color color, {
    bool isHero = false,
  }) {
    return Column(
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: isHero ? 28 : 22,
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: Colors.white.withOpacity(0.8),
          ),
        ),
      ],
    );
  }

  Widget _buildEnrollmentDistributionChart() {
    final males = _enrollmentDistribution['males'] ?? 0;
    final females = _enrollmentDistribution['females'] ?? 0;
    final total = _enrollmentDistribution['total'] ?? 0;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: _borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade100),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enrolled Students Distribution',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: _Brand.charcoal,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Students with an active class in the current school year',
              style: TextStyle(fontSize: 12, color: _Brand.mutedText),
            ),
            const SizedBox(height: 32),
            SizedBox(
              height: 180,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  PieChart(
                    PieChartData(
                      sectionsSpace: 4,
                      centerSpaceRadius: 55,
                      startDegreeOffset: -90,
                      sections: [
                        PieChartSectionData(
                          color: _Brand.blueAccent,
                          value: males.toDouble(),
                          title: males > 0 ? '$males' : '',
                          titleStyle: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                          radius: 35,
                        ),
                        PieChartSectionData(
                          color: _Brand.pinkAccent,
                          value: females.toDouble(),
                          title: females > 0 ? '$females' : '',
                          titleStyle: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                          radius: 35,
                        ),
                      ],
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$total',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          color: _Brand.charcoal,
                        ),
                      ),
                      const Text(
                        'Enrolled',
                        style: TextStyle(
                          fontSize: 12,
                          color: _Brand.mutedText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _buildLegendItem('Male', _Brand.blueAccent),
                const SizedBox(width: 24),
                _buildLegendItem('Female', _Brand.pinkAccent),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(shape: BoxShape.circle, color: color),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: _Brand.charcoal,
          ),
        ),
      ],
    );
  }

  // ── Attendance ─────────────────────────────────────────────────────────────

  Widget _buildAttendanceSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Attendance', Icons.fact_check_rounded),
        _buildMetricTile(
          title: 'Monthly Attendance Rate',
          value: '${_monthlyAttendanceRate.toStringAsFixed(1)}%',
          color: _Brand.emerald,
          surfaceColor: _Brand.emeraldSurf,
          icon: Icons.event_available_rounded,
        ),
        const SizedBox(height: 16),
        _buildAttendanceTrendChart(),
        const SizedBox(height: 16),
        _buildChronicAbsenteesCard(),
      ],
    );
  }

  Widget _buildAttendanceTrendChart() {
    const maxRate = 100.0;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: _borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade100),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Attendance Trend',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: _Brand.charcoal,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Monthly attendance rate, most recent months',
              style: TextStyle(fontSize: 12, color: _Brand.mutedText),
            ),
            const SizedBox(height: 32),
            if (_attendanceTrend.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: Text(
                    'No attendance data yet',
                    style: TextStyle(color: _Brand.mutedText),
                  ),
                ),
              )
            else
              SizedBox(
                height: 220,
                child: BarChart(
                  BarChartData(
                    maxY: maxRate,
                    alignment: BarChartAlignment.spaceAround,
                    barTouchData: BarTouchData(
                      enabled: true,
                      touchTooltipData: BarTouchTooltipData(
                        tooltipBgColor: _Brand.charcoal.withOpacity(0.9),
                        getTooltipItem: (group, groupIndex, rod, rodIndex) {
                          final month =
                              _attendanceTrend[group.x.toInt()]['month'];
                          return BarTooltipItem(
                            '$month\n',
                            const TextStyle(
                              color: Colors.white70,
                              fontSize: 10,
                            ),
                            children: [
                              TextSpan(
                                text: '${rod.toY.toStringAsFixed(1)}%',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                    barGroups: List.generate(_attendanceTrend.length, (index) {
                      final rate = (_attendanceTrend[index]['rate'] as num)
                          .toDouble();
                      return BarChartGroupData(
                        x: index,
                        barRods: [
                          BarChartRodData(
                            toY: rate,
                            gradient: const LinearGradient(
                              colors: [_Brand.primary, _Brand.primaryDark],
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                            ),
                            width: 22,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ],
                      );
                    }),
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: false,
                      horizontalInterval: 25,
                      getDrawingHorizontalLine: (v) => FlLine(
                        color: Colors.grey.shade200,
                        strokeWidth: 1,
                        dashArray: [4, 4],
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 36,
                          getTitlesWidget: (value, meta) {
                            if (value % 25 != 0) return const SizedBox();
                            return SideTitleWidget(
                              axisSide: meta.axisSide,
                              child: Text(
                                '${value.toInt()}%',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: _Brand.mutedText,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 32,
                          getTitlesWidget: (val, meta) {
                            if (val.toInt() >= _attendanceTrend.length) {
                              return const SizedBox();
                            }
                            final label =
                                (_attendanceTrend[val.toInt()]['month']
                                        as String)
                                    .substring(5); // "MM" from "YYYY-MM"
                            return SideTitleWidget(
                              axisSide: meta.axisSide,
                              child: Text(
                                label,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: _Brand.mutedText,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildChronicAbsenteesCard() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: _borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade100),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Chronic Absentees',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                    color: _Brand.charcoal,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: _Brand.redSurf,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_chronicAbsentees.length}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: _Brand.redText,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Missing 10%+ of recorded school days',
              style: TextStyle(fontSize: 12, color: _Brand.mutedText),
            ),
            const SizedBox(height: 16),
            if (_chronicAbsentees.isEmpty)
              const Text(
                'No chronic absentees flagged.',
                style: TextStyle(color: _Brand.mutedText, fontSize: 13),
              )
            else
              ..._chronicAbsentees.take(5).map((row) {
                final name = row['full_name'] as String? ?? 'Unknown';
                final absences = row['absences'] as int? ?? 0;
                final totalRecords = row['totalRecords'] as int? ?? 0;
                final rate = totalRecords > 0
                    ? (absences / totalRecords * 100)
                    : 0.0;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _Brand.charcoal,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(
                        '${rate.toStringAsFixed(0)}% absent',
                        style: const TextStyle(
                          fontSize: 12,
                          color: _Brand.redText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            if (_chronicAbsentees.length > 5)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '+ ${_chronicAbsentees.length - 5} more',
                  style: const TextStyle(fontSize: 12, color: _Brand.mutedText),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ── Assessment ─────────────────────────────────────────────────────────────

  Widget _buildAssessmentSection() {
    final average = (_assessmentStats['average'] as num?)?.toDouble() ?? 0.0;
    final highest = (_assessmentStats['highest'] as num?)?.toDouble() ?? 0.0;
    final lowest = (_assessmentStats['lowest'] as num?)?.toDouble() ?? 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Assessment', Icons.assessment_rounded),
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text(
            'Combined across gradebook, OMR scans, and assignments',
            style: TextStyle(fontSize: 12, color: _Brand.mutedText),
          ),
        ),
        _buildMetricTile(
          title: 'Average Score',
          value: '${average.toStringAsFixed(1)}%',
          color: _Brand.primary,
          surfaceColor: _Brand.primarySurf,
          icon: Icons.grade_rounded,
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _buildMetricTile(
                title: 'Highest',
                value: '${highest.toStringAsFixed(1)}%',
                color: _Brand.emerald,
                surfaceColor: _Brand.emeraldSurf,
                icon: Icons.trending_up_rounded,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _buildMetricTile(
                title: 'Lowest',
                value: '${lowest.toStringAsFixed(1)}%',
                color: _Brand.redText,
                surfaceColor: _Brand.redSurf,
                icon: Icons.trending_down_rounded,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _buildScoreDistributionChart(),
      ],
    );
  }

  Widget _buildScoreDistributionChart() {
    final buckets =
        (_assessmentStats['distribution'] as List?)?.cast<int>() ??
        [0, 0, 0, 0, 0];
    final labels = ['<60', '60-69', '70-79', '80-89', '90-100'];
    final maxCount = buckets.isNotEmpty
        ? buckets.reduce(math.max).toDouble()
        : 0.0;
    final maxY = maxCount > 0 ? maxCount * 1.2 : 10.0;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: _borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade100),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Score Distribution',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: _Brand.charcoal,
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              height: 220,
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  alignment: BarChartAlignment.spaceAround,
                  barTouchData: BarTouchData(enabled: true),
                  barGroups: List.generate(buckets.length, (index) {
                    return BarChartGroupData(
                      x: index,
                      barRods: [
                        BarChartRodData(
                          toY: buckets[index].toDouble(),
                          gradient: const LinearGradient(
                            colors: [_Brand.primary, _Brand.primaryDark],
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                          ),
                          width: 28,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ],
                    );
                  }),
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (v) => FlLine(
                      color: Colors.grey.shade200,
                      strokeWidth: 1,
                      dashArray: [4, 4],
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 32,
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 32,
                        getTitlesWidget: (val, meta) {
                          if (val.toInt() >= labels.length) {
                            return const SizedBox();
                          }
                          return SideTitleWidget(
                            axisSide: meta.axisSide,
                            child: Text(
                              labels[val.toInt()],
                              style: const TextStyle(
                                fontSize: 10,
                                color: _Brand.mutedText,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Teacher Planner ────────────────────────────────────────────────────────

  Widget _buildTeacherPlannerSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('Teacher Planner', Icons.edit_calendar_rounded),
        Row(
          children: [
            Expanded(
              child: _buildMetricTile(
                title: 'Lessons Planned',
                value: '${_lessonPlannerStats['lessonsPlanned'] ?? 0}',
                color: _Brand.blueAccent,
                surfaceColor: _Brand.blueSurf,
                icon: Icons.menu_book_rounded,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _buildMetricTile(
                title: 'Completed Lessons',
                value: '${_lessonPlannerStats['completedLessons'] ?? 0}',
                color: _Brand.emerald,
                surfaceColor: _Brand.emeraldSurf,
                icon: Icons.check_circle_rounded,
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ── AI ──────────────────────────────────────────────────────────────────────

  Widget _buildAiSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader('AI', Icons.auto_awesome_rounded),
        Row(
          children: [
            Expanded(
              child: _buildMetricTile(
                title: 'Lesson Plans Generated',
                value: '${_aiStats['lessonPlansGenerated'] ?? 0}',
                color: _Brand.primary,
                surfaceColor: _Brand.primarySurf,
                icon: Icons.description_rounded,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: _buildMetricTile(
                title: 'Quizzes Generated',
                value: '${_aiStats['quizzesGenerated'] ?? 0}',
                color: _Brand.pinkAccent,
                surfaceColor: const Color(0xFFFCE7F3),
                icon: Icons.quiz_rounded,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildClassDistributionBarChart() {
    // 1. Calculate a dynamic maximum for better chart scaling
    double maxClassCount = 0;
    if (_classMetrics.isNotEmpty) {
      maxClassCount = _classMetrics
          .map((e) => (e['classCount'] as int? ?? 0).toDouble())
          .reduce(math.max);
    }
    // Add 20% headroom above the tallest bar for visual breathing room
    final double maxY = maxClassCount > 0 ? maxClassCount * 1.2 : 10;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: _borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
        border: Border.all(color: Colors.grey.shade100),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Class Distribution',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: _Brand.charcoal,
              ),
            ),
            const SizedBox(height: 32),
            SizedBox(
              height: 250, // Slightly taller to accommodate rotated labels
              child: BarChart(
                BarChartData(
                  maxY: maxY,
                  alignment: BarChartAlignment.spaceAround,
                  // 2. Add interactive tooltips
                  barTouchData: BarTouchData(
                    enabled: true,
                    touchTooltipData: BarTouchTooltipData(
                      tooltipBgColor: _Brand.charcoal.withOpacity(0.9),
                      tooltipRoundedRadius: 8,
                      tooltipPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      getTooltipItem: (group, groupIndex, rod, rodIndex) {
                        final className =
                            _classMetrics[group.x.toInt()]['className'];
                        return BarTooltipItem(
                          '$className\n',
                          const TextStyle(
                            color: Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                          children: [
                            TextSpan(
                              text: '${rod.toY.toInt()} Students',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                  barGroups: List.generate(_classMetrics.length, (index) {
                    final count =
                        (_classMetrics[index]['classCount'] as int? ?? 0)
                            .toDouble();
                    return BarChartGroupData(
                      x: index,
                      barRods: [
                        BarChartRodData(
                          toY: count,
                          gradient: const LinearGradient(
                            colors: [_Brand.primary, _Brand.primaryDark],
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                          ),
                          width: 28, // Slightly wider for better visibility
                          borderRadius: BorderRadius.circular(6),
                          backDrawRodData: BackgroundBarChartRodData(
                            show: true,
                            toY:
                                maxY, // Fixed: Now uses dynamic max instead of total enrollment
                            color: _Brand.bgSurface,
                          ),
                        ),
                      ],
                    );
                  }),
                  // 3. Add subtle horizontal grid lines
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    horizontalInterval: maxClassCount > 0
                        ? (maxClassCount / 4).ceilToDouble()
                        : 1,
                    getDrawingHorizontalLine: (value) => FlLine(
                      color: Colors.grey.shade200,
                      strokeWidth: 1,
                      dashArray: [4, 4],
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  titlesData: FlTitlesData(
                    // 4. Show a minimalist left Y-axis
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 32,
                        getTitlesWidget: (value, meta) {
                          // Skip the absolute max value to avoid clipping at the top
                          if (value == maxY || value % 1 != 0)
                            return const SizedBox();
                          return SideTitleWidget(
                            axisSide: meta.axisSide,
                            child: Text(
                              value.toInt().toString(),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: _Brand.mutedText,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 60, // Increased space for rotation
                        getTitlesWidget: (val, meta) {
                          if (val.toInt() >= _classMetrics.length)
                            return const SizedBox();
                          final label = _classMetrics[val.toInt()]['className']
                              .toString();

                          return SideTitleWidget(
                            axisSide: meta.axisSide,
                            space: 12,
                            child: Transform.rotate(
                              angle:
                                  -0.785, // -45 degrees prevents overlap better
                              child: Text(
                                label,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: _Brand.mutedText,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
