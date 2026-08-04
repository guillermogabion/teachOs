import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'models/section_model.dart';
import 'repositories/section_repository.dart';
import 'add_section_screen.dart';
import 'class_roster_screen.dart';
import 'archived_classes_screen.dart';

// ─── Reference Design Palette ────────────────────────────────────────────────
class _AppTheme {
  static const primary = Color(0xFF2563EB);
  static const primaryLight = Color(0xFFEEECFF);
  static const background = Color(0xFFF8F9FB);
  static const surface = Colors.white;
  static const textDark = Color(0xFF1E293B);
  static const textGrey = Color(0xFF64748B);
  static const error = Color(0xFFEF4444);
  static const errorLight = Color(0xFFFEF2F2);
}
// ─────────────────────────────────────────────────────────────────────────────

class ClassManagementScreen extends StatefulWidget {
  const ClassManagementScreen({super.key});

  @override
  State<ClassManagementScreen> createState() => _ClassManagementScreenState();
}

class _ClassManagementScreenState extends State<ClassManagementScreen>
    with RestorationMixin<ClassManagementScreen> {
  final RestorableString _classManagementScreen = RestorableString('');

  final _sectionRepo = SectionRepository();
  final _localAuth = LocalAuthentication();

  List<Section> _sections = [];
  bool _isLoading = true;

  @override
  String? get restorationId => 'class_management_screen';

  @override
  void restoreState(RestorationBucket? oldBucket, bool initialRestore) {
    registerForRestoration(_classManagementScreen, 'class_management_screen');
  }

  @override
  void initState() {
    super.initState();
    _loadSections();
  }

  Future<void> _loadSections() async {
    final sections = await _sectionRepo.getActiveSections();
    if (mounted) {
      setState(() {
        _sections = sections;
        _isLoading = false;
      });
    }
  }

  // ── Auth & delete ──────────────────────────────────────────────────────────

  Future<bool> _authenticate() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isDeviceSupported = await _localAuth.isDeviceSupported();
      if (!canCheck && !isDeviceSupported) return true;
      return await _localAuth.authenticate(
        localizedReason: 'Confirm your identity to delete this class',
        options: const AuthenticationOptions(
          biometricOnly: false,
          stickyAuth: true,
        ),
      );
    } catch (_) {
      return false;
    }
  }

  Future<void> _confirmAndDelete(Section section) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: _AppTheme.surface,
        title: const Text(
          'Delete class',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _AppTheme.textDark,
          ),
        ),
        content: Text(
          'Permanently delete "${section.name}"?\n\n'
          'All enrollments linked to this class will also be removed.',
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
              backgroundColor: _AppTheme.error,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete',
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
          'Authentication failed. Class was not deleted.',
          isError: true,
        );
      }
      return;
    }

    await _sectionRepo.deleteSection(section.id);
    if (mounted) {
      setState(() => _sections.removeWhere((s) => s.id == section.id));
      _showSnackBar('"${section.name}" has been deleted.');
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
        ),
        backgroundColor: isError ? _AppTheme.error : _AppTheme.primary,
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
          : _sections.isEmpty
          ? _buildEmptyState()
          : _buildList(),
      floatingActionButton: _buildFAB(),
    );
  }

  // ── AppBar ─────────────────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: _AppTheme.background,
      elevation: 0,
      centerTitle: true,
      // No `leading` set on purpose: this screen is a bottom-nav tab root
      // (see MainLayout's IndexedStack), never a pushed route, so there's
      // nothing to pop back to — a hardcoded Navigator.pop(context) here
      // crashed with `_history.isNotEmpty is not true`. Leaving `leading`
      // unset lets AppBar fall back to its own Navigator.canPop(context)
      // check, so no back button shows here, but one would correctly
      // reappear if this screen is ever legitimately pushed elsewhere.
      title: const Text(
        'Current Classes',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: _AppTheme.textDark,
          fontSize: 18,
        ),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.archive_outlined, color: _AppTheme.textDark),
          tooltip: 'Archived classes',
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ArchivedClassesScreen()),
            ).then((_) => _loadSections());
          },
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  // ── Empty State ────────────────────────────────────────────────────────────

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 40),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: const BoxDecoration(
                color: _AppTheme.primaryLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.co_present_rounded,
                color: _AppTheme.primary,
                size: 32,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'No active classes',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: _AppTheme.textDark,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'No classes are set up for this term. Tap + to add one, or check the Archive.',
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

  // ── List ───────────────────────────────────────────────────────────────────

  Widget _buildList() {
    return RefreshIndicator(
      onRefresh: _loadSections,
      color: _AppTheme.primary,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 100),
        itemCount: _sections.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return _buildListHeader();
          final section = _sections[index - 1];
          return _buildSectionCard(section);
        },
      ),
    );
  }

  Widget _buildListHeader() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text(
            'ACTIVE THIS SCHOOL YEAR',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: _AppTheme.textGrey,
              letterSpacing: 0.5,
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: _AppTheme.primaryLight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '${_sections.length} ${_sections.length == 1 ? 'class' : 'classes'}',
              style: const TextStyle(
                fontSize: 12,
                color: _AppTheme.primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Section Card ───────────────────────────────────────────────────────────

  Widget _buildSectionCard(Section section) {
    return Dismissible(
      key: ValueKey(section.id),
      direction: DismissDirection.endToStart,
      background: _buildSwipeBackground(),
      confirmDismiss: (_) async {
        await _confirmAndDelete(section);
        return false;
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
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
        child: InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ClassRosterScreen(section: section),
              ),
            ).then((_) => _loadSections());
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: _AppTheme.primaryLight,
                      child: Text(
                        'G${section.gradeLevel}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: _AppTheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            section.name,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: _AppTheme.textDark,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Adviser: ${section.adviserName ?? 'Unassigned'}',
                            style: const TextStyle(
                              fontSize: 13,
                              color: _AppTheme.textGrey,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.edit_outlined,
                        color: _AppTheme.textGrey,
                        size: 20,
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                AddSectionScreen(sectionToEdit: section),
                          ),
                        ).then((v) {
                          if (v == true) _loadSections();
                        });
                      },
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Divider(height: 1, color: Colors.grey.shade100),
                ),
                Row(
                  children: [
                    _genderBadge(Icons.male_rounded, 'Boys', section),
                    const SizedBox(width: 16),
                    _genderBadge(Icons.female_rounded, 'Girls', section),
                    const SizedBox(width: 16),
                    _totalBadge(section),
                    const Spacer(),
                    const Icon(
                      Icons.chevron_left_rounded,
                      size: 16,
                      color: Colors.black26,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _genderBadge(IconData icon, String label, Section section) {
    return FutureBuilder<Map<String, int>>(
      future: _sectionRepo.getGenderCounts(section.id),
      builder: (context, snap) {
        final count = snap.data?[label.toLowerCase()] ?? 0;
        return Row(
          children: [
            Icon(icon, size: 16, color: _AppTheme.textGrey),
            const SizedBox(width: 4),
            Text(
              '$count',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: _AppTheme.textDark,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _totalBadge(Section section) {
    return FutureBuilder<Map<String, int>>(
      future: _sectionRepo.getGenderCounts(section.id),
      builder: (context, snap) {
        final total = (snap.data?['males'] ?? 0) + (snap.data?['females'] ?? 0);
        return Row(
          children: [
            const Text(
              'Total ',
              style: TextStyle(fontSize: 13, color: _AppTheme.textGrey),
            ),
            Text(
              '$total',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: _AppTheme.textDark,
              ),
            ),
          ],
        );
      },
    );
  }

  // ── Swipe Background ───────────────────────────────────────────────────────

  Widget _buildSwipeBackground() {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: _AppTheme.errorLight,
        borderRadius: BorderRadius.circular(16),
      ),
      alignment: Alignment.centerRight,
      padding: const EdgeInsets.only(right: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: const [
          Icon(Icons.delete_outline_rounded, color: _AppTheme.error, size: 24),
          SizedBox(height: 4),
          Text(
            'Delete',
            style: TextStyle(
              color: _AppTheme.error,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  // ── FAB ────────────────────────────────────────────────────────────────────

  Widget _buildFAB() {
    return FloatingActionButton(
      backgroundColor: _AppTheme.primary,
      foregroundColor: Colors.white,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      onPressed: () {
        Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const AddSectionScreen()),
        ).then((v) {
          if (v == true) _loadSections();
        });
      },
      child: const Icon(Icons.add_rounded, size: 28),
    );
  }
}
