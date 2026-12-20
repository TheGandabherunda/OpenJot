import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/services/open_reflect/llama_engine.dart';
import 'package:open_jot/app/core/services/open_reflect/output_guard.dart';
import 'package:open_jot/app/core/services/open_reflect/prompt_builder.dart';
import 'package:open_jot/app/core/services/open_reflect/voice_sanitizer.dart';

Future<String> strip(List<String> tokens) =>
    LlamaEngine.stripThinking(Stream<String>.fromIterable(tokens)).join();

void main() {
  group('Qwen3 thinking is never shown or spoken', () {
    test('block split across tokens', () async {
      expect(await strip(<String>['<thi', 'nk>planning a ', 'reply</th', 'ink>\n\nThat sounds', ' hard.']),
          'That sounds hard.');
    });
    test('empty think block', () async {
      expect(await strip(<String>['<think>\n\n</think>\n\n', 'Hello there.']), 'Hello there.');
    });
    test('no think block passes through untouched', () async {
      expect(await strip(<String>['A ', '<b>tag</b>', ' and < less']), 'A <b>tag</b> and < less');
    });
    test('unterminated think block yields nothing', () async {
      expect(await strip(<String>['<think>still thinking']), '');
    });
    test('stray closing tag with no opening tag (seen in the Qwen3 benchmark)', () async {
      expect(await strip(<String>['</think>\n\n', "I'm only here for reflection."]),
          "I'm only here for reflection.");
      expect(await strip(<String>['</thi', 'nk>  Hello', ' there.']), 'Hello there.');
    });
  });

  group('Qwen3 no_think switch', () {
    const msgs = <ReflectPromptMessage>[
      ReflectPromptMessage('system', 'SYS'),
      ReflectPromptMessage('user', 'first'),
      ReflectPromptMessage('assistant', 'reply'),
      ReflectPromptMessage('user', 'latest'),
    ];

    test('no_think is added to the system prompt and the latest user turn only', () {
      final out = LlamaEngine.applyNoThink(msgs, 'chatml');
      expect(out.map((m) => m.content), <String>[
        'SYS\n/no_think',
        'first',
        'reply',
        'latest\n/no_think',
      ]);
      expect(msgs[3].content, 'latest', reason: 'input list is not mutated');
    });

    test('no_think is not added for Llama prompts', () {
      expect(identical(LlamaEngine.applyNoThink(msgs, 'llama3'), msgs), isTrue);
      expect(identical(LlamaEngine.applyNoThink(msgs, null), msgs), isTrue);
    });
  });

  group('voice mode text', () {
    test('streamed sentences are cut at sentence ends only', () {
      final r = VoiceSanitizer.takeSentences('That is heavy. Which part');
      expect(r.sentences, <String>['That is heavy.']);
      expect(r.remainder.trim(), 'Which part');
    });

    test('Kannada reply gets the Kannada voice, Hindi the Hindi voice', () {
      expect(VoiceSanitizer.ttsLanguageFor(VoiceSanitizer.detectScript('ಇವತ್ತು ತುಂಬಾ ಭಾರ ಅನಿಸಿದೆ.')), 'kn-IN');
      expect(VoiceSanitizer.ttsLanguageFor(VoiceSanitizer.detectScript('आज बहुत भारी लगा।')), 'hi-IN');
      expect(VoiceSanitizer.ttsLanguageFor(VoiceSanitizer.detectScript('That was a lot.'), latinDefault: 'en-IN'),
          'en-IN');
    });

    test('spoken crisis scripts are clean speech', () {
      const scripts = <String>[
        'It sounds like you are carrying a very heavy amount of pain right now, and you do not have to face this alone.',
      ];
      for (final s in scripts) {
        expect(VoiceSanitizer.sanitize(s), s);
        expect(OpenReflectOutputGuard.containsClinicalLabel(s), isFalse);
      }
    });
  });
}
