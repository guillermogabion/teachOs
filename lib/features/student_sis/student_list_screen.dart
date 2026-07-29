import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'models/student_model.dart';
import 'repositories/student_repository.dart';
import 'add_student_screen.dart';

// ─── TeachOS Brand Palette ──────────────────────────────────────────────────
class _TeachOSColors {
  static const primary = Color(0xFF5352ED); // TeachOS Indigo
  static const textDark = Color(0xFF101828);
  static const textGrey = Color(0xFF667085);
  static const border = Color(0xFFEAECF0);
  static const background = Colors.white;

  // Modern gender accents (softer than previous version)
  static const boyBlue = Color(0xFF3B82F6);
  static const boyBg = Color(0xFFEFF6FF);
  static const girlPink = Color(0xFFEC4899);
  static const girlBg = Color(0xFFFDF2F8);

  static const danger = Color(0xFFEF4444);
  static const dangerBg = Color(0xFFFEF2F2);
}
// ─────────────────────────────────────────────────────────────────────────────

class StudentListScreen extends StatefulWidget {
  const StudentListScreen({super.key});

  @override
  State<StudentListScreen> createState() => _StudentListScreenState();
}

class _StudentListScreenState extends State<StudentListScreen>
    with SingleTickerProviderStateMixin {
  final _studentRepo = StudentRepository();
  final _localAuth = LocalAuthentication();

  List<Student> _students = [];
  bool _isLoading = true;
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadStudents();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  // ── Data Getters ───────────────────────────────────────────────────────────

  Future<void> _loadStudents() async {
    final students = await _studentRepo.getAllStudents();
    if (mounted) {
      setState(() {
        _students = students;
        _isLoading = false;
      });
    }
  }

  List<Student> get _boys => _students.where((s) {
    final g = (s.gender ?? '').toLowerCase();
    return g == 'male' || g == 'm';
  }).toList();

  List<Student> get _girls => _students.where((s) {
    final g = (s.gender ?? '').toLowerCase();
    return g == 'female' || g == 'f';
  }).toList();

  // ── Biometric Auth & Deletion ──────────────────────────────────────────────

  Future<bool> _authenticate() async {
    try {
      final isSupported = await _localAuth.isDeviceSupported();
      if (!isSupported) return false;

      final didAuthenticate = await _localAuth.authenticate(
        localizedReason: 'Please authenticate to delete the student.',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
      return didAuthenticate;
    } catch (_) {
      return false;
    }
  }

  Future<void> _confirmAndDelete(Student student) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Delete Student',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _TeachOSColors.textDark,
          ),
        ),
        content: Text(
          'Are you sure you want to permanently delete "${student.fullName}"? '
          'This action cannot be undone.',
          style: const TextStyle(
            fontSize: 14,
            color: _TeachOSColors.textGrey,
            height: 1.5,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              'Cancel',
              style: TextStyle(
                color: _TeachOSColors.textGrey,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _TeachOSColors.danger,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Delete',
              style: TextStyle(fontWeight: FontWeight.bold),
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
          'Authentication failed. Student was not deleted.',
          isError: true,
        );
      }
      return;
    }

    await _studentRepo.deleteStudent(student.id!);

    if (mounted) {
      setState(() {
        _students.removeWhere((s) => s.id == student.id);
      });
      _showSnackBar('${student.fullName} has been permanently deleted.');
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        backgroundColor: isError
            ? _TeachOSColors.danger
            : _TeachOSColors.textDark,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      ),
    );
  }

  // ── Build Stage ────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _TeachOSColors.background,
      appBar: _buildAppBar(),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: _TeachOSColors.primary),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildStatsPills(),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildStudentList(
                        _boys,
                        isMale: true,
                        emptyMessage: 'No male students found.',
                      ),
                      _buildStudentList(
                        _girls,
                        isMale: false,
                        emptyMessage: 'No female students found.',
                      ),
                    ],
                  ),
                ),
              ],
            ),
      floatingActionButton: _buildFAB(),
    );
  }

  // ── AppBar & Custom Tabs ───────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: _TeachOSColors.background,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      title: const Text(
        'Students',
        style: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.bold,
          color: _TeachOSColors.textDark,
        ),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.search, color: _TeachOSColors.textGrey),
          onPressed: () {},
        ),
        IconButton(
          icon: const Icon(Icons.filter_list, color: _TeachOSColors.textGrey),
          onPressed: () {},
        ),
        const SizedBox(width: 8),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16.0,
                vertical: 8.0,
              ),
              child: Container(
                height: 40,
                decoration: BoxDecoration(
                  color: Colors.grey.shade100,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: TabBar(
                  controller: _tabController,
                  indicator: BoxDecoration(
                    color: _TeachOSColors.primary,
                    borderRadius: BorderRadius.circular(99),
                    boxShadow: [
                      BoxShadow(
                        color: _TeachOSColors.primary.withOpacity(0.2),
                        blurRadius: 4,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  indicatorSize: TabBarIndicatorSize.tab,
                  labelColor: Colors.white,
                  unselectedLabelColor: _TeachOSColors.textGrey,
                  labelStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                  dividerColor: Colors.transparent,
                  tabs: const [
                    Tab(text: 'Boys'),
                    Tab(text: 'Girls'),
                  ],
                ),
              ),
            ),
            Divider(height: 1, thickness: 1, color: _TeachOSColors.border),
          ],
        ),
      ),
    );
  }

  // ── Stats Row ──────────────────────────────────────────────────────────────

  Widget _buildStatsPills() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _statChip(
              'Total Students',
              _students.length,
              _TeachOSColors.textDark,
              Colors.grey.shade100,
            ),
            const SizedBox(width: 12),
            _statChip(
              'Boys',
              _boys.length,
              _TeachOSColors.boyBlue,
              _TeachOSColors.boyBg,
            ),
            const SizedBox(width: 12),
            _statChip(
              'Girls',
              _girls.length,
              _TeachOSColors.girlPink,
              _TeachOSColors.girlBg,
            ),
          ],
        ),
      ),
    );
  }

  Widget _statChip(String label, int count, Color textColor, Color bgColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: textColor,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              '$count',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Main Content Lists ─────────────────────────────────────────────────────

  Widget _buildStudentList(
    List<Student> students, {
    required bool isMale,
    required String emptyMessage,
  }) {
    if (students.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.people_outline,
                size: 32,
                color: Colors.grey.shade400,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              emptyMessage,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: _TeachOSColors.textGrey,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: students.length,
      itemBuilder: (context, index) {
        final student = students[index];

        return Dismissible(
          key: ValueKey(student.id),
          direction: DismissDirection.endToStart,
          background: Container(
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            color: _TeachOSColors.danger,
            child: const Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.delete_outline, color: Colors.white, size: 24),
                SizedBox(height: 4),
                Text(
                  'Delete',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          confirmDismiss: (_) async {
            await _confirmAndDelete(student);
            return false;
          },
          child: InkWell(
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) =>
                      AddStudentScreen(studentToEdit: student),
                ),
              ).then((value) {
                if (value == true) _loadStudents();
              });
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: const BoxDecoration(
                border: Border(
                  bottom: BorderSide(color: _TeachOSColors.border, width: 1),
                ),
              ),
              child: Row(
                children: [
                  // Avatar Photo Placeholder
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: isMale
                          ? _TeachOSColors.boyBg
                          : _TeachOSColors.girlBg,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isMale
                            ? _TeachOSColors.boyBlue.withOpacity(0.2)
                            : _TeachOSColors.girlPink.withOpacity(0.2),
                      ),
                    ),
                    child: Center(
                      child: Text(
                        student.fullName.isNotEmpty
                            ? student.fullName[0].toUpperCase()
                            : '?',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: isMale
                              ? _TeachOSColors.boyBlue
                              : _TeachOSColors.girlPink,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),

                  // Student Info
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          student.fullName,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: _TeachOSColors.textDark,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            const Icon(
                              Icons.class_outlined,
                              size: 14,
                              color: _TeachOSColors.textGrey,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Enrolled Student', // Placeholder for Subtitle to match mockup
                              style: const TextStyle(
                                fontSize: 13,
                                color: _TeachOSColors.textGrey,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  // Chevron arrow indicating tapability
                  const Icon(Icons.chevron_right, color: Colors.grey, size: 20),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ── FAB Layout ─────────────────────────────────────────────────────────────

  Widget _buildFAB() {
    return FloatingActionButton(
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (context) => const AddStudentScreen()),
        ).then((value) {
          if (value == true) _loadStudents();
        });
      },
      backgroundColor: _TeachOSColors.primary,
      foregroundColor: Colors.white,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: const Icon(Icons.add, size: 28),
    );
  }
}
