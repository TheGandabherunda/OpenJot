import '../../models/reflect_chat.dart';
import '../../open_reflect_strings.dart';
import 'crisis_pre_check.dart';
import 'llm_engine.dart';
import 'prompt_builder.dart';

/// Optional background tagging of persistent chats with one mood label from a
/// fixed set. Never runs on temporary chats or chats that showed a Support
/// Card, and any answer outside the set is discarded.
class MoodClassifier {
  MoodClassifier._();

  /// First run after this many user messages, then again every few turns.
  static const int firstAfterUserTurns = 4;
  static const int everyUserTurns = 4;

  /// English labels are the stored values (they are also translation keys).
  static const List<String> labels = <String>[
    ReflectStrings.moodAnxious,
    ReflectStrings.moodReflective,
    ReflectStrings.moodStressed,
    ReflectStrings.moodGrateful,
    ReflectStrings.moodVenting,
    ReflectStrings.moodUnmotivated,
    ReflectStrings.moodSad,
    ReflectStrings.moodHopeful,
  ];

  static bool isDue(ReflectChatSession s) {
    if (s.crisisLocked) return false;
    if (s.messages.any((m) => m.role == ReflectRole.support)) return false;
    final turns = s.userTurns;
    if (turns < firstAfterUserTurns) return false;
    return turns - s.moodClassifiedAtUserTurns >= everyUserTurns ||
        s.moodClassifiedAtUserTurns == 0;
  }

  static List<ReflectPromptMessage> prompt(ReflectChatSession s) {
    final userText = s.messages
        .where((m) => m.role == ReflectRole.user)
        .map((m) {
          final normalized = m.text.trim().replaceAll(RegExp(r'\s+'), ' ');
          return normalized.length <= 180
              ? normalized
              : '${normalized.substring(0, 179)}…';
        })
        .toList();
    final recent = userText.length > 4 ? userText.sublist(userText.length - 4) : userText;
    return <ReflectPromptMessage>[
      ReflectPromptMessage(
        'system',
        'Label the overall mood of these journal messages with exactly one '
            'word from this list: ${labels.join(', ')}. Reply with the word only.',
      ),
      ReflectPromptMessage('user', recent.join('\n')),
    ];
  }

  /// Maps the model's answer onto the fixed set, or null.
  static String? parse(String raw) {
    final cleaned = raw.toLowerCase().replaceAll(RegExp('[^a-z]'), ' ');
    for (final word in cleaned.split(' ')) {
      for (final label in labels) {
        if (word == label.toLowerCase()) return label;
      }
    }
    return null;
  }

  /// Runs the classifier. Returns the updated session, or null when nothing
  /// changed. Callers must not run this while a reply is being generated.
  static Future<ReflectChatSession?> classify(
    ReflectChatSession s,
    LlmEngine engine,
  ) async {
    if (!isDue(s) || !engine.isLoaded) return null;
    // Belt and braces: a message that matches the crisis check is never
    // sent anywhere, including the classifier.
    final anyCrisis = s.messages.any((m) =>
        m.role == ReflectRole.user &&
        OpenReflectCrisisPreCheck.evaluate(m.text).triggered);
    if (anyCrisis) return null;

    final buffer = StringBuffer();
    try {
      await for (final t in engine.generate(prompt(s), ReflectGenerationConfig.classify)) {
        buffer.write(t);
      }
    } catch (_) {
      return null;
    }
    // An unusable answer keeps any earlier tag; the turn count still moves on
    // so the model is not asked again on every message.
    final label = parse(buffer.toString());
    return s.copyWith(
      moodTag: label,
      moodClassifiedAtUserTurns: s.userTurns,
    );
  }
}
