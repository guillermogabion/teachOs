import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:syncfusion_flutter_pdf/pdf.dart';
import 'package:xml/xml.dart' as xml;

import 'lesson_file_type.dart';

/// Extracts plain text from a lesson file so it can be handed to the
/// question generator as raw context.
///
/// This is a thin, single-purpose layer: it does not chunk, summarize, or
/// know anything about prompts — that's QuestionGenerator's job. Keeping
/// extraction separate means that when Stage 3 adds chunking for long
/// lesson files, this class doesn't need to change.
class LessonTextExtractor {
  Future<String> extractText(String filePath, LessonFileType type) async {
    switch (type) {
      case LessonFileType.pdf:
        return _extractFromPdf(filePath);
      case LessonFileType.docx:
        return _extractFromDocx(filePath);
      case LessonFileType.pptx:
        return _extractFromPptx(filePath);
      case LessonFileType.image:
        return _extractFromImage(filePath);
    }
  }

  Future<String> _extractFromPdf(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    final document = PdfDocument(inputBytes: bytes);
    try {
      final text = PdfTextExtractor(document).extractText();
      return _clean(text);
    } finally {
      document.dispose();
    }
  }

  Future<String> _extractFromDocx(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);
    final documentFile = archive.files.firstWhere(
      (f) => f.name == 'word/document.xml',
      orElse: () => throw StateError(
        'word/document.xml not found — is this a valid .docx file?',
      ),
    );

    final content = utf8.decode(
      documentFile.content as List<int>,
      allowMalformed: true,
    );
    final document = xml.XmlDocument.parse(content);

    // Word wraps runs of text in <w:t> elements, grouped into <w:p>
    // paragraphs. Join <w:t> text within a paragraph, then put a newline
    // between paragraphs so the extracted text keeps rough structure.
    final buffer = StringBuffer();
    for (final paragraph in document.findAllElements('w:p')) {
      final texts = paragraph.findAllElements('w:t').map((e) => e.innerText);
      final line = texts.join();
      if (line.trim().isNotEmpty) {
        buffer.writeln(line);
      }
    }
    return _clean(buffer.toString());
  }

  Future<String> _extractFromPptx(String filePath) async {
    final bytes = await File(filePath).readAsBytes();
    final archive = ZipDecoder().decodeBytes(bytes);

    // Slide XML files are named slide1.xml, slide2.xml, ... but archive
    // entries aren't guaranteed to come back in that order, so sort by
    // the numeric part of the filename to keep slides in presentation
    // order rather than whatever order the zip happens to list them.
    final slideFiles =
        archive.files.where((f) {
          final name = f.name;
          return name.startsWith('ppt/slides/slide') && name.endsWith('.xml');
        }).toList()..sort((a, b) {
          int numberOf(String name) {
            final match = RegExp(r'slide(\d+)\.xml$').firstMatch(name);
            return int.tryParse(match?.group(1) ?? '') ?? 0;
          }

          return numberOf(a.name).compareTo(numberOf(b.name));
        });

    if (slideFiles.isEmpty) {
      throw StateError('No slides found — is this a valid .pptx file?');
    }

    final buffer = StringBuffer();
    for (final slideFile in slideFiles) {
      final content = utf8.decode(
        slideFile.content as List<int>,
        allowMalformed: true,
      );
      final document = xml.XmlDocument.parse(content);

      // Slide text lives in <a:t> runs inside shapes. There's no
      // reliable paragraph grouping worth preserving here the way there
      // is with Word's <w:p>, so each run is just joined with a space
      // and each slide gets its own line.
      final texts = document.findAllElements('a:t').map((e) => e.innerText);
      final slideText = texts.join(' ').trim();
      if (slideText.isNotEmpty) {
        buffer.writeln(slideText);
      }
    }
    return _clean(buffer.toString());
  }

  Future<String> _extractFromImage(String filePath) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final input = InputImage.fromFilePath(filePath);
      final result = await recognizer.processImage(input);
      return _clean(result.text);
    } finally {
      await recognizer.close();
    }
  }

  String _clean(String text) {
    return text
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'[ \t]+'), ' ')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
}
