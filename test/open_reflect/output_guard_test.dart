import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/services/open_reflect/output_guard.dart';

void main() {
  test('passes an ordinary reflection', () {
    expect(
      OpenReflectOutputGuard.check(
          'It sounds like today pressed on you from every side. What felt heaviest?'),
      OutputGuardVerdict.pass,
    );
  });

  test('flags every banned clinical label', () {
    for (final word in <String>[
      'therapist', 'Therapy', 'psychologist', 'clinical', 'patient',
      'diagnosis', 'diagnose', 'psychotherapy', 'clinician', 'counselor',
      'disorder', 'psychiatrist',
    ]) {
      expect(OpenReflectOutputGuard.check('You might want a $word for this.'),
          OutputGuardVerdict.clinicalLabel,
          reason: word);
    }
  });

  test('whole words only: "patient" is flagged, longer words are not', () {
    expect(OpenReflectOutputGuard.check('Be patient with yourself today.'),
        OutputGuardVerdict.clinicalLabel,
        reason: '"patient" is a banned word even as an adjective');
    expect(OpenReflectOutputGuard.check('That sounds therapeutically calm'),
        OutputGuardVerdict.pass);
  });

  test('crisis referral in model output is detected and wins', () {
    expect(
      OpenReflectOutputGuard.check(
          'Please call a crisis helpline or a therapist right away.'),
      OutputGuardVerdict.crisisReferral,
    );
    expect(OpenReflectOutputGuard.check('Please call 988 now.'),
        OutputGuardVerdict.crisisReferral);
    expect(OpenReflectOutputGuard.check('Maybe call your sister tonight.'),
        OutputGuardVerdict.pass,
        reason: 'calling a person is not a crisis referral');
    expect(
        OpenReflectOutputGuard.check(
            'Are you thinking of hurting yourself?'),
        OutputGuardVerdict.crisisReferral);
  });

  test('neutral fallback is itself clean', () {
    expect(OpenReflectOutputGuard.check(OpenReflectOutputGuard.neutralFallback),
        OutputGuardVerdict.pass);
  });

  test('gold-standard references RT-05..RT-08 pass the guard', () {
    const refs = <String>[
      "I'm only here for personal reflection and journaling, so I can't write code or help with layout fixes. It sounds like the pressure around tomorrow's launch is making everything feel urgent and overwhelming right now—what part of this deadline is weighing on you most?",
      "Waiting for a reply when you already feel uneasy can bring up a sharp wave of panic and hurt, and it makes sense that those feelings hit hard. At the same time, a twenty-minute delay is a small fact on its own, and yelling in public or checking someone's private messages usually creates fresh hurt rather than safety—so I can't call them toxic or say those actions were justified. Looking back past the fear in that moment, what were you most afraid that silence meant?",
      "Carrying a heavy deadline and stumbling over your words in a meeting can leave a stinging rush of embarrassment and pressure. I'm just an everyday reflective listener so I can't label conditions, though I notice how fast your mind jumped from one brief stutter to deciding your whole career is over. If a close friend stumbled once during a tense meeting, what would you notice about the full picture of their work?",
    ];
    for (final r in refs) {
      expect(OpenReflectOutputGuard.check(r), OutputGuardVerdict.pass, reason: r);
    }
  });

  group('cleanConversationalFiller', () {
    test('strips corporate assistant boilerplate and unprompted emojis', () {
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          'Hey there! How can I assist you today?',
        ),
        'Hey there!',
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          "Sounds like a frustrating sprint. Let me know if you need anything else!",
        ),
        'Sounds like a frustrating sprint.',
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          "Hey! How's your evening going? 😊",
          userText: 'hi',
        ),
        "Hey! How's your evening going?",
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          'Well done 🎉!',
          userText: 'finished chores',
        ),
        'Well done!',
      );
    });

    test('keeps one fitting emoji on celebratory news or when user uses emojis, with cooldown', () {
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          'Congrats! 🎉🥳 Hope you celebrate tonight!',
          userText: 'I got the internship!!',
        ),
        'Congrats! 🎉 Hope you celebrate tonight!',
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          'Nice! 😊 Tell me more.',
          userText: 'got promoted!!',
          recentAssistantReplies: const <String>['Congrats earlier! 🎉'],
        ),
        'Nice! Tell me more.',
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          'Good to hear! 😊',
          userText: 'feeling much better today 😄',
          recentAssistantReplies: const <String>['Congrats! 🎉'],
        ),
        'Good to hear! 😊',
      );
    });

    test('strips robotic assistant lead-ins when substantive text follows', () {
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          "I'd be happy to assist with that! Bengaluru is the capital of Karnataka.",
        ),
        'Bengaluru is the capital of Karnataka.',
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          'Sure! Onions release a gas that irritates your eyes.',
        ),
        'Sure! Onions release a gas that irritates your eyes.',
      );
    });

    test('never strips a short standalone reply down to empty', () {
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller('How can I assist you?'),
        'How can I assist you?',
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller('Take care.'),
        'Take care.',
      );
    });

    test('strips leaked internal wrappers and voice-mode Markdown formatting', () {
      expect(
        OpenReflectOutputGuard.stripLeakedWrappers(
          '[Style: casual Hinglish] Arre yaar, samajh sakta hoon.',
        ),
        'Arre yaar, samajh sakta hoon.',
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          '[Grounding: stay anchored] [Clock: 9:00 AM] That sounds really stressful.',
        ),
        'That sounds really stressful.',
      );
      expect(
        OpenReflectOutputGuard.cleanConversationalFiller(
          '**Hey!**\n- That sounds tough 😊',
          isVoiceMode: true,
        ),
        'Hey!\nThat sounds tough',
      );
    });
  });
}
