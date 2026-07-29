import 'package:flutter/material.dart';

import 'model_loader.dart';
import 'ai_engine.dart';

/// Throwaway screen for Phase 1 / Milestones 2–3: proves the whole
/// chain (assets → writable storage → LlamaEngine → first token)
/// works end to end before AIService or any real UI gets touched.
///
/// Not meant to ship — wire a route to this temporarily (or swap it
/// in as `home:` in MaterialApp for a test build) and remove once
/// Phase 3 wires AIService in for real.
class AIEngineTestScreen extends StatefulWidget {
  const AIEngineTestScreen({super.key});

  @override
  State<AIEngineTestScreen> createState() => _AIEngineTestScreenState();
}

class _AIEngineTestScreenState extends State<AIEngineTestScreen> {
  final List<String> _log = [];
  bool _running = false;
  String? _answer;

  // Whether the model-copy step is in flight at all — this, not
  // _copyProgress, decides whether the progress UI shows.
  bool _copying = false;

  // null while copying = indeterminate (the untracked read phase);
  // 0.0–1.0 = real progress through the write phase.
  double? _copyProgress;

  void _append(String line) => setState(() => _log.add(line));

  Future<void> _runTest() async {
    setState(() {
      _running = true;
      _log.clear();
      _answer = null;
      _copying = true;
      _copyProgress = null; // starts indeterminate — read phase runs first
    });

    try {
      _append('Copying model from assets (first run only)...');

      final modelPath = await ModelLoader.ensureModel(
        onProgress: (progress) {
          if (mounted) {
            setState(() => _copyProgress = progress);
          }
        },
      );

      setState(() => _copying = false); // Done — hide the bar
      _append('Model ready at:\n$modelPath');

      _append('Initializing engine...');
      await AIEngine.instance.initialize(modelPath: modelPath);
      _append('✓ Model loaded');
      _append('✓ Context created');
      _append('✓ AI Engine Ready');

      _append('Running first inference: "Hello!"');
      final answer = await AIEngine.instance.generate('Hello!');
      setState(() => _answer = answer);
      _append('✓ Inference complete');
    } catch (e, st) {
      _append('✗ FAILED: $e');
      debugPrint('$e\n$st');
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _copying = false;
          _copyProgress = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI Engine Test')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ElevatedButton(
              onPressed: _running ? null : _runTest,
              child: Text(_running ? 'Running...' : 'Run Inference Test'),
            ),
            if (_copying) ...[
              const SizedBox(height: 16),
              // value: null renders as an indeterminate/animated bar —
              // this is the state while ModelLoader is still doing the
              // untracked rootBundle.load() read, so it doesn't look
              // frozen at 0% for however long that takes.
              LinearProgressIndicator(value: _copyProgress),
              const SizedBox(height: 4),
              Text(
                _copyProgress == null
                    ? 'Loading model into memory…'
                    : 'Copying model: ${(_copyProgress! * 100).toStringAsFixed(0)}%',
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: 16),
            Expanded(
              child: ListView(
                children: [
                  ..._log.map(
                    (line) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        line,
                        style: const TextStyle(fontFamily: 'monospace'),
                      ),
                    ),
                  ),
                  if (_answer != null) ...[
                    const Divider(),
                    const Text(
                      'Response:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(_answer!),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
