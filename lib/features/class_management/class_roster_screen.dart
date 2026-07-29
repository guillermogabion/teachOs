import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'models/section_model.dart';
import 'repositories/enrollment_repository.dart';
import 'enroll_students_screen.dart';
import 'class_attendance_screen.dart';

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

class ClassRosterScreen extends StatefulWidget {
  final Section section;
  const ClassRosterScreen({super.key, required this.section});

  @override
  State<ClassRosterScreen> createState() => _ClassRosterScreenState();
}

class _ClassRosterScreenState extends State<ClassRosterScreen>
    with SingleTickerProviderStateMixin, RestorationMixin<ClassRosterScreen> {
  final RestorableString _classRosterScreen = RestorableString('');
  final _enrollRepo = EnrollmentRepository();
  final _localAuth = LocalAuthentication();

  List _students = [];
  bool _isLoading = true;

  late final TabController _tabController;

  @override
  String? get restorationId => 'class_roster_screen';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_classRosterScreen, 'class_roster_screen');
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadRoster();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  // ── Data ───────────────────────────────────────────────────────────────────

  Future<void> _loadRoster() async {
    final students = await _enrollRepo.getStudentsInSection(widget.section.id);
    if (mounted) {
      setState(() {
        _students = students;
        _isLoading = false;
      });
    }
  }

  List get _boys => _students.where((s) {
    final g = (s.gender ?? '').toString().toLowerCase();
    return g == 'male' || g == 'm';
  }).toList();

  List get _girls => _students.where((s) {
    final g = (s.gender ?? '').toString().toLowerCase();
    return g == 'female' || g == 'f';
  }).toList();

  // ── Auth & unenroll ────────────────────────────────────────────────────────

  Future<bool> _authenticate() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isDeviceSupported = await _localAuth.isDeviceSupported();
      if (!canCheck && !isDeviceSupported) return true;
      return await _localAuth.authenticate(
        localizedReason: 'Confirm your identity to unenroll this student',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> _confirmAndUnenroll(dynamic student) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: _AppTheme.surface,
        title: const Text(
          'Unenroll student',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _AppTheme.textDark,
          ),
        ),
        content: Text(
          'Remove "${student.fullName}" from ${widget.section.name}?\n\n'
          'Their records will be kept but they won\'t appear in this class.',
          style: const TextStyle(
            fontSize: 14,
            color: _AppTheme.textGrey,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Cancel',
              style: TextStyle(
                color: _AppTheme.textGrey,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _AppTheme.warning,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Unenroll',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    final authenticated = await _authenticate();
    if (!authenticated) {
      if (mounted) {
        _showSnackBar(
          'Authentication failed. Student was not unenrolled.',
          isWarning: true,
        );
      }
      return;
    }

    await _enrollRepo.unenrollStudent(widget.section.id, student.id as int);
    if (mounted) {
      await _loadRoster();
      _showSnackBar(
        '${student.fullName} unenrolled from ${widget.section.name}.',
      );
    }
  }

  void _showSnackBar(String message, {bool isWarning = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        backgroundColor: isWarning ? _AppTheme.warning : _AppTheme.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      ),
    );
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _AppTheme.background,
      appBar: _buildAppBar(),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: _AppTheme.primary),
            )
          : Column(
              children: [
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildRosterList(_boys, isMale: true),
                      _buildRosterList(_girls, isMale: false),
                    ],
                  ),
                ),
              ],
            ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _buildFAB(),
    );
  }

  // ── AppBar ─────────────────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: _AppTheme.background,
      elevation: 0,
      centerTitle: true,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: _AppTheme.textDark),
        onPressed: () => Navigator.pop(context),
      ),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            widget.section.name,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: _AppTheme.textDark,
            ),
          ),
          Text(
            'Grade ${widget.section.gradeLevel} Roster',
            style: const TextStyle(
              fontSize: 12,
              color: _AppTheme.textGrey,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.fact_check_outlined, color: _AppTheme.primary),
          tooltip: 'Take Attendance',
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ClassAttendanceScreen(section: widget.section),
              ),
            ).then((_) => _loadRoster());
          },
        ),
        const SizedBox(width: 8),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Colors.grey.shade200, width: 1),
            ),
          ),
          child: TabBar(
            controller: _tabController,
            indicatorColor: _AppTheme.primary,
            indicatorWeight: 3,
            labelColor: _AppTheme.primary,
            unselectedLabelColor: _AppTheme.textGrey,
            labelStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 14,
            ),
            unselectedLabelStyle: const TextStyle(
              fontWeight: FontWeight.w500,
              fontSize: 14,
            ),
            tabs: [
              Tab(text: 'Boys (${_boys.length})'),
              Tab(text: 'Girls (${_girls.length})'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRosterList(List students, {required bool isMale}) {
    if (students.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 40),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: _AppTheme.primaryLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.people_outline,
                  color: _AppTheme.primary,
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isMale ? 'No boys enrolled' : 'No girls enrolled',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: _AppTheme.textDark,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Tap "Add students" below to enroll students in this section.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  color: _AppTheme.textGrey,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 100),
      itemCount: students.length,
      itemBuilder: (context, index) {
        final student = students[index];
        return _buildStudentRow(student, isMale: isMale);
      },
    );
  }

  Widget _buildStudentRow(dynamic student, {required bool isMale}) {
    final initials = _getInitials(student.fullName as String);

    return Dismissible(
      key: ValueKey(student.id),
      direction: DismissDirection.endToStart,
      background: _buildSwipeBackground(),
      confirmDismiss: (_) async {
        await _confirmAndUnenroll(student);
        return false;
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _AppTheme.surface,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.02),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: 20,
              backgroundColor: _AppTheme.primaryLight,
              child: Text(
                initials,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: _AppTheme.primary,
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                student.fullName as String,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: _AppTheme.textDark,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(
              Icons.chevron_left_rounded,
              size: 16,
              color: Colors.black26,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSwipeBackground() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 24),
      decoration: BoxDecoration(
        color: _AppTheme.warningLight,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          Icon(Icons.link_off_rounded, color: _AppTheme.warning, size: 24),
          SizedBox(height: 4),
          Text(
            'Unenroll',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: _AppTheme.warning,
            ),
          ),
        ],
      ),
    );
  }

  // ── FAB ────────────────────────────────────────────────────────────────────

  Widget _buildFAB() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: SizedBox(
        width: double.infinity,
        height: 56,
        child: ElevatedButton.icon(
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => EnrollStudentsScreen(
                  sectionId: widget.section.id,
                  sectionName: widget.section.name,
                ),
              ),
            ).then((v) {
              if (v == true) _loadRoster();
            });
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: _AppTheme.primary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            elevation: 0,
          ),
          icon: const Icon(Icons.person_add_alt_1_rounded, color: Colors.white),
          label: const Text(
            'Add Students',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  String _getInitials(String fullName) {
    final parts = fullName.trim().split(RegExp(r'[\s,]+'));
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts[0][0].toUpperCase();
    return (parts[0][0] + parts[1][0]).toUpperCase();
  }
}
