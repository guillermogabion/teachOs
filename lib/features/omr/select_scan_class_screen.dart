// lib/features/omr/select_scan_class_screen.dart
//
// Shown right after a teacher taps "Scan" on an AnswerKeySheet -- lets
// them pick which class they're scanning for before the camera opens.
// Deliberately reuses SectionRepository.getActiveSections(), the exact
// same "current school year, not archived" filter the main Gradebook
// list uses, so a class that's archived or from a prior school year
// never appears here (per the requirement that inactive classes don't
// show up on Scan).

import 'package:flutter/material.dart';
import '../../features/class_management/models/section_model.dart';
import '../../features/class_management/repositories/section_repository.dart';
import 'models/omr_models.dart';
import 'scan_sheet_screen.dart';

class _Brand {
  static const primary = Color(0xFF5352ED); // Vibrant Indigo/Purple
  static const primaryLight = Color(0xFFEEEDFE); // Soft purple surface
  static const background = Color(0xFFF8F9FC); // Modern off-white background
  static const surface = Colors.white;
  static const textPrimary = Color(0xFF1F2937);
  static const textSecondary = Color(0xFF6B7280);

  static final subtleShadow = BoxShadow(
    color: Colors.black.withOpacity(0.04),
    blurRadius: 12,
    offset: const Offset(0, 4),
  );
}

class SelectScanClassScreen extends StatefulWidget {
  final AnswerKeySheet sheet;
  const SelectScanClassScreen({super.key, required this.sheet});

  @override
  State<SelectScanClassScreen> createState() => _SelectScanClassScreenState();
}

class _SelectScanClassScreenState extends State<SelectScanClassScreen> {
  final _sectionRepo = SectionRepository();
  late Future<List<Section>> _sectionsFuture;

  @override
  void initState() {
    super.initState();
    _sectionsFuture = _sectionRepo.getActiveSections();
  }

  void _openScan(Section section) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ScanSheetScreen(sheet: widget.sheet, section: section),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _Brand.background,
      appBar: AppBar(
        title: const Text(
          'Select Class',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: _Brand.textPrimary,
          ),
        ),
        backgroundColor: _Brand.background,
        foregroundColor: _Brand.textPrimary,
        elevation: 0,
        centerTitle: true,
      ),
      body: FutureBuilder<List<Section>>(
        future: _sectionsFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: _Brand.primary),
            );
          }
          final sections = snapshot.data!;
          if (sections.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: const BoxDecoration(
                        color: _Brand.primaryLight,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.groups_2_outlined,
                        size: 48,
                        color: _Brand.primary,
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'No active classes for this school year.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _Brand.textPrimary,
                        fontWeight: FontWeight.w600,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Archived classes can\'t be scanned into.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: _Brand.textSecondary,
                        fontSize: 14,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
            itemCount: sections.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) => _classCard(sections[i]),
          );
        },
      ),
    );
  }

  Widget _classCard(Section section) {
    return Container(
      decoration: BoxDecoration(
        color: _Brand.surface,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [_Brand.subtleShadow],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _openScan(section),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: _Brand.primaryLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Center(
                    child: Text(
                      'G${section.gradeLevel}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: _Brand.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    section.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: _Brand.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: _Brand.background,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.arrow_forward_ios_rounded,
                    size: 14,
                    color: _Brand.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
