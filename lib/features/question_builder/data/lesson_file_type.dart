/// The kinds of lesson files Stage 2 knows how to pull text out of.
enum LessonFileType { pdf, docx, pptx, image }

extension LessonFileTypeX on LessonFileType {
  /// Maps a file path's extension to a [LessonFileType], or null if the
  /// extension isn't supported. Keep this the single source of truth for
  /// "what can we import" — the file picker's allowedExtensions list and
  /// this switch should always agree.
  static LessonFileType? fromExtension(String path) {
    final ext = path.split('.').last.toLowerCase();
    switch (ext) {
      case 'pdf':
        return LessonFileType.pdf;
      case 'docx':
        return LessonFileType.docx;
      case 'pptx':
        return LessonFileType.pptx;
      case 'jpg':
      case 'jpeg':
      case 'png':
      case 'heic':
        return LessonFileType.image;
      default:
        return null;
    }
  }

  /// Extensions accepted by the file picker. Kept next to the enum so the
  /// two never drift apart.
  static const List<String> allowedExtensions = [
    'pdf',
    'docx',
    'pptx',
    'jpg',
    'jpeg',
    'png',
    'heic',
  ];
}
