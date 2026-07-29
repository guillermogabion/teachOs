import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'lesson_planner_form_controller.dart';
import 'widgets/lesson_planner_step_1.dart';
import 'widgets/lesson_planner_step_2.dart';
import 'widgets/lesson_planner_step_3.dart';
import 'widgets/lesson_planner_step_4.dart';

class LessonPlannerFormScreen extends StatefulWidget {
  const LessonPlannerFormScreen({super.key});

  @override
  State<LessonPlannerFormScreen> createState() =>
      _LessonPlannerFormScreenState();
}

class _LessonPlannerFormScreenState extends State<LessonPlannerFormScreen> {
  final PageController _pageController = PageController();

  void _nextStep() {
    _pageController.nextPage(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  void _previousStep() {
    if (_pageController.page == 0) {
      Navigator.of(context).pop();
    } else {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Color(0xFF101828)),
          onPressed: _previousStep,
        ),
        title: const Text(
          'Lesson Planner',
          style: TextStyle(
            color: Color(0xFF101828),
            fontWeight: FontWeight.bold,
            fontSize: 18,
          ),
        ),
        centerTitle: true,
      ),
      body: PageView(
        controller: _pageController,
        physics: const NeverScrollableScrollPhysics(), // Prevent manual swipe
        children: [
          LessonPlannerStep1(onNext: _nextStep),
          LessonPlannerStep2(onNext: _nextStep, onBack: _previousStep),
          LessonPlannerStep3(onNext: _nextStep, onBack: _previousStep),
          LessonPlannerStep4(onBack: _previousStep),
        ],
      ),
    );
  }
}
