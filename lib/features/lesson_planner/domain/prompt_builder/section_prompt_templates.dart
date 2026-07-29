import '../../data/models/lesson_plan_enums.dart';

/// Defines what to ask the model for a single section, and the exact
/// JSON shape it must return. Keeping the schema explicit and narrow
/// (rather than "generate a lesson plan") is the main hallucination
/// defense for a small model like Qwen 3B — it only has one small job
/// per call, with a fixed shape to fill in.
class SectionPromptTemplate {
  /// Plain-language instruction for what this section should contain.
  final String instruction;

  /// Example JSON shape the model must follow. Field names here are
  /// exactly what lesson_section_json_parser.dart expects.
  final String jsonSchemaExample;

  const SectionPromptTemplate({
    required this.instruction,
    required this.jsonSchemaExample,
  });
}

const Map<LessonSectionType, SectionPromptTemplate> sectionPromptTemplates = {
  LessonSectionType.objectives: SectionPromptTemplate(
    instruction:
        'Write 2-4 specific, measurable learning objectives for this lesson. '
        'Each objective should start with an observable action verb '
        '(e.g., "identify", "explain", "demonstrate") appropriate to the '
        'requested Bloom\'s Taxonomy level(s). Do not restate the competency '
        'verbatim — make each objective concrete and classroom-specific.',
    jsonSchemaExample: '{"objectives": ["string", "string"]}',
  ),
  LessonSectionType.motivation: SectionPromptTemplate(
    instruction:
        'Design a short motivational activity (3-5 minutes) that introduces '
        'the topic and captures student interest. It must use only the '
        'resources listed as available. If a game was requested in special '
        'instructions, the motivation activity is the right place for it.',
    jsonSchemaExample:
        '{"activityName": "string", "description": "string", '
        '"materialsNeeded": ["string"], "estimatedMinutes": 0}',
  ),
  LessonSectionType.review: SectionPromptTemplate(
    instruction:
        'Write a brief review connecting prior knowledge to today\'s topic. '
        'Include 2-3 short recall questions a teacher can ask the class '
        'before moving into the new lesson.',
    jsonSchemaExample: '{"summary": "string", "recallQuestions": ["string"]}',
  ),
  LessonSectionType.lessonProper: SectionPromptTemplate(
    instruction:
        'Explain the core lesson content at a level appropriate for the '
        'stated grade level and student ability. Include the key points a '
        'teacher must cover and at least one concrete example. Use local '
        '(Philippine) examples if requested in special instructions.',
    jsonSchemaExample:
        '{"explanation": "string", "keyPoints": ["string"], '
        '"examples": ["string"]}',
  ),
  LessonSectionType.guidedPractice: SectionPromptTemplate(
    instruction:
        'Design a guided practice activity the teacher leads with the whole '
        'class or in groups, appropriate to the selected teaching '
        'strategy/strategies. Clearly separate what the teacher does from '
        'what students do.',
    jsonSchemaExample:
        '{"steps": ["string"], "teacherRole": "string", '
        '"studentRole": "string"}',
  ),
  LessonSectionType.independentActivity: SectionPromptTemplate(
    instruction:
        'Design an activity students complete on their own or in small '
        'groups without direct teacher guidance, matching the stated class '
        'size and student ability level.',
    jsonSchemaExample:
        '{"task": "string", "instructions": "string", '
        '"estimatedMinutes": 0}',
  ),
  LessonSectionType.assessment: SectionPromptTemplate(
    instruction:
        'Write an assessment matching the requested assessment type(s) and '
        'Bloom\'s Taxonomy level(s). Include actual items/questions, not '
        'just a description of the assessment.',
    jsonSchemaExample:
        '{"assessmentType": "string", "items": ["string"], '
        '"rubric": "string or null"}',
  ),
  LessonSectionType.assignment: SectionPromptTemplate(
    instruction:
        'Write a short take-home assignment that reinforces today\'s '
        'lesson. Keep it appropriate for the grade level and, if internet '
        'access was excluded in special instructions, do not require it.',
    jsonSchemaExample: '{"task": "string", "notes": "string"}',
  ),
  LessonSectionType.reflection: SectionPromptTemplate(
    instruction:
        'Write 2-3 reflection prompts — one for the teacher to self-assess '
        'the lesson\'s effectiveness, and one or two for students to '
        'reflect on their own learning.',
    jsonSchemaExample:
        '{"teacherPrompt": "string", "studentPrompts": ["string"]}',
  ),
};
