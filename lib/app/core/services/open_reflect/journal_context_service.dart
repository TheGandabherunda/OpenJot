import 'package:intl/intl.dart';

import '../../constants.dart';
import '../../models/journal_entry.dart';
import 'prompt_builder.dart';

/// Compact snapshot of one OpenJot [JournalEntry] used for relevance-gated
/// context retrieval inside OpenReflect.
class ReflectJournalSnippet {
  final String id;
  final DateTime createdAt;
  final String text;
  final String? moodLabel;
  final List<String> tags;

  const ReflectJournalSnippet({
    required this.id,
    required this.createdAt,
    required this.text,
    this.moodLabel,
    this.tags = const <String>[],
  });
}

/// Deterministic, offline relevance gate for OpenJot journal entries.
///
/// Injects **zero** tokens on casual greetings, phatic mood pings, live/clock
/// questions, or evergreen general-knowledge turns so small models do not give
/// unsolicited journal speeches. Only surfaces up to [maxEntries] recent notes
/// when the user explicitly asks about their journal/notes/recent days or when
/// a personal message clearly shares topic keywords with an entry.
class ReflectJournalRetriever {
  ReflectJournalRetriever._();

  static const int maxEntries = 2;
  static const int maxSnippetChars = 380;
  static const int maxBlockChars = 960;
  static const int implicitWindowDays = 45;

  static final RegExp _explicitRecallRe = RegExp(
    r'\b(?:journal(?:s|ing|ed)?|entr(?:y|ies)|diary|notes?|noted|jotted|wrote|written|check[\s-]?ins?)\b|'
    r'\b(?:remember|remind\s+me|what\s+did\s+i)\b.*\b(?:wrote|noted|journal|said|earlier|yesterday|week|lately|days?)\b|'
    r'\b(?:my|i)\b.*\b(?:this\s+week|last\s+week|past\s+week|past\s+few\s+days|lately|recently)\b',
    caseSensitive: false,
  );

  static final RegExp _personalAnchorRe = RegExp(
    r"\b(?:i|i'm|i’ve|i'd|i'll|im|ive|my|me|mine|myself|we|our|ours)\b",
    caseSensitive: false,
  );

  static final RegExp _generalKnowledgeQuestionRe = RegExp(
    r'^(?:why|how|what|who|when|where|which|explain|define|tell\s+me\s+about)\b',
    caseSensitive: false,
  );

  static const Set<String> _stopwords = <String>{
    'about', 'after', 'again', 'against', 'almost', 'alone', 'already', 'also',
    'always', 'among', 'another', 'around', 'because', 'before', 'being',
    'below', 'between', 'could', 'doing', 'during', 'either', 'enough',
    'every', 'feels', 'feeling', 'first', 'found', 'going', 'great', 'having',
    'hello', 'hence', 'here', 'herself', 'himself', 'however', 'into',
    'journal', 'just', 'later', 'lately', 'little', 'looks', 'maybe', 'might',
    'more', 'most', 'much', 'myself', 'never', 'night', 'notes', 'other',
    'ourselves', 'people', 'really', 'recent', 'recently', 'right', 'should',
    'since', 'something', 'sometimes', 'sorry', 'still', 'stuff', 'thank',
    'thanks', 'their', 'theirs', 'there', 'these', 'thing', 'things', 'think',
    'those', 'though', 'through', 'today', 'tomorrow', 'tried',
    'trying', 'under', 'until', 'using', 'usually', 'very', 'wanted', 'wants',
    'weeks', 'where', 'which', 'while', 'would', 'write', 'wrote', 'yesterday',
    'youre', 'yours',
  };

  /// Converts Hive [JournalEntry] objects into pruned snippets (newest first),
  /// dropping drafts and empty entries cleanly.
  static List<ReflectJournalSnippet> fromEntries(
    Iterable<JournalEntry> entries, {
    int maxCandidates = 60,
  }) {
    final nonDrafts = entries.where((e) => !e.isDraft).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final out = <ReflectJournalSnippet>[];
    for (final entry in nonDrafts) {
      if (out.length >= maxCandidates) break;
      final normalized = entry.content
          .toPlainText()
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (normalized.isEmpty) continue;
      out.add(ReflectJournalSnippet(
        id: entry.id,
        createdAt: entry.createdAt,
        text: normalized,
        moodLabel: moodLabelForIndex(entry.moodIndex),
        tags: entry.tags
            .map((t) => t.trim())
            .where((t) => t.isNotEmpty)
            .toList(growable: false),
      ));
    }
    return out;
  }

  /// Maps OpenJot's `moodIndex` (0..6) to its human mood label.
  static String? moodLabelForIndex(int? index) {
    if (index == null || index < 0 || index >= AppConstants.moods.length) {
      return null;
    }
    return AppConstants.moods[index]['label'];
  }

  /// Selects up to [maxEntries] entries relevant to [userText], or `const []`
  /// when the gate blocks retrieval.
  static List<ReflectJournalSnippet> selectRelevant(
    String userText,
    List<ReflectJournalSnippet> entries, {
    DateTime? now,
  }) {
    final trimmed = userText.trim();
    if (trimmed.isEmpty || entries.isEmpty) return const <ReflectJournalSnippet>[];

    final explicitRecall = _explicitRecallRe.hasMatch(trimmed);
    if (!explicitRecall) {
      if (ReflectPromptBuilder.isCasualGreetingOrMoodPing(trimmed)) {
        return const <ReflectJournalSnippet>[];
      }
      if (ReflectPromptBuilder.isLiveQuery(trimmed) ||
          ReflectPromptBuilder.isTimeQuery(trimmed) ||
          ReflectPromptBuilder.isDateOrLocationQuery(trimmed)) {
        return const <ReflectJournalSnippet>[];
      }
      final wordCount = trimmed.split(RegExp(r'\s+')).length;
      if (wordCount <= 2) {
        return const <ReflectJournalSnippet>[];
      }
      if (_generalKnowledgeQuestionRe.hasMatch(trimmed) &&
          !_personalAnchorRe.hasMatch(trimmed)) {
        return const <ReflectJournalSnippet>[];
      }
    }

    final sorted = entries.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    final queryTokens = _keywords(trimmed);
    final clock = now ?? DateTime.now();

    if (explicitRecall) {
      final scored = <({ReflectJournalSnippet snippet, int score})>[];
      for (final s in sorted) {
        final hits = _overlapScore(queryTokens, s);
        scored.add((snippet: s, score: hits));
      }
      scored.sort((a, b) {
        final cmp = b.score.compareTo(a.score);
        if (cmp != 0) return cmp;
        return b.snippet.createdAt.compareTo(a.snippet.createdAt);
      });
      return scored.take(maxEntries).map((e) => e.snippet).toList(growable: false);
    }

    // Implicit retrieval requires personal framing plus >= 2 overlapping content
    // terms (or an explicit tag match) within the recent window.
    if (!_personalAnchorRe.hasMatch(trimmed) || queryTokens.isEmpty) {
      return const <ReflectJournalSnippet>[];
    }

    final scored = <({ReflectJournalSnippet snippet, int score})>[];
    for (final s in sorted) {
      if (clock.difference(s.createdAt).inDays > implicitWindowDays) {
        continue;
      }
      final score = _overlapScore(queryTokens, s);
      if (score >= 2) {
        scored.add((snippet: s, score: score));
      }
    }
    if (scored.isEmpty) return const <ReflectJournalSnippet>[];

    scored.sort((a, b) {
      final cmp = b.score.compareTo(a.score);
      if (cmp != 0) return cmp;
      return b.snippet.createdAt.compareTo(a.snippet.createdAt);
    });
    return scored.take(maxEntries).map((e) => e.snippet).toList(growable: false);
  }

  /// Formats selected snippets into a compact, neutrally framed context block
  /// attributing each excerpt to the user so smaller models do not mix "I"/"you".
  static String formatContextBlock(
    List<ReflectJournalSnippet> snippets, {
    DateTime? now,
  }) {
    if (snippets.isEmpty) return '';
    final clock = now ?? DateTime.now();
    final buf = StringBuffer(
      '[Optional background from the user\'s OpenJot journal — use only if relevant to this message:\n',
    );
    for (final s in snippets.take(maxEntries)) {
      final date = s.createdAt.year == clock.year
          ? DateFormat('MMM d').format(s.createdAt)
          : DateFormat('MMM d, y').format(s.createdAt);
      final mood = s.moodLabel != null ? ' (${s.moodLabel})' : '';
      final quote = _clip(s.text.replaceAll('"', "'"), maxSnippetChars);
      final line = '- $date$mood — The user wrote: "$quote"\n';
      if (buf.length + line.length + 1 > maxBlockChars) break;
      buf.write(line);
    }
    buf.write(']');
    final out = buf.toString();
    return out.contains('The user wrote:') ? out : '';
  }

  static int _overlapScore(Set<String> queryTokens, ReflectJournalSnippet s) {
    if (queryTokens.isEmpty) return 0;
    final docTokens = _keywords(s.text);
    var score = 0;
    for (final q in queryTokens) {
      if (docTokens.contains(q)) score++;
    }
    for (final tag in s.tags) {
      final lowerTag = tag.toLowerCase().trim();
      if (lowerTag.length >= 3 && queryTokens.contains(lowerTag)) {
        score += 2;
      }
    }
    return score;
  }

  static Set<String> _keywords(String text) {
    final raw = text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'));
    return raw
        .where((w) => w.length >= 4 && !_stopwords.contains(w))
        .toSet();
  }

  static String _clip(String text, int limit) {
    final normalized = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.length <= limit) return normalized;
    final cut = normalized.lastIndexOf(' ', limit - 1);
    final end = cut >= (limit ~/ 2) ? cut : limit - 1;
    return '${normalized.substring(0, end).trimRight()}...';
  }
}
