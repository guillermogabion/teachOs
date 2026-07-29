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
  static const tealDark = Color(0xFF085041);
  static const tealMid = Color(0xFF0F6E56);
  static const teal = Color(0xFF1D9E75);
  static const tealSurf = Color(0xFFEAF8F3);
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
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Select Class'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: FutureBuilder<List<Section>>(
        future: _sectionsFuture,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: _Brand.teal),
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
                    Icon(
                      Icons.groups_2_outlined,
                      size: 48,
                      color: Colors.grey.shade300,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No active classes for this school year.\n'
                      'Archived classes can\'t be scanned into.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade500),
                    ),
                  ],
                ),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
            itemCount: sections.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, i) => _classCard(sections[i]),
          );
        },
      ),
    );
  }

  Widget _classCard(Section section) {
    return InkWell(
      onTap: () => _openScan(section),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.grey.shade200),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: _Brand.tealSurf,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Center(
                child: Text(
                  'G${section.gradeLevel}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: _Brand.tealDark,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                section.name,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Colors.black87,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 20,
              color: Colors.black26,
            ),
          ],
        ),
      ),
    );
  }
}
