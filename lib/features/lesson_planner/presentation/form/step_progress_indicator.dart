import 'package:flutter/material.dart';

class StepProgressIndicator extends StatelessWidget {
  final int currentStep;
  final int totalSteps;
  final String title;
  final String subtitle;

  const StepProgressIndicator({
    super.key,
    required this.currentStep,
    this.totalSteps = 4,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    const primaryColor = Color(0xFF5352ED);
    const textPrimary = Color(0xFF101828);
    const textSecondary = Color(0xFF667085);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          'Step $currentStep of $totalSteps',
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: textSecondary,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: List.generate(totalSteps, (index) {
            final stepIndex = index + 1;
            final isActive = stepIndex == currentStep;
            final isCompleted = stepIndex < currentStep;

            return AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              margin: const EdgeInsets.symmetric(horizontal: 4.0),
              width: isActive ? 12 : 8,
              height: isActive ? 12 : 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isActive
                    ? primaryColor
                    : (isCompleted
                          ? primaryColor.withOpacity(0.5)
                          : Colors.transparent),
                border: Border.all(
                  color: isActive || isCompleted
                      ? primaryColor
                      : const Color(0xFFD0D5DD),
                  width: isActive ? 2.5 : 1.5,
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: 24),
        Text(
          title,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: textPrimary,
            letterSpacing: -0.3,
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 14, color: textSecondary),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}
