import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../data/models/lesson_plan_enums.dart';
import '../../generation/lesson_generation_entry.dart';
import '../lesson_planner_form_controller.dart';
import 'lesson_planner_styles.dart';
import 'step_progress_indicator.dart';

class LessonPlannerStep4 extends StatelessWidget {
  final VoidCallback onBack;
  const LessonPlannerStep4({super.key, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Consumer<LessonPlannerFormController>(
      builder: (context, controller, _) {
        final draft = controller.draft;
        final completeness = controller.completeness;
        final canGenerate = completeness.canGenerate;

        return ListView(
          padding: const EdgeInsets.all(24.0),
          children: [
            const StepProgressIndicator(
              currentStep: 4,
              title: "Final Settings",
              subtitle: 'Review requirements and generate.',
            ),

            // Additional Settings
            const Text(
              'Additional Settings',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Differentiated Instruction',
                style: TextStyle(fontSize: 14),
              ),
              activeColor: const Color(0xFF5352ED),
              value: draft.differentiatedInstruction,
              onChanged: controller.updateDifferentiatedInstruction,
            ),
            const SizedBox(height: 12),
            const Text(
              'Language',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF667085),
              ),
            ),
            const SizedBox(height: 6),
            DropdownButtonFormField<LessonLanguage>(
              value: draft.language,
              decoration: customInputDecoration(),
              items: LessonLanguage.values
                  .map((l) => DropdownMenuItem(value: l, child: Text(l.label)))
                  .toList(),
              onChanged: (val) {
                if (val != null) controller.updateLanguage(val);
              },
            ),
            const SizedBox(height: 16),
            const Text(
              'Special Instructions',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF667085),
              ),
            ),
            const SizedBox(height: 6),
            TextFormField(
              initialValue: draft.specialInstructions,
              maxLines: 3,
              decoration: customInputDecoration(
                hintText: 'e.g. Avoid internet activities.',
              ),
              onChanged: controller.updateSpecialInstructions,
            ),

            const SizedBox(height: 32),

            // Completeness Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8F9FD),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Completeness',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        '${completeness.overallPercent}%',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF5352ED),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: completeness.overallPercent / 100,
                    backgroundColor: Colors.grey[300],
                    color: const Color(0xFF5352ED),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 16),
                  if (!canGenerate)
                    Text(
                      'Missing: ${completeness.missingRequired.map((i) => i.label).join(', ')}',
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),

            const SizedBox(height: 32),

            // Generate Button
            buildPrimaryButton(
              label: 'Generate Lesson Plan',
              icon: Icons.auto_awesome,
              onPressed: canGenerate
                  ? () => _submit(context, controller)
                  : null,
            ),
          ],
        );
      },
    );
  }

  Future<void> _submit(
    BuildContext context,
    LessonPlannerFormController formController,
  ) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final sections = await formController.submitForGeneration();
      if (!context.mounted) return;
      navigator.pushReplacement(
        MaterialPageRoute(
          builder: (_) => LessonGenerationEntry(
            plan: formController.draft,
            initialSections: sections,
            generator: formController.generator,
            dao: formController.dao,
          ),
        ),
      );
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not save lesson plan: $e')),
      );
    }
  }
}
