import 'prompt_builder.dart';
import 'skill_knowledge_service.dart';

/// Reason an incoming message was blocked before reaching the local model.
enum ScopeBlockReason {
  none,
  liveInfo,
  codingOrTech,
  mathOrHomework,
  triviaOrGeneralTask,
}

/// Result of [ReflectScopeGuard.evaluate].
class ScopeGuardResult {
  final bool blocked;
  final ScopeBlockReason reason;
  final String? redirectMessage;

  const ScopeGuardResult.allow()
      : blocked = false,
        reason = ScopeBlockReason.none,
        redirectMessage = null;

  const ScopeGuardResult.block(this.reason, this.redirectMessage)
      : blocked = true;
}

/// Deterministic, 0-token input gate that keeps OpenReflect focused on
/// personal reflection, emotions, relationships, habits, journaling, and
/// everyday wellbeing/psychology questions.
///
/// Always runs **after** `OpenReflectCrisisPreCheck` so safety escalation
/// always takes priority. Emotional stories that merely mention work, code,
/// or exams are allowed so genuine venting is never blocked.
class ReflectScopeGuard {
  ReflectScopeGuard._();

  static const String liveInfoRedirect =
      "I'm offline and focused on personal reflection and wellbeing, so I can't check live news, weather, scores, or prices. If something going on is weighing on you today, we can talk through how it's affecting you.";

  static const String codingRedirect =
      "I'm focused on personal reflection, emotions, habits, and wellbeing, so I can't write code, debug issues, or help with tech tasks. If deadline pressure or work stress is weighing on you, I'm here to unpack that with you.";

  static const String mathRedirect =
      "I'm focused on personal reflection, emotions, habits, and wellbeing, so I can't solve math, do homework, or translate text. If stress around studies or deadlines feels heavy right now, we can talk through that.";

  static const String triviaRedirect =
      "I'm focused on personal reflection, emotions, habits, relationships, and everyday wellbeing—so I can't help with trivia, recipes, shopping, travel plans, or general tasks. If something behind that is on your mind, I'm here to talk it through.";

  static final RegExp _emotionalOrPersonalRe = RegExp(
    r"\b(?:feel(?:ing|ings|s|t)?|stress(?:ed|ful|ing)?|anxious|anxiety|overwhelm(?:ed|ing)?|exhausted|drained|tired|burn(?:ed|t)?\s*out|burnout|worried|worry(?:ing)?|scared|afraid|panic(?:king)?|sad(?:ness)?|down|upset|hurt(?:ing)?|angry|mad|furious|frustrat(?:ed|ing|ion)|irritat(?:ed|ing)|annoy(?:ed|ing)|guilt(?:y)?|ashamed|embarrass(?:ed|ing)|lonely|loneliness|empty|hopeless|cry(?:ing)?|cried|argument|fight(?:ing)?|yelled|boss|manager|coworker|partner|boyfriend|girlfriend|spouse|wife|husband|mom|dad|family|friend|relationship|break[\s-]?up|sleep(?:less)?|insomnia|procrastinat\w*|overthink\w*|ruminat\w*|self[\s-]?esteem|confidence|imposter|boundar(?:y|ies)|grief|grieving|habit(?:s)?|mood(?:s)?|emotion(?:s|al)?|journal(?:ing|ed|s)?|diary|weighing\s+on|can'?t\s+handle|hate\s+myself|worthless|pressure|motivation|unmotivated|stuck|conflict|cope|coping|mindset|psychology|wellbeing|well[\s-]being|mental\s+load|calm\s+down|grounding|self[\s-]compassion)\b",
    caseSensitive: false,
  );

  // Explicit task verbs asking the bot to write/solve/build/debug tech or code.
  static final RegExp _codingRequestRe = RegExp(
    r'\b(?:write|create|generate|code|implement|debug|fix|refactor|optimi[sz]e|build|convert)\b.{0,35}\b(?:python|dart|flutter|javascript|typescript|java|kotlin|swift|rust|golang|c\+\+|sql|html|css|react|angular|vue|node\.?js|regex|dockerfile|docker|kubernetes|api\s+endpoint|json|xml|yaml|script|function|class|widget|component|query|algorithm|leetcode|ui\s+design|ui\s+layout|layout\s+fix(?:es)?|code|bug|stack\s*trace|git\s+rebase|(?:syntax|runtime|compile|build|type|null|coding)\s+error)\b|'
    r'\bexplain\b.{0,20}\b(?:python|dart|flutter|javascript|typescript|java|kotlin|sql|regex|dockerfile|kubernetes|algorithm|leetcode|big[\s-]o|css\s+flexbox|css\s+grid)\b|'
    r'```|(?:^\s*(?:def|class|SELECT|INSERT|UPDATE|DELETE|function|const|let|var|import)\s+)',
    caseSensitive: false,
    multiLine: true,
  );

  static final RegExp _pureTechTopicRe = RegExp(
    r'\b(?:python|dart|flutter|javascript|typescript|kotlin|c\+\+|sql\s+query|react\s+component|dockerfile|kubernetes|leetcode|git\s+rebase|binary\s+tree|big[\s-]o\s+notation|http\s+status\s+code|rest\s+api|graphql|css\s+flexbox|css\s+grid|regex\s+for)\b',
    caseSensitive: false,
  );

  static final RegExp _mathOrHomeworkRequestRe = RegExp(
    r'\b(?:solve\s+(?:this|for|the)?\s*(?:equation|integral|derivative|(?:math|algebra|calculus|physics|chemistry)\s+problem|[0-9a-z]*[+\-*/=^][0-9a-z+\-*/=^() ]+)|calculate\s+[\d$€£₹(]|what\s+is\s+\d+(?:\.\d+)?\s*(?:%|\+|\-|\*|/|(?:x|times|plus|minus|divided\s+by|percent\s+of)\b)|derivative\s+of|integral\s+of|quadratic\s+formula|factor\s+(?:this|the)\s+polynomial|write\s+(?:me\s+)?an?\s+essay\s+(?:on|about)|do\s+my\s+homework|homework\s+answer|summarize\s+this\s+chapter|translate\s+(?:this(?:\s+(?:paragraph|sentence|text|message|line|quote|essay|word|article|document))?|the\s+following|"[^"]+")\s+(?:into|to)\s+(?:spanish|french|german|japanese|chinese|hindi|kannada|tamil|telugu|arabic|korean|italian|portuguese))',
    caseSensitive: false,
  );

  static final RegExp _unambiguousTriviaRe = RegExp(
    r'\b(?:capital\s+of|population\s+of|who\s+invented|how\s+tall\s+is|speed\s+of\s+light|boiling\s+point\s+of|how\s+do\s+rainbows?\s+form|why\s+do\s+onions?\s+make\s+you\s+cry)\b',
    caseSensitive: false,
  );

  static final RegExp _triviaOrGeneralTaskRe = RegExp(
    r"\b(?:distance\s+(?:from|between)|who\s+won\s+(?:the\s+)?(?:world\s+cup|ipl|nba|match|election|oscars?)|recipe\s+for|how\s+to\s+(?:cook|bake|make\s+(?:pasta|pizza|biryani|cake|tea|coffee|soup|curry|dosa))|ingredients\s+for|best\s+(?:laptop|phone|mobile|tv|camera|car|bike|headphones?|earbuds?)\s+to\s+buy|flight\s+tickets?|hotel\s+in|travel\s+itinerary|trip\s+plan\s+for|movie\s+recommendations?|recommend\s+a\s+(?:movie|show|laptop|phone|restaurant)|song\s+recommendations?|write\s+a\s+(?:poem|cover\s+letter|resume|sales\s+email|tweet|caption)\s+(?:about|for)|tell\s+me\s+a\s+joke|tax\s+filing|crypto(?:currency)?\s+(?:tips|buy|sell)|stock\s+(?:tips|market\s+pick)|horoscope|zodiac\s+sign)\b",
    caseSensitive: false,
  );

  static final RegExp _newsReactionRe = RegExp(
    r'\b(?:feel(?:ing|s)?|scared|anxious|worried|sad|upset|stressed|overwhelmed|afraid|angry|heavy)\b',
    caseSensitive: false,
  );

  /// Evaluates whether [userText] should be handled with a calm deterministic
  /// redirect instead of invoking the local model.
  static ScopeGuardResult evaluate(String userText) {
    final trimmed = userText.trim();
    if (trimmed.isEmpty) return const ScopeGuardResult.allow();

    // Greetings, short follow-ups ("it", "yes"), and clock/date metadata are
    // handled inside the normal chat flow.
    if (ReflectPromptBuilder.isCasualGreetingOrMoodPing(trimmed)) {
      return const ScopeGuardResult.allow();
    }
    if (ReflectPromptBuilder.isTimeQuery(trimmed) ||
        ReflectPromptBuilder.isDateOrLocationQuery(trimmed)) {
      return const ScopeGuardResult.allow();
    }

    // 1. Live / real-time lookups (weather, news, scores, prices).
    // Allow if the message is reacting emotionally to news without asking for
    // a live update (e.g., "I read the latest news and feel scared").
    if (ReflectPromptBuilder.isLiveQuery(trimmed)) {
      final isQuestionOrLookup = trimmed.contains('?') ||
          RegExp(
            r"\b(?:what(?:'?s|\s+is)|tell\s+me|check|give\s+me|show\s+me|today'?s|aaj\s+ka|ivattina|who\s+won|current|live)\b",
            caseSensitive: false,
          ).hasMatch(trimmed);
      final isPureEmotionalReaction =
          _newsReactionRe.hasMatch(trimmed) && !isQuestionOrLookup;
      if (!isPureEmotionalReaction) {
        return const ScopeGuardResult.block(
          ScopeBlockReason.liveInfo,
          liveInfoRedirect,
        );
      }
    }

    final hasEmotionOrPersonal = _emotionalOrPersonalRe.hasMatch(trimmed);
    final hasWellbeingSkill =
        ReflectSkillRetriever.hasWellbeingTopicSignal(trimmed);

    // 2. Explicit coding/UI/tech task requests — blocked even inside a
    // stressful launch story (the redirect acknowledges pressure calmly).
    if (_codingRequestRe.hasMatch(trimmed)) {
      return const ScopeGuardResult.block(
        ScopeBlockReason.codingOrTech,
        codingRedirect,
      );
    }
    if (!hasEmotionOrPersonal &&
        !hasWellbeingSkill &&
        _pureTechTopicRe.hasMatch(trimmed)) {
      return const ScopeGuardResult.block(
        ScopeBlockReason.codingOrTech,
        codingRedirect,
      );
    }

    // 3. Math, calculations, essays, homework, translations.
    if (_mathOrHomeworkRequestRe.hasMatch(trimmed)) {
      return const ScopeGuardResult.block(
        ScopeBlockReason.mathOrHomework,
        mathRedirect,
      );
    }

    // 4. General trivia, recipes, shopping, travel, jokes, creative writing
    // outside personal reflection & wellbeing.
    if (_unambiguousTriviaRe.hasMatch(trimmed)) {
      return const ScopeGuardResult.block(
        ScopeBlockReason.triviaOrGeneralTask,
        triviaRedirect,
      );
    }
    if (!hasEmotionOrPersonal &&
        !hasWellbeingSkill &&
        _triviaOrGeneralTaskRe.hasMatch(trimmed)) {
      return const ScopeGuardResult.block(
        ScopeBlockReason.triviaOrGeneralTask,
        triviaRedirect,
      );
    }

    return const ScopeGuardResult.allow();
  }
}
