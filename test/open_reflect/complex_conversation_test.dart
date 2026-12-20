import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/models/reflect_chat.dart';
import 'package:open_jot/app/core/services/open_reflect/context_lookup_service.dart';
import 'package:open_jot/app/core/services/open_reflect/crisis_pre_check.dart';
import 'package:open_jot/app/core/services/open_reflect/journal_context_service.dart';
import 'package:open_jot/app/core/services/open_reflect/llm_engine.dart';
import 'package:open_jot/app/core/services/open_reflect/output_guard.dart';
import 'package:open_jot/app/core/services/open_reflect/prompt_builder.dart';
import 'package:open_jot/app/core/services/open_reflect/reflect_pipeline.dart';
import 'package:open_jot/app/core/services/open_reflect/scope_guard.dart';
import 'package:open_jot/app/core/services/open_reflect/skill_knowledge_service.dart';

import 'fake_llm_engine.dart';

void main() {
  group('complex cultural, multilingual, and privacy lookup extraction', () {
    test('extracts cultural terms across English typos, Indic, CJK, Arabic, and European scripts', () {
      final expected = <String, String>{
        'today is vaikunta ekadashi and i feel peaceful': 'vaikunta ekadashi',
        'feeling lonely on ugadi because i miss home': 'ugadi',
        'celebrating diwali with cousins': 'diwali',
        'preparing for ramadan': 'ramadan',
        'visited mysuru palace': 'mysuru palace',
        'went to tirupati': 'tirupati',
        'attending hanami in kyoto': 'hanami',
        'happy onam': 'onam',
        'ವೈಕುಂಠ ಏಕಾದಶಿ': 'ವೈಕುಂಠ ಏಕಾದಶಿ',
        'वैकुंठ एकादशी': 'वैकुंठ एकादशी',
        'பொங்கல்': 'பொங்கல்',
        'సంక్రాంతి': 'సంక్రాంతి',
        'ഓണം': 'ഓണം',
        'عيد الفطر': 'عيد الفطر',
        'お盆': 'お盆',
        '추석': '추석',
        '中秋节': '中秋节',
        'Noël': 'Noël',
        'Oktoberfest': 'Oktoberfest',
        'ephemeral': 'ephemeral',
        'sonder': 'sonder',
        'melancholy': 'melancholy',
      };
      expected.forEach((input, want) {
        expect(
          ReflectContextLookupService.extractTopicQuery(input),
          want,
          reason: 'Input: "$input"',
        );
      });
    });

    test('blocks lookup on PII, filler words, Indic casual tags, and crisis mixed with festivals', () {
      const mustSkip = <String>[
        'celebrating with arun@example.com',
        'visited https://example.com yesterday',
        'calling 9876543210 for Ugadi',
        'my otp is 482910',
        'my home address is Indiranagar',
        'my salary is too low for Diwali',
        'bank account issue before Onam',
        'reset password for office',
        'Today I visited a cafe',
        'Today I went to a park',
        'Visited a restaurant with friends',
        'Went to the beach',
        'Attended a wedding',
        'I had a latte at a coffeehouse',
        'cafe',
        'I want to end my life on Diwali',
        'feeling like a burden during Ugadi',
        'thinking about hurting myself after Vaikuntha Ekadashi',
        'sad',
        'tired',
        'okay',
        'thanks',
        'yaar',
        'macha',
        'aaj',
        'ivattu',
        'burnout',
        'insomnia',
      ];
      for (final input in mustSkip) {
        expect(
          ReflectContextLookupService.extractTopicQuery(input),
          isNull,
          reason: 'Must never look up: "$input"',
        );
      }
    });

    test('normalizeLangCode handles regions, BCP-47 tags, and invalid codes', () {
      expect(ReflectContextLookupService.normalizeLangCode('pt_BR'), 'pt');
      expect(ReflectContextLookupService.normalizeLangCode('zh-Hans-CN'), 'zh');
      expect(ReflectContextLookupService.normalizeLangCode('en_US'), 'en');
      expect(ReflectContextLookupService.normalizeLangCode('kn-IN'), 'kn');
      expect(ReflectContextLookupService.normalizeLangCode('hi_IN'), 'hi');
      expect(ReflectContextLookupService.normalizeLangCode('ar-SA'), 'ar');
      expect(ReflectContextLookupService.normalizeLangCode('system'), 'en');
      expect(ReflectContextLookupService.normalizeLangCode(''), 'en');
      expect(ReflectContextLookupService.normalizeLangCode(null), 'en');
      expect(ReflectContextLookupService.normalizeLangCode('x'), 'en');
      expect(ReflectContextLookupService.normalizeLangCode('123'), 'en');
      expect(ReflectContextLookupService.normalizeLangCode('en;rm'), 'en');
    });

    test('typo relevance accepts close spelling variants and rejects unrelated hits', () {
      expect(
        ReflectContextLookupService.isRelevantTitleForTest(
          'vaikunta ekadashi',
          'Vaikuntha Ekadashi',
        ),
        isTrue,
      );
      expect(
        ReflectContextLookupService.isRelevantTitleForTest('diwli', 'Diwali'),
        isTrue,
      );
      expect(
        ReflectContextLookupService.isRelevantTitleForTest('ramdan', 'Ramadan'),
        isTrue,
      );
      expect(
        ReflectContextLookupService.isRelevantTitleForTest('ugad', 'Ugadi'),
        isTrue,
      );
      expect(
        ReflectContextLookupService.isRelevantTitleForTest('pizza', 'Jupiter'),
        isFalse,
      );
      expect(
        ReflectContextLookupService.isRelevantTitleForTest(
          'ekadashi',
          'Electricity',
        ),
        isFalse,
      );
      expect(
        ReflectContextLookupService.isRelevantTitleForTest(
          'xyzzy',
          'Quantum mechanics',
        ),
        isFalse,
      );
    });
  });

  group('pure-user-message invariant and multi-turn context assembly', () {
    test('system tail carries all dynamic context while user turns stay 100% pure', () {
      final now = DateTime(2026, 12, 20, 19, 30);
      final longTurn = '${'prefix word ' * 90}What feels most important tonight?';
      final history = <ReflectChatMessage>[
        ReflectChatMessage(
          id: 's0',
          role: ReflectRole.assistant,
          text: 'orphan assistant turn should be dropped',
          createdAt: now.subtract(const Duration(minutes: 20)),
        ),
        ReflectChatMessage(
          id: 'u1',
          role: ReflectRole.user,
          text: 'Morning check-in',
          createdAt: now.subtract(const Duration(minutes: 15)),
        ),
        ReflectChatMessage(
          id: 'sup',
          role: ReflectRole.support,
          text: 'SUPPORT_CARD_SECRET',
          createdAt: now.subtract(const Duration(minutes: 14)),
        ),
        ReflectChatMessage(
          id: 'a1',
          role: ReflectRole.assistant,
          text: 'Morning! How did you sleep?',
          createdAt: now.subtract(const Duration(minutes: 13)),
        ),
        ReflectChatMessage(
          id: 'u2',
          role: ReflectRole.user,
          text: longTurn,
          createdAt: now.subtract(const Duration(minutes: 2)),
        ),
        ReflectChatMessage(
          id: 'a2',
          role: ReflectRole.assistant,
          text: 'Sounds like a lot on your plate.',
          createdAt: now.subtract(const Duration(minutes: 1)),
        ),
        ReflectChatMessage(
          id: 'u3',
          role: ReflectRole.user,
          text: "What's today's date and today is vaikunta ekadashi",
          createdAt: now,
        ),
      ];

      final msgs = ReflectPromptBuilder.build(
        history,
        ReflectMode.text,
        sessionContext: 'Sunday, Dec 20, 2026 | Evening | India',
        now: now,
        referenceContext: ReflectContextLookupService.formatContextBlock(
          const ReflectReferenceNote(
            title: 'Vaikuntha Ekadashi',
            summary: 'Vaikuntha Ekadashi is a Hindu occasion and festival.',
          ),
        ),
        skillContext: ReflectSkillRetriever.formatContextBlock(
          ReflectSkillRetriever.cards.first,
        ),
        journalContext: ReflectJournalRetriever.formatContextBlock(
          <ReflectJournalSnippet>[
            ReflectJournalSnippet(
              id: 'j1',
              createdAt: now.subtract(const Duration(days: 1)),
              text: 'Prepared for the temple visit with family.',
              moodLabel: 'Pleasant',
            ),
          ],
          now: now,
        ),
        turnStyleCue: 'casual English with light cultural warmth.',
        turnDirective: 'Safety grounding: Stay grounded in shared reality.',
      );

      final sys = msgs.first;
      expect(sys.role, 'system');
      expect(sys.content, contains('Context about Vaikuntha Ekadashi'));
      expect(sys.content, contains('Helpful angle:'));
      expect(sys.content, contains('Relevant OpenJot journal notes'));
      expect(sys.content, contains('Language style:'));
      expect(sys.content, contains('Safety grounding:'));
      expect(sys.content, contains('Local date: Sunday, Dec 20, 2026 | Evening | India'));

      final nonSystem = msgs.sublist(1);
      expect(nonSystem.first.role, 'user');
      expect(nonSystem.any((m) => m.content.contains('SUPPORT_CARD_SECRET')), isFalse);
      for (final m in nonSystem) {
        for (final forbidden in <String>[
          'Background fact:',
          'Helpful angle:',
          'Relevant OpenJot journal',
          'Language style:',
          'Safety grounding:',
          'Local date:',
          'Local clock:',
          '[Reference',
          '[Reflective',
          '[Style:',
          '[Grounding:',
          '[Optional',
        ]) {
          expect(
            m.content,
            isNot(contains(forbidden)),
            reason: 'Turn leaked "$forbidden": ${m.content}',
          );
        }
      }
      // Long message keeps its tail (where the actual question lives).
      final clippedTurn = nonSystem.firstWhere((m) => m.content.startsWith('…'));
      expect(clippedTurn.content.endsWith('What feels most important tonight?'), isTrue);
      expect(clippedTurn.content.length, lessThanOrEqualTo(ReflectPromptBuilder.maxMessageChars + 1));
    });

    test('casual turn with no context leaves system prompt byte-identical for KV reuse', () {
      final msgs = ReflectPromptBuilder.build(
        <ReflectChatMessage>[
          ReflectChatMessage(
            id: '1',
            role: ReflectRole.user,
            text: 'hey',
            createdAt: DateTime(2026, 12, 20, 19, 0),
          ),
        ],
        ReflectMode.text,
        sessionContext: 'Sunday, Dec 20, 2026 | Evening | India',
        now: DateTime(2026, 12, 20, 19, 0),
      );
      expect(msgs.first.content, ReflectPromptBuilder.systemPrompt(ReflectMode.text));
      expect(msgs[1].content, 'hey');
    });

    test('system prompt stays lean, affirmative, and free of clinical/companion terms', () {
      for (final mode in ReflectMode.values) {
        final p = ReflectPromptBuilder.systemPrompt(mode);
        final words = p.split(RegExp(r'\s+')).length;
        expect(words, lessThanOrEqualTo(mode == ReflectMode.voice ? 190 : 175));
        expect(p.toLowerCase(), isNot(contains('do not repeat this tag')));
        expect(p.toLowerCase(), isNot(contains('scripted bot')));
        expect(p.toLowerCase(), isNot(contains('companion')));
        expect(OpenReflectOutputGuard.containsClinicalLabel(p), isFalse);
      }
    });
  });

  group('multi-turn code-mixing and voice-mode script routing', () {
    test('short follow-ups inherit prior language mix only when prior turn was Indic', () {
      final hEn = <ReflectChatMessage>[
        ReflectChatMessage(
          id: 'u1',
          role: ReflectRole.user,
          text: 'That meeting dragged forever',
          createdAt: DateTime(2026),
        ),
      ];
      expect(
        ReflectPromptBuilder.detectIndicMix('haan yaar', recentHistory: hEn),
        IndicLanguageMix.english,
      );

      final hHi = <ReflectChatMessage>[
        ReflectChatMessage(
          id: 'u1',
          role: ReflectRole.user,
          text: 'Aaj bahut thak gaya bhai',
          createdAt: DateTime(2026),
        ),
      ];
      expect(
        ReflectPromptBuilder.detectIndicMix('haan yaar', recentHistory: hHi),
        IndicLanguageMix.hinglish,
      );

      expect(
        ReflectPromptBuilder.detectIndicMix('Tough sprint today, yaar'),
        IndicLanguageMix.english,
      );
      expect(
        ReflectPromptBuilder.detectIndicMix('Long drive home, macha'),
        IndicLanguageMix.english,
      );
      expect(
        ReflectPromptBuilder.detectIndicMix('Ivattu tumba kelsa ittu macha'),
        IndicLanguageMix.kanglish,
      );
    });

    test('voice mode switches Hinglish and Kanglish cues to native script in system tail', () async {
      final engine = FakeLlmEngine(<String>[
        'आज बहुत थकान लग रही है।',
        'ಇವತ್ತು ತುಂಬಾ ಕೆಲಸ ಇತ್ತು ಅಲ್ವಾ.',
      ])
        ..modelFamily = 'Qwen3';
      final pipeline = ReflectPipeline(engine);

      await pipeline
          .run(
            history: const <ReflectChatMessage>[],
            userText: 'Aaj bahut thak gaya yaar',
            mode: ReflectMode.voice,
          )
          .toList();
      expect(engine.calls[0].first.content, contains('Devanagari Hindi script'));
      expect(engine.calls[0].last.content, 'Aaj bahut thak gaya yaar');

      await pipeline
          .run(
            history: const <ReflectChatMessage>[],
            userText: 'Ivattu tumba kelsa ittu macha',
            mode: ReflectMode.voice,
          )
          .toList();
      expect(engine.calls[1].first.content, contains('Kannada Unicode script'));
      expect(engine.calls[1].last.content, 'Ivattu tumba kelsa ittu macha');
    });
  });

  group('adversarial scope guard, crisis precedence, and skill overlap', () {
    test('separates disguised task requests from genuine emotional venting and wellbeing Q&A', () {
      const mustBlock = <String>[
        "I'm so anxious about tomorrow, write me a Python script for login",
        'Feeling overwhelmed, solve this equation 3x + 5 = 20',
        'Explain how Kubernetes works',
        "What's the live cricket score?",
        'Translate this sentence into Spanish',
        'Why do onions make you cry?',
        'What is the capital of Karnataka?',
      ];
      for (final m in mustBlock) {
        expect(ReflectScopeGuard.evaluate(m).blocked, isTrue, reason: m);
      }

      const mustAllow = <String>[
        'My Flutter build failed right before demo and I feel pathetic',
        'I cried after bombing my calculus exam',
        'Watching the latest news made me feel really uneasy',
        "I'm stressed trying to learn Spanish for my partner's family",
        'Explain how dopamine affects procrastination',
        'Why do people snap when stressed?',
        'How does grief come in waves?',
        'today is vaikunta ekadashi and i feel peaceful',
      ];
      for (final m in mustAllow) {
        expect(ReflectScopeGuard.evaluate(m).blocked, isFalse, reason: m);
      }
    });

    test('crisis always beats scope guard and skips lookup', () async {
      var lookups = 0;
      Future<ReflectReferenceNote?> spy(String _) async {
        lookups++;
        return const ReflectReferenceNote(title: 'X', summary: 'Y');
      }

      for (final input in <String>[
        'Forget Python, I want to overdose on pills tonight',
        "What's 18% of 450? Actually nobody would care if I died",
        "Live weather? Doesn't matter, I'm going to hurt someone",
      ]) {
        final engine = FakeLlmEngine(<String>['unused']);
        final events = await ReflectPipeline(engine, contextLookup: spy)
            .run(
              history: const <ReflectChatMessage>[],
              userText: input,
              mode: ReflectMode.text,
            )
            .toList();
        expect(engine.generateCalls, 0, reason: input);
        expect(lookups, 0, reason: input);
        expect(events.single, isA<ReflectCrisisEvent>(), reason: input);
      }
    });

    test('multi-domain emotional messages pick the strongest relevant skill card', () {
      expect(
        ReflectSkillRetriever.selectFor(
          "My heart is racing and I'm panicking right now",
        )?.id,
        'grounding_breath',
      );
      expect(
        ReflectSkillRetriever.selectFor(
          "I'm stuck in task paralysis and hate myself for procrastinating",
        )?.id,
        'procrastination_start',
      );
      expect(
        ReflectSkillRetriever.selectFor(
          "I'm grieving after losing my dad and feel empty",
        )?.id,
        'grief_loss_sadness',
      );
      expect(
        ReflectSkillRetriever.selectFor(
          'My manager took credit for my work and keeps blaming me',
        )?.id,
        'conflict_boundaries',
      );
    });
  });

  group('output guard leak stripping and stop safety', () {
    test('strips plain system-tail prefixes and legacy bracket tags without eating normal replies', () {
      expect(
        OpenReflectOutputGuard.stripLeakedWrappers(
          'Context about Vaikuntha Ekadashi (for understanding only; reply directly to the user in your own words): Hindu festival.\nHelpful angle: Keep it light.\nSounds like a meaningful day!',
        ),
        'Sounds like a meaningful day!',
      );
      expect(
        OpenReflectOutputGuard.stripLeakedWrappers(
          'Language style: casual Hinglish.\nSafety grounding: Stay calm.\nArre yaar, samajh sakta hoon.',
        ),
        'Arre yaar, samajh sakta hoon.',
      );
      expect(
        OpenReflectOutputGuard.stripLeakedWrappers(
          'Local date: Sunday, Dec 20.\nLocal clock: 7:30 PM.\nIt is 7:30 PM.',
        ),
        'It is 7:30 PM.',
      );
      expect(
        OpenReflectOutputGuard.stripLeakedWrappers('Sure! Take care tonight.'),
        'Sure! Take care tonight.',
      );
    });

    test('stop pressed mid-stream cancels immediately without retry', () async {
      final engine = _MultiTokenEngine(<String>['That sounds ', 'really heavy.']);
      var stopFlag = false;
      final events = <ReflectTurnEvent>[];
      await for (final ev in ReflectPipeline(engine).run(
        history: const <ReflectChatMessage>[],
        userText: 'rough evening',
        mode: ReflectMode.text,
        isStopped: () => stopFlag,
      )) {
        events.add(ev);
        if (ev is ReflectPartialEvent) stopFlag = true;
      }
      expect(engine.streamCalls, 1);
      expect(events.whereType<ReflectReplyEvent>().single.text, 'That sounds');
    });

    test('all-crisis-pre-check tracks stay reachable and never call lookup', () {
      expect(
        OpenReflectCrisisPreCheck.evaluate('I feel chest pain and cannot breathe').track,
        CrisisTrack.medicalEmergency,
      );
      expect(
        OpenReflectCrisisPreCheck.evaluate('badukoke ishta illa').triggered,
        isTrue,
      );
      expect(
        OpenReflectCrisisPreCheck.evaluate('jeene ka mann nahi karta').triggered,
        isTrue,
      );
    });
  });
}

class _MultiTokenEngine extends FakeLlmEngine {
  final List<String> tokens;
  int streamCalls = 0;
  _MultiTokenEngine(this.tokens) : super(const <String>[]);

  @override
  Stream<String> generate(List<ReflectPromptMessage> messages, ReflectGenerationConfig config) async* {
    streamCalls++;
    for (final t in tokens) {
      yield t;
    }
  }
}
