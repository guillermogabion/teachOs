import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../lesson_planner_form_controller.dart';
import 'lesson_planner_styles.dart';
import 'step_progress_indicator.dart';

class LessonPlannerStep1 extends StatefulWidget {
  final VoidCallback onNext;
  const LessonPlannerStep1({super.key, required this.onNext});

  @override
  State<LessonPlannerStep1> createState() => _LessonPlannerStep1State();
}

class _LessonPlannerStep1State extends State<LessonPlannerStep1> {
  final _formKey = GlobalKey<FormState>();
  bool _autoValidate = false;

  void _handleNext() {
    FocusScope.of(context).unfocus();
    setState(() => _autoValidate = true);
    if (_formKey.currentState?.validate() ?? false) widget.onNext();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<LessonPlannerFormController>(
      builder: (context, controller, _) {
        final draft = controller.draft;
        return Form(
          key: _formKey,
          autovalidateMode: _autoValidate
              ? AutovalidateMode.always
              : AutovalidateMode.disabled,
          child: ListView(
            padding: const EdgeInsets.all(24.0),
            children: [
              const StepProgressIndicator(
                currentStep: 1,
                title: "Let's create a lesson plan",
                subtitle: 'Fill in the details to get started.',
              ),
              _buildBottomSheetSelector(
                context,
                label: 'Subject',
                value: draft.subject,
                options: [
                  'Mathematics',
                  'Science',
                  'English',
                  'Filipino',
                  'Araling Panlipunan',
                  'MAPEH',
                  'TLE',
                ],
                onSelected: controller.updateSubject,
              ),
              const SizedBox(height: 16),
              _buildBottomSheetSelector(
                context,
                label: 'Grade Level',
                value: draft.gradeLevel,
                options: List.generate(12, (i) => 'Grade ${i + 1}'),
                onSelected: controller.updateGradeLevel,
              ),
              const SizedBox(height: 16),
              _buildBottomSheetSelector(
                context,
                label: 'Quarter',
                value: draft.quarter,
                options: [
                  '1st Quarter',
                  '2nd Quarter',
                  '3rd Quarter',
                  '4th Quarter',
                ],
                onSelected: controller.updateQuarter,
              ),
              const SizedBox(height: 16),
              _buildTextField(
                'Lesson Title',
                draft.lessonTitle,
                controller.updateLessonTitle,
                required: true,
              ),
              const SizedBox(height: 16),
              _buildTextField(
                'Topic',
                draft.topic,
                controller.updateTopic,
                required: true,
              ),
              const SizedBox(height: 16),
              _buildTextField(
                'Learning Competency',
                draft.learningCompetency,
                controller.updateLearningCompetency,
                maxLines: 3,
                required: true,
              ),
              const SizedBox(height: 16),
              _buildTextField(
                'Duration (Minutes)',
                draft.lessonDurationMinutes == 0
                    ? ''
                    : draft.lessonDurationMinutes.toString(),
                (v) => controller.updateDurationMinutes(int.tryParse(v) ?? 0),
                isNumber: true,
                required: true,
              ),
              const SizedBox(height: 32),
              buildPrimaryButton(label: 'Next', onPressed: _handleNext),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTextField(
    String label,
    String initialValue,
    ValueChanged<String> onChanged, {
    bool required = false,
    int maxLines = 1,
    bool isNumber = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: Color(0xFF667085),
          ),
        ),
        const SizedBox(height: 6),
        TextFormField(
          initialValue: initialValue,
          maxLines: maxLines,
          keyboardType: isNumber ? TextInputType.number : TextInputType.text,
          onChanged: onChanged,
          validator: required
              ? (v) => (v == null || v.isEmpty) ? 'Required' : null
              : null,
          decoration: customInputDecoration(),
        ),
      ],
    );
  }

  Widget _buildBottomSheetSelector(
    BuildContext context, {
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String> onSelected,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: Color(0xFF667085),
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () => _showPicker(context, label, options, value, onSelected),
          borderRadius: BorderRadius.circular(14),
          child: InputDecorator(
            decoration: customInputDecoration(
              errorText: (_autoValidate && value.isEmpty) ? 'Required' : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  value.isNotEmpty ? value : 'Select $label',
                  style: TextStyle(
                    color: value.isNotEmpty
                        ? const Color(0xFF101828)
                        : Colors.grey[400],
                  ),
                ),
                const Icon(Icons.keyboard_arrow_down_rounded),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _showPicker(
    BuildContext context,
    String title,
    List<String> options,
    String current,
    ValueChanged<String> onSelected,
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
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (_, i) => ListTile(
                  title: Text(options[i]),
                  trailing: options[i] == current
                      ? const Icon(Icons.check_circle, color: Color(0xFF5352ED))
                      : null,
                  onTap: () {
                    onSelected(options[i]);
                    Navigator.pop(ctx);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
