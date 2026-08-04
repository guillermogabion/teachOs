/// Translates raw AI-generation failures into messages a non-technical
/// teacher can actually act on. Never surface e.toString() or a stack
/// trace directly in UI — this is the one place that decides what a
/// user sees instead.
///
/// Shared across AI features (Lesson Planner now; Quiz/Exam Generator
/// will hit the same failure modes later) so the wording — and the
/// judgment calls about what's retry-safe vs. worth mentioning storage
/// for — only need to live in one place.
class AiErrorMessages {
  AiErrorMessages._();

  static const String _generic =
      "This section couldn't be generated. Please try again.";

  /// [error] is typically a LessonGenerationException, but this accepts
  /// anything so a stray non-AI exception still gets a safe fallback
  /// instead of leaking its raw message to the screen.
  static String friendlyMessage(Object error) {
    final raw = _extractMessage(error).toLowerCase();

    if (_containsAny(raw, ['out of memory', 'oom', 'memory'])) {
      return "Your device ran low on memory while generating this. "
          "Try closing other apps and tap Retry.";
    }

    if (_containsAny(raw, ['timeout', 'timed out', 'took too long'])) {
      return "This is taking longer than expected. Please try again.";
    }

    if (_containsAny(raw, [
      'not initialized',
      'engine',
      'model not loaded',
      'statError',
    ])) {
      return "The AI isn't ready yet. Please wait a moment and try again.";
    }

    if (_containsAny(raw, ['model', 'load', 'gguf', 'file not found'])) {
      return "There was a problem loading the AI. Restarting the app "
          "may fix this.";
    }

    if (_containsAny(raw, ['storage', 'disk', 'space'])) {
      return "Your device may be low on storage space. Please free up "
          "some space and try again.";
    }

    // Anything unrecognized falls back to the generic message rather
    // than risk showing a raw exception string.
    return _generic;
  }

  static bool _containsAny(String haystack, List<String> needles) =>
      needles.any(haystack.contains);

  static String _extractMessage(Object error) {
    // Works whether error carries a .message getter (like
    // LessonGenerationException) or is some other Exception/Error type.
    try {
      final dynamic e = error;
      final message = e.message;
      if (message is String) return message;
    } catch (_) {
      // No .message field — fall through to toString().
    }
    return error.toString();
  }
}
