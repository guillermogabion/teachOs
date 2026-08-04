import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:intl/intl.dart';
import '../attendance/repository/attendance_repository.dart';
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
  bool _isLoading = true;

  // Integrated Metric States
  int _totalEnrolled = 0;
  int _males = 0;
  int _females = 0;
  int _presentCount = 0;
  int _absentCount = 0;
  List<Map<String, dynamic>> _classMetrics = [];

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
    try {
      String? formattedDate = _selectedDate != null
          ? DateFormat('yyyy-MM-dd').format(_selectedDate!)
          : null;

      final data = await _attendanceRepo.getAdvancedAnalytics(
        schoolYear: _selectedSchoolYear,
        gender: _selectedGender,
        targetDate: formattedDate,
        targetMonth: _selectedMonth == 'All' ? null : _selectedMonth,
        targetYear: _selectedYear == 'All' ? null : _selectedYear,
      );

      setState(() {
        _totalEnrolled = data['totalEnrolled'] ?? 0;
        _males = data['males'] ?? 0;
        _females = data['females'] ?? 0;
        _presentCount = data['presentToday'] ?? 0;
        _absentCount = data['absentToday'] ?? 0;
        _classMetrics = List<Map<String, dynamic>>.from(data['classes'] ?? []);
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('Analytics pipeline execution failure: $e');
      setState(() => _isLoading = false);
    }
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
                  _buildRealtimeAttendanceRow(),
                  const SizedBox(height: 24),
                  _buildDemographicSummaryCard(),
                  const SizedBox(height: 24),
                  _buildPieChartVisualizer(),
                  const SizedBox(height: 24),
                  _buildClassDistributionBarChart(),
                  const SizedBox(height: 40),
                ],
              ),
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

  Widget _buildRealtimeAttendanceRow() {
    return Row(
      children: [
        Expanded(
          child: _buildMetricTile(
            title: 'Present Today',
            value: '$_presentCount',
            color: _Brand.emerald,
            surfaceColor: _Brand.emeraldSurf,
            icon: Icons.how_to_reg_rounded,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: _buildMetricTile(
            title: 'Absent Today',
            value: '$_absentCount',
            color: _Brand.redText,
            surfaceColor: _Brand.redSurf,
            icon: Icons.person_off_rounded,
          ),
        ),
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

  Widget _buildPieChartVisualizer() {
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
              'Attendance Ratio',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: _Brand.charcoal,
              ),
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
                          color: _Brand.emerald,
                          value: _presentCount.toDouble(),
                          title: '${_presentCount > 0 ? '$_presentCount' : ''}',
                          titleStyle: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                          radius: 35,
                        ),
                        PieChartSectionData(
                          color: _Brand.redText,
                          value: _absentCount.toDouble(),
                          title: '${_absentCount > 0 ? '$_absentCount' : ''}',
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
                        '${_presentCount + _absentCount}',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                          color: _Brand.charcoal,
                        ),
                      ),
                      const Text(
                        'Total',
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
                _buildLegendItem('Present', _Brand.emerald),
                const SizedBox(width: 24),
                _buildLegendItem('Absent', _Brand.redText),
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
