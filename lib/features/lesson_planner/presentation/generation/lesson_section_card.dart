import 'package:flutter/material.dart';

import '../../data/models/lesson_plan_enums.dart';
import '../../data/models/lesson_section_model.dart';
import '../../../../shared/widgets/bouncing_logo_loader.dart'; // Make sure this path is correct!

class LessonSectionCard extends StatelessWidget {
  final LessonSection section;
  final bool isLoading;
  final String? error;
  final VoidCallback onRegenerate;

  const LessonSectionCard({
    super.key,
    required this.section,
    required this.isLoading,
    required this.error,
    required this.onRegenerate,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    section.sectionType.label,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Color(0xFF1E293B), // Dark text color
                    ),
                  ),
                ),
                if (section.isEdited)
                  const Padding(
                    padding: EdgeInsets.only(right: 8),
                    child: Chip(
                      label: Text('Edited', style: TextStyle(fontSize: 11)),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                _RegenerateButton(
                  isLoading: isLoading,
                  onPressed: onRegenerate,
                ),
              ],
            ),
            const Divider(height: 24),

            // ─── IMPLEMENTATION IS HERE ──────────────────────────────────────
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(
                  vertical: 32,
                ), // Added more room for the bounce
                child: Center(
                  child:
                      BouncingLogoLoader(), // Replaced CircularProgressIndicator
                ),
              )
            // ─────────────────────────────────────────────────────────────────
            else if (error != null)
              _ErrorState(message: error!, onRetry: onRegenerate)
            else if (!section.isGenerated)
              _EmptyState(onGenerate: onRegenerate)
            else
              _SectionContent(section: section),
          ],
        ),
      ),
    );
  }
}

class _RegenerateButton extends StatelessWidget {
  final bool isLoading;
  final VoidCallback onPressed;
  const _RegenerateButton({required this.isLoading, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Regenerate',
      onPressed: isLoading ? null : onPressed,
      icon: const Icon(Icons.refresh, color: Color(0xFF64748B)),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onGenerate;
  const _EmptyState({required this.onGenerate});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: OutlinedButton.icon(
          onPressed: onGenerate,
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF2563EB),
            side: const BorderSide(color: Color(0xFF2563EB)),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          icon: const Icon(Icons.auto_awesome, size: 18),
          label: const Text('Generate Section'),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _ErrorState({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFCA5A5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.error_outline,
                color: Color(0xFFDC2626),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(
                    color: Color(0xFF991B1B),
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFDC2626),
              side: const BorderSide(color: Color(0xFFDC2626)),
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// Renders contentJson according to the known shape for each section
/// type (matching section_prompt_templates.dart's schemas).
class _SectionContent extends StatelessWidget {
  final LessonSection section;
  const _SectionContent({required this.section});

  @override
  Widget build(BuildContext context) {
    final json = section.contentJson;

    switch (section.sectionType) {
      case LessonSectionType.objectives:
        return _bulletList(json['objectives']);
      case LessonSectionType.motivation:
        return _keyValueBlock({
          'Activity': json['activityName'],
          'Description': json['description'],
          'Materials': (json['materialsNeeded'] as List?)?.join(', '),
          'Minutes': json['estimatedMinutes'],
        });
      case LessonSectionType.review:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              json['summary']?.toString() ?? '',
              style: const TextStyle(height: 1.5),
            ),
            const SizedBox(height: 12),
            _bulletList(json['recallQuestions']),
          ],
        );
      case LessonSectionType.lessonProper:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              json['explanation']?.toString() ?? '',
              style: const TextStyle(height: 1.5),
            ),
            const SizedBox(height: 16),
            const Text(
              'Key Points:',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 4),
            _bulletList(json['keyPoints']),
            const SizedBox(height: 16),
            const Text(
              'Examples:',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 4),
            _bulletList(json['examples']),
          ],
        );
      case LessonSectionType.guidedPractice:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _bulletList(json['steps']),
            const SizedBox(height: 16),
            _keyValueBlock({
              'Teacher Role': json['teacherRole'],
              'Student Role': json['studentRole'],
            }),
          ],
        );
      case LessonSectionType.independentActivity:
        return _keyValueBlock({
          'Task': json['task'],
          'Instructions': json['instructions'],
          'Minutes': json['estimatedMinutes'],
        });
      case LessonSectionType.assessment:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              json['assessmentType']?.toString() ?? '',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            _bulletList(json['items']),
            if (json['rubric'] != null) ...[
              const SizedBox(height: 16),
              _keyValueBlock({'Rubric': json['rubric']}),
            ],
          ],
        );
      case LessonSectionType.assignment:
        return _keyValueBlock({'Task': json['task'], 'Notes': json['notes']});
      case LessonSectionType.reflection:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _keyValueBlock({'Teacher Prompt': json['teacherPrompt']}),
            const SizedBox(height: 12),
            const Text(
              'Student Prompts:',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: Color(0xFF1E293B),
              ),
            ),
            const SizedBox(height: 4),
            _bulletList(json['studentPrompts']),
          ],
        );
    }
  }

  Widget _bulletList(dynamic items) {
    if (items is! List || items.isEmpty) {
      return const Text('—', style: TextStyle(color: Colors.black45));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: items
          .map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '• ',
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.2,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '$item',
                      style: const TextStyle(
                        height: 1.4,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _keyValueBlock(Map<String, dynamic> pairs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: pairs.entries
          .where((e) => e.value != null && e.value.toString().isNotEmpty)
          .map(
            (e) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 100, // Fixed width for clean alignment
                    child: Text(
                      '${e.key}: ',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF475569),
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${e.value}',
                      style: const TextStyle(
                        color: Color(0xFF334155),
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
    );
  }
}
