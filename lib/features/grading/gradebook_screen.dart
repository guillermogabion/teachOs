import 'package:flutter/material.dart';
import '../../features/class_management/models/section_model.dart';
import '../../features/class_management/repositories/section_repository.dart';
import './class_gradebook_screen.dart';
import './archived_gradebook_screen.dart';
import './curriculum_settings_screen.dart';

// ─── Brand palette (Updated to match TeachOS Purple Theme) ───────────────────
class _Brand {
  static const primary = Color(0xFF2563EB); // Main purple/indigo from buttons
  static const primaryLight = Color(
    0xFFEEECFF,
  ); // Light purple for badges/pills
  static const background = Color(0xFFF8F9FB);
  static const surface = Colors.white;
  static const textDark = Color(0xFF1E293B);
  static const textGrey = Color(0xFF64748B);
  static const border = Color(0xFFF1F5F9);
}
// ─────────────────────────────────────────────────────────────────────────────

class GradebookScreen extends StatefulWidget {
  const GradebookScreen({super.key});

  @override
  State<GradebookScreen> createState() => _GradebookScreenState();
}

class _GradebookScreenState extends State<GradebookScreen> {
  final _sectionRepo = SectionRepository();

  List<Section> _sections = [];
  bool _isLoading = true;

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

  void _openClass(Section section) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ClassGradebookScreen(section: section)),
    ).then((_) => _loadSections());
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _Brand.surface,
      appBar: _buildAppBar(),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: _Brand.primary),
            )
          : _sections.isEmpty
          ? _buildEmptyState()
          : _buildList(),
    );
  }

  // ── AppBar ─────────────────────────────────────────────────────────────────

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: _Brand.surface,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      titleSpacing: 0,
      // Removed the heavy bordered container to match the clean design
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, size: 22, color: _Brand.textDark),
        onPressed: () => Navigator.pop(context),
      ),
      title: const Text(
        'Gradebook',
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: _Brand.textDark,
          fontSize: 18,
          letterSpacing: -0.2,
        ),
      ),
      bottom: const PreferredSize(
        preferredSize: Size.fromHeight(1),
        child: Divider(height: 1, thickness: 1, color: _Brand.border),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.settings_outlined, color: _Brand.textDark),
          tooltip: 'Curriculum & Grading Setup',
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => const CurriculumSettingsScreen(),
              ),
            ).then((_) => _loadSections());
          },
        ),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: IconButton(
            icon: const Icon(Icons.archive_outlined, color: _Brand.textDark),
            tooltip: 'Archived gradebooks',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => const ArchivedGradebookScreen(),
                ),
              ).then((_) => _loadSections());
            },
          ),
        ),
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
              decoration: BoxDecoration(
                color: _Brand.primaryLight,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.calculate_rounded,
                color: _Brand.primary,
                size: 32,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'No active classes',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: _Brand.textDark,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'No classes are set up for this term yet. Add a class first, or check the Archive for past school years.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: _Brand.textGrey,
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
      color: _Brand.primary,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        itemCount: _sections.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) return _buildListHeader();
          final section = _sections[index - 1];
          return _buildClassCard(section);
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
            'This School Year',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: _Brand.textDark,
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: _Brand.primaryLight,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              '${_sections.length} ${_sections.length == 1 ? 'Class' : 'Classes'}',
              style: const TextStyle(
                fontSize: 12,
                color: _Brand.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Class Card ─────────────────────────────────────────────────────────────

  Widget _buildClassCard(Section section) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _openClass(section),
        borderRadius: BorderRadius.circular(16),
        child: Container(
          decoration: BoxDecoration(
            color: _Brand.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: _Brand.border, width: 1.5),
          ),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              _buildGradeBadge(section.gradeLevel),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      section.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: _Brand.textDark,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        const Icon(
                          Icons.groups_2_rounded,
                          size: 14,
                          color: _Brand.textGrey,
                        ),
                        const SizedBox(width: 6),
                        FutureBuilder<Map<String, int>>(
                          future: _sectionRepo.getGenderCounts(section.id),
                          builder: (context, snap) {
                            final total =
                                (snap.data?['males'] ?? 0) +
                                (snap.data?['females'] ?? 0);
                            return Text(
                              '$total student${total == 1 ? '' : 's'}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: _Brand.textGrey,
                                fontWeight: FontWeight.w500,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 24,
                color: _Brand.textGrey,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGradeBadge(int gradeLevel) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: _Brand.primaryLight,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(
        child: Text(
          'G$gradeLevel',
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: _Brand.primary,
          ),
        ),
      ),
    );
  }
}
