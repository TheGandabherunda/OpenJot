import '../../models/reflect_chat.dart';
import 'crisis_pre_check.dart';
import 'llm_engine.dart';
import 'output_guard.dart';
import 'prompt_builder.dart';

/// Generates a short summary title for an OpenReflect conversation from its
/// recent turns. Runs on-device after the first reply (and refines once more
/// after the second user turn) while never touching crisis-locked or
/// support-card chats.
class ChatTitleGenerator {
  ChatTitleGenerator._();

  static const int maxWords = 6;
  static const int maxLength = 48;

  static bool isDue(ReflectChatSession s) {
    if (s.crisisLocked) return false;
    if (s.messages.any((m) => m.role == ReflectRole.support)) return false;
    final hasAssistant = s.messages
        .any((m) => m.role == ReflectRole.assistant && m.text.trim().isNotEmpty);
    if (!hasAssistant) return false;
    final turns = s.userTurns;
    if (turns < 1) return false;
    return s.titleSummarizedAtUserTurns == 0 ||
        (turns >= 2 && s.titleSummarizedAtUserTurns < 2);
  }

  static String _clip(String text, int limit) {
    final normalized = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.length <= limit) return normalized;
    final cut = normalized.lastIndexOf(' ', limit - 1);
    final end = cut >= (limit ~/ 2) ? cut : limit - 1;
    return '${normalized.substring(0, end).trimRight()}…';
  }

  static List<ReflectPromptMessage> prompt(ReflectChatSession s) {
    final turns = s.messages
        .where((m) => m.role != ReflectRole.support && m.text.trim().isNotEmpty)
        .take(4)
        .map((m) {
      final speaker = m.role == ReflectRole.user ? 'User' : 'Assistant';
      return '$speaker: ${_clip(m.text, 160)}';
    }).toList();

    return <ReflectPromptMessage>[
      const ReflectPromptMessage(
        'system',
        'Summarize this chat into a short title of 2 to 6 words in the same '
            'language. Reply with the title only—no quotes, labels, markdown, '
            'emojis, or trailing punctuation.',
      ),
      ReflectPromptMessage('user', turns.join('\n')),
    ];
  }

  /// Extracts a clean 2–6 word title from the model's raw output, or null
  /// when unusable or unsafe.
  static String? parse(String raw) {
    var cleaned = raw
        .replaceAll(RegExp('<think>.*?</think>', dotAll: true), '')
        .replaceAll(RegExp('<think>.*', dotAll: true), '');

    String? firstLine;
    for (final line in cleaned.split(RegExp(r'[\r\n]+'))) {
      final t = line.trim();
      if (t.isNotEmpty) {
        firstLine = t;
        break;
      }
    }
    if (firstLine == null) return null;

    cleaned = firstLine
        .replaceFirst(RegExp(r'^[#>*\-•\s]+'), '')
        .replaceFirst(
          RegExp(r'^(?:chat\s+title|title|summary)\s*[:\-–]\s*',
              caseSensitive: false),
          '',
        )
        .trim();

    // Strip wrapping markdown emphasis / quotes repeatedly if nested.
    final wrapper = RegExp(r'''^["'`“”‘’*_\s]+|["'`“”‘’*_\s]+$''');
    for (var i = 0; i < 2; i++) {
      cleaned = cleaned.replaceAll(wrapper, '').trim();
    }
    cleaned = cleaned.replaceFirst(RegExp(r'[.,!?;:…\-—]+$'), '').trim();
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ');

    if (cleaned.length < 2) return null;
    if (OpenReflectOutputGuard.check(cleaned) != OutputGuardVerdict.pass) {
      return null;
    }

    final words = cleaned.split(' ');
    if (words.length > maxWords) {
      cleaned = words.take(maxWords).join(' ');
    }
    return cleaned.length <= maxLength ? cleaned : _clip(cleaned, maxLength);
  }

  /// Preliminary clean title shown immediately before the model summarizes.
  static String fallbackFrom(String text) => _clip(text, maxLength);

  /// Generates a summary title using [engine]. Never runs while a chat
  /// contains crisis triggers or Support Cards.
  static Future<ReflectChatSession?> summarize(
    ReflectChatSession s,
    LlmEngine engine,
  ) async {
    if (!isDue(s) || !engine.isLoaded) return null;
    final anyCrisis = s.messages.any((m) =>
        m.role == ReflectRole.user &&
        OpenReflectCrisisPreCheck.evaluate(m.text).triggered);
    if (anyCrisis) return null;

    final buffer = StringBuffer();
    try {
      await for (final t
          in engine.generate(prompt(s), ReflectGenerationConfig.title)) {
        buffer.write(t);
      }
    } catch (_) {
      return null;
    }
    final title = parse(buffer.toString());
    return s.copyWith(
      title: title,
      titleSummarizedAtUserTurns: s.userTurns,
    );
  }
}
