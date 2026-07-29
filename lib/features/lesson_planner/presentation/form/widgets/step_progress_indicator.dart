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
    const lineColor = Color(0xFFEAECF0);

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
        const SizedBox(height: 14),

        // Stepper Track with Connected Line
        SizedBox(
          width: 150, // Controls the spread of the steps
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Continuous background line connecting the steps
              Container(height: 2, color: lineColor),
              // Row of step nodes
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(totalSteps, (index) {
                  final stepIndex = index + 1;
                  final isActive = stepIndex == currentStep;
                  final isCompleted = stepIndex < currentStep;

                  return Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isActive || isCompleted
                          ? primaryColor
                          : Colors.white,
                      border: Border.all(
                        color: isActive || isCompleted
                            ? primaryColor
                            : const Color(0xFFD0D5DD),
                        width: 2,
                      ),
                    ),
                    child: isActive
                        ? Center(
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white,
                              ),
                            ),
                          )
                        : null,
                  );
                }),
              ),
            ],
          ),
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
