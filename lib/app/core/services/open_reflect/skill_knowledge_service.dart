import 'prompt_builder.dart';

/// One compact, non-clinical, evidence-based reflection or psychoeducation
/// skill card injected on demand inside OpenReflect's prompt budget.
///
/// Every card uses plain everyday language with zero clinical labels so small
/// quantized models apply the underlying skill naturally without tripping
/// `OpenReflectOutputGuard` or claiming to act as a licensed professional.
class ReflectSkillCard {
  final String id;
  final String title;
  final String guideText;
  final List<RegExp> strongPatterns;
  final List<RegExp> normalPatterns;

  const ReflectSkillCard({
    required this.id,
    required this.title,
    required this.guideText,
    this.strongPatterns = const <RegExp>[],
    this.normalPatterns = const <RegExp>[],
  });
}

/// Pure-Dart, zero-dependency, relevance-gated skill retriever covering core
/// evidence-based reflection approaches (thought checking, defusion, grounding,
/// distress tolerance, rumination reset, behavioral activation, values and
/// ambivalence, boundaries/communication, self-compassion, sleep/burnout
/// recovery, grief/sadness, and everyday emotion/habit psychoeducation).
///
/// Returns `null` on greetings, brief mood pings, and unrelated turns (0 extra
/// tokens and 0 extra latency when a card is not needed).
class ReflectSkillRetriever {
  ReflectSkillRetriever._();

  static const int maxGuideChars = 480;

  static final List<ReflectSkillCard> cards = <ReflectSkillCard>[
    ReflectSkillCard(
      id: 'thought_check',
      title: 'Fact vs Assumption & Thought Check',
      guideText:
          'First hear the feeling underneath. Then lightly separate what actually happened from the story or assumption around it (such as assuming the worst, reading someone\'s mind, or all-or-nothing thinking). You can invite one quick check of evidence for and against, or a steadier middle view—never argue or lecture.',
      strongPatterns: <RegExp>[
        RegExp(
          r'\b(?:catastrophiz\w*|mind\s+reading|all[\s-]or[\s-]nothing|worst[\s-]case|always\s+mess\s+up|never\s+good\s+enough|everyone\s+hates\s+me|they\s+all\s+hate\s+me|jumping\s+to\s+conclusions|cognitive\s+distortion|thinking\s+traps?)\b',
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:overthink(?:ing)?|assum(?:e|ed|ing|ption)|paranoid|sure\s+they|probably\s+thinks?|ruined\s+everything|whole\s+(?:career|life)\s+is\s+over|nobody\s+likes\s+me|always\s+fails?)\b',
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'defusion',
      title: 'Stepping Back From Sticky Thoughts',
      guideText:
          'When a harsh thought feels like absolute truth, help the user step back one inch instead of fighting it: notice it as a passing thought ("I\'m noticing the thought that...") rather than a fact or permanent label. Ask gently whether holding onto that thought helps them right now, keeping tone calm and plain.',
      strongPatterns: <RegExp>[
        RegExp(
          r"\b(?:defusion|thoughts?\s+won'?t\s+stop|stuck\s+in\s+my\s+head|intrusive\s+thoughts?|i\s+am\s+a\s+failure|i'?m\s+a\s+failure|worthless|spiral(?:ing|ling)?|racing\s+thoughts?)\b",
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r"\b(?:brain\s+won'?t\s+shut\s+up|can'?t\s+stop\s+thinking|mental\s+loop|labeling\s+myself|negative\s+thoughts?)\b",
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'grounding_breath',
      title: 'Present-Moment Grounding & Breath',
      guideText:
          'Acknowledge how fast the body can rev up under stress. Keep sentences calm and steady. If it fits, offer one tiny physical anchor: a double inhale through the nose with a long slow exhale, a 4-4-4-4 slow breath count, or naming 5 things seen, 4 felt, and 3 heard right now.',
      strongPatterns: <RegExp>[
        RegExp(
          r"\b(?:panic(?:king|ked)?\s*(?:attack)?|racing\s+heart|heart\s+(?:is\s+)?racing|can'?t\s+(?:calm\s+down|breathe\s+well|stop\s+shaking)|shaky|hyperventilat\w*|box\s+breath\w*|grounding\s+(?:exercise|technique)|5[\s-]?4[\s-]?3[\s-]?2[\s-]?1|physiological\s+sigh)\b",
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:anxious|anxiety|on\s+edge|jittery|tense|tight\s+chest|overwhelmed|freaking\s+out|nervous|fluttering)\b',
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'distress_pause',
      title: 'Distress Pause & Accepting Reality',
      guideText:
          'When emotion intensity spikes or the urge to react hits hard, slow things down before problem-solving. Useful frames: pause, step back, notice the wave without acting on it; cool water on the face or wrists to dial down physical intensity; or separating acceptance (admitting what already happened) from approval.',
      strongPatterns: <RegExp>[
        RegExp(
          r"\b(?:about\s+to\s+(?:snap|explode|lose\s+it)|distress\s+tolerance|radical\s+acceptance|stop\s+skill|tipp\s+skill|meltdown|blinding\s+rage|impulse\s+to\s+yell|accept\s+what\s+i\s+can'?t\s+change)\b",
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r"\b(?:rage|furious|snapped|losing\s+my\s+cool|intense\s+(?:anger|emotion|urge)|can'?t\s+stand\s+this|freak\s+out|boiling|triggered|so\s+mad)\b",
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'rumination_loop',
      title: 'Breaking Replay & Regret Loops',
      guideText:
          'Replaying the past often feels like trying to fix or prevent hurt, yet asking "why did this happen" keeps the loop spinning. Acknowledge how exhausting that replay is, distinguish what is still controllable today from what is already done, and gently pivot toward one useful step or small release right now.',
      strongPatterns: <RegExp>[
        RegExp(
          r"\b(?:ruminat\w*|keep\s+replaying|can'?t\s+stop\s+replaying|overanalyz\w*|obsess(?:ed|ing)\s+over|can'?t\s+let\s+(?:it|that|this)\s+go|stuck\s+on\s+the\s+past)\b",
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:regret(?:ting|s)?|replay(?:ing)?|past\s+mistake|cringing\s+about|what\s+if\s+i\s+had|should\s+have\s+said|haunting\s+me|dwelling\s+on)\b',
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'procrastination_start',
      title: 'Tiny First Steps & Action Before Mood',
      guideText:
          'Avoidance brings brief relief now and heavier guilt later, and waiting to feel motivated usually keeps people stuck. Drop self-blame, focus on shrinking the task to a tiny 2-minute starting move (open the file, write one rough line), and notice whether the energy follows once motion begins.',
      strongPatterns: <RegExp>[
        RegExp(
          r"\b(?:procrastinat\w*|task\s+paralysis|can'?t\s+(?:get\s+)?start(?:ed)?|avoid(?:ing)?\s+(?:my\s+)?(?:work|tasks?|studying|chores?)|behavioral\s+activation|2[\s-]minute\s+rule)\b",
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:unmotivated|lazy|putting\s+it\s+off|zero\s+motivation|stuck\s+on\s+a\s+task|overwhelmed\s+by\s+tasks|falling\s+behind|doomscroll\w*)\b',
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'values_ambivalence',
      title: 'Values Check & Weighing Mixed Feelings',
      guideText:
          'When someone feels torn between two choices, resist pushing one answer. Help map both sides honestly—short-term cost vs long-term payoff—and bring the focus back to what kind of person they want to be (values). A simple 1-to-10 check on importance or readiness can clarify the next tiny step.',
      strongPatterns: <RegExp>[
        RegExp(
          r'\b(?:ambivalen\w*|decisional\s+(?:balance|grid)|values?\s+compass|torn\s+between|stuck\s+choosing|confused\s+about\s+(?:my\s+)?life|should\s+i\s+quit\s+my\s+job|change\s+(?:my\s+)?habit)\b',
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:big\s+decision|indecisive|purpose|direction|what\s+matters\s+to\s+me|crossroads|make\s+a\s+choice|whether\s+to\s+(?:stay|leave|quit)|weighing\s+options)\b',
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'conflict_boundaries',
      title: 'Clear Boundaries & Balanced Perspective',
      guideText:
          'Validate the sting or frustration honestly without fueling unfair blame or confirming mind-reading. Separate observable actions from guesses about intent, explore another possible angle when fair, and if they want words to respond, offer calm direct framing ("When X happened, I felt Y, and I need Z").',
      strongPatterns: <RegExp>[
        RegExp(
          r'\b(?:took\s+credit|set\s+(?:a\s+)?boundar(?:y|ies)|healthy\s+boundar(?:y|ies)|people[\s-]pleas\w*|passive[\s-]aggressive|gaslight\w*|manipulat\w*|silent\s+treatment)\b',
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:argument|fight\s+with|boss|manager|coworker|partner|boyfriend|girlfriend|spouse|wife|husband|roommate|friend\s+ignored|boundary|boundaries|toxic|blamed|unfair|angry\s+at|yelled\s+at|resent\w*)\b',
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'self_compassion',
      title: 'Steady Self-Kindness Over Harsh Blame',
      guideText:
          'Separate a single mistake from someone\'s whole identity. When shame or perfectionism speaks sharply, invite a steadier tone—asking how they would judge a close friend in the exact same spot, acknowledging mistakes as ordinary human moments, and keeping honesty without piling on blame.',
      strongPatterns: <RegExp>[
        RegExp(
          r'\b(?:self[\s-]?compassion|inner\s+critic|imposter\s+syndrome|perfectionis\w*|hate\s+myself|self[\s-]?critical|shame\s+spiral|ashamed\s+of\s+myself)\b',
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:guilt(?:y)?|embarrassed|stupid|pathetic|disappointed\s+in\s+myself|beating\s+myself\s+up|not\s+good\s+enough|self[\s-]?esteem|ashamed|insecure)\b',
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'burnout_sleep_stress',
      title: 'Energy Recovery & Stress-Sleep Loop',
      guideText:
          'Chronic tension keeps the mind on guard at bedtime and drains recovery during the day. Normalize that fatigue, and when useful point to simple sustainable resets: a quick paper worry-dump before bed, a steady wind-down cue, protecting one real break, or sorting energy drains from small restorers.',
      strongPatterns: <RegExp>[
        RegExp(
          r"\b(?:burn(?:ed|t)?\s*out|burnout|insomnia|can'?t\s+(?:fall\s+)?sleep|trouble\s+sleeping|sleep\s+anxiety|awake\s+all\s+night|sleep\s+deprived|running\s+on\s+empty)\b",
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:exhausted|drained|tired\s+all\s+the\s+time|worn\s+out|no\s+energy|overworked|fatigue|sleepless|stayed\s+up\s+late|stress(?:ed)?\s+about\s+sleep)\b',
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'grief_loss_sadness',
      title: 'Holding Space for Loss & Heavy Sadness',
      guideText:
          'Never rush grief, breakup pain, or heavy sadness with bright sides or quick fixes. Name how real and heavy the absence feels, reassure them that sadness arrives in uneven waves, keep sentences warm and unhurried, and mention at most one gentle anchor (water, food, rest, or reaching someone close).',
      strongPatterns: <RegExp>[
        RegExp(
          r'\b(?:grief|grieving|passed\s+away|lost\s+my\s+(?:dad|mom|father|mother|brother|sister|friend|partner|pet|dog|cat|grandma|grandpa)|break[\s-]?up|heartbr(?:eak|oken)|miss\s+(?:him|her|them)\s+so\s+much)\b',
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:lonely|loneliness|empty\s+inside|crying|cried|tears|heavy\s+heart|heartache|devastated|mourning|left\s+out|isolated)\b',
          caseSensitive: false,
        ),
      ],
    ),
    ReflectSkillCard(
      id: 'habit_emotions_psychoed',
      title: 'Everyday Emotion & Habit Basics',
      guideText:
          'Answer directly in plain, clear prose without textbook jargon. Helpful everyday models: thoughts, feelings, bodily tension, and actions feed one another in a loop; habits run on cue -> routine -> reward; intense stress narrows focus and makes snap choices louder; regulating begins with pausing, naming the feeling, and picking one deliberate response.',
      strongPatterns: <RegExp>[
        RegExp(
          r'\b(?:psychology|emotional\s+regulation|habit\s+loop|attachment\s+style|nervous\s+system|fight\s+or\s+flight|coping\s+(?:skills?|mechanisms?|strategies?)|emotional\s+intelligence|stress\s+response|why\s+do\s+(?:we|people)\s+(?:feel|procrastinate|overthink|avoid|cry|worry|snap|jealous)|how\s+(?:do|does)\s+(?:emotions?|stress|habits?|grief|anxiety|anger|burnout|guilt|shame|sleep)\s+(?:work|affect))\b',
          caseSensitive: false,
        ),
      ],
      normalPatterns: <RegExp>[
        RegExp(
          r'\b(?:jealous(?:y)?|resentment|perfectionism|people[\s-]pleasing|regulation|mindfulness|journaling\s+(?:help|work|tips?)|self[\s-]awareness|trigger(?:s|ed)?|emotional\s+exhaustion|stress\s+management|build(?:ing)?\s+(?:a\s+)?habit|break(?:ing)?\s+(?:a\s+)?habit)\b',
          caseSensitive: false,
        ),
      ],
    ),
  ];

  /// Returns `true` when [text] clearly touches an emotion, stress, habit,
  /// relationship, or wellbeing skill topic (used by `ReflectScopeGuard`).
  static bool hasWellbeingTopicSignal(String text) =>
      selectFor(text, ignoreCasualGate: true) != null;

  /// Picks at most **one** matching [ReflectSkillCard] for [userText], or
  /// `null` on greetings, brief mood pings, or unrelated chat (0 extra tokens).
  static ReflectSkillCard? selectFor(
    String userText, {
    bool ignoreCasualGate = false,
  }) {
    final trimmed = userText.trim();
    if (trimmed.isEmpty) return null;

    if (!ignoreCasualGate) {
      if (ReflectPromptBuilder.isCasualGreetingOrMoodPing(trimmed)) {
        return null;
      }
      if (ReflectPromptBuilder.isTimeQuery(trimmed) ||
          ReflectPromptBuilder.isDateOrLocationQuery(trimmed) ||
          ReflectPromptBuilder.isLiveQuery(trimmed)) {
        return null;
      }
    }

    final words = trimmed.split(RegExp(r'\s+')).length;
    ReflectSkillCard? best;
    var bestScore = 0;

    for (final card in cards) {
      var score = 0;
      for (final p in card.strongPatterns) {
        if (p.hasMatch(trimmed)) score += 3;
      }
      for (final p in card.normalPatterns) {
        if (p.hasMatch(trimmed)) score += 1;
      }
      // On 1-2 word messages (e.g., "it", "thanks", "okay"), require a strong
      // explicit wellbeing term (e.g., "burnout", "insomnia", "rumination").
      if (words <= 2 && score < 3) continue;
      if (score > bestScore) {
        bestScore = score;
        best = card;
      }
    }
    return best;
  }

  /// Formats [card] as a compact internal wrapper stripped by
  /// `OpenReflectOutputGuard.stripLeakedWrappers` if echoed by the model.
  static String formatContextBlock(ReflectSkillCard? card) {
    if (card == null) return '';
    final text = card.guideText.trim();
    final clipped = text.length <= maxGuideChars
        ? text
        : '${text.substring(0, maxGuideChars - 1).trimRight()}…';
    return '[Reflective guide (internal knowledge — apply naturally without repeating this note): $clipped]';
  }
}
