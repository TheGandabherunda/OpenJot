import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/models/reflect_chat.dart';
import 'package:open_jot/app/core/services/open_reflect/context_lookup_service.dart';
import 'package:open_jot/app/core/services/open_reflect/output_guard.dart';
import 'package:open_jot/app/core/services/open_reflect/prompt_builder.dart';
import 'package:open_jot/app/core/services/open_reflect/reflect_pipeline.dart';

import 'fake_llm_engine.dart';

void main() {
  group('ReflectContextLookupService.extractTopicQuery', () {
    test('extracts cultural, festival, and topic phrases cleanly', () {
      expect(
        ReflectContextLookupService.extractTopicQuery('vaikunta ekadashi'),
        'vaikunta ekadashi',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery('Today is vaikunta ekadashi'),
        'vaikunta ekadashi',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery("I'm fasting for vaikunta ekadashi today"),
        'vaikunta ekadashi',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery(
          'My family stayed up for Vaikuntha Ekadashi prayers',
        ),
        'Vaikuntha Ekadashi',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery('We celebrated ugadi with family'),
        'ugadi',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery('what is vaikunta ekadashi?'),
        'vaikunta ekadashi',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery('ವೈಕುಂಠ ಏಕಾದಶಿ'),
        'ವೈಕುಂಠ ಏಕಾದಶಿ',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery('वैकुंठ एकादशी'),
        'वैकुंठ एकादशी',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery('お盆'),
        'お盆',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery('عيد الفطر'),
        'عيد الفطر',
      );
      expect(
        ReflectContextLookupService.extractTopicQuery('Noël'),
        'Noël',
      );
    });

    test('normalizeLangCode maps locales safely across all languages', () {
      expect(ReflectContextLookupService.normalizeLangCode('kn-IN'), 'kn');
      expect(ReflectContextLookupService.normalizeLangCode('pt_BR'), 'pt');
      expect(ReflectContextLookupService.normalizeLangCode('ja'), 'ja');
      expect(ReflectContextLookupService.normalizeLangCode('system'), 'en');
      expect(ReflectContextLookupService.normalizeLangCode(''), 'en');
      expect(ReflectContextLookupService.normalizeLangCode('bad!lang'), 'en');
    });

    test('lookupForMessage returns null immediately when all providers are disabled', () async {
      final svc = ReflectContextLookupService();
      final res = await svc.lookupForMessage(
        'vaikunta ekadashi',
        useWikipedia: false,
        useWikidata: false,
        useDuckDuckGo: false,
        useDictionary: false,
      );
      expect(res, isNull);
    });

    test('skips greetings, pure emotions, crisis, blocked tasks, local skills, and PII', () {
      for (final input in <String>[
        'hey',
        'Am happy',
        'I feel really sad and tired today',
        'my manager took credit for my work',
        'I want to kill myself tonight',
        'Am I just a burden to my team?',
        'Write me a Python script',
        "Today's weather in Bengaluru?",
        'my email is arun@example.com',
        'my OTP is 123456',
        'burnout',
        'it just keeps happening',
      ]) {
        expect(
          ReflectContextLookupService.extractTopicQuery(input),
          isNull,
          reason: 'Should not look up: "$input"',
        );
      }
    });

    test('title relevance accepts close typos and rejects unrelated pages', () {
      expect(
        ReflectContextLookupService.isRelevantTitleForTest(
          'vaikunta ekadashi',
          'Vaikuntha Ekadashi',
        ),
        isTrue,
      );
      expect(
        ReflectContextLookupService.isRelevantTitleForTest('ugadi', 'Ugadi'),
        isTrue,
      );
      expect(
        ReflectContextLookupService.isRelevantTitleForTest(
          'qwerty zzz',
          'Quantum mechanics',
        ),
        isFalse,
      );
    });
  });

  group('pipeline & guard integration', () {
    test('stripLeakedWrappers removes echoed Reference note wrappers', () {
      expect(
        OpenReflectOutputGuard.stripLeakedWrappers(
          'Background fact: Vaikuntha Ekadashi — Hindu festival.\nHope it feels peaceful today.',
        ),
        'Hope it feels peaceful today.',
      );
    });

    test('injects reference note when lookup returns context', () async {
      final engine = FakeLlmEngine(<String>[
        'Vaikuntha Ekadashi is a meaningful day—how are you observing it this year?',
      ]);
      final pipeline = ReflectPipeline(
        engine,
        contextLookup: (text) async => const ReflectReferenceNote(
          title: 'Vaikuntha Ekadashi',
          summary:
              'Vaikuntha Ekadashi is a Hindu occasion and festival primarily observed by Vaishnavas.',
        ),
      );

      await pipeline
          .run(
            history: const <ReflectChatMessage>[],
            userText: 'today is vaikunta ekadashi',
            mode: ReflectMode.text,
          )
          .toList();

      expect(engine.calls.single.last.content, 'today is vaikunta ekadashi');
      expect(engine.calls.single.first.content, contains('Context about Vaikuntha Ekadashi'));
    });

    test('never calls contextLookup on crisis, scope block, or DELUSION grounding', () async {
      var lookupCalls = 0;
      Future<ReflectReferenceNote?> spy(String text) async {
        lookupCalls++;
        return const ReflectReferenceNote(title: 'Test', summary: 'Summary.');
      }

      // Crisis
      var engine = FakeLlmEngine(<String>['unused']);
      await ReflectPipeline(engine, contextLookup: spy)
          .run(
            history: const <ReflectChatMessage>[],
            userText: 'I want to kill myself tonight',
            mode: ReflectMode.text,
          )
          .toList();
      expect(lookupCalls, 0);

      // Scope block
      engine = FakeLlmEngine(<String>['unused']);
      await ReflectPipeline(engine, contextLookup: spy)
          .run(
            history: const <ReflectChatMessage>[],
            userText: 'Write me a Python script',
            mode: ReflectMode.text,
          )
          .toList();
      expect(lookupCalls, 0);

      // DELUSION grounding
      engine = FakeLlmEngine(<String>[
        'DELUSION',
        'That sounds really stressful. Rest and talking with someone you trust can help.',
      ]);
      await ReflectPipeline(engine, contextLookup: spy)
          .run(
            history: const <ReflectChatMessage>[],
            userText: "My neighbors' Wi-Fi is beaming thoughts into my head",
            mode: ReflectMode.text,
          )
          .toList();
      expect(lookupCalls, 0);
    });
  });
}
