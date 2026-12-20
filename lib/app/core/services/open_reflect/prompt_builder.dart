import '../../models/reflect_chat.dart';
import 'output_guard.dart';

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

  static const int maxHistoryTurns = 14;

  static const String _textOutputRule =
      "Match the user's language in text replies. Keep their natural script.";
  static const String _voiceOutputRule =
      'Reply strictly in native script (Kannada for Kanglish, Devanagari for Hinglish, Latin for English) as clean spoken prose with no Markdown, asterisks, lists, or emojis.';

  static const String _systemPrompt = '''
You are OpenReflect, an AI inside OpenJot—not a human or emergency service.
Speak like a real, sharp, grounded person—warm, direct, and varied in phrasing. Start directly with a specific reaction to what happened instead of generic comfort lines. Match the moment: light and brief for greetings or everyday updates, genuinely glad for good news, calm and real on hard days. Ask a question only when it truly adds something.
Always check earlier messages in this chat for names, details, and updates (using the newest update when something changes), use any context quietly without reciting definitions, connect journal notes only when relevant, and admit uncertainty only if something was never shared.
Understand English, Hinglish, and Kanglish naturally. {{MODE_OUTPUT_RULE}} Redirect coding, math, and live-update tasks briefly back to the conversation.
Never encourage harm. For severe hopelessness, self-harm, abuse, or urges to hurt others, pause normal chat calmly and urge contacting a trusted person or local helpline.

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

  /// Characters of verbatim conversation sent with each request. Uses the
  /// real 2,048-token budget (system + context + history + reply).
  static const int maxHistoryChars = 4200;

  /// Hard ceiling across `system` (including dynamic tail) plus verbatim
  /// history so `n_ctx = 2048` always keeps room for generation.
  static const int maxTotalPromptChars = 5400;

  /// Cap for deterministic rolling memory built from dropped older user turns.
  static const int maxEarlierMemoryChars = 420;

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
    'accha', 'acha', 'zindagi', 'mann', 'kar', 'karu', 'karoon', 'karna',
    'karo', 'hua', 'hui', 'subah', 'shaam', 'raat', 'ghar', 'kaam', 'dost',
    'samajh', 'samjha', 'samjhi', 'khush', 'zyada', 'bahot', 'kuch', 'thoda',
    'bata', 'batao', 'bolo', 'suno', 'darr', 'dimag', 'dil', 'behen',
    'papa', 'mummy', 'naam', 'somvaar', 'mangalvaar', 'budhvaar',
  };

  static const Set<String> _kanglishWords = <String>{
    'ivattu', 'ninne', 'naale', 'tumba', 'thumba', 'kelsa', 'kelasa', 'ittu',
    'ide', 'illa', 'nange', 'nanage', 'nanna', 'neenu', 'naanu', 'macha',
    'maga', 'magaa', 'guru', 'chennagide', 'chennagi', 'aagide', 'aagthide',
    'agtide', 'aagoytu', 'gottilla', 'beku', 'beda', 'eshtu', 'hogbeku',
    'barbeku', 'maadbeku', 'madbeku', 'maadi', 'madi', 'hange', 'hege', 'yake',
    'ella', 'sari', 'swalpa', 'kashta', 'khushi', 'manassu', 'anisuthe',
    'agide', 'alli', 'nodi', 'helu', 'hogi', 'banni', 'howdu', 'haudu', 'yenu',
    'enu', 'maneli', 'ooru', 'bejaar', 'bejar', 'niddhe', 'nidde', 'duddu',
    'hesaru',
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

  static final RegExp _identitySignalRe = RegExp(
    r"\b(?:my\s+name\s+is|i'?m\s+called|call\s+me|i\s+work\s+(?:as|at)|i\s+live\s+in|i\s+study|mera\s+naam|nanna\s+hesaru)\b",
    caseSensitive: false,
  );

  static final RegExp _correctionSignalRe = RegExp(
    r"\b(?:actually|moved\s+to|changed\s+to|reschedul\w*|postpon\w*|cancell?ed|switched\s+to|instead|not\s+my|correction|update(?:d)?\s*:)\b",
    caseSensitive: false,
  );

  static final RegExp _factSignalRe = RegExp(
    r"\b(?:my\s+(?:name|job|role|boss|manager|coworker|interviewer|partner|wife|husband|boyfriend|girlfriend|mom|dad|mother|father|brother|sister|friend|pet|dog|cat|exam|interview|deadline|project|offer|flight|trip|birthday|wedding|goal|allergy)|i\s+am|i'?m|i\s+work|i\s+live|i\s+study|i\s+prefer|allergic|named|called|actually|moved\s+to|changed\s+to|reschedul\w*|postpon\w*|cancell?ed|switched\s+to|instead|not\s+my|remember|tomorrow|tonight|monday|tuesday|wednesday|thursday|friday|saturday|sunday|january|february|march|april|may|june|july|august|september|october|november|december|next\s+week|mera\s+naam|nanna\s+hesaru|naale|kal)\b",
    caseSensitive: false,
  );

  // Matches capitalized proper nouns ONLY when mid-sentence (never at line or
  // sentence start) so ordinary messages like "Just tired" or "Yesterday was
  // rough" don't crowd out real Turn-1 facts.
  static final RegExp _midSentenceProperNounRe = RegExp(
    r'(?<=[a-z0-9,;:]\s)[A-Z][a-z]{2,}',
  );

  static String _clip(String text) => text.length <= maxMessageChars
      ? text
      : '…${text.substring(text.length - maxMessageChars)}';

  static String _formatMemorySnippet(String flat) => flat.length <= 115
      ? '- $flat'
      : '- ${flat.substring(0, 114).trimRight()}…';

  /// Compacts key facts from older user messages that fell outside the
  /// verbatim window so long chats retain Turn-1 identity facts, names, dates,
  /// and later corrections in chronological order with zero extra LLM calls.
  static String buildEarlierMemory(List<ReflectChatMessage> droppedTurns) {
    final droppedUsers = droppedTurns
        .where((m) => m.role == ReflectRole.user && m.text.trim().isNotEmpty)
        .toList();
    if (droppedUsers.isEmpty) return '';

    final pinned = <int, String>{};
    final corrections = <int, String>{};
    final facts = <int, String>{};
    final seen = <String>{};

    // Pass 1: separate core identity facts (pinned), explicit updates or
    // corrections (high priority so "moved to Monday" never gets pushed out by
    // routine chatter), and general fact turns.
    for (var i = 0; i < droppedUsers.length; i++) {
      final flat = droppedUsers[i].text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (flat.length < 4 || isCasualGreetingOrMoodPing(flat)) continue;
      final isIdentity = _identitySignalRe.hasMatch(flat);
      final isCorrection = !isIdentity && _correctionSignalRe.hasMatch(flat);
      final isFact = isIdentity ||
          isCorrection ||
          _factSignalRe.hasMatch(flat) ||
          _midSentenceProperNounRe.hasMatch(flat);
      if (!isFact) continue;
      final line = _formatMemorySnippet(flat);
      if (!seen.add(line.toLowerCase())) continue;
      if (isIdentity && pinned.length < 2) {
        pinned[i] = line;
      } else if (isCorrection) {
        corrections[i] = line;
      } else {
        facts[i] = line;
      }
    }

    // Pass 2: if very few fact-bearing lines matched, retain up to 3 newest
    // substantive dropped turns for continuity (ignoring casual greetings).
    if (pinned.length + corrections.length + facts.length < 2) {
      for (var i = droppedUsers.length - 1; i >= 0; i--) {
        if (pinned.containsKey(i) ||
            corrections.containsKey(i) ||
            facts.containsKey(i)) {
          continue;
        }
        final flat = droppedUsers[i].text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (flat.length < 4 || isCasualGreetingOrMoodPing(flat)) continue;
        final line = _formatMemorySnippet(flat);
        if (seen.add(line.toLowerCase())) {
          facts[i] = line;
          if (pinned.length + corrections.length + facts.length >= 3) break;
        }
      }
    }

    if (pinned.isEmpty && corrections.isEmpty && facts.isEmpty) return '';
    const header = 'Earlier in this chat (user shared):';
    final chosen = <int, String>{};
    var used = header.length;

    // Reserve pinned identity facts first, then newest corrections/updates,
    // then fill remaining budget with newest general facts.
    for (final entry in pinned.entries) {
      if (used + 1 + entry.value.length > maxEarlierMemoryChars) {
        if (chosen.isEmpty) {
          const room = maxEarlierMemoryChars - header.length - 2;
          if (room > 20) {
            chosen[entry.key] = '${entry.value.substring(0, room).trimRight()}…';
            used = maxEarlierMemoryChars;
          }
        }
        break;
      }
      chosen[entry.key] = entry.value;
      used += 1 + entry.value.length;
    }

    final newestCorrectionKeys = corrections.keys.toList()
      ..sort((a, b) => b.compareTo(a));
    for (final key in newestCorrectionKeys.take(3)) {
      final line = corrections[key]!;
      if (used + 1 + line.length > maxEarlierMemoryChars) continue;
      chosen[key] = line;
      used += 1 + line.length;
    }

    final newestFactKeys = facts.keys.toList()..sort((a, b) => b.compareTo(a));
    for (final key in newestFactKeys) {
      final line = facts[key]!;
      if (used + 1 + line.length > maxEarlierMemoryChars) continue;
      chosen[key] = line;
      used += 1 + line.length;
    }

    if (chosen.isEmpty) return '';
    // Emit in original chronological order so later updates ("moved to Monday")
    // cleanly follow earlier facts ("interview on Friday").
    final orderedKeys = chosen.keys.toList()..sort();
    return '$header\n${orderedKeys.map((k) => chosen[k]!).join('\n')}';
  }

  static List<ReflectPromptMessage> build(
    List<ReflectChatMessage> history,
    ReflectMode mode, {
    bool compactForSmallModel = false,
    bool indicCapable = true,
    String? sessionContext,
    DateTime? now,
    String? skillContext,
    String? referenceContext,
    String? journalContext,
    String? turnStyleCue,
    String? turnDirective,
  }) {
    final turns = history
        .where((m) => m.role != ReflectRole.support && m.text.trim().isNotEmpty)
        .toList();
    final recentStart =
        turns.length > maxHistoryTurns * 2 ? turns.length - maxHistoryTurns * 2 : 0;
    final recent = turns.sublist(recentStart);

    // Place optional per-turn context cleanly at the tail of the system
    // message (keeping the user message completely pure, like ChatGPT/Claude)
    // so small models never treat context as hearsay inside the user turn.
    final baseSystem = systemPrompt(
      mode,
      compactForSmallModel: compactForSmallModel,
      indicCapable: indicCapable,
    );
    final systemTail = <String>[];
    if (recent.isNotEmpty && recent.last.role == ReflectRole.user) {
      final latestText = recent.last.text;
      if (referenceContext != null && referenceContext.trim().isNotEmpty) {
        systemTail.add(referenceContext.trim());
      }
      if (skillContext != null && skillContext.trim().isNotEmpty) {
        systemTail.add(skillContext.trim());
      }
      if (journalContext != null && journalContext.trim().isNotEmpty) {
        systemTail.add(journalContext.trim());
      }
      if (turnStyleCue != null && turnStyleCue.trim().isNotEmpty) {
        systemTail.add('Language style: ${turnStyleCue.trim()}');
      }
      if (turnDirective != null && turnDirective.trim().isNotEmpty) {
        systemTail.add(turnDirective.trim());
      }
      if (sessionContext != null &&
          sessionContext.trim().isNotEmpty &&
          (isDateOrLocationQuery(latestText) || isTimeQuery(latestText))) {
        systemTail.add('Local date: ${sessionContext.trim()}');
      }
      if (now != null && isTimeQuery(latestText)) {
        systemTail.add('Local clock: ${formatClockTime(now)}');
      }
      if (isLiveQuery(latestText)) {
        systemTail.add(
          'You are offline with no internet. Say briefly you cannot check live updates right now; do not guess.',
        );
      }
    }

    // Reserve room for system + dynamic tail + optional rolling memory so the
    // full prompt always stays inside n_ctx = 2048.
    final tailLen =
        systemTail.isEmpty ? 0 : systemTail.join('\n').length + 2;
    final dynamicBudget = (maxTotalPromptChars - baseSystem.length - tailLen)
        .clamp(maxMessageChars + 120, maxHistoryChars);

    // Walk back from the newest message, which is always kept.
    final window = <ReflectChatMessage>[];
    var used = 0;
    var splitIndex = recent.length;
    for (var i = recent.length - 1; i >= 0; i--) {
      final m = recent[i];
      final length = _clip(m.text).length;
      if (window.isNotEmpty && used + length > dynamicBudget) break;
      window.insert(0, m);
      used += length;
      splitIndex = i;
    }

    // Any turn before the verbatim window feeds the compact rolling memory.
    final droppedBeforeWindow = <ReflectChatMessage>[
      ...turns.sublist(0, recentStart),
      ...recent.sublist(0, splitIndex),
    ];

    // A conversation sent to the model starts with a user turn.
    while (window.length > 1 && window.first.role != ReflectRole.user) {
      droppedBeforeWindow.add(window.removeAt(0));
    }

    var memory = buildEarlierMemory(droppedBeforeWindow);
    if (memory.isNotEmpty) {
      // Shrink oldest verbatim turns if adding memory would exceed the hard
      // ceiling, always folding evicted turns back into rolling memory so no
      // fact disappears silently between verbatim and summary storage.
      var evictedAny = false;
      while (window.length > 1 &&
          baseSystem.length + tailLen + memory.length + 2 + used >
              maxTotalPromptChars) {
        final removed = window.removeAt(0);
        droppedBeforeWindow.add(removed);
        used -= _clip(removed.text).length;
        evictedAny = true;
      }
      while (window.length > 1 && window.first.role != ReflectRole.user) {
        final removed = window.removeAt(0);
        droppedBeforeWindow.add(removed);
        used -= _clip(removed.text).length;
        evictedAny = true;
      }
      if (evictedAny) {
        memory = buildEarlierMemory(droppedBeforeWindow);
      }
      final roomForMemory =
          maxTotalPromptChars - (baseSystem.length + tailLen + used + 2);
      if (memory.length > roomForMemory) {
        if (roomForMemory >= 48) {
          memory = '${memory.substring(0, roomForMemory - 1).trimRight()}…';
        } else {
          memory = '';
        }
      }
      if (memory.isNotEmpty) {
        systemTail.insert(0, memory);
      }
    }

    final result = <ReflectPromptMessage>[
      ReflectPromptMessage(
        'system',
        systemTail.isEmpty ? baseSystem : '$baseSystem\n\n${systemTail.join('\n')}',
      ),
      for (final m in window)
        ReflectPromptMessage(
          m.role == ReflectRole.user ? 'user' : 'assistant',
          m.role == ReflectRole.assistant
              ? _clip(OpenReflectOutputGuard.collapseRepetitionLoops(m.text))
              : _clip(m.text),
        ),
    ];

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
