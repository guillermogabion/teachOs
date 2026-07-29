import 'package:flutter/material.dart';
import 'models/section_model.dart';
import 'repositories/section_repository.dart';
import 'class_roster_screen.dart';

// ─── Reference Design Palette ────────────────────────────────────────────────
class _AppTheme {
  static const primary = Color(0xFF2563EB);
  static const background = Color(0xFFF8F9FB);
  static const surface = Colors.white;
  static const textDark = Color(0xFF1E293B);
  static const textGrey = Color(0xFF64748B);
}
// ─────────────────────────────────────────────────────────────────────────────

class ArchivedClassesScreen extends StatefulWidget {
  const ArchivedClassesScreen({super.key});

  @override
  State<ArchivedClassesScreen> createState() => _ArchivedClassesScreenState();
}

class _ArchivedClassesScreenState extends State<ArchivedClassesScreen> {
  final _sectionRepo = SectionRepository();
  late Future<List<Section>> _archivedSectionsFuture;

  @override
  void initState() {
    super.initState();
    _archivedSectionsFuture = _sectionRepo.getArchivedSections();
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
        title: const Text(
          'Archived History',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _AppTheme.textDark,
          ),
        ),
      ),
      body: FutureBuilder<List<Section>>(
        future: _archivedSectionsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: _AppTheme.primary),
            );
          }

          if (!snapshot.hasData || snapshot.data!.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.archive_outlined,
                    size: 48,
                    color: Colors.grey.shade300,
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Archive is empty',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: _AppTheme.textDark,
                    ),
                  ),
                ],
              ),
            );
          }

          final archivedSections = snapshot.data!;
          return ListView.builder(
            itemCount: archivedSections.length,
            padding: const EdgeInsets.all(24),
            itemBuilder: (context, index) {
              final section = archivedSections[index];

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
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
                child: ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) =>
                            ClassRosterScreen(section: section),
                      ),
                    );
                  },
                  leading: CircleAvatar(
                    backgroundColor: _AppTheme.primary.withOpacity(0.1),
                    radius: 24,
                    child: Text(
                      'G${section.gradeLevel}',
                      style: const TextStyle(
                        color: _AppTheme.primary,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  title: Text(
                    section.name,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: _AppTheme.textDark,
                    ),
                  ),
                  subtitle: Text(
                    'Adviser: ${section.adviserName ?? "None"} • SY: ${section.schoolYearId}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: _AppTheme.textGrey,
                    ),
                  ),
                  trailing: const Icon(Icons.chevron_right, color: Colors.grey),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
