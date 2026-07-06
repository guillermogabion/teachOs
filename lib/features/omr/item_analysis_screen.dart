// lib/features/omr/item_analysis_screen.dart

import 'package:flutter/material.dart';
import 'models/omr_models.dart';
import 'repository/omr_repository.dart';

class _Brand {
  static const tealDark = Color(0xFF085041);
  static const tealMid = Color(0xFF0F6E56);
  static const teal = Color(0xFF1D9E75);
  static const redText = Color(0xFFA32D2D);
  static const amberText = Color(0xFF854F0B);
  static const greenText = Color(0xFF3B6D11);
}

class ItemAnalysisScreen extends StatefulWidget {
  final AnswerKeySheet sheet;
  const ItemAnalysisScreen({super.key, required this.sheet});

  @override
  State<ItemAnalysisScreen> createState() => _ItemAnalysisScreenState();
}

class _ItemAnalysisScreenState extends State<ItemAnalysisScreen> {
  final _repo = OmrRepository();
  late Future<List<CompetencyAnalysis>> _future;

  @override
  void initState() {
    super.initState();
    _future = _repo.getItemAnalysis(widget.sheet.id);
  }

  Color _difficultyColor(double index) {
    // Classical item analysis convention: LOW difficultyIndex means the
    // question was hard (few got it right), not easy -- named for
    // "difficulty of the item," not difficulty for the student to guess.
    if (index >= 0.7) return _Brand.greenText;
    if (index >= 0.4) return _Brand.amberText;
    return _Brand.redText;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Item Analysis'),
        backgroundColor: Colors.white,
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
      body: FutureBuilder<List<CompetencyAnalysis>>(
        future: _future,
        builder: (context, snapshot) {
          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: _Brand.teal),
            );
          }
          final groups = snapshot.data!;
          final totalAttempts = groups
              .expand((g) => g.questions)
              .fold<int>(0, (sum, q) => sum + q.attemptCount);

          if (totalAttempts == 0) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  'No scans recorded for this sheet yet.\nScan a few sheets to see the breakdown here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade500),
                ),
              ),
            );
          }

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                widget.sheet.title,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 16),
              ...groups.map(_competencyBlock),
            ],
          );
        },
      ),
    );
  }

  Widget _competencyBlock(CompetencyAnalysis group) {
    final masteryPct = (group.masteryRate * 100).toStringAsFixed(0);
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  group.competencyName,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
              ),
              Text(
                '$masteryPct% mastery',
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _difficultyColor(group.masteryRate),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: group.masteryRate,
              minHeight: 6,
              backgroundColor: Colors.grey.shade100,
              valueColor: AlwaysStoppedAnimation(
                _difficultyColor(group.masteryRate),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: group.questions.map(_questionChip).toList(),
          ),
        ],
      ),
    );
  }

  Widget _questionChip(QuestionAnalysis q) {
    final color = _difficultyColor(q.difficultyIndex);
    final pct = (q.difficultyIndex * 100).toStringAsFixed(0);
    return Tooltip(
      message:
          'Q${q.questionNumber}: ${q.correctCount}/${q.attemptCount} correct (key: ${q.correctAnswer})',
      child: Container(
        width: 64,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withOpacity(0.3)),
        ),
        child: Column(
          children: [
            Text(
              'Q${q.questionNumber}',
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
            const SizedBox(height: 2),
            Text(
              '$pct%',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: color,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
