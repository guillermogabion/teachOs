import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../data/models/lesson_plan_enums.dart';
import '../lesson_planner_form_controller.dart';
import 'lesson_planner_styles.dart';
import 'step_progress_indicator.dart';

class LessonPlannerStep2 extends StatelessWidget {
  final VoidCallback onNext;
  final VoidCallback onBack;

  const LessonPlannerStep2({
    super.key,
    required this.onNext,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    return Consumer<LessonPlannerFormController>(
      builder: (context, controller, _) {
        final draft = controller.draft;
        final objectives = draft.objectives;

        return ListView(
          padding: const EdgeInsets.all(24.0),
          children: [
            const StepProgressIndicator(
              currentStep: 2,
              totalSteps: 4,
              title: 'Objectives & Audience',
              subtitle: 'Define what the students will learn.',
            ),

            // Objectives Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Learning Objectives',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF101828),
                  ),
                ),
                TextButton.icon(
                  onPressed: () =>
                      controller.updateObjectives([...objectives, '']),
                  icon: const Icon(
                    Icons.add,
                    size: 18,
                    color: Colors.blue, // Updated to blue
                  ),
                  label: const Text(
                    'Add',
                    style: TextStyle(
                      color: Colors.blue, // Updated to blue
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Objectives List
            for (var i = 0; i < objectives.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: objectives[i],
                        maxLines: null,
                        decoration: customInputDecoration(
                          hintText: 'e.g. Students will be able to...',
                        ),
                        onChanged: (val) {
                          final updated = List<String>.from(objectives);
                          updated[i] = val;
                          controller.updateObjectives(updated);
                        },
                      ),
                    ),
                    // Only show delete button if there is more than 1 objective
                    if (objectives.length > 1) ...[
                      const SizedBox(width: 8),
                      Padding(
                        padding: const EdgeInsets.only(top: 4.0),
                        child: IconButton(
                          icon: const Icon(
                            Icons.close,
                            color: Color(0xFF98A2B3),
                          ),
                          onPressed: () {
                            final updated = List<String>.from(objectives)
                              ..removeAt(i);
                            controller.updateObjectives(updated);
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),

            // AI Generate Button
            OutlinedButton.icon(
              onPressed: controller.isGeneratingObjectives
                  ? null
                  : controller.generateObjectives,
              icon: controller.isGeneratingObjectives
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.blue, // Updated to blue
                      ),
                    )
                  : const Icon(
                      Icons.auto_awesome,
                      color: Colors.blue,
                    ), // Updated to blue
              label: Text(
                controller.isGeneratingObjectives
                    ? 'Generating...'
                    : 'Generate with AI',
                style: const TextStyle(
                  color: Colors.blue, // Updated text to blue
                  fontWeight: FontWeight.w600,
                ),
              ),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                backgroundColor: const Color(
                  0xFFE3F2FD,
                ), // Updated to soft blue tint
                side: const BorderSide(
                  color: Colors.blue,
                  width: 1.5,
                ), // Updated border to blue
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
            if (controller.objectivesError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  controller.objectivesError!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 13),
                ),
              ),

            const SizedBox(height: 32),

            // Student Profile Section
            const Text(
              'Student Profile',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Color(0xFF101828),
              ),
            ),
            const SizedBox(height: 16),

            const Text(
              'Class Size',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF667085),
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              initialValue: draft.classSize?.toString() ?? '',
              keyboardType: TextInputType.number,
              onChanged: (v) => controller.updateClassSize(int.tryParse(v)),
              decoration: customInputDecoration(hintText: 'e.g. 40'),
            ),

            const SizedBox(height: 16),

            const Text(
              'Student Ability',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF667085),
              ),
            ),
            const SizedBox(height: 6),

            // Bottom Sheet Selector
            _buildAbilitySelector(context, draft.studentAbility, controller),

            const SizedBox(height: 32),

            buildPrimaryButton(label: 'Next', onPressed: onNext),
          ],
        );
      },
    );
  }

  Widget _buildAbilitySelector(
    BuildContext context,
    StudentAbility? currentAbility,
    LessonPlannerFormController controller,
  ) {
    final currentValue = currentAbility?.label ?? 'Select Ability Level';

    return InkWell(
      onTap: () => _showAbilityPicker(context, currentAbility, controller),
      borderRadius: BorderRadius.circular(14),
      child: InputDecorator(
        decoration: customInputDecoration(),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              currentValue,
              style: TextStyle(
                color: currentAbility != null
                    ? const Color(0xFF101828)
                    : Colors.grey[400],
              ),
            ),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              color: Color(0xFF667085),
            ),
          ],
        ),
      ),
    );
  }

  void _showAbilityPicker(
    BuildContext context,
    StudentAbility? current,
    LessonPlannerFormController controller,
  ) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Student Ability',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF101828),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: StudentAbility.values.length,
                itemBuilder: (_, i) {
                  final ability = StudentAbility.values[i];
                  return ListTile(
                    title: Text(ability.label),
                    trailing: ability == current
                        ? const Icon(
                            Icons.check_circle,
                            color: Colors.blue, // Updated checkmark to blue
                          )
                        : null,
                    onTap: () {
                      controller.updateStudentAbility(ability);
                      Navigator.pop(ctx);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
