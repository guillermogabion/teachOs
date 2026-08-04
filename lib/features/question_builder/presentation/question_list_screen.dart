import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

// Import domain models and repository
import '../domain/saved_quiz.dart';
import '../domain/question_models.dart';
import '../domain/lesson_language.dart';
import '../repository/quiz_repository.dart';
import 'lesson_question_gen_screen.dart';
import 'package:teacheros/ai/generation/llm_runner.dart';
import 'package:teacheros/ai/ai_service.dart';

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

class QuizListScreen extends StatefulWidget {
  final OnDeviceLlmRunner runner;

  const QuizListScreen({super.key, required this.runner});

  @override
  State<QuizListScreen> createState() => _QuizListScreenState();
}

class _QuizListScreenState extends State<QuizListScreen> {
  final QuizRepository _repository = QuizRepository();
  List<SavedQuiz> _savedQuizzes = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadQuizzes();
  }

  Future<void> _loadQuizzes() async {
    setState(() => _isLoading = true);
    final quizzes = await _repository.loadAllQuizzes();
    if (mounted) {
      setState(() {
        _savedQuizzes = quizzes;
        _isLoading = false;
      });
    }
  }

  Future<void> _openGenerator() async {
    final newQuiz = await Navigator.push<SavedQuiz?>(
      context,
      MaterialPageRoute(
        builder: (context) => LessonQuestionGenScreen(runner: widget.runner),
      ),
    );

    if (newQuiz != null) {
      await _repository.saveGeneratedQuiz(newQuiz);
      await _loadQuizzes();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _AppTheme.background,
      appBar: AppBar(
        backgroundColor: _AppTheme.background,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: _AppTheme.textDark),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'AI Quizzes',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _AppTheme.textDark,
          ),
        ),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _savedQuizzes.isEmpty
          ? _buildEmptyState()
          : _buildQuizList(),

      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openGenerator,
        backgroundColor: _AppTheme.primary,
        icon: const Icon(Icons.auto_awesome, color: Colors.white),
        label: const Text(
          'Generate Quiz',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                color: _AppTheme.primaryLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.psychology_outlined,
                size: 64,
                color: _AppTheme.primary,
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'No quizzes generated yet',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: _AppTheme.textDark,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Tap the button below to upload lesson materials and generate an AI quiz.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                color: _AppTheme.textGrey,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuizList() {
    return ListView.builder(
      padding: const EdgeInsets.all(24),
      itemCount: _savedQuizzes.length,
      itemBuilder: (context, index) {
        final quiz = _savedQuizzes[index];
        final formattedDate = DateFormat('MMM d, yyyy').format(quiz.createdAt);
        final langText = quiz.language == LessonLanguage.filipino
            ? 'Filipino'
            : 'English';

        return InkWell(
          onTap: () {
            // TODO: Navigate to a detailed view to take or edit the quiz
          },
          borderRadius: BorderRadius.circular(12),
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: _AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.grey.shade200),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _AppTheme.primaryLight.withOpacity(0.5),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.quiz_outlined,
                    color: _AppTheme.primary,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        quiz.title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 16,
                          color: _AppTheme.textDark,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${quiz.questions.length} Questions • $langText • $formattedDate',
                        style: const TextStyle(
                          fontSize: 12,
                          color: _AppTheme.textGrey,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: Colors.grey.shade400),
              ],
            ),
          ),
        );
      },
    );
  }
}
