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
}
