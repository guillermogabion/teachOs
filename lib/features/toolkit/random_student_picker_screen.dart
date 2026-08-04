import 'dart:async';
import 'package:flutter_fortune_wheel/flutter_fortune_wheel.dart';
import 'package:flutter/material.dart';
import 'dart:math';
import '../class_management/models/section_model.dart';
import '../class_management/repositories/section_repository.dart';
import '../../../core/database/database_service.dart';

// ─── Unified Brand Palette ───────────────────────────────────────────────────
class _Brand {
  static const primaryDark = Color(0xFF5352ED);
  static const primaryMid = Color(0xFF4F46E5);
  static const primary = Color(0xFF5A52FF);
  static const primarySurf = Color(0xFFEEEDFE);
  static const charcoal = Color(0xFF1F2937);
  static const mutedText = Color(0xFF6B7280);
  static const bgSurface = Color(0xFFF9FAFB);
  static const amberWarning = Color(0xFFD97706);
  static const amberSurf = Color(0xFFFEF3C7);
  static const redText = Color(0xFFDC2626);
  static const redSurf = Color(0xFFFEE2E2);
  static const blueAccent = Color(0xFF2563EB);
  static const blueSurf = Color(0xFFDBEAFE);
}

class RandomStudentPickerScreen extends StatefulWidget {
  const RandomStudentPickerScreen({super.key});

  @override
  State<RandomStudentPickerScreen> createState() =>
      _RandomStudentPickerScreenState();
}

class _RandomStudentPickerScreenState extends State<RandomStudentPickerScreen>
    with SingleTickerProviderStateMixin {
  final SectionRepository _sectionRepo = SectionRepository();

  late TabController _tabController;
  List<Section> _activeSections = [];
  List<Section> _archivedSections = [];
  Map<String, Map<String, int>> _sectionGenderStats = {};
  bool _loadingClasses = true;

  // Picker Engine Engine States
  Section? _selectedSection;
  List<Map<String, dynamic>> _currentClassRoster = [];
  List<Map<String, dynamic>> _remainingStudents = [];
  Map<String, dynamic>? _pickedStudent;
  bool _isShuffling = false;
  bool _loadingRoster = false;
  String? _errorMessage;

  // Wheel Motor Engine Variables
  final StreamController<int> _spinController =
      StreamController<int>.broadcast();
  int _winningIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadInitialData();
  }

  @override
  void dispose() {
    _spinController.close();
    _tabController.dispose();
    super.dispose();
  }

  Color _getWheelColor(int index) {
    // Updated to match TeachOS dynamic branding
    final colors = [
      _Brand.primary,
      _Brand.blueAccent,
      const Color(0xFF7C3AED), // Deep purple
      _Brand.primaryMid,
      _Brand.amberWarning,
      const Color(0xFF0D9488), // Teal accent
    ];
    return colors[index % colors.length];
  }

  Future<void> _loadInitialData() async {
    setState(() => _loadingClasses = true);
    try {
      final active = await _sectionRepo.getActiveSections();
      final archived = await _sectionRepo.getArchivedSections();

      Map<String, Map<String, int>> statsCache = {};
      for (var section in [...active, ...archived]) {
        final counts = await _sectionRepo.getGenderCounts(section.id);
        statsCache[section.id] = counts;
      }

      setState(() {
        _activeSections = active;
        _archivedSections = archived;
        _sectionGenderStats = statsCache;
        _loadingClasses = false;
      });
    } catch (e) {
      debugPrint('Database query exception: $e');
      setState(() => _loadingClasses = false);
    }
  }

  Future<void> _loadClassRoster(Section section) async {
    setState(() {
      _selectedSection = section;
      _loadingRoster = true;
      _pickedStudent = null;
      _errorMessage = null;
    });

    try {
      final db = await DatabaseService.instance.database;
      final List<Map<String, dynamic>> result = await db.rawQuery(
        '''
        SELECT s.* FROM enrollments e
        INNER JOIN students s ON e.student_id = s.id
        WHERE e.section_id = ?
      ''',
        [section.id],
      );

      if (mounted) {
        setState(() {
          _currentClassRoster = result;
          _remainingStudents = List.from(result);
          _loadingRoster = false;
        });
      }
    } catch (e) {
      debugPrint('Error pulling section roster: $e');
      if (mounted) {
        setState(() {
          _loadingRoster = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  void _spinWheel() {
    if (_remainingStudents.isEmpty) return;

    // FIX: Handle single student picker scenario without soft-locking the wheel UI
    if (_remainingStudents.length == 1) {
      setState(() {
        _isShuffling = true;
        _pickedStudent = null;
        _winningIndex = 0;
      });

      Future.delayed(const Duration(milliseconds: 600), () {
        if (!mounted) return;
        setState(() {
          _pickedStudent = _remainingStudents[0];
          _remainingStudents.clear();
          _isShuffling = false;
        });
      });
      return;
    }

    setState(() {
      _isShuffling = true;
      _pickedStudent = null;
      _winningIndex = Random().nextInt(_remainingStudents.length);
    });

    _spinController.add(_winningIndex);
  }

  void _resetRosterPool() {
    setState(() {
      _remainingStudents = List.from(_currentClassRoster);
      _pickedStudent = null;
      _isShuffling = false;
    });
  }

  Widget _buildLastStudentCard() {
    final student = _remainingStudents.first;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Icon(
          Icons.person_pin_rounded,
          size: 64,
          color: _Brand.primaryMid,
        ),
        const SizedBox(height: 16),
        const Text(
          'ONE STUDENT REMAINING',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: _Brand.mutedText,
            letterSpacing: 1,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          (student['full_name'] ?? 'Unknown').toString().toUpperCase(),
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w900,
            color: _Brand.charcoal,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_selectedSection != null) {
      return _buildPickerEngineInterface();
    }

    return Scaffold(
      backgroundColor: _Brand.bgSurface,
      appBar: AppBar(
        title: const Text(
          'Random Student Picker',
          style: TextStyle(fontWeight: FontWeight.bold, color: _Brand.charcoal),
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        bottom: TabBar(
          controller: _tabController,
          labelColor: _Brand.primaryDark,
          unselectedLabelColor: _Brand.mutedText,
          indicatorColor: _Brand.primaryDark,
          indicatorWeight: 3,
          tabs: const [
            Tab(text: 'Active Classes'),
            Tab(text: 'Archived / Past Years'),
          ],
        ),
      ),
      body: _loadingClasses
          ? const Center(
              child: CircularProgressIndicator(color: _Brand.primary),
            )
          : TabBarView(
              controller: _tabController,
              children: [
                _buildClassGridList(_activeSections, isActivePool: true),
                _buildClassGridList(_archivedSections, isActivePool: false),
              ],
            ),
    );
  }

  Widget _buildClassGridList(
    List<Section> sections, {
    required bool isActivePool,
  }) {
    if (sections.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.folder_off_rounded,
              size: 48,
              color: Colors.grey.shade300,
            ),
            const SizedBox(height: 12),
            Text(
              isActivePool
                  ? 'No active classes configured for this school year.'
                  : 'No archived class structures detected.',
              style: const TextStyle(color: _Brand.mutedText, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16.0),
      itemCount: sections.length,
      itemBuilder: (context, index) {
        final section = sections[index];
        final stats =
            _sectionGenderStats[section.id] ?? {'males': 0, 'females': 0};
        final totalCount = stats['males']! + stats['females']!;

        return Card(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.fromLTRB(0, 0, 0, 12.0),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: Colors.grey.shade200, width: 1),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => _loadClassRoster(section),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isActivePool
                          ? _Brand.primarySurf
                          : Colors.grey.shade100,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.casino_rounded,
                      color: isActivePool
                          ? _Brand.primaryDark
                          : _Brand.mutedText,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${section.gradeLevel} - ${section.name}',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: _Brand.charcoal,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: _Brand.bgSurface,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                section.schoolYearId,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: _Brand.mutedText,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$totalCount Students total',
                              style: const TextStyle(
                                fontSize: 12,
                                color: _Brand.mutedText,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_ios_rounded,
                    color: Colors.grey.shade300,
                    size: 16,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPickerEngineInterface() {
    final sectionTitle =
        '${_selectedSection!.gradeLevel} - ${_selectedSection!.name}';

    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: _Brand.charcoal),
          onPressed: () => setState(() => _selectedSection = null),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              sectionTitle,
              style: const TextStyle(
                color: _Brand.charcoal,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            Text(
              'School Year ${_selectedSection!.schoolYearId}',
              style: const TextStyle(color: _Brand.mutedText, fontSize: 12),
            ),
          ],
        ),
        backgroundColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, color: _Brand.primaryMid),
            tooltip: 'Reset Picking Pool',
            onPressed: _resetRosterPool,
          ),
        ],
      ),
      body: _loadingRoster
          ? const Center(
              child: CircularProgressIndicator(color: _Brand.primary),
            )
          : _errorMessage != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32.0),
                child: Text(
                  'Database Error:\n$_errorMessage',
                  style: const TextStyle(
                    color: _Brand.redText,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : _currentClassRoster.isEmpty
          ? _buildEmptyRosterNotice()
          : Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 24.0,
                vertical: 16.0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Roster Remaining Counter Badge
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: _Brand.bgSurface,
                        borderRadius: BorderRadius.circular(30),
                        border: Border.all(
                          color: Colors.grey.shade200,
                          width: 1,
                        ),
                      ),
                      child: Text(
                        'POOL RUNTIME: ${_remainingStudents.length} / ${_currentClassRoster.length} REMAINING',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: _Brand.mutedText,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Primary Display Section (Optimized layout tree)
                  Expanded(
                    child: _remainingStudents.isEmpty
                        ? const Center(
                            child: Text(
                              'ALL STUDENTS PICKED',
                              style: TextStyle(
                                color: _Brand.mutedText,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          )
                        : _remainingStudents.length == 1
                        ? Center(child: _buildLastStudentCard())
                        : FortuneWheel(
                            selected: _spinController.stream,
                            animateFirst: false,
                            physics: CircularPanPhysics(
                              duration: const Duration(seconds: 4),
                              curve: Curves.decelerate,
                            ),
                            onAnimationEnd: () {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (!mounted) return;
                                setState(() {
                                  _pickedStudent =
                                      _remainingStudents[_winningIndex];
                                  _remainingStudents.removeAt(_winningIndex);
                                  _isShuffling = false;
                                });
                              });
                            },
                            items: [
                              for (
                                int i = 0;
                                i < _remainingStudents.length;
                                i++
                              )
                                FortuneItem(
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 120,
                                    ),
                                    child: Text(
                                      _remainingStudents[i]['full_name'] ??
                                          'Unknown',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  style: FortuneItemStyle(
                                    color: _getWheelColor(i),
                                    borderColor: Colors.white,
                                    borderWidth: 2,
                                  ),
                                ),
                            ],
                          ),
                  ),

                  const SizedBox(height: 24),

                  // Winner Announcement Card
                  if (_pickedStudent != null && !_isShuffling)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: _Brand.blueSurf,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Colors.blue.shade200,
                          width: 2,
                        ),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'WINNER!',
                            style: TextStyle(
                              color: _Brand.blueAccent,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 1,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_pickedStudent!['full_name'] ?? 'Unknown'}'
                                .toUpperCase(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              color: _Brand.charcoal,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    const SizedBox(height: 86),

                  const SizedBox(height: 24),

                  // Interaction Control Buttons
                  ElevatedButton(
                    onPressed: (_isShuffling || _remainingStudents.isEmpty)
                        ? null
                        : _spinWheel,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _Brand.primaryDark,
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.grey.shade300,
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 0,
                    ),
                    child: Text(
                      _remainingStudents.isEmpty
                          ? 'POOL EXHAUSTED'
                          : _isShuffling
                          ? 'SPINNING...'
                          : 'SPIN THE WHEEL',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  TextButton(
                    onPressed: _isShuffling
                        ? null
                        : () => setState(() => _selectedSection = null),
                    style: TextButton.styleFrom(
                      foregroundColor: _Brand.mutedText,
                    ),
                    child: const Text(
                      'Return to Class Selection',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _buildEmptyRosterNotice() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.person_off_rounded,
              size: 48,
              color: Colors.grey.shade300,
            ),
            const SizedBox(height: 16),
            const Text(
              'No Students Enrolled',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: _Brand.charcoal,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'To execute recursive recitations, link records within the student directory database architecture first.',
              textAlign: TextAlign.center,
              style: TextStyle(color: _Brand.mutedText, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
