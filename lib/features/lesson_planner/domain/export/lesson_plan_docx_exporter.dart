import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../data/models/lesson_plan_enums.dart';
import '../../data/models/lesson_plan_model.dart';
import '../../data/models/lesson_section_model.dart';

/// Builds a minimal, valid .docx (OOXML) file from a LessonPlan and its
/// generated sections — no template file, no third-party templating
/// package. Mirrors the same per-section-type rendering logic as
/// LessonSectionCard's `_SectionContent` widget, so the exported
/// document matches what the teacher already reviewed on screen.
class LessonPlanDocxExporter {
  LessonPlanDocxExporter._();

  static Future<Uint8List> export(
    LessonPlan plan,
    List<LessonSection> sections,
  ) async {
    final archive = Archive();

    void addXmlFile(String path, String xml) {
      final bytes = utf8.encode(xml);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    addXmlFile('[Content_Types].xml', _contentTypesXml);
    addXmlFile('_rels/.rels', _rootRelsXml);
    addXmlFile('word/_rels/document.xml.rels', _documentRelsXml);
    addXmlFile('word/styles.xml', _stylesXml);
    addXmlFile('word/document.xml', _buildDocumentXml(plan, sections));

    final zipBytes = ZipEncoder().encode(archive);
    if (zipBytes == null) {
      throw StateError('Failed to encode DOCX archive');
    }
    return Uint8List.fromList(zipBytes);
  }

  /// Filesystem-safe filename (no extension) derived from the lesson
  /// title, for callers to append ".docx" and a share/save path to.
  static String suggestedFileName(LessonPlan plan) {
    final base = plan.lessonTitle.trim().isEmpty
        ? 'Lesson Plan'
        : plan.lessonTitle.trim();
    final sanitized = base.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return sanitized.isEmpty ? 'Lesson Plan' : sanitized;
  }

  // ─── Document body ─────────────────────────────────────────────────

  static String _buildDocumentXml(
    LessonPlan plan,
    List<LessonSection> sections,
  ) {
    final body = StringBuffer();

    body.write(
      _heading(
        plan.lessonTitle.trim().isEmpty ? 'Untitled Lesson' : plan.lessonTitle,
        level: 1,
      ),
    );
    if (plan.topic.trim().isNotEmpty) {
      body.write(_paragraph(plan.topic, italic: true));
    }
    body.write(_spacer());

    for (final section in sections) {
      body.write(_heading(section.sectionType.label, level: 2));

      if (!section.isGenerated) {
        body.write(_paragraph('(Not yet generated)', italic: true));
        body.write(_spacer());
        continue;
      }

      body.write(_renderSection(section));
      body.write(_spacer());
    }

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
        '<w:body>$body'
        '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/>'
        '<w:pgMar w:top="1440" w:right="1440" w:bottom="1440" w:left="1440"/>'
        '</w:sectPr>'
        '</w:body></w:document>';
  }

  /// Mirrors _SectionContent's switch in lesson_section_card.dart —
  /// same fields, same fallbacks, so the export matches the screen.
  static String _renderSection(LessonSection section) {
    final json = section.contentJson;
    final buffer = StringBuffer();

    switch (section.sectionType) {
      case LessonSectionType.objectives:
        buffer.write(_bulletList(json['objectives']));
        break;
      case LessonSectionType.motivation:
        buffer.write(
          _keyValueBlock({
            'Activity': json['activityName'],
            'Description': json['description'],
            'Materials': (json['materialsNeeded'] as List?)?.join(', '),
            'Minutes': json['estimatedMinutes'],
          }),
        );
        break;
      case LessonSectionType.review:
        buffer.write(_paragraph(json['summary']?.toString() ?? ''));
        buffer.write(_bulletList(json['recallQuestions']));
        break;
      case LessonSectionType.lessonProper:
        buffer.write(_paragraph(json['explanation']?.toString() ?? ''));
        buffer.write(_paragraph('Key Points:', bold: true));
        buffer.write(_bulletList(json['keyPoints']));
        buffer.write(_paragraph('Examples:', bold: true));
        buffer.write(_bulletList(json['examples']));
        break;
      case LessonSectionType.guidedPractice:
        buffer.write(_bulletList(json['steps']));
        buffer.write(
          _keyValueBlock({
            'Teacher Role': json['teacherRole'],
            'Student Role': json['studentRole'],
          }),
        );
        break;
      case LessonSectionType.independentActivity:
        buffer.write(
          _keyValueBlock({
            'Task': json['task'],
            'Instructions': json['instructions'],
            'Minutes': json['estimatedMinutes'],
          }),
        );
        break;
      case LessonSectionType.assessment:
        buffer.write(
          _paragraph(json['assessmentType']?.toString() ?? '', bold: true),
        );
        buffer.write(_bulletList(json['items']));
        if (json['rubric'] != null) {
          buffer.write(_keyValueBlock({'Rubric': json['rubric']}));
        }
        break;
      case LessonSectionType.assignment:
        buffer.write(
          _keyValueBlock({'Task': json['task'], 'Notes': json['notes']}),
        );
        break;
      case LessonSectionType.reflection:
        buffer.write(_keyValueBlock({'Teacher Prompt': json['teacherPrompt']}));
        buffer.write(_paragraph('Student Prompts:', bold: true));
        buffer.write(_bulletList(json['studentPrompts']));
        break;
    }

    return buffer.toString();
  }

  // ─── Paragraph builders ────────────────────────────────────────────

  static String _heading(String text, {int level = 1}) {
    return '<w:p><w:pPr><w:pStyle w:val="Heading$level"/></w:pPr>'
        '<w:r><w:t xml:space="preserve">${_esc(text)}</w:t></w:r></w:p>';
  }

  static String _paragraph(
    String text, {
    bool bold = false,
    bool italic = false,
  }) {
    if (text.isEmpty) return '';
    final rPr = (bold || italic)
        ? '<w:rPr>${bold ? '<w:b/>' : ''}${italic ? '<w:i/>' : ''}</w:rPr>'
        : '';
    return '<w:p><w:r>$rPr<w:t xml:space="preserve">${_esc(text)}</w:t></w:r></w:p>';
  }

  static String _spacer() => '<w:p/>';

  /// Literal bullet-character prefix rather than real Word numbering
  /// (word/numbering.xml) — matches the "• " prefix LessonSectionCard
  /// already uses on screen, and avoids the extra numbering part/
  /// relationship wiring for what's otherwise a big scope increase.
  static String _bulletList(dynamic items) {
    if (items is! List || items.isEmpty) {
      return _paragraph('—');
    }
    final buffer = StringBuffer();
    for (final item in items) {
      buffer.write(_paragraph('•  $item'));
    }
    return buffer.toString();
  }

  static String _keyValueBlock(Map<String, dynamic> pairs) {
    final buffer = StringBuffer();
    for (final entry in pairs.entries) {
      if (entry.value == null || entry.value.toString().isEmpty) continue;
      buffer.write(
        '<w:p><w:r><w:rPr><w:b/></w:rPr>'
        '<w:t xml:space="preserve">${_esc(entry.key)}: </w:t></w:r>'
        '<w:r><w:t xml:space="preserve">${_esc(entry.value.toString())}</w:t></w:r></w:p>',
      );
    }
    return buffer.toString();
  }

  static String _esc(String input) => input
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');

  // ─── Fixed OOXML package parts ──────────────────────────────────────

  static const String _contentTypesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'
      '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>'
      '</Types>';

  static const String _rootRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>'
      '</Relationships>';

  static const String _documentRelsXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>';

  static const String _stylesXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">'
      '<w:style w:type="paragraph" w:default="1" w:styleId="Normal">'
      '<w:name w:val="Normal"/><w:rPr><w:sz w:val="22"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading1">'
      '<w:name w:val="heading 1"/><w:basedOn w:val="Normal"/>'
      '<w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style>'
      '<w:style w:type="paragraph" w:styleId="Heading2">'
      '<w:name w:val="heading 2"/><w:basedOn w:val="Normal"/>'
      '<w:rPr><w:b/><w:sz w:val="26"/></w:rPr></w:style>'
      '</w:styles>';
}
