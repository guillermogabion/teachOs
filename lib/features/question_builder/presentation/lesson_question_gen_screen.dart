import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../../ai/generation/llm_runner.dart';
import '../domain/lesson_language.dart';
import '../domain/question_generator.dart';
import '../domain/question_models.dart';
import '../data/lesson_file_type.dart';
import '../data/lesson_text_extractor.dart';
import '../domain/saved_quiz.dart';

// ─── Reference Design Palette ────────────────────────────────────────────────
class _AppTheme {
  static const primary = Color(0xFF2563EB);
  static const primaryLight = Color(0xFFEEECFF);
  static const background = Color(0xFFF8F9FB);
  static const surface = Colors.white;
  static const textDark = Color(0xFF1E293B);
  static const textGrey = Color(0xFF64748B);
  static const success = Color(0xFF10B981);
  static const successLight = Color(0xFFECFDF5);
  static const error = Color(0xFFEF4444);
}
// ─────────────────────────────────────────────────────────────────────────────

const int kMaxLessonFiles = 15;

enum _LanguageOption { auto, english, filipino }

class LessonQuestionGenScreen extends StatefulWidget {
  final OnDeviceLlmRunner runner;

  const LessonQuestionGenScreen({super.key, required this.runner});

  @override
  State<LessonQuestionGenScreen> createState() =>
      _LessonQuestionGenScreenState();
}

class _ImportedFile {
  _ImportedFile({required this.name, required this.path, required this.type});

  final String name;
  final String path;
  final LessonFileType type;

  bool isExtracting = true;
  String? text;
  String? error;
}

class _LessonQuestionGenScreenState extends State<LessonQuestionGenScreen> {
  final _extractor = LessonTextExtractor();
  late final _generator = QuestionGenerator(widget.runner);

  final List<_ImportedFile> _files = [];
  final StringBuffer _rawOutput = StringBuffer();
  List<GeneratedQuestion> _questions = [];

  bool _isGenerating = false;
  bool _showRawOutput = false;
  String? _error;

  int _generatedSoFar = 0;
  LessonLanguage? _resolvedLanguage;

  static const List<int> kQuestionCountOptions = [3, 5, 8, 10, 20, 30, 50];
  static const List<int> kChoiceCountOptions = [3, 4, 5];

  int _questionCount = 5;
  int _choiceCount = 4;
  _LanguageOption _languageOption = _LanguageOption.auto;

  bool get _hasUsableText => _files.any((f) => (f.text ?? '').isNotEmpty);

  Future<void> _pickFiles() async {
    final remainingSlots = kMaxLessonFiles - _files.length;
    if (remainingSlots <= 0) {
      setState(() {
        _error =
            'You\'ve reached the $kMaxLessonFiles-file limit for one '
            'quiz. Remove a file below to add another.';
      });
      return;
    }

    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: LessonFileTypeX.allowedExtensions,
      allowMultiple: true,
    );
    if (result == null || result.files.isEmpty) return;

    var picked = result.files;
    String? limitNotice;
    if (picked.length > remainingSlots) {
      limitNotice =
          'Only added $remainingSlots of ${picked.length} files '
          '— the $kMaxLessonFiles-file limit was reached.';
      picked = picked.sublist(0, remainingSlots);
    }

    setState(() {
      _questions = [];
      _rawOutput.clear();
      _error = limitNotice;
    });

    for (final platformFile in picked) {
      final path = platformFile.path;
      if (path == null) continue;

      final type = LessonFileTypeX.fromExtension(path);
      if (type == null) continue;

      final imported = _ImportedFile(
        name: path.split(Platform.pathSeparator).last,
        path: path,
        type: type,
      );
      setState(() => _files.add(imported));
      unawaited(_extractOne(imported));
    }
  }

  Future<void> _extractOne(_ImportedFile file) async {
    try {
      final text = await _extractor.extractText(file.path, file.type);
      if (!mounted) return;
      setState(() {
        if (text.trim().isEmpty) {
          file.error = 'No readable text found.';
        } else {
          file.text = text;
        }
        file.isExtracting = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        file.error = 'Could not read file: $e';
        file.isExtracting = false;
      });
    }
  }

  void _removeFile(_ImportedFile file) {
    setState(() {
      _files.remove(file);
      _questions = [];
      _rawOutput.clear();
    });
  }

  Future<void> _generateQuestions() async {
    final combined = _files
        .where((f) => (f.text ?? '').isNotEmpty)
        .map((f) => '=== ${f.name} ===\n${f.text}')
        .join('\n\n');

    if (combined.trim().isEmpty) return;

    setState(() {
      _rawOutput.clear();
      _questions = [];
      _error = null;
      _isGenerating = true;
      _showRawOutput = false;
      _generatedSoFar = 0;
      _resolvedLanguage = null;
    });

    final LessonLanguage? forcedLanguage = switch (_languageOption) {
      _LanguageOption.auto => null,
      _LanguageOption.english => LessonLanguage.english,
      _LanguageOption.filipino => LessonLanguage.filipino,
    };

    try {
      if (!widget.runner.isLoaded) {
        await widget.runner.loadModel();
      }
      final questions = await _generator.generate(
        combined,
        count: _questionCount,
        choiceCount: _choiceCount,
        language: forcedLanguage,
        onToken: (t) => setState(() => _rawOutput.write(t)),
        onBatchProgress: (completed, total) =>
            setState(() => _generatedSoFar = completed),
        onLanguageDetected: (lang) => setState(() => _resolvedLanguage = lang),
      );
      setState(() => _questions = questions);
      if (questions.isEmpty) {
        setState(() {
          _error =
              'The model did not return questions in the expected format. '
              'Small models are inconsistent — try again, or trim down to fewer/shorter files.';
        });
      } else if (questions.length < _questionCount) {
        setState(() {
          _error =
              'Generated ${questions.length} of $_questionCount — a few '
              'came back incomplete and were dropped rather than shown broken. '
              'Try again to fill the rest, or lower the count.';
        });
      }
    } catch (e) {
      setState(() => _error = 'Generation failed: $e');
    } finally {
      setState(() => _isGenerating = false);
    }
  }

  InputDecoration _buildInputDecoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(
        fontSize: 14,
        color: _AppTheme.textGrey,
        fontWeight: FontWeight.w500,
      ),
      floatingLabelStyle: const TextStyle(
        color: _AppTheme.primary,
        fontWeight: FontWeight.w600,
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      fillColor: _AppTheme.surface,
      filled: true,
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: Colors.grey.shade200, width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: _AppTheme.primary, width: 1.5),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String languageLabel(_LanguageOption o) => switch (o) {
      _LanguageOption.auto => 'Auto-Detect',
      _LanguageOption.english => 'English',
      _LanguageOption.filipino => 'Filipino',
    };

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
          'Quiz Generator',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: _AppTheme.textDark,
          ),
        ),
      ),
      body: _questions.isEmpty
          ? _buildConfigView(languageLabel)
          : _buildPreviewView(),
    );
  }

  Widget _buildConfigView(String Function(_LanguageOption) languageLabel) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      children: [
        const Center(
          child: Text(
            'Choose Quiz Settings',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: _AppTheme.textDark,
            ),
          ),
        ),
        const SizedBox(height: 24),

        // Settings Form
        DropdownButtonFormField<int>(
          value: _questionCount,
          icon: const Icon(
            Icons.keyboard_arrow_down,
            color: _AppTheme.textGrey,
          ),
          decoration: _buildInputDecoration('Number of Questions'),
          items: kQuestionCountOptions.map((n) {
            return DropdownMenuItem(
              value: n,
              child: Text(
                '$n Questions',
                style: const TextStyle(color: _AppTheme.textDark),
              ),
            );
          }).toList(),
          onChanged: (n) {
            if (n != null) setState(() => _questionCount = n);
          },
        ),
        const SizedBox(height: 16),

        DropdownButtonFormField<int>(
          value: _choiceCount,
          icon: const Icon(
            Icons.keyboard_arrow_down,
            color: _AppTheme.textGrey,
          ),
          decoration: _buildInputDecoration('Choices per Question'),
          items: kChoiceCountOptions.map((n) {
            return DropdownMenuItem(
              value: n,
              child: Text(
                '$n Choices',
                style: const TextStyle(color: _AppTheme.textDark),
              ),
            );
          }).toList(),
          onChanged: (n) {
            if (n != null) setState(() => _choiceCount = n);
          },
        ),
        const SizedBox(height: 16),

        DropdownButtonFormField<_LanguageOption>(
          value: _languageOption,
          icon: const Icon(
            Icons.keyboard_arrow_down,
            color: _AppTheme.textGrey,
          ),
          decoration: _buildInputDecoration('Language'),
          items: _LanguageOption.values.map((o) {
            return DropdownMenuItem(
              value: o,
              child: Text(
                languageLabel(o),
                style: const TextStyle(color: _AppTheme.textDark),
              ),
            );
          }).toList(),
          onChanged: (o) {
            if (o != null) setState(() => _languageOption = o);
          },
        ),
        const SizedBox(height: 24),

        // File Uploader
        const Text(
          'Lesson Materials',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: _AppTheme.textDark,
          ),
        ),
        const SizedBox(height: 12),
        InkWell(
          onTap: _pickFiles,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 20),
            decoration: BoxDecoration(
              color: _AppTheme.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: _AppTheme.primary.withOpacity(0.3),
                width: 1.5,
                style: BorderStyle.solid,
              ),
            ),
            child: Column(
              children: [
                Icon(
                  Icons.upload_file_rounded,
                  color: _AppTheme.primary,
                  size: 32,
                ),
                const SizedBox(height: 8),
                Text(
                  _files.isEmpty
                      ? 'Upload lesson files (PDF, DOCX, Images)'
                      : 'Add more files (${_files.length}/$kMaxLessonFiles)',
                  style: const TextStyle(
                    fontSize: 14,
                    color: _AppTheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),

        if (_error != null) ...[
          const SizedBox(height: 12),
          Text(
            _error!,
            style: const TextStyle(color: _AppTheme.error, fontSize: 13),
          ),
        ],

        if (_files.isNotEmpty) ...[
          const SizedBox(height: 12),
          ..._files.map(
            (f) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _FileRow(file: f, onRemove: () => _removeFile(f)),
            ),
          ),
        ],

        const SizedBox(height: 32),

        // Generate Button
        SizedBox(
          width: double.infinity,
          height: 56,
          child: ElevatedButton(
            onPressed: (_isGenerating || !_hasUsableText)
                ? null
                : _generateQuestions,
            style: ElevatedButton.styleFrom(
              backgroundColor: _AppTheme.primary,
              foregroundColor: Colors.white,
              disabledBackgroundColor: Colors.grey.shade300,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              textStyle: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            child: Text(
              _isGenerating
                  ? (_generatedSoFar > 0
                        ? 'Generating $_generatedSoFar of $_questionCount...'
                        : 'Generating...')
                  : 'Generate Quiz',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewView() {
    return Column(
      children: [
        if (_resolvedLanguage != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_awesome,
                  size: 16,
                  color: _AppTheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Generated in ${_resolvedLanguage == LessonLanguage.filipino ? 'Filipino' : 'English'}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: _AppTheme.primary,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () =>
                      setState(() => _showRawOutput = !_showRawOutput),
                  child: Text(
                    _showRawOutput ? 'Hide Output' : 'View Raw Output',
                  ),
                ),
              ],
            ),
          ),

        Expanded(
          child: _showRawOutput
              ? SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    _rawOutput.toString(),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 8,
                  ),
                  itemCount: _questions.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 24),
                  itemBuilder: (context, i) => _QuestionPreviewCard(
                    question: _questions[i],
                    index: i,
                    total: _questions.length,
                  ),
                ),
        ),

        // Bottom Action
        Padding(
          padding: const EdgeInsets.all(24),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => setState(() => _questions.clear()),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    side: const BorderSide(color: _AppTheme.primary),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text('Back'),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: ElevatedButton(
                  onPressed: _questions.isEmpty
                      ? null
                      : () {
                          // Package the generated questions into a SavedQuiz
                          final quizToSave = SavedQuiz(
                            title:
                                'AI Quiz (${_questions.length} Questions)', // You can change or make this customizable
                            createdAt: DateTime.now(),
                            language:
                                _resolvedLanguage ?? LessonLanguage.english,
                            questions: _questions,
                          );

                          // Pop and return the saved quiz back to QuizListScreen
                          Navigator.pop(context, quizToSave);
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _AppTheme.primary,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: const Text(
                    'Save Quiz',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FileRow extends StatelessWidget {
  const _FileRow({required this.file, required this.onRemove});

  final _ImportedFile file;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    Widget trailing;
    if (file.isExtracting) {
      trailing = const SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: _AppTheme.primary,
        ),
      );
    } else if (file.error != null) {
      trailing = const Icon(
        Icons.error_outline,
        color: _AppTheme.error,
        size: 22,
      );
    } else {
      trailing = const Icon(
        Icons.check_circle,
        color: _AppTheme.success,
        size: 22,
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: _AppTheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        leading: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _AppTheme.primaryLight,
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Icon(
            Icons.description_outlined,
            size: 20,
            color: _AppTheme.primary,
          ),
        ),
        title: Text(
          file.name,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: _AppTheme.textDark,
          ),
        ),
        subtitle: file.error != null
            ? Text(
                file.error!,
                style: const TextStyle(fontSize: 12, color: _AppTheme.error),
              )
            : (file.text != null
                  ? Text(
                      '${file.text!.length} chars extracted',
                      style: const TextStyle(
                        fontSize: 12,
                        color: _AppTheme.textGrey,
                      ),
                    )
                  : null),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            trailing,
            const SizedBox(width: 8),
            IconButton(
              icon: const Icon(
                Icons.close_rounded,
                size: 20,
                color: _AppTheme.textGrey,
              ),
              onPressed: onRemove,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuestionPreviewCard extends StatelessWidget {
  const _QuestionPreviewCard({
    required this.question,
    required this.index,
    required this.total,
  });

  final GeneratedQuestion question;
  final int index;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Center(
          child: Text(
            'Question ${index + 1} of $total',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: _AppTheme.textGrey,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          question.prompt,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: _AppTheme.textDark,
          ),
        ),
        const SizedBox(height: 16),
        if (question.type == QuestionType.multipleChoice)
          ...question.choices.map((choice) {
            final isCorrect = choice == question.answer;
            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: isCorrect ? _AppTheme.successLight : _AppTheme.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isCorrect ? _AppTheme.success : Colors.grey.shade200,
                  width: isCorrect ? 1.5 : 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    isCorrect
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                    color: isCorrect ? _AppTheme.success : _AppTheme.textGrey,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      choice,
                      style: TextStyle(
                        fontSize: 14,
                        color: isCorrect
                            ? _AppTheme.textDark
                            : _AppTheme.textGrey,
                        fontWeight: isCorrect
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            );
          })
        else
          Container(
            padding: const EdgeInsets.all(16),
            width: double.infinity,
            decoration: BoxDecoration(
              color: _AppTheme.successLight,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _AppTheme.success.withOpacity(0.5)),
            ),
            child: Text(
              'Answer: ${question.answer}',
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: _AppTheme.success,
              ),
            ),
          ),
      ],
    );
  }
}
