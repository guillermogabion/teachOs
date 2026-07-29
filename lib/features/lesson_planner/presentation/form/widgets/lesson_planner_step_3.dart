import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../data/models/lesson_plan_enums.dart';
import '../lesson_planner_form_controller.dart';
import 'lesson_planner_styles.dart';
import 'step_progress_indicator.dart';

class LessonPlannerStep3 extends StatelessWidget {
  final VoidCallback onNext;
  final VoidCallback onBack;

  const LessonPlannerStep3({
    super.key,
    required this.onNext,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<LessonPlannerFormController>(
      builder: (context, controller, _) {
        final draft = controller.draft;
        return ListView(
          padding: const EdgeInsets.all(24.0),
          children: [
            const StepProgressIndicator(
              currentStep: 3,
              title: "Pedagogy & Resources",
              subtitle: 'Select teaching methods and materials.',
            ),

            _buildChipGroup(
              'Teaching Strategy',
              TeachingStrategy.values,
              draft.teachingStrategies,
              (e) => e.label,
              controller.toggleTeachingStrategy,
            ),
            const SizedBox(height: 24),

            _buildChipGroup(
              'Learning Styles',
              LearningStyle.values,
              draft.learningStyles,
              (e) => e.label,
              controller.toggleLearningStyle,
            ),
            const SizedBox(height: 24),

            _buildChipGroup(
              'Available Resources',
              ClassroomResource.values,
              draft.resources,
              (e) => e.label,
              controller.toggleResource,
            ),
            const SizedBox(height: 24),

            _buildChipGroup(
              'Assessment Type',
              AssessmentType.values,
              draft.assessmentTypes,
              (e) => e.label,
              controller.toggleAssessmentType,
            ),
            const SizedBox(height: 24),

            _buildChipGroup(
              "Bloom's Taxonomy",
              BloomsLevel.values,
              draft.bloomsLevels,
              (e) => e.label,
              controller.toggleBloomsLevel,
            ),
            const SizedBox(height: 32),

            // Replaced _buildNextButton with the shared buildPrimaryButton
            buildPrimaryButton(label: 'Next', onPressed: onNext),
          ],
        );
      },
    );
  }

  Widget _buildChipGroup<T>(
    String title,
    List<T> options,
    List<T> selected,
    String Function(T) labelOf,
    ValueChanged<T> onToggle,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: options.map((option) {
            final isSelected = selected.contains(option);
            return FilterChip(
              label: Text(
                labelOf(option),
                style: TextStyle(
                  color: isSelected ? Colors.white : Colors.black87,
                ),
              ),
              selected: isSelected,
              showCheckmark: false,
              selectedColor: const Color(0xFF5352ED),
              backgroundColor: const Color(0xFFF1F3F9),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: BorderSide.none,
              ),
              onSelected: (_) => onToggle(option),
            );
          }).toList(),
        ),
      ],
    );
  }
}
