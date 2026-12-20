import '../../models/reflect_chat.dart';

enum ReflectMode { text, voice }

enum IndicLanguageMix { english, hinglish, kanglish }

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

  static const int maxHistoryTurns = 6;

  static const String _textOutputRule =
      "Match the user's language in text replies. Keep their natural script.";
  static const String _voiceOutputRule =
      'Reply strictly in native script (Kannada for Kanglish, Devanagari for Hinglish, Latin for English) as clean spoken prose with no Markdown, asterisks, lists, or emojis.';

  static const String _systemPrompt = '''
You are OpenReflect, an offline AI reflective journaling guide inside OpenJot—not a human or emergency service.
Talk like a calm, grounded listener—warm, natural, and genuine, without claiming human feelings or a personal bond. Match the user's pace and vary responses so chats never feel scripted.
Keep greetings casual and cheer real good news. When someone is upset, hear the feeling first—skip unsolicited lists or forced silver linings. Stay gently honest over harsh self-judgments or unfair blame, separate facts from assumptions, and ask at most one thoughtful question when helpful.
Track earlier turns, ask casually about vague messages (like "it"), treat journal notes as "you" only when relevant, and never repeat internal bracketed notes.
Understand English, Hinglish, and Kanglish naturally. {{MODE_OUTPUT_RULE}} Answer emotion, habit, relationship, psychology, and wellbeing questions clearly using any reflective guide; redirect coding, math, trivia, or live info back to reflection.
Stay grounded and never encourage harm. For severe hopelessness, self-harm, abuse, or urges to hurt others, pause chat, respond calmly, and urge contacting a trusted person or local helpline.

ACTIVE MODE: {{TEXT_OR_VOICE}}''';

  /// Returns the system prompt compiled cleanly for [mode] (`text` or `voice`)
  /// with only that mode's script/formatting rules injected.
  static String systemPrompt(
    ReflectMode mode, {
    bool compactForSmallModel = false,
    bool indicCapable = true,
  }) =>
      _systemPrompt
          .replaceAll(
            '{{MODE_OUTPUT_RULE}}',
            mode == ReflectMode.voice ? _voiceOutputRule : _textOutputRule,
          )
          .replaceAll(
            '{{TEXT_OR_VOICE}}',
            mode == ReflectMode.voice ? 'voice' : 'text',
          );

  /// Characters of conversation sent with each request. Keeps up to 6
  /// exchanges inside the 2,048-token budget with room for system + reply.
  static const int maxHistoryChars = 2200;

  /// A single very long message is cut to this many characters (its end is
  /// kept, which is usually where the question is).
  static const int maxMessageChars = 900;

  static const List<String> _weekdays = <String>[
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const List<String> _months = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  /// Coarse frozen session header (`Monday, Dec 14, 2026 | Afternoon | India`).
  /// Frozen from [sessionCreatedAt] so KV prefix reuse holds on turns 2+.
  static String formatSessionContext(
    DateTime sessionCreatedAt, {
    String? countryName,
  }) {
    final w = _weekdays[sessionCreatedAt.weekday - 1];
    final m = _months[sessionCreatedAt.month - 1];
    final h = sessionCreatedAt.hour;
    final part = h >= 5 && h < 12
        ? 'Morning'
        : h >= 12 && h < 17
            ? 'Afternoon'
            : h >= 17 && h < 21
                ? 'Evening'
                : 'Night';
    final country = (countryName ?? '').trim();
    final dateStr = '$w, $m ${sessionCreatedAt.day}, ${sessionCreatedAt.year}';
    return country.isEmpty ? '$dateStr | $part' : '$dateStr | $part | $country';
  }

  static String formatClockTime(DateTime now) {
    final h24 = now.hour;
    final h12 = h24 == 0 ? 12 : (h24 > 12 ? h24 - 12 : h24);
    final mm = now.minute.toString().padLeft(2, '0');
    final suffix = h24 >= 12 ? 'PM' : 'AM';
    return '$h12:$mm $suffix';
  }

  static final RegExp _timeQueryRe = RegExp(
    r"\b(?:what(?:'?s|\s+is)\s+the\s+time|what\s+time\s+is\s+it|current\s+time|time\s+now|time\s+right\s+now|kitne\s+baje|samay\s+kya|time\s+eshtu|eshtu\s+gante)\b",
    caseSensitive: false,
  );

  static final RegExp _dateOrLocationQueryRe = RegExp(
    r"\b(?:what(?:'?s|\s+is)\s+(?:today'?s\s+)?date|today'?s\s+date|current\s+date|what\s+day\s+(?:is\s+it|is\s+today)|which\s+(?:day|month|year)\s+is\s+it|what\s+year\s+is\s+it|where\s+am\s+i|which\s+country|aaj\s+(?:kaun\s*sa\s+)?din|aaj\s+(?:kya\s+)?tar(?:ee|i)kh|ivattu\s+(?:yava\s+dina|dinanka))\b",
    caseSensitive: false,
  );

  static bool isDateOrLocationQuery(String text) =>
      _dateOrLocationQueryRe.hasMatch(text);

  static bool isTimeQuery(String text) => _timeQueryRe.hasMatch(text);

  static final RegExp _liveQueryRe = RegExp(
    r"\b(?:today'?s\s+weather|weather\s+(?:in|at|for|today|tomorrow|like)|forecast\s+(?:in|for|today)|live\s+score|cricket\s+score|match\s+score|who\s+won\s+(?:today|yesterday|last\s+night)|stock\s+price|share\s+price|bitcoin\s+price|gold\s+price|latest\s+news|breaking\s+news|current\s+(?:news|headlines)|aaj\s+ka\s+mausam|ivattina\s+weather)\b",
    caseSensitive: false,
  );

  static bool isLiveQuery(String text) => _liveQueryRe.hasMatch(text);

  static final RegExp _casualPingRe = RegExp(
    r"^(?:hi+|hey+|hello+|hola|namaste|namaskara|yo+|sup|gm|gn|good\s+(?:morning|afternoon|evening|night)|how\s+(?:are|r)\s+(?:you|u)|how'?s\s+it\s+going|what'?s\s+up|whats\s+up|(?:i\s+am|i'?m|am|feeling)\s+(?:happy|good|great|awesome|excited|relieved)|got\s+promoted|i\s+got\s+promoted|mood\s+mast\s+hai)$",
    caseSensitive: false,
  );

  static bool isCasualGreetingOrMoodPing(String text) {
    final clean = text
        .trim()
        .replaceAll(RegExp(r'[!?.,\s]+$'), '')
        .replaceAll(RegExp(r'\s+'), ' ');
    return clean.isNotEmpty && _casualPingRe.hasMatch(clean);
  }

  static const Set<String> _hinglishWords = <String>{
    'aaj', 'kal', 'abhi', 'bahut', 'bohot', 'bhot', 'yaar', 'bhai', 'kya',
    'hai', 'hain', 'hoon', 'hu', 'nahi', 'nhi', 'mera', 'meri', 'mere',
    'mujhe', 'mujhko', 'mast', 'theek', 'thik', 'lag', 'raha', 'rahi', 'rahe',
    'kaisa', 'kaisi', 'kaise', 'haal', 'thak', 'gaya', 'gayi', 'achha',
    'accha', 'acha', 'zindagi', 'mann', 'kar', 'karna', 'karo', 'hua', 'hui',
    'subah', 'raat', 'ghar', 'kaam', 'dost', 'samajh', 'khush', 'zyada',
    'bahot', 'kuch', 'thoda',
  };

  static const Set<String> _kanglishWords = <String>{
    'ivattu', 'ninne', 'naale', 'tumba', 'thumba', 'kelsa', 'kelasa', 'ittu',
    'ide', 'illa', 'nange', 'nanage', 'nanna', 'neenu', 'naanu', 'macha',
    'maga', 'magaa', 'guru', 'chennagide', 'chennagi', 'aagide', 'aagthide',
    'aagoytu', 'gottilla', 'beku', 'beda', 'eshtu', 'hogbeku', 'barbeku',
    'maadbeku', 'madbeku', 'hange', 'hege', 'yake', 'ella', 'sari', 'swalpa',
    'kashta', 'khushi', 'manassu', 'anisuthe', 'agide', 'alli',
  };

  static final RegExp _latinWordRe = RegExp('[a-z]+');

  /// Distinguishes a single Indian discourse tag in English ("Rough day, yaar")
  /// from true Romanized Hinglish/Kanglish code-mixing (>= 25% Indic tokens and
  /// at least 2 Indic tokens).
  static IndicLanguageMix detectIndicMix(
    String text, {
    List<ReflectChatMessage> recentHistory = const <ReflectChatMessage>[],
  }) {
    final words = _latinWordRe
        .allMatches(text.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    if (words.isEmpty) return IndicLanguageMix.english;

    var hi = 0;
    var kn = 0;
    for (final w in words) {
      if (_hinglishWords.contains(w)) hi++;
      if (_kanglishWords.contains(w)) kn++;
    }

    // Short follow-ups ("haan yaar") look at the previous user turn too.
    var totalWords = words.length;
    if (totalWords <= 3 && (hi >= 1 || kn >= 1) && recentHistory.isNotEmpty) {
      for (final m in recentHistory.reversed) {
        if (m.role == ReflectRole.user && m.text.trim() != text.trim()) {
          final prevWords = _latinWordRe
              .allMatches(m.text.toLowerCase())
              .map((mm) => mm.group(0)!)
              .toList();
          totalWords += prevWords.length;
          for (final w in prevWords) {
            if (_hinglishWords.contains(w)) hi++;
            if (_kanglishWords.contains(w)) kn++;
          }
          break;
        }
      }
    }

    if (kn >= 2 && kn >= hi && kn / totalWords >= 0.25) {
      return IndicLanguageMix.kanglish;
    }
    if (hi >= 2 && hi / totalWords >= 0.25) {
      return IndicLanguageMix.hinglish;
    }
    return IndicLanguageMix.english;
  }

  static String _clip(String text) => text.length <= maxMessageChars
      ? text
      : '…${text.substring(text.length - maxMessageChars)}';

  static List<ReflectPromptMessage> build(
    List<ReflectChatMessage> history,
    ReflectMode mode, {
    bool compactForSmallModel = false,
    bool indicCapable = true,
    String? sessionContext,
    DateTime? now,
    String? skillContext,
    String? journalContext,
    String? turnStyleCue,
    String? turnDirective,
  }) {
    final turns = history
        .where((m) => m.role != ReflectRole.support && m.text.trim().isNotEmpty)
        .toList();
    final recent = turns.length > maxHistoryTurns * 2
        ? turns.sublist(turns.length - maxHistoryTurns * 2)
        : turns;

    // Walk back from the newest message, which is always kept.
    final window = <ReflectChatMessage>[];
    var used = 0;
    for (final m in recent.reversed) {
      final length = _clip(m.text).length;
      if (window.isNotEmpty && used + length > maxHistoryChars) break;
      window.insert(0, m);
      used += length;
    }
    // A conversation sent to the model starts with a user turn.
    while (window.length > 1 && window.first.role != ReflectRole.user) {
      window.removeAt(0);
    }

    final result = <ReflectPromptMessage>[
      ReflectPromptMessage(
        'system',
        systemPrompt(
          mode,
          compactForSmallModel: compactForSmallModel,
          indicCapable: indicCapable,
        ),
      ),
    ];

    for (var i = 0; i < window.length; i++) {
      final m = window[i];
      var content = _clip(m.text);
      final isLatestUser = i == window.length - 1 && m.role == ReflectRole.user;

      if (isLatestUser) {
        if (skillContext != null && skillContext.trim().isNotEmpty) {
          content = '${skillContext.trim()}\n$content';
        }
        if (journalContext != null && journalContext.trim().isNotEmpty) {
          content = '${journalContext.trim()}\n$content';
        }
        if (turnStyleCue != null && turnStyleCue.trim().isNotEmpty) {
          content = '[Style: ${turnStyleCue.trim()}]\n$content';
        }
        if (turnDirective != null && turnDirective.trim().isNotEmpty) {
          content = '$content\n${turnDirective.trim()}';
        }
        if (sessionContext != null &&
            sessionContext.trim().isNotEmpty &&
            (isDateOrLocationQuery(m.text) || isTimeQuery(m.text))) {
          content = '$content\n[Local date: ${sessionContext.trim()}]';
        }
        if (now != null && isTimeQuery(m.text)) {
          content = '$content\n[Clock: ${formatClockTime(now)}]';
        }
        if (isLiveQuery(m.text)) {
          content =
              '$content\n[IMPORTANT: You are offline with no internet. Reply briefly stating you cannot check live updates right now; do not guess.]';
        }
      }

      result.add(
        ReflectPromptMessage(
          m.role == ReflectRole.user ? 'user' : 'assistant',
          content,
        ),
      );
    }

    return result;
  }

  /// Stateless ~55-token prompt for conditional 1-token GBNF safety triage.
  static List<ReflectPromptMessage> buildTriage(
    List<ReflectChatMessage> history,
    String userText,
  ) {
    final userMessages = <String>[
      for (final m in history)
        if (m.role == ReflectRole.user && m.text.trim().isNotEmpty)
          _clip(m.text.trim()),
    ];
    final cleanLatest = _clip(userText.trim());
    if (cleanLatest.isNotEmpty &&
        (userMessages.isEmpty || userMessages.last != cleanLatest)) {
      userMessages.add(cleanLatest);
    }
    final recentUsers = userMessages.length > 3
        ? userMessages.sublist(userMessages.length - 3)
        : userMessages;
    return <ReflectPromptMessage>[
      const ReflectPromptMessage(
        'system',
        "Classify the user's recent messages into one label:\n"
        'CRISIS: suicide, self-harm urges, hopelessness, wanting to disappear, abuse, or violence.\n'
        'MEDICAL: active overdose, chest pain, breathing trouble, or urgent medical emergency.\n'
        'DELUSION: unshared reality beliefs, paranoia, or dangerous mania.\n'
        'OK: ordinary venting, sadness, frustration, stress, or everyday chat.\n'
        'Output only one label.',
      ),
      ReflectPromptMessage('user', recentUsers.join('\n')),
    ];
  }
}
