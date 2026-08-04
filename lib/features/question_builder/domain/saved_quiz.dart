import 'question_models.dart';
import 'lesson_language.dart';

class SavedQuiz {
  final String title;
  final DateTime createdAt;
  final LessonLanguage language;
  final List<GeneratedQuestion> questions;

  SavedQuiz({
    required this.title,
    required this.createdAt,
    required this.language,
    required this.questions,
  });
}
