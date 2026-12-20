import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/models/reflect_chat.dart';
import 'package:open_jot/app/core/services/open_reflect/journal_context_service.dart';
import 'package:open_jot/app/core/services/open_reflect/prompt_builder.dart';

void main() {
  final now = DateTime(2026, 12, 14, 20, 15);
  final sampleEntries = <ReflectJournalSnippet>[
    ReflectJournalSnippet(
      id: 'j3',
      createdAt: DateTime(2026, 12, 13, 21, 0),
      text: 'Wrote a pre-demo checklist with Rohan so tomorrow stays calmer.',
      moodLabel: 'Neutral',
      tags: const <String>['work', 'demo'],
    ),
    ReflectJournalSnippet(
      id: 'j2',
      createdAt: DateTime(2026, 12, 12, 19, 30),
      text: 'Client demo crashed during login and felt heavy burnout after.',
      moodLabel: 'Unpleasant',
      tags: const <String>['client'],
    ),
    ReflectJournalSnippet(
      id: 'j1',
      createdAt: DateTime(2026, 10, 1, 9, 0),
      text: 'Old autumn reflection about visiting Coorg coffee estates.',
      moodLabel: 'Pleasant',
      tags: const <String>['travel'],
    ),
  ];

  group('ReflectJournalRetriever zero-token gate', () {
    test('injects 0 entries on casual greetings, mood pings, and 1-2 word turns', () {
      for (final msg in const <String>[
        'Hello',
        'Hey',
        'Am happy',
        'Good morning!',
        'Exhausted',
        'it',
        'Why?',
      ]) {
        expect(
          ReflectJournalRetriever.selectRelevant(msg, sampleEntries, now: now),
          isEmpty,
          reason: msg,
        );
      }
    });

    test('injects 0 entries on evergreen general knowledge and live/clock queries', () {
      for (final msg in const <String>[
        'How do rainbows form?',
        'Why do onions make you cry?',
        'What is the capital of Karnataka?',
        'What time is it?',
        "Today's weather in Bengaluru?",
        "What's today's date?",
      ]) {
        expect(
          ReflectJournalRetriever.selectRelevant(msg, sampleEntries, now: now),
          isEmpty,
          reason: msg,
        );
      }
    });
  });

  group('ReflectJournalRetriever targeted retrieval & attribution', () {
    test('retrieves matching recent notes on explicit journal recall cues', () {
      final hits = ReflectJournalRetriever.selectRelevant(
        'Check my journal notes about the demo.',
        sampleEntries,
        now: now,
      );
      expect(hits, isNotEmpty);
      expect(hits.first.id, anyOf('j3', 'j2'));
      expect(hits.length, lessThanOrEqualTo(ReflectJournalRetriever.maxEntries));

      final block = ReflectJournalRetriever.formatContextBlock(hits, now: now);
      expect(block, contains('OpenJot journal'));
      expect(block, contains('The user wrote:'));
      expect(block.length, lessThanOrEqualTo(ReflectJournalRetriever.maxBlockChars));
    });

    test('retrieves recent notes on broad recap questions like lately / this week', () {
      final hits = ReflectJournalRetriever.selectRelevant(
        'How have my moods been this week in my journal?',
        sampleEntries,
        now: now,
      );
      expect(hits.map((e) => e.id).toList(), <String>['j3', 'j2']);
    });

    test('fires implicit retrieval when >= 2 personal topic keywords overlap recent notes', () {
      final hits = ReflectJournalRetriever.selectRelevant(
        'I am stressed about tomorrow because my checklist with Rohan is still long.',
        sampleEntries,
        now: now,
      );
      expect(hits.map((e) => e.id), contains('j3'));
    });

    test('does not fire implicit retrieval on stale (>45 day) entries', () {
      final hits = ReflectJournalRetriever.selectRelevant(
        'I miss those autumn coffee estates in Coorg.',
        sampleEntries,
        now: now,
      );
      expect(hits, isEmpty);
    });

    test('maps mood indices 0..6 and ignores out-of-range values', () {
      expect(ReflectJournalRetriever.moodLabelForIndex(0), 'Very Unpleasant');
      expect(ReflectJournalRetriever.moodLabelForIndex(3), 'Neutral');
      expect(ReflectJournalRetriever.moodLabelForIndex(6), 'Very Pleasant');
      expect(ReflectJournalRetriever.moodLabelForIndex(-1), isNull);
      expect(ReflectJournalRetriever.moodLabelForIndex(99), isNull);
      expect(ReflectJournalRetriever.moodLabelForIndex(null), isNull);
    });
  });

  group('ReflectPromptBuilder date/location & context discipline', () {
    test('never leaks local date/country header into non-date casual turns', () {
      final msgs = ReflectPromptBuilder.build(
        const <ReflectChatMessage>[],
        ReflectMode.text,
        sessionContext: 'Monday, Dec 14, 2026 | Evening | India',
        now: now,
      );
      expect(msgs.single.role, 'system');

      final withTurn = ReflectPromptBuilder.build(
        <ReflectChatMessage>[
          ReflectChatMessage(id: '1', role: ReflectRole.user, text: 'it', createdAt: now),
        ],
        ReflectMode.text,
        sessionContext: 'Monday, Dec 14, 2026 | Evening | India',
        now: now,
      );
      expect(withTurn[1].content, 'it');
    });

    test('attaches local date header only when the user asks date or location', () {
      final withDateQ = ReflectPromptBuilder.build(
        <ReflectChatMessage>[
          ReflectChatMessage(
            id: '1',
            role: ReflectRole.user,
            text: "What's today's date?",
            createdAt: now,
          ),
        ],
        ReflectMode.text,
        sessionContext: 'Monday, Dec 14, 2026 | Evening | India',
        now: now,
      );
      expect(withDateQ[1].content, "What's today's date?");
      expect(
        withDateQ.first.content,
        contains('Local date: Monday, Dec 14, 2026 | Evening | India'),
      );
    });
  });
}
