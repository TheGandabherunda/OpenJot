import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'crisis_pre_check.dart';
import 'prompt_builder.dart';
import 'scope_guard.dart';
import 'skill_knowledge_service.dart';

/// Compact factual reference pulled from open, no-key knowledge APIs for an
/// unfamiliar term, festival, tradition, word, or place mentioned in chat.
class ReflectReferenceNote {
  final String title;
  final String summary;

  const ReflectReferenceNote({
    required this.title,
    required this.summary,
  });
}

/// Optional, **off-by-default**, multilingual term-only context lookup.
///
/// Ordered fallback chain (stops at the first strong match, capped by
/// [totalBudget]):
/// 1. App-language Wikipedia (`{lang}.wikipedia.org`, when `lang != 'en'`)
/// 2. English Wikipedia (`en.wikipedia.org`, broad coverage + typo resolution)
/// 3. Wikidata (`wbsearchentities`, cross-lingual across all supported locales)
/// 4. DuckDuckGo Instant Answer (no-tracking abstract fallback)
/// 5. Free Dictionary API (single-word English definitions)
///
/// Privacy guarantees:
/// - Never sends raw chat messages, conversation history, or journal entries.
/// - Extracts at most one short neutral phrase (`1–3` words, `<= 40` chars).
/// - Skips greetings, pure emotional turns, crisis/distress turns, blocked
///   out-of-scope tasks, and any input with PII cues.
/// - Uses zero external packages (`dart:io` `HttpClient` only, HTTPS only).
/// - Fails silently on offline/slow networks within [totalBudget].
class ReflectContextLookupService {
  static const int maxCacheEntries = 50;
  static const int maxSummaryChars = 320;
  static const Duration defaultTimeout = Duration(milliseconds: 2200);
  static const Duration defaultTotalBudget = Duration(milliseconds: 3500);
  static const String userAgent =
      'OpenJot/2.0 (https://github.com/TheGandabherunda/OpenJot)';

  final Duration timeout;
  final Duration totalBudget;
  final LinkedHashMap<String, ReflectReferenceNote?> _cache =
      LinkedHashMap<String, ReflectReferenceNote?>();

  ReflectContextLookupService({
    this.timeout = defaultTimeout,
    this.totalBudget = defaultTotalBudget,
  });

  static final RegExp _piiRe = RegExp(
    r'@|https?://|www\.|\d{5,}|\b(?:password|passcode|otp|aadhaar|pan\s+card|bank\s+account|account\s+number|card\s+number|cvv|street\s+address|home\s+address|salary|income|phone\s+number|mobile\s+number)\b',
    caseSensitive: false,
  );

  static final RegExp _validLangRe = RegExp(r'^[a-z]{2,3}$');
  static final RegExp _nonAsciiLetterRe = RegExp(r'[^\x00-\x7F]', unicode: true);
  static final RegExp _singleAsciiWordRe = RegExp(r'^[A-Za-z]{4,}$');
  static final RegExp _unicodeWordTokenRe =
      RegExp(r"^[\p{L}\p{M}'’-]{2,}$", unicode: true);

  // Explicit mention contexts where even lowercase cultural/place terms carry
  // real journaling context (e.g., "today is vaikunta ekadashi").
  // Casual mention verbs intentionally disallow indefinite articles ("a"/"an")
  // so ordinary phrases like "visited a cafe" or "went to a park" never trigger
  // dictionary/encyclopedia lookups.
  static final List<RegExp> _contextPhrasePatterns = <RegExp>[
    RegExp(
      r"\b(?:celebrat(?:ed|ing|e)|fast(?:ing|ed)?\s+for|observ(?:ed|ing|e)|visited|went\s+to|attend(?:ed|ing)?|preparing\s+for|prep\s+for|festival\s+(?:of|called)|tradition\s+(?:of|called)|ritual\s+(?:of|called)|pooja\s+(?:for|of)|puja\s+(?:for|of)|happy|because\s+of|on|during)\s+(?!a\s+|an\s+)(?:the\s+)?([a-z][a-z'’-]{2,}(?:\s+[a-z][a-z'’-]{1,}){0,2})",
      caseSensitive: false,
    ),
    RegExp(
      r"\b(?:today\s+is|it'?s|is\s+it|what\s+is|what'?s|meaning\s+of|tell\s+me\s+about|explain|who\s+is|where\s+is)\s+(?!a\s+|an\s+|my\s+|our\s+|his\s+|her\s+|their\s+|your\s+|this\s+|that\s+)(?:the\s+)?([a-z][a-z'’-]{2,}(?:\s+[a-z][a-z'’-]{1,}){0,2})",
      caseSensitive: false,
    ),
  ];

  // Multi-word capitalized proper noun sequence anywhere in a sentence
  // (e.g., "My family stayed up for Vaikuntha Ekadashi prayers").
  static final RegExp _properNounSeqRe = RegExp(
    r'\b([A-Z][a-z]{2,}(?:\s+[A-Z][a-z]{2,}){0,2})\b',
  );

  // Person-name introduction/relationship prefixes that must never be looked up
  // in public encyclopedias (privacy + prevents bogus stranger trivia).
  static final RegExp _personNameBeforeRe = RegExp(
    r"\b(?:my\s+name\s+is|name\s+is|i\s+am|i'?m|called|named|with|from|told|met|texted|emailed|messaged|asked|dear|hi|hey|hello|thanks|sorry|mr\.?|ms\.?|mrs\.?|dr\.?|friend|boss|manager|coworker|colleague|interviewer|partner|wife|husband|boyfriend|girlfriend|mom|dad|mother|father|sister|brother|cousin|uncle|aunt)\s+$",
    caseSensitive: false,
  );

  static const Set<String> _stopwords = <String>{
    // Pronouns / grammar / filler
    'the', 'and', 'for', 'with', 'from', 'into', 'onto', 'over', 'under',
    'in', 'at', 'on', 'to', 'of', 'by', 'is', 'am', 'as', 'or', 'my', 'me',
    'that', 'this', 'these', 'those', 'what', 'when', 'where', 'which', 'who',
    'why', 'how', 'you', 'your', 'yours', 'our', 'ours', 'their', 'theirs',
    'mine', 'myself', 'himself', 'herself', 'itself', 'just', 'very', 'really',
    'too', 'also', 'even', 'still', 'about', 'after', 'before', 'because',
    'been', 'being', 'have', 'has', 'had', 'does', 'did', 'will', 'would',
    'could', 'should', 'can', 'cannot', 'cant', 'wont', 'dont', 'didnt',
    'was', 'were', 'are', 'not', 'but', 'yes', 'nope', 'okay', 'sure',
    'well', 'much', 'many', 'more', 'most', 'some', 'any', 'all', 'every',
    'something', 'everything', 'nothing', 'anything', 'someone', 'anyone',
    'everyone', 'maybe', 'probably', 'actually', 'literally', 'always',
    'never', 'sometimes', 'already', 'again', 'only', 'both', 'each', 'same',
    'other', 'another', 'such', 'here', 'there', 'then', 'than', 'like',
    'thing', 'things', 'stuff', 'way', 'kind', 'sort', 'part', 'bit', 'lot',
    // Time / casual words
    'today', 'tonight', 'tomorrow', 'yesterday', 'morning', 'afternoon',
    'evening', 'night', 'week', 'weeks', 'month', 'months', 'year', 'years',
    'day', 'days', 'time', 'now', 'soon', 'later', 'lately', 'recently',
    'monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday',
    'sunday', 'january', 'february', 'march', 'april', 'june', 'july',
    'august', 'september', 'october', 'november', 'december',
    'hey', 'hello', 'thanks', 'thank', 'sorry', 'please', 'good', 'bad',
    'great', 'nice', 'fine', 'cool', 'wow', 'ugh',
    // Common journaling / emotion / everyday generic nouns
    'feel', 'feels', 'feeling', 'feelings', 'felt', 'sad', 'happy', 'angry',
    'mad', 'upset', 'hurt', 'tired', 'exhausted', 'drained', 'stressed',
    'stress', 'anxious', 'anxiety', 'worried', 'worry', 'scared', 'afraid',
    'lonely', 'empty', 'heavy', 'rough', 'hard', 'long', 'busy', 'calm',
    'peaceful', 'excited', 'proud', 'guilty', 'ashamed', 'embarrassed',
    'frustrated', 'irritated', 'annoyed', 'overwhelmed', 'confused', 'stuck',
    'done', 'lost', 'broken', 'better', 'worse', 'best', 'worst',
    'life', 'mind', 'mood', 'heart', 'head', 'body', 'sleep', 'work', 'job',
    'office', 'boss', 'manager', 'team', 'coworker', 'meeting', 'deadline',
    'school', 'college', 'exam', 'exams', 'test', 'class', 'study', 'studies',
    'home', 'house', 'room', 'family', 'parents', 'mom', 'dad', 'mother',
    'father', 'sister', 'brother', 'friend', 'friends', 'partner', 'wife',
    'husband', 'boyfriend', 'girlfriend', 'spouse', 'people', 'person',
    'relationship', 'temple', 'church', 'mosque', 'hospital', 'doctor',
    'food', 'dinner', 'lunch', 'breakfast', 'brunch', 'snack', 'coffee',
    'tea', 'chai', 'latte', 'cappuccino', 'espresso', 'water', 'juice',
    'pizza', 'burger', 'pasta', 'soup', 'salad', 'cake', 'bread', 'chocolate',
    'beer', 'wine', 'walk', 'run', 'drive', 'ride', 'gym', 'yoga', 'workout',
    'nap', 'shower', 'bath', 'haircut', 'music', 'movie', 'movies', 'show',
    'series', 'song', 'songs', 'game', 'games', 'book', 'books', 'news',
    'weather', 'rain', 'snow', 'sun', 'wind', 'money', 'rent', 'health',
    'cafe', 'cafes', 'coffeehouse', 'coffeeshop', 'restaurant', 'restaurants',
    'diner', 'bakery', 'bar', 'pub', 'club', 'park', 'parks', 'garden',
    'beach', 'lake', 'river', 'forest', 'hill', 'mountain', 'mall', 'store',
    'shop', 'shops', 'market', 'supermarket', 'pharmacy', 'clinic', 'salon',
    'studio', 'library', 'museum', 'theater', 'theatre', 'cinema', 'stadium',
    'airport', 'station', 'metro', 'subway', 'hotel', 'hostel', 'motel',
    'bank', 'street', 'road', 'city', 'town', 'village', 'flat',
    'apartment', 'balcony', 'terrace', 'rooftop', 'kitchen', 'bedroom',
    'wedding', 'birthday', 'concert', 'picnic', 'hike', 'vacation', 'holiday',
    'weekend', 'shift', 'lecture', 'interview', 'presentation', 'project',
    'date', 'funeral', 'dentist', 'pet', 'pets', 'dog', 'dogs', 'cat', 'cats',
    'bird', 'plant', 'car', 'bike', 'bus', 'train', 'flight', 'taxi', 'phone',
    'laptop', 'cousin', 'cousins', 'uncle', 'aunt', 'grandma', 'grandpa',
    'baby', 'kid', 'kids', 'child', 'children', 'son', 'daughter', 'relative',
    'journal', 'diary', 'note', 'notes', 'chat', 'talk', 'help', 'question',
    'thought', 'thoughts', 'problem', 'issue', 'story', 'plan', 'plans',
    'name', 'names', 'age', 'interviewer', 'interviewers', 'salary', 'answer',
    'reason', 'status', 'update', 'schedule', 'memory', 'mistake', 'choice',
    'option', 'secret',
    'event', 'trip', 'party', 'prep', 'preparations', 'prayers', 'prayer',
    'fasting', 'festival', 'tradition', 'ritual', 'celebration',
    // Indic discourse tags / common words
    'yaar', 'bhai', 'macha', 'maga', 'anna', 'guru', 'aaj', 'kal', 'abhi',
    'bahut', 'bohot', 'thak', 'gaya', 'gayi', 'kya', 'hai', 'hain', 'hoon',
    'nahi', 'nhi', 'mera', 'meri', 'mere', 'mujhe', 'mast', 'theek', 'ivattu',
    'ninne', 'naale', 'tumba', 'thumba', 'kelsa', 'kelasa', 'ittu', 'ide',
    'illa', 'nange', 'nanage', 'nanna', 'neenu', 'naanu', 'chennagide',
    'aagide', 'gottilla', 'beku', 'beda', 'eshtu', 'sari', 'swalpa',
  };

  /// Sentence-start capitalized words that should not be treated as proper
  /// nouns when extracting capitalized entities.
  static const Set<String> _sentenceStarts = <String>{
    'Today', 'Tomorrow', 'Yesterday', 'Tonight', 'Monday', 'Tuesday',
    'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday', 'January',
    'February', 'March', 'April', 'May', 'June', 'July', 'August',
    'September', 'October', 'November', 'December', 'Hello', 'Hey', 'Thanks',
    'Sorry', 'Please', 'Maybe', 'Just', 'Really', 'Feeling', 'Going', 'Went',
    'Visited', 'Attended', 'Celebrating', 'Celebrated', 'Preparing', 'Having',
    'Still', 'After', 'Before', 'During', 'Since', 'When', 'Where',
    'What', 'Why', 'How', 'Because', 'Everything', 'Nothing', 'Something',
    'Actually', 'Finally', 'Honestly', 'Hopefully', 'Luckily', 'Sadly',
    'Suddenly', 'Anyway', 'Anyways', 'Meanwhile', 'Sometimes', 'Always',
    'Never', 'Perhaps', 'Also', 'Plus',
  };

  /// Normalizes a locale tag such as `'pt_BR'`, `'kn-IN'`, or `'system'` to a
  /// safe 2–3 letter Wikimedia language code, falling back to `'en'`.
  static String normalizeLangCode(String? rawLocale) {
    if (rawLocale == null) return 'en';
    final base = rawLocale
        .trim()
        .toLowerCase()
        .split(RegExp('[_-]'))
        .first;
    if (base.isEmpty || base == 'system' || !_validLangRe.hasMatch(base)) {
      return 'en';
    }
    return base;
  }

  /// Extracts a short, neutral `1–3` word topic phrase (supporting Latin and
  /// non-Latin Unicode scripts) safe for a term-only lookup, or `null` when
  /// nothing should be looked up.
  static String? extractTopicQuery(String userText) {
    final trimmed = userText.trim();
    if (trimmed.length < 2) return null;

    // Never touch the network on greetings, metadata, crisis/distress turns,
    // blocked out-of-scope tasks, or messages containing PII cues.
    if (ReflectPromptBuilder.isCasualGreetingOrMoodPing(trimmed)) return null;
    if (ReflectPromptBuilder.isTimeQuery(trimmed) ||
        ReflectPromptBuilder.isDateOrLocationQuery(trimmed)) {
      return null;
    }
    if (OpenReflectCrisisPreCheck.evaluate(trimmed).triggered ||
        OpenReflectCrisisPreCheck.hasSoftDistressSignal(trimmed)) {
      return null;
    }
    if (ReflectScopeGuard.evaluate(trimmed).blocked) return null;
    if (_piiRe.hasMatch(trimmed)) return null;

    // 1. Explicit contextual mention phrases ("today is vaikunta ekadashi",
    //    "fasting for vaikunta ekadashi", "what is ugadi").
    for (final pattern in _contextPhrasePatterns) {
      for (final match in pattern.allMatches(trimmed)) {
        final raw = match.group(1);
        final cleaned = _cleanCandidate(raw);
        if (cleaned != null && !_isAlreadyCoveredLocally(cleaned)) {
          return cleaned;
        }
      }
    }

    // 2. Proper-noun sequences inside a longer sentence ("My family stayed up
    //    for Vaikuntha Ekadashi prayers").
    for (final match in _properNounSeqRe.allMatches(trimmed)) {
      final before = trimmed.substring(0, match.start);
      final raw = match.group(1) ?? '';
      final words = raw.split(RegExp(r'\s+'));
      // Skip likely personal names introduced by cues like "my name is Arun",
      // "interview with Priya", or "told Rohan".
      if (words.length == 1 && _personNameBeforeRe.hasMatch(before)) {
        continue;
      }
      final filtered = match.start == 0 &&
              words.length == 1 &&
              _sentenceStarts.contains(words.first)
          ? const <String>[]
          : words
              .where((w) => !_sentenceStarts.contains(w) || words.length > 1)
              .toList();
      if (filtered.isEmpty) continue;
      final cleaned = _cleanCandidate(filtered.join(' '));
      if (cleaned != null && !_isAlreadyCoveredLocally(cleaned)) {
        return cleaned;
      }
    }

    // 3. Standalone short topic phrase in any script (e.g., "vaikunta ekadashi",
    //    "ವೈಕುಂಠ ಏಕಾದಶಿ", "वैकुंठ एकादशी", "お盆", "عيد الفطر", "Noël").
    final tokens = trimmed
        .replaceAll(RegExp(r'[?!.,;:()\[\]"{}।]'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (tokens.isNotEmpty && tokens.length <= 3) {
      final allWords = tokens.every((t) => _unicodeWordTokenRe.hasMatch(t));
      if (allWords) {
        final hasNonAscii = _nonAsciiLetterRe.hasMatch(trimmed);
        final cleaned = _cleanCandidate(tokens.join(' '), allowShortUnicode: hasNonAscii);
        if (cleaned != null && !_isAlreadyCoveredLocally(cleaned)) {
          return cleaned;
        }
      }
    }

    return null;
  }

  static bool _isAlreadyCoveredLocally(String candidate) =>
      ReflectSkillRetriever.selectFor(
        candidate.toLowerCase(),
        ignoreCasualGate: true,
      ) !=
      null;

  static String? _cleanCandidate(
    String? raw, {
    bool allowShortUnicode = false,
  }) {
    if (raw == null) return null;
    final words = raw
        .trim()
        .split(RegExp(r'\s+'))
        .map((w) => w.replaceAll(RegExp(r"^[^\p{L}\p{M}]+|[^\p{L}\p{M}]+$", unicode: true), ''))
        .where((w) => w.isNotEmpty)
        .toList();

    while (words.isNotEmpty && _stopwords.contains(words.first.toLowerCase())) {
      words.removeAt(0);
    }
    // Stop at the first connector/stopword so phrases like "diwali with
    // cousins" or "hanami in kyoto" yield the clean topic ("diwali", "hanami").
    final stopAt = words.indexWhere((w) => _stopwords.contains(w.toLowerCase()));
    if (stopAt >= 0) {
      words.removeRange(stopAt, words.length);
    }
    words.removeWhere((w) => allowShortUnicode ? w.length < 2 : w.length < 3);
    if (words.isEmpty || words.length > 3) return null;

    final joined = words.join(' ');
    final minLen = allowShortUnicode ? 2 : 4;
    if (joined.length < minLen || joined.length > 40) return null;
    return joined;
  }

  /// Looks up a short factual reference for [userText] across enabled open,
  /// no-key knowledge APIs using only the extracted 1–3 word neutral phrase.
  Future<ReflectReferenceNote?> lookupForMessage(
    String userText, {
    String? langCode,
    bool useWikipedia = true,
    bool useWikidata = true,
    bool useDuckDuckGo = true,
    bool useDictionary = true,
  }) async {
    if (!useWikipedia && !useWikidata && !useDuckDuckGo && !useDictionary) {
      return null;
    }
    final query = extractTopicQuery(userText);
    if (query == null) return null;
    return fetchSummary(
      query,
      langCode: langCode,
      useWikipedia: useWikipedia,
      useWikidata: useWikidata,
      useDuckDuckGo: useDuckDuckGo,
      useDictionary: useDictionary,
    );
  }

  /// Fetches a compact factual summary for a short neutral [query] phrase.
  Future<ReflectReferenceNote?> fetchSummary(
    String query, {
    String? langCode,
    bool useWikipedia = true,
    bool useWikidata = true,
    bool useDuckDuckGo = true,
    bool useDictionary = true,
  }) async {
    if (!useWikipedia && !useWikidata && !useDuckDuckGo && !useDictionary) {
      return null;
    }
    final cleanQuery = query.trim();
    final hasNonAscii = _nonAsciiLetterRe.hasMatch(cleanQuery);
    final minLen = hasNonAscii ? 2 : 4;
    if (cleanQuery.length < minLen || cleanQuery.length > 40) return null;

    final lang = normalizeLangCode(langCode);
    final flags =
        '${useWikipedia ? 1 : 0}${useWikidata ? 1 : 0}${useDuckDuckGo ? 1 : 0}${useDictionary ? 1 : 0}';
    final cacheKey = '$lang|$flags|${cleanQuery.toLowerCase()}';
    if (_cache.containsKey(cacheKey)) {
      final hit = _cache.remove(cacheKey);
      _cache[cacheKey] = hit;
      return hit;
    }

    final deadline = DateTime.now().add(totalBudget);
    Duration remaining() {
      final left = deadline.difference(DateTime.now());
      if (left <= Duration.zero) return Duration.zero;
      return left < timeout ? left : timeout;
    }

    ReflectReferenceNote? note;
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      // Order Wikipedia by query script so Latin queries (e.g. "ugadi",
      // "vaikunta ekadashi") never hit unrelated stubs on smaller non-Latin
      // wikis, while native-script queries check the app-language wiki first.
      final wikiOrder = hasNonAscii && lang != 'en'
          ? <String>[lang, 'en']
          : <String>['en', if (lang != 'en') lang];
      for (final wikiLang in wikiOrder) {
        if (!useWikipedia || note != null || remaining() <= Duration.zero) {
          break;
        }
        note = await _fetchWikipediaSummary(
          client,
          cleanQuery,
          lang: wikiLang,
          stepTimeout: remaining(),
          allowUnicodeMatch: hasNonAscii,
        );
      }

      // 3. Cross-lingual Wikidata entity search (covers all 55+ languages).
      if (useWikidata && note == null && remaining() > Duration.zero) {
        note = await _fetchWikidataSummary(
          client,
          cleanQuery,
          lang: lang,
          stepTimeout: remaining(),
          allowUnicodeMatch: hasNonAscii,
        );
      }

      // 4. DuckDuckGo Instant Answer abstract fallback.
      if (useDuckDuckGo && note == null && remaining() > Duration.zero) {
        note = await _fetchDuckDuckGoSummary(
          client,
          cleanQuery,
          stepTimeout: remaining(),
          allowUnicodeMatch: hasNonAscii,
        );
      }

      // 5. Free Dictionary API for single English words/idioms.
      if (useDictionary &&
          note == null &&
          !hasNonAscii &&
          _singleAsciiWordRe.hasMatch(cleanQuery) &&
          remaining() > Duration.zero) {
        note = await _fetchDictionaryDefinition(
          client,
          cleanQuery,
          stepTimeout: remaining(),
        );
      }
    } catch (_) {
      note = null;
    } finally {
      client.close(force: true);
    }

    _remember(cacheKey, note);
    return note;
  }

  Future<ReflectReferenceNote?> _fetchWikipediaSummary(
    HttpClient client,
    String query, {
    required String lang,
    required Duration stepTimeout,
    required bool allowUnicodeMatch,
  }) async {
    try {
      final host = '$lang.wikipedia.org';
      final searchUri = Uri.https(
        host,
        '/w/rest.php/v1/search/page',
        <String, String>{'q': query, 'limit': '1'},
      );
      final searchJson = await _getJson(client, searchUri, stepTimeout);
      if (searchJson == null) return null;
      final pages = searchJson['pages'];
      if (pages is! List || pages.isEmpty) return null;
      final first = pages.first;
      if (first is! Map) return null;
      final pageKey = first['key'] as String?;
      final searchTitle = first['title'] as String? ?? pageKey ?? '';
      if (pageKey == null || pageKey.isEmpty) return null;
      if (!allowUnicodeMatch && !_isRelevantTitle(query, searchTitle)) {
        return null;
      }

      final encoded = Uri.encodeComponent(pageKey);
      final sumUri = Uri.parse(
        'https://$host/api/rest_v1/page/summary/$encoded',
      );
      final sumJson = await _getJson(client, sumUri, stepTimeout);
      if (sumJson == null || sumJson['type'] != 'standard') return null;
      final title = (sumJson['title'] as String?)?.trim() ?? '';
      final extract = (sumJson['extract'] as String?)?.trim() ?? '';
      if (title.isEmpty || extract.isEmpty) return null;
      if (!allowUnicodeMatch && !_isRelevantTitle(query, title)) return null;
      return ReflectReferenceNote(
        title: title,
        summary: _trimToTwoSentences(extract, maxSummaryChars),
      );
    } catch (_) {
      return null;
    }
  }

  Future<ReflectReferenceNote?> _fetchWikidataSummary(
    HttpClient client,
    String query, {
    required String lang,
    required Duration stepTimeout,
    required bool allowUnicodeMatch,
  }) async {
    try {
      final uri = Uri.https(
        'www.wikidata.org',
        '/w/api.php',
        <String, String>{
          'action': 'wbsearchentities',
          'search': query,
          'language': lang,
          'uselang': lang == 'en' ? 'en' : lang,
          'format': 'json',
          'limit': '1',
        },
      );
      final json = await _getJson(client, uri, stepTimeout);
      if (json == null) return null;
      final hits = json['search'];
      if (hits is! List || hits.isEmpty) return null;
      final first = hits.first;
      if (first is! Map) return null;
      final label = (first['label'] as String?)?.trim() ?? '';
      final desc = (first['description'] as String?)?.trim() ?? '';
      if (label.isEmpty || desc.isEmpty) return null;
      if (!allowUnicodeMatch && !_isRelevantTitle(query, label)) return null;
      return ReflectReferenceNote(
        title: label,
        summary: _trimToTwoSentences(desc, maxSummaryChars),
      );
    } catch (_) {
      return null;
    }
  }

  Future<ReflectReferenceNote?> _fetchDuckDuckGoSummary(
    HttpClient client,
    String query, {
    required Duration stepTimeout,
    required bool allowUnicodeMatch,
  }) async {
    try {
      final uri = Uri.https(
        'api.duckduckgo.com',
        '/',
        <String, String>{
          'q': query,
          'format': 'json',
          'no_html': '1',
          'skip_disambig': '1',
        },
      );
      final json = await _getJson(client, uri, stepTimeout);
      if (json == null) return null;
      final heading = (json['Heading'] as String?)?.trim() ?? '';
      final abstractText = (json['AbstractText'] as String?)?.trim() ?? '';
      if (heading.isEmpty || abstractText.isEmpty) return null;
      if (!allowUnicodeMatch && !_isRelevantTitle(query, heading)) return null;
      return ReflectReferenceNote(
        title: heading,
        summary: _trimToTwoSentences(abstractText, maxSummaryChars),
      );
    } catch (_) {
      return null;
    }
  }

  Future<ReflectReferenceNote?> _fetchDictionaryDefinition(
    HttpClient client,
    String word, {
    required Duration stepTimeout,
  }) async {
    try {
      final uri = Uri.parse(
        'https://api.dictionaryapi.dev/api/v2/entries/en/${Uri.encodeComponent(word.toLowerCase())}',
      );
      final req = await client.getUrl(uri).timeout(stepTimeout);
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final resp = await req.close().timeout(stepTimeout);
      if (resp.statusCode != HttpStatus.ok) return null;
      final body =
          await resp.transform(utf8.decoder).join().timeout(stepTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! List || decoded.isEmpty) return null;
      final first = decoded.first;
      if (first is! Map) return null;
      final term = (first['word'] as String?)?.trim() ?? word;
      final meanings = first['meanings'];
      if (meanings is! List || meanings.isEmpty) return null;
      final firstMeaning = meanings.first;
      if (firstMeaning is! Map) return null;
      final defs = firstMeaning['definitions'];
      if (defs is! List || defs.isEmpty) return null;
      final firstDef = defs.first;
      if (firstDef is! Map) return null;
      final defText = (firstDef['definition'] as String?)?.trim() ?? '';
      if (defText.isEmpty) return null;
      return ReflectReferenceNote(
        title: term,
        summary: _trimToTwoSentences(defText, maxSummaryChars),
      );
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>?> _getJson(
    HttpClient client,
    Uri uri,
    Duration stepTimeout,
  ) async {
    final req = await client.getUrl(uri).timeout(stepTimeout);
    req.headers.set(HttpHeaders.userAgentHeader, userAgent);
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final resp = await req.close().timeout(stepTimeout);
    if (resp.statusCode != HttpStatus.ok) return null;
    final body = await resp.transform(utf8.decoder).join().timeout(stepTimeout);
    final decoded = jsonDecode(body);
    return decoded is Map<String, dynamic> ? decoded : null;
  }

  void _remember(String key, ReflectReferenceNote? value) {
    if (_cache.length >= maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
    _cache[key] = value;
  }

  /// Ensures a search result genuinely matches [query] (tolerating small typos
  /// such as "vaikunta" -> "Vaikuntha", edit distance <= 2 on words len >= 5).
  static bool isRelevantTitleForTest(String query, String title) =>
      _isRelevantTitle(query, title);

  static bool _isRelevantTitle(String query, String title) {
    final qTokens = query
        .toLowerCase()
        .split(RegExp('[^a-z0-9]+'))
        .where((t) => t.length >= 3)
        .toList();
    final tTokens = title
        .toLowerCase()
        .split(RegExp('[^a-z0-9]+'))
        .where((t) => t.length >= 3)
        .toList();
    if (qTokens.isEmpty || tTokens.isEmpty) return false;

    for (final q in qTokens) {
      for (final t in tTokens) {
        if (q == t) return true;
        if (q.length >= 4 && (t.startsWith(q) || q.startsWith(t))) return true;
        final maxDist = q.length >= 7 ? 2 : (q.length >= 5 ? 1 : 0);
        if (maxDist > 0 && _levenshtein(q, t) <= maxDist) return true;
      }
    }
    return false;
  }

  static int _levenshtein(String a, String b) {
    if ((a.length - b.length).abs() > 2) return 99;
    final prev = List<int>.generate(b.length + 1, (i) => i);
    final curr = List<int>.filled(b.length + 1, 0);
    for (var i = 1; i <= a.length; i++) {
      curr[0] = i;
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        final del = prev[j] + 1;
        final ins = curr[j - 1] + 1;
        final sub = prev[j - 1] + cost;
        curr[j] = del < ins ? (del < sub ? del : sub) : (ins < sub ? ins : sub);
      }
      for (var j = 0; j <= b.length; j++) {
        prev[j] = curr[j];
      }
    }
    return prev[b.length];
  }

  static String _trimToTwoSentences(String text, int maxChars) {
    final normalized = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    final sentences = normalized.split(RegExp(r'(?<=[.!?।])\s+'));
    var out = sentences.take(2).join(' ');
    if (out.length <= maxChars) return out;
    final cut = out.lastIndexOf(' ', maxChars - 1);
    final end = cut >= maxChars ~/ 2 ? cut : maxChars - 1;
    return '${out.substring(0, end).trimRight()}…';
  }

  /// Formats [note] as quiet factual context (without a glossary em-dash
  /// pattern) so small models use it to understand the user rather than
  /// echoing the definition verbatim.
  static String formatContextBlock(ReflectReferenceNote? note) {
    if (note == null) return '';
    final cleanSummary = note.summary.trim();
    if (cleanSummary.isEmpty) return '';
    return 'Context about ${note.title} (for understanding only; reply directly to the user in your own words): $cleanSummary';
  }
}
