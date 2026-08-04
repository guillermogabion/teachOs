import 'dart:convert';
import 'package:uuid/uuid.dart';
import 'package:flutter/foundation.dart';
// Adjust relative paths according to your actual folder layout
import '../../../core/database/database_service.dart';
import '../domain/question_models.dart';
import '../domain/lesson_language.dart';
import '../domain/saved_quiz.dart'; // <--- ADD THIS IMPORT

class QuizRepository {
  /// Saves a newly generated quiz into question_topics and question_bank_v2
  Future<void> saveGeneratedQuiz(SavedQuiz quiz) async {
    final db = await DatabaseService.instance.database;
    final topicId = const Uuid().v4();

    // 1. Insert the Topic (The Quiz Container)
    await db.insert('question_topics', {
      'id': topicId,
      'title': quiz.title,
      'created_at': quiz.createdAt.toIso8601String(),
    });

    // 2. Insert the Questions
    final batch = db.batch();
    for (final q in quiz.questions) {
      final questionId = const Uuid().v4();

      final metadata = {'answer': q.answer, 'language': quiz.language.name};

      batch.insert('question_bank_v2', {
        'id': questionId,
        'topic_id': topicId,
        'type': q.type == QuestionType.multipleChoice
            ? 'Multiple Choice'
            : 'Identification',
        'question_text': q.prompt,
        'metadata_tags': jsonEncode(metadata),
        'choices': jsonEncode(q.choices),
      });
    }

    await batch.commit(noResult: true);
  }

  /// Loads all quizzes for the List Screen
  Future<List<SavedQuiz>> loadAllQuizzes() async {
    final db = await DatabaseService.instance.database;

    final topicRows = await db.query(
      'question_topics',
      orderBy: 'created_at DESC',
    );

    final List<SavedQuiz> quizzes = [];

    for (final topicRow in topicRows) {
      final topicId = topicRow['id'] as String;

      final questionRows = await db.query(
        'question_bank_v2',
        where: 'topic_id = ?',
        whereArgs: [topicId],
      );

      final questions = <GeneratedQuestion>[];
      LessonLanguage language = LessonLanguage.english;

      for (final qRow in questionRows) {
        final metadataStr = qRow['metadata_tags'] as String?;
        final choicesStr = qRow['choices'] as String?;

        Map<String, dynamic> metadata = {};
        if (metadataStr != null && metadataStr.isNotEmpty) {
          try {
            final decoded = jsonDecode(metadataStr);
            // Only assign if it is actually a Map
            if (decoded is Map) {
              metadata = Map<String, dynamic>.from(decoded);
            } else {
              debugPrint(
                'Warning: Expected Map for metadata, got ${decoded.runtimeType}',
              );
            }
          } catch (e) {
            debugPrint('Error decoding metadata: $e');
          }
        }

        List<String> choices = [];
        if (choicesStr != null && choicesStr.isNotEmpty) {
          try {
            final decoded = jsonDecode(choicesStr);
            // Only assign if it is actually a List
            if (decoded is List) {
              choices = decoded.map((e) => e.toString()).toList();
            }
          } catch (e) {
            debugPrint('Error decoding choices: $e');
          }
        }

        if (questions.isEmpty && metadata.containsKey('language')) {
          language = metadata['language'] == 'filipino'
              ? LessonLanguage.filipino
              : LessonLanguage.english;
        }

        questions.add(
          GeneratedQuestion(
            type: qRow['type'] == 'Multiple Choice'
                ? QuestionType.multipleChoice
                : QuestionType.identification,
            prompt: qRow['question_text'] as String,
            choices: choices,
            answer: metadata['answer'] ?? '',
          ),
        );
      }

      quizzes.add(
        SavedQuiz(
          title: topicRow['title'] as String,
          createdAt: DateTime.parse(topicRow['created_at'] as String),
          language: language,
          questions: questions,
        ),
      );
    }

    return quizzes;
  }
}
