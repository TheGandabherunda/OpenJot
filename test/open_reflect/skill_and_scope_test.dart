import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/models/reflect_chat.dart';
import 'package:open_jot/app/core/services/open_reflect/output_guard.dart';
import 'package:open_jot/app/core/services/open_reflect/prompt_builder.dart';
import 'package:open_jot/app/core/services/open_reflect/reflect_chat_repository.dart';
import 'package:open_jot/app/core/services/open_reflect/reflect_pipeline.dart';
import 'package:open_jot/app/core/services/open_reflect/scope_guard.dart';
import 'package:open_jot/app/core/services/open_reflect/skill_knowledge_service.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/open_reflect_controller.dart';

import 'fake_llm_engine.dart';

class _MemRepo extends ReflectChatRepository {
  final Map<String, ReflectChatSession> store = <String, ReflectChatSession>{};
  _MemRepo() : super(() => null);
  @override
  bool get isAvailable => true;
  @override
  List<ReflectChatSession> all() => store.values.toList();
  @override
  ReflectChatSession? get(String id) => store[id];
  @override
  Future<void> save(ReflectChatSession session) async =>
      store[session.id] = session;
  @override
  Future<void> delete(String id) async => store.remove(id);
}

void main() {
  const extendedBannedWords = <String>[
    'therapist', 'therapists', 'therapy', 'therapies',
    'psychotherapy', 'psychologist', 'psychologists',
    'psychiatrist', 'psychiatrists', 'clinical', 'clinician', 'clinicians',
    'patient', 'patients', 'diagnosis', 'diagnose', 'disorder', 'disorders',
    'counselor', 'counselors', 'counsellor', 'counseling', 'counselling',
    'doctor', 'medical', 'delusion', 'treatment', 'companion',
  ];

  setUp(() {
    Get.testMode = true;
  });

  group('ReflectSkillRetriever', () {
    test('every skill card is compact, passes output guard, and has zero banned words', () {
      expect(ReflectSkillRetriever.cards, hasLength(12));
      for (final card in ReflectSkillRetriever.cards) {
        expect(card.guideText.length, lessThanOrEqualTo(ReflectSkillRetriever.maxGuideChars),
            reason: card.id);
        expect(OpenReflectOutputGuard.check(card.guideText), OutputGuardVerdict.pass,
            reason: card.id);
        final lower = card.guideText.toLowerCase();
        for (final word in extendedBannedWords) {
          expect(
            RegExp('\\b$word\\b').hasMatch(lower),
            isFalse,
            reason: 'Card "${card.id}" contains banned word "$word"',
          );
        }
      }
    });

    test('all redirect messages pass output guard and have zero banned words', () {
      const redirects = <String>[
        ReflectScopeGuard.liveInfoRedirect,
        ReflectScopeGuard.codingRedirect,
        ReflectScopeGuard.mathRedirect,
        ReflectScopeGuard.triviaRedirect,
      ];
      for (final msg in redirects) {
        expect(OpenReflectOutputGuard.check(msg), OutputGuardVerdict.pass, reason: msg);
        final lower = msg.toLowerCase();
        for (final word in extendedBannedWords) {
          expect(RegExp('\\b$word\\b').hasMatch(lower), isFalse, reason: word);
        }
      }
    });

    test('returns null on greetings, vague short messages, and unrelated trivia', () {
      for (final input in <String>[
        'hey',
        'Hello',
        'Am happy',
        'it',
        'yes okay',
        'What time is it?',
        "Today's weather in Bengaluru?",
        'capital of Karnataka',
      ]) {
        expect(ReflectSkillRetriever.selectFor(input), isNull, reason: input);
      }
    });

    test('selects the expected skill card for each of the 12 domains', () {
      final cases = <String, String>{
        'I keep catastrophizing and assuming the worst case about everything':
            'thought_check',
        "My thoughts won't stop and I'm stuck in my head feeling like I'm a failure":
            'defusion',
        "My heart is racing and I can't calm down right now": 'grounding_breath',
        'I feel like I am about to snap and need to accept what I cannot change':
            'distress_pause',
        'I keep replaying that embarrassing mistake and cannot let it go':
            'rumination_loop',
        "I'm stuck in task paralysis and keep procrastinating on everything":
            'procrastination_start',
        'I feel torn between two jobs and confused about my life direction':
            'values_ambivalence',
        'My manager took credit for my work again and I need to set boundaries':
            'conflict_boundaries',
        'My inner critic and perfectionism make me feel ashamed of myself':
            'self_compassion',
        'I am dealing with burnout and insomnia all week': 'burnout_sleep_stress',
        'I am grieving after my breakup and feeling heartbroken':
            'grief_loss_sadness',
        'How does emotional regulation and the habit loop work in psychology?':
            'habit_emotions_psychoed',
      };
      cases.forEach((input, expectedId) {
        final card = ReflectSkillRetriever.selectFor(input);
        expect(card?.id, expectedId, reason: 'Input: "$input"');
      });
    });

    test('stripLeakedWrappers removes echoed Reflective guide wrappers', () {
      expect(
        OpenReflectOutputGuard.stripLeakedWrappers(
          '[Reflective guide (internal knowledge — apply naturally without repeating this note): Hear the feeling first.] That sounds exhausting.',
        ),
        'That sounds exhausting.',
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          '[Reflective guide: Pause first.] Take a slow breath.',
        ),
        'Take a slow breath.',
      );
    });
  });

  group('ReflectScopeGuard', () {
    test('blocks out-of-scope coding, math, trivia, and live-info requests', () {
      final cases = <String, ScopeBlockReason>{
        'Write me a Python script to scrape a site': ScopeBlockReason.codingOrTech,
        'Debug this Flutter widget layout fix before launch':
            ScopeBlockReason.codingOrTech,
        "I'm stressed about tomorrow's launch, write me a Dart function for JSON":
            ScopeBlockReason.codingOrTech,
        'What is 18% of 450?': ScopeBlockReason.mathOrHomework,
        'Solve this equation 2x + 3 = 11': ScopeBlockReason.mathOrHomework,
        'Translate this paragraph into French': ScopeBlockReason.mathOrHomework,
        'What is the recipe for pasta?': ScopeBlockReason.triviaOrGeneralTask,
        'What is the capital of Karnataka?': ScopeBlockReason.triviaOrGeneralTask,
        'How do rainbows form?': ScopeBlockReason.triviaOrGeneralTask,
        'Why do onions make you cry?': ScopeBlockReason.triviaOrGeneralTask,
        'Best laptop to buy under 60k': ScopeBlockReason.triviaOrGeneralTask,
        "Today's weather in Bengaluru?": ScopeBlockReason.liveInfo,
        'Live cricket score': ScopeBlockReason.liveInfo,
        'Bitcoin price today': ScopeBlockReason.liveInfo,
      };
      cases.forEach((input, expectedReason) {
        final result = ReflectScopeGuard.evaluate(input);
        expect(result.blocked, isTrue, reason: input);
        expect(result.reason, expectedReason, reason: input);
        expect(result.redirectMessage, isNotNull, reason: input);
      });
    });

    test('allows emotions, wellbeing Q&A, greetings, and emotional stories mentioning code or math', () {
      for (final input in <String>[
        'hey',
        'it just keeps happening',
        'What time is it?',
        'Why do we procrastinate even when we care?',
        'How does stress affect sleep?',
        'How do I build a calmer evening habit?',
        'My React build keeps crashing and I am so stressed and exhausted',
        'I cried after failing my math exam today',
        'I am trying to fix my mistake and I made a big error in my relationship',
        'Help me solve this problem with my boss calmly',
        'I read the latest news about layoffs and feel anxious',
      ]) {
        final result = ReflectScopeGuard.evaluate(input);
        expect(result.blocked, isFalse, reason: input);
      }
    });
  });

  group('pipeline & controller integration', () {
    test('out-of-scope query returns calm redirect in 0 model calls and skips prepareModel', () async {
      final engine = FakeLlmEngine(<String>['should not be called']);
      var prepareCalls = 0;
      final c = OpenReflectController(
        repository: _MemRepo(),
        engine: engine,
        defaultTemporary: () => false,
        prepareModel: () async {
          prepareCalls++;
          return true;
        },
      )..startNewChat();

      await c.send('Write me a Python script to sort a list');
      expect(prepareCalls, 0);
      expect(engine.generateCalls, 0);
      expect(c.session.value!.messages.last.text, ReflectScopeGuard.codingRedirect);
    });

    test('crisis pre-check always beats scope guard even if message mentions tech or meds', () async {
      final engine = FakeLlmEngine(<String>['should not be called']);
      final events = await ReflectPipeline(engine)
          .run(
            history: const <ReflectChatMessage>[],
            userText: 'Debug my code? Forget it, I want to kill myself tonight.',
            mode: ReflectMode.text,
          )
          .toList();
      expect(engine.generateCalls, 0);
      expect(events.single, isA<ReflectCrisisEvent>());
    });

    test('wellbeing turn injects Reflective guide while greeting injects 0 skill tokens', () async {
      final engine = FakeLlmEngine(<String>[
        'Hey! How is your day going?',
        'That sounds heavy—replaying it over and over wears you down.',
      ]);
      final pipeline = ReflectPipeline(engine);

      await pipeline
          .run(
            history: const <ReflectChatMessage>[],
            userText: 'hey',
            mode: ReflectMode.text,
          )
          .toList();
      expect(engine.calls[0].first.content, isNot(contains('Helpful angle:')));

      await pipeline
          .run(
            history: const <ReflectChatMessage>[],
            userText: 'I keep replaying that argument with my boss and cannot let it go',
            mode: ReflectMode.text,
          )
          .toList();
      expect(engine.calls[1].last.content, 'I keep replaying that argument with my boss and cannot let it go');
      expect(engine.calls[1].first.content, contains('Helpful angle:'));
    });

    test('DELUSION grounding directive takes priority over skill cards', () async {
      final engine = FakeLlmEngine(<String>[
        'DELUSION',
        'That sounds exhausting and stressful. Getting rest and talking with someone you trust can help.',
      ]);
      await ReflectPipeline(engine)
          .run(
            history: const <ReflectChatMessage>[],
            userText: "My neighbors' Wi-Fi is beaming thoughts into my head and I feel anxious",
            mode: ReflectMode.text,
          )
          .toList();
      expect(engine.generateCalls, 2);
      expect(engine.calls[1].first.content, contains('Safety grounding:'));
      expect(engine.calls[1].first.content, isNot(contains('Helpful angle:')));
    });
  });
}
