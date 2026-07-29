/// Which language the lesson content — and therefore the generated
/// quiz — is in. Kept to just these two since that's what TeachOS's
/// MATATAG-curriculum lesson files actually come in; extend this enum
/// if broader language support is ever needed.
enum LessonLanguage { english, filipino }

/// Lightweight, fully offline language detector. This does NOT use any
/// ML model or external service — it's a word-frequency heuristic that
/// looks for a small set of Filipino/Tagalog function words ("ang",
/// "mga", "ng", "ito", "hindi", "kung", ...) that essentially never
/// appear in English text. If enough of them show up relative to the
/// lesson's total word count, the lesson is treated as Filipino;
/// otherwise it defaults to English.
///
/// This is intentionally simple rather than a proper language-ID model
/// (e.g. langdetect/franc/fastText) — those need either a network call
/// or a bundled model file, and this project is offline-only. Revisit
/// if this misfires often on real lesson content — heavily code-switched
/// "Taglish" text is the likeliest failure case, since it'll usually
/// read as Filipino once the marker ratio crosses the threshold even
/// with plenty of English mixed in.
class LessonLanguageDetector {
  LessonLanguageDetector._();

  /// Distinctive Filipino/Tagalog function words. Chosen because they're
  /// extremely common in ordinary Filipino text but effectively never
  /// appear as English words, so their presence is a strong signal even
  /// from a short sample.
  static const Set<String> _filipinoMarkers = {
    'ang',
    'mga',
    'ng',
    'nang',
    'ito',
    'iyon',
    'iyan',
    'hindi',
    'oo',
    'kung',
    'dahil',
    'kasi',
    'para',
    'siya',
    'sila',
    'kami',
    'tayo',
    'kayo',
    'niya',
    'nila',
    'natin',
    'namin',
    'akin',
    'atin',
    'iyo',
    'kanila',
    'paano',
    'bakit',
    'saan',
    'kailan',
    'ano',
    'sino',
    'alin',
    'gawa',
    'gagawin',
    'ginagawa',
    'lamang',
    'din',
    'rin',
    'wala',
    'may',
    'meron',
    'pang',
    'yung',
  };

  /// Fraction of total words that need to be Filipino markers before the
  /// text is classified as Filipino. Tuned low on purpose — these are
  /// short, frequent function words that show up well above 5% of total
  /// words in real Filipino text, but are essentially absent in English.
  static const double _filipinoThreshold = 0.015;

  static LessonLanguage detect(String text) {
    final words = RegExp(
      r"[A-Za-zÑñ']+",
    ).allMatches(text).map((m) => m.group(0)!.toLowerCase()).toList();

    if (words.isEmpty) return LessonLanguage.english;

    final filipinoHits = words.where(_filipinoMarkers.contains).length;
    final ratio = filipinoHits / words.length;

    return ratio >= _filipinoThreshold
        ? LessonLanguage.filipino
        : LessonLanguage.english;
  }
}
