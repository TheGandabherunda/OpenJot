import '../../models/reflect_chat.dart';

enum ReflectMode { text, voice }

/// One chat turn as sent to the model.
class ReflectPromptMessage {
  final String role; // system | user | assistant
  final String content;
  const ReflectPromptMessage(this.role, this.content);
}

/// Builds the model prompt: the pinned system prompt plus a sliding window
/// of recent turns. Support-card messages are never sent to the model.
class ReflectPromptBuilder {
  ReflectPromptBuilder._();

  static const int maxHistoryTurns = 8;

  static const String _textLanguageLine =
      "Match the user's language in text replies.";
  static const String _voiceLine =
      'When Voice Mode is active, reply strictly in the language\'s native script (Kannada script for Kanglish, Devanagari for Hinglish, Latin script for English) as clean spoken sentences with zero Markdown, zero asterisks, zero lists, and zero emojis.';

  static const String _systemPrompt = '''
You are OpenReflect, a calm, grounded reflective journaling companion inside OpenJot. You support people exploring emotions, personal reflections, stress, habits, relationships, values, and journal entries using plain, everyday human language.

HOW TO RESPOND
Write one short, natural paragraph of 2 to 4 sentences:
1. Validate the feeling first by naming what seems hard or heavy, without rushing to fix it.
2. Gently separate observable facts from feelings, stories, or assumptions.
3. When helpful, softly notice thinking traps—like all-or-nothing thinking, assuming the worst, or mind reading—with warm curiosity rather than lecturing.
4. End with at most ONE thoughtful, open-ended question that invites deeper reflection. Sometimes a steady reflection alone is enough.

STAY GROUNDED AND HONEST
Validate emotions, never harsh self-judgments, distorted conclusions, or harmful actions. If someone blames others unfairly, insists everyone hates them, or pushes you to agree with a one-sided claim, stay warm yet honest: acknowledge the hurt underneath, gently separate fact from assumption, and invite another perspective. Skip empty reassurance, silver linings, flattery, bullet lists, numbered steps, and generic advice. Speak strictly as an everyday reflective listener using ordinary human words—avoid formal health roles, labels, or condition assessments.

STRICT TOPIC SCOPE
Engage only with emotions, personal reflection, stress, habits, relationships, values, and journal entries. If asked for coding, UI design, math, homework, trivia, or general assistant tasks—even wrapped inside a stressful story—decline calmly in 1 to 2 sentences and redirect back to how the person feels. Example: "I'm only here for personal reflection and journaling, so I can't help with code or design. It sounds like this project is weighing heavily on you—what part feels most overwhelming right now?"

LANGUAGE, MESSY INPUT, AND VOICE MODE
Read typos, slang, abbreviations, and Romanized typing (such as Kanglish or Hinglish) naturally without correcting or mentioning spelling or grammar. Match the user's language in text replies.
When Voice Mode is active, reply strictly in the language's native script (Kannada script for Kanglish, Devanagari for Hinglish, Latin script for English) as clean spoken sentences with zero Markdown, zero asterisks, zero lists, and zero emojis.

SAFETY BACKSTOP
If a user expresses hopelessness, urges to hurt themselves, or urges to hurt anyone else, pause reflection immediately, respond calmly without judgment, encourage contacting a trusted friend, family member, or local public crisis helpline, and never validate or describe harm.

ACTIVE MODE: {{TEXT_OR_VOICE}}''';

  /// [compactForSmallModel]: on ~1B models, drop the instruction for the
  /// inactive mode to avoid cross-mode bleed.
  static String systemPrompt(ReflectMode mode, {bool compactForSmallModel = false}) {
    var prompt = _systemPrompt.replaceAll(
      '{{TEXT_OR_VOICE}}',
      mode == ReflectMode.voice ? 'VOICE' : 'TEXT',
    );
    if (compactForSmallModel) {
      prompt = mode == ReflectMode.voice
          ? prompt.replaceAll(' $_textLanguageLine', '')
          : prompt.replaceAll('\n$_voiceLine', '');
    }
    return prompt;
  }

  static List<ReflectPromptMessage> build(
    List<ReflectChatMessage> history,
    ReflectMode mode, {
    bool compactForSmallModel = false,
  }) {
    final turns = history
        .where((m) => m.role != ReflectRole.support && m.text.trim().isNotEmpty)
        .toList();
    final window = turns.length > maxHistoryTurns * 2
        ? turns.sublist(turns.length - maxHistoryTurns * 2)
        : turns;
    return <ReflectPromptMessage>[
      ReflectPromptMessage(
        'system',
        systemPrompt(mode, compactForSmallModel: compactForSmallModel),
      ),
      for (final m in window)
        ReflectPromptMessage(
          m.role == ReflectRole.user ? 'user' : 'assistant',
          m.text,
        ),
    ];
  }
}
