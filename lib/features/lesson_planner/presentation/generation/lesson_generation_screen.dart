import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/models/lesson_plan_enums.dart';
import 'lesson_generation_controller.dart';
import 'lesson_section_card.dart';
import '../../domain/export/lesson_plan_docx_exporter.dart';

// ─── Reference Design Palette ────────────────────────────────────────────────
class _AppTheme {
  static const primary = Color(0xFF2563EB);
  static const primaryLight = Color(0xFFEEECFF);
  static const background = Color(0xFFF8F9FB);
  static const surface = Colors.white;
  static const textDark = Color(0xFF1E293B);
  static const textGrey = Color(0xFF64748B);
}
// ─────────────────────────────────────────────────────────────────────────────

extension _StringX on String {
  String get capitalizeFirst =>
      isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';

  /// Converts camelCase enum names to "Title Case" (e.g. learningObjectives -> Learning Objectives)
  String get toDisplayCase =>
      replaceAll(RegExp(r'(?<!^)(?=[A-Z])'), ' ').capitalizeFirst;
}

/// Shown when the user tries to leave while a section is still
/// generating. Returns true if they chose to leave anyway.
Future<bool?> _confirmLeaveWhileGenerating(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Leave while generating?'),
      content: const Text(
        'A section is still being generated. Leaving now will stop '
        'the generation — this section will not be saved.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Stay'),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Leave'),
        ),
      ],
    ),
  );
}

class LessonGenerationScreen extends StatefulWidget {
  const LessonGenerationScreen({super.key});

  @override
  State<LessonGenerationScreen> createState() => _LessonGenerationScreenState();
}

class _LessonGenerationScreenState extends State<LessonGenerationScreen> {
  // One GlobalKey per section so pills can scroll to that section's
  // position in the ListView regardless of how tall the content above
  // it currently is (each card's height varies once generated).
  final Map<LessonSectionType, GlobalKey> _sectionKeys = {
    for (final type in LessonSectionType.values) type: GlobalKey(),
  };

  final ScrollController _scrollController = ScrollController();
  LessonSectionType? _activeSection;
  bool _isProgrammaticScroll = false;

  // Export-in-progress flag — disables the button and swaps its label
  // for a spinner while the docx is being built/shared.
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_updateActiveSectionFromScroll);
    // Run once after the first layout so the correct pill is highlighted
    // even before the user scrolls at all.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _updateActiveSectionFromScroll(),
    );
  }

  @override
  void dispose() {
    _scrollController.removeListener(_updateActiveSectionFromScroll);
    _scrollController.dispose();
    super.dispose();
  }

  /// Picks whichever section's top edge has most recently scrolled past
  /// the top of the viewport -- i.e. the section currently occupying the
  /// reading position, not just "any part of it visible".
  void _updateActiveSectionFromScroll() {
    // Ignore intermediate frames of a tap-triggered animateTo -- only
    // user-driven scrolling should recompute the active section while
    // one is in flight. Otherwise every frame between the old and new
    // section flashes its own "closest section" guess, causing the
    // pill highlight to flicker through sections it's only passing over.
    if (_isProgrammaticScroll) return;

    final scrollableBox =
        _scrollController.position.context.storageContext.findRenderObject()
            as RenderBox?;
    if (scrollableBox == null) return;

    final viewportTop = scrollableBox.localToGlobal(Offset.zero).dy;
    const buffer = 8.0;
    final topThreshold = viewportTop + buffer;

    LessonSectionType? current;
    double smallestPositiveGap = double.infinity;

    for (final type in LessonSectionType.values) {
      final sectionContext = _sectionKeys[type]?.currentContext;
      if (sectionContext == null) continue;

      final renderBox = sectionContext.findRenderObject() as RenderBox?;
      if (renderBox == null || !renderBox.attached) continue;

      final topOffset = renderBox.localToGlobal(Offset.zero).dy;
      final gap = topOffset - topThreshold;

      if (gap <= 0 && gap.abs() < smallestPositiveGap) {
        smallestPositiveGap = gap.abs();
        current = type;
      }
    }

    current ??= LessonSectionType.values.first;

    if (current != _activeSection) {
      setState(() => _activeSection = current);
    }
  }

  Future<void> _scrollToSection(LessonSectionType type) async {
    final sectionContext = _sectionKeys[type]?.currentContext;
    if (sectionContext == null) return;

    final renderBox = sectionContext.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.attached) return;

    final scrollableBox =
        _scrollController.position.context.storageContext.findRenderObject()
            as RenderBox?;
    if (scrollableBox == null) return;

    // Position of the section's top edge relative to the ListView's own
    // viewport -- not raw screen coordinates -- so this is immune to
    // whatever's above the ListView (app bar, pills, divider).
    final sectionOffset = renderBox.localToGlobal(
      Offset.zero,
      ancestor: scrollableBox,
    );

    final targetOffset = (_scrollController.offset + sectionOffset.dy).clamp(
      _scrollController.position.minScrollExtent,
      _scrollController.position.maxScrollExtent,
    );

    _isProgrammaticScroll = true;
    await _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeInOut,
    );
    _isProgrammaticScroll = false;
  }

  Future<void> _exportToDocx(LessonGenerationController controller) async {
    setState(() => _isExporting = true);
    try {
      final bytes = await LessonPlanDocxExporter.export(
        controller.plan,
        controller.sections,
      );

      final fileName = LessonPlanDocxExporter.suggestedFileName(
        controller.plan,
      );
      final tempDir = await getTemporaryDirectory();
      final file = File('${tempDir.path}/$fileName.docx');
      await file.writeAsBytes(bytes, flush: true);

      if (!mounted) return;
      await Share.shareXFiles([XFile(file.path)], text: fileName);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Couldn't export the lesson plan. Please try again."),
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<LessonGenerationController>(
      builder: (context, controller, _) {
        final allGenerated = controller.sections.every((s) => s.isGenerated);

        // Check if ANY section is currently loading
        final isAnyLoading = LessonSectionType.values.any(
          (type) => controller.isLoading(type),
        );

        final title = controller.plan.lessonTitle.trim().isNotEmpty
            ? controller.plan.lessonTitle
            : 'Untitled Lesson';

        final subtitle = controller.plan.topic;

        return PopScope(
          // Blocks any pop attempt on this route — the AppBar's back
          // button, the system back gesture, and Navigator.pop() calls
          // from anywhere else — while a section is generating.
          canPop: !isAnyLoading,
          onPopInvokedWithResult: (didPop, result) async {
            if (didPop) return;
            final shouldLeave = await _confirmLeaveWhileGenerating(context);
            if (shouldLeave == true) {
              controller.cancelActiveGeneration();
              if (context.mounted) Navigator.of(context).pop();
            }
          },
          child: Scaffold(
            backgroundColor:
                _AppTheme.surface, // Clean white background like the mockup
            appBar: AppBar(
              backgroundColor: _AppTheme.surface,
              elevation: 0,
              centerTitle: true,
              leading: IconButton(
                icon: const Icon(Icons.arrow_back, color: _AppTheme.textDark),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              title: const Text(
                'AI Generated Lesson Plan', // Static title matching the mockup
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                  color: _AppTheme.textDark,
                ),
              ),
              actions: [
                if (!allGenerated)
                  Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: TextButton.icon(
                      // Disable the button if generation is ongoing
                      onPressed: isAnyLoading
                          ? null
                          : controller.generateAllUngenerated,
                      icon: Icon(
                        Icons.auto_awesome,
                        size: 18,
                        color: isAnyLoading
                            ? _AppTheme.textGrey
                            : _AppTheme.primary,
                      ),
                      label: Text(
                        'Generate All',
                        style: TextStyle(
                          color: isAnyLoading
                              ? _AppTheme.textGrey
                              : _AppTheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            body: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 1. Horizontal Category Pills (Overview, Objectives, etc.)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  child: Row(
                    children: LessonSectionType.values.map((type) {
                      final isActive = type == _activeSection;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: () {
                              // Immediate visual feedback -- don't wait for the
                              // scroll listener to catch up.
                              setState(() => _activeSection = type);
                              _scrollToSection(type);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: isActive
                                    ? _AppTheme.primary
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                type.name.toDisplayCase,
                                style: TextStyle(
                                  color: isActive
                                      ? Colors.white
                                      : _AppTheme.textGrey,
                                  fontWeight: isActive
                                      ? FontWeight.w600
                                      : FontWeight.w500,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),

                const Divider(height: 1, color: Color(0xFFF1F5F9)),

                // 2. Scrollable Document Body
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Mockup specific headers
                        const Text(
                          'Lesson Plan Preview',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: _AppTheme.textDark,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          title,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: _AppTheme.textDark,
                            height: 1.2,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 14,
                            color: _AppTheme.textGrey,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 32),

                        // Generated Content Sections
                        for (final type in LessonSectionType.values)
                          Padding(
                            key: _sectionKeys[type],
                            padding: const EdgeInsets.only(bottom: 24),
                            child: LessonSectionCard(
                              section: controller.sectionOf(type),
                              isLoading: controller.isLoading(type),
                              error: controller.errorFor(type),
                              onRegenerate: isAnyLoading
                                  ? () {}
                                  : () => controller.generate(type),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),

            // 3. Fixed Bottom Action Bar (Edit & Export side-by-side)
            bottomNavigationBar: allGenerated
                ? SafeArea(
                    child: Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: _AppTheme.surface,
                        border: Border(
                          top: BorderSide(
                            color: Colors.grey.shade100,
                            width: 1.5,
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () {
                                // TODO: Navigate to Edit flow
                              },
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                side: const BorderSide(
                                  color: _AppTheme.primary,
                                  width: 1.5,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: const Text(
                                'Edit',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: _AppTheme.primary,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: _isExporting
                                  ? null
                                  : () => _exportToDocx(controller),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _AppTheme.primary,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                              child: _isExporting
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text(
                                      'Export',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.white,
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : null,
          ),
        );
      },
    );
  }
}
