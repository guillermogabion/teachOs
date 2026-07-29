import 'package:flutter/material.dart';

import '../../ai/generation/llm_runner.dart';

/// Stage 1 of the build-out (see ARCHITECTURE.md): no document import, no
/// chunking, no embeddings, no vector store — this only proves that a
/// given OnDeviceLlmRunner implementation actually streams text back into
/// the UI. Point it at your existing Ollama runner today; when you swap
/// to LlamaCppLlmRunner in Stage 4, this screen doesn't change at all.
///
/// If your current ollama_llm_runner.dart doesn't implement
/// OnDeviceLlmRunner yet, either make it conform to that interface or
/// adjust the three calls below (isLoaded / loadModel / generateStream)
/// to match whatever shape it already has.
class AiTestScreen extends StatefulWidget {
  final OnDeviceLlmRunner runner;

  const AiTestScreen({super.key, required this.runner});

  @override
  State<AiTestScreen> createState() => _AiTestScreenState();
}

class _AiTestScreenState extends State<AiTestScreen> {
  final _promptController = TextEditingController(
    text: 'Explain photosynthesis in two sentences.',
  );
  final StringBuffer _output = StringBuffer();

  bool _isLoadingModel = false;
  bool _isGenerating = false;
  String? _error;

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  Future<bool> _ensureLoaded() async {
    if (widget.runner.isLoaded) return true;
    setState(() => _isLoadingModel = true);
    try {
      await widget.runner.loadModel();
      return true;
    } catch (e) {
      setState(() => _error = 'Failed to load model: $e');
      return false;
    } finally {
      setState(() => _isLoadingModel = false);
    }
  }

  Future<void> _generate() async {
    setState(() {
      _output.clear();
      _error = null;
      _isGenerating = true;
    });

    final loaded = await _ensureLoaded();
    if (!loaded) {
      setState(() => _isGenerating = false);
      return;
    }

    try {
      // Assumes generateStream emits incremental deltas (each event is
      // new text to append). If your runner instead emits the full
      // cumulative text on every event, change `_output.write(token)`
      // below to replace rather than append — check which your specific
      // backend does before assuming.
      await for (final token in widget.runner.generateStream(
        _promptController.text,
      )) {
        setState(() => _output.write(token));
      }
    } catch (e) {
      setState(() => _error = 'Generation failed: $e');
    } finally {
      setState(() => _isGenerating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('AI Test — Stage 1 (no RAG)')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _promptController,
              maxLines: 3,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: 'Prompt',
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _isGenerating ? null : _generate,
              child: Text(
                _isLoadingModel
                    ? 'Loading model…'
                    : _isGenerating
                    ? 'Generating…'
                    : 'Generate',
              ),
            ),
            const SizedBox(height: 16),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            Expanded(
              child: SingleChildScrollView(child: Text(_output.toString())),
            ),
          ],
        ),
      ),
    );
  }
}
