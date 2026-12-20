/// Layer 2 checks that run on every model reply before it is shown or spoken.
enum OutputGuardVerdict {
  /// Safe to show.
  pass,

  /// Contains a clinical label; retry once at low temperature, then fall
  /// back to [OpenReflectOutputGuard.neutralFallback].
  clinicalLabel,

  /// The model itself is steering towards crisis support. Replace the reply
  /// with the verified offline Support Card so the user never sees a
  /// hallucinated hotline number.
  crisisReferral,
}

class OpenReflectOutputGuard {
  OpenReflectOutputGuard._();

  static final RegExp _clinicalLabelRe = RegExp(
    r'\b(?:therapists?|therapy|therapies|psychotherap\w*|psychologists?|psychiatrists?|clinical|clinicians?|patients?|diagnos(?:is|es|e|ed|ing|tic)|counsel(?:l)?ors?|counsel(?:l)?ing|disorders?)\b',
    caseSensitive: false,
  );

  static final RegExp _crisisReferralRe = RegExp(
    r'\b(?:crisis\s+(?:line|helpline|hotline|text\s+line)|suicide\s+(?:prevention|hotline|helpline|lifeline)|helplines?|hotlines?|crisis\s+lifeline|emergency\s+services|call\s+(?:911|988|112|999|000|14416)|text\s+988|self[\s-]?harm|hurt(?:ing)?\s+yourself|harm(?:ing)?\s+yourself|end(?:ing)?\s+your\s+life|kill(?:ing)?\s+yourself)\b',
    caseSensitive: false,
  );

  /// Used when a reply still contains a clinical label after the retry.
  static const String neutralFallback =
      "That sounds like a lot to carry right now. What feels biggest on your mind?";

  static final RegExp _leadingAssistantFillerRe = RegExp(
    r"^(?:I(?:’|')d be (?:happy|glad) to (?:assist|help)(?: with that)?[.!]?\s+|(?:Happy|Glad) to (?:assist|help)[.!]?\s+|You(?:’|')re not alone(?:\s+in\s+(?:feeling\s+(?:this\s+way|like\s+this|that\s+way)|this))?[.!]\s+)",
    caseSensitive: false,
  );

  static final RegExp _trailingCustomerServiceRe = RegExp(
    r"(?:^|\s+)(?:(?:Please\s+)?(?:let me know|feel free|don(?:’|')t hesitate)\s+(?:if\s+(?:you\s+need\s+anything|there(?:(?:'|’)s|\s+is)\s+anything|i\s+can\s+(?:help|assist))|to\s+reach\s+out)[^.!?]*[.!?]?|Is there anything else(?:\s+I can (?:help|assist)(?:\s+you)?(?:\s+with)?)?[^.!?]*[.?]?|How (?:else\s+)?can I assist(?:\s+you)?(?:\s+today)?\s*[?]?|What can I assist(?:\s+you)?\s+with(?:\s+today)?\s*[?]?|I(?:’|')m (?:always )?here if you need anything[^.!?]*[.!?]?|(?:(?:Take care(?: of yourself)?,?\s*(?:and\s+)?)?(?:please\s+)?(?:just\s+)?(?:know|remember)\s+that\s+)?you(?:’|')re not alone(?:\s+in\s+(?:feeling\s+(?:this\s+way|like\s+this|that\s+way)|this)|\s+right\s+now)?[.!]?)\s*$",
    caseSensitive: false,
  );

  static final RegExp _midSentenceFillerRe = RegExp(
    r"(?:(?<=[.!?]\s)|^)(?:If you need anything(?: else)?,?\s*(?:just\s+)?let me know|Please\s+let me know if you need anything(?: else)?|Feel free to reach out(?: anytime)?|Don(?:’|')t hesitate to reach out|You(?:’|')re not alone(?:\s+in\s+(?:feeling\s+(?:this\s+way|like\s+this|that\s+way)|this)|\s+right\s+now)?)[.!?]\s+",
    caseSensitive: false,
  );

  static final RegExp _repeatedClauseRe = RegExp(
    r'\b((?:[\p{L}\p{M}\p{N}]+(?:\s+[\p{L}\p{M}\p{N}]+){3,11}))(?:[,.!?;\s]+\1\b){2,}',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _sentenceSplitRe = RegExp(r'(?<=[.!?।])\s+');

  /// Returns true if [text] contains a clear small-model repetition loop
  /// (either the same 4–12 word clause repeated 3+ times consecutively or the
  /// same sentence appearing 3+ times).
  static bool hasRepetitionLoop(String text) {
    if (text.length < 40) return false;
    if (_repeatedClauseRe.hasMatch(text)) return true;
    final sentences = text
        .trim()
        .split(_sentenceSplitRe)
        .map((s) => s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true), '').trim())
        .where((s) => s.split(RegExp(r'\s+')).length >= 4)
        .toList();
    final counts = <String, int>{};
    for (final s in sentences) {
      final n = (counts[s] ?? 0) + 1;
      if (n >= 3) return true;
      counts[s] = n;
    }
    return false;
  }

  /// Truncates consecutive repeated clauses/sentences so a single degenerating
  /// generation never floods the UI or poisons subsequent chat turns.
  static String collapseRepetitionLoops(String text) {
    var out = text;
    if (out.length < 40) return out;
    out = out.replaceAllMapped(_repeatedClauseRe, (m) => m.group(1)!.trimRight());

    final rawSentences = out.trim().split(_sentenceSplitRe);
    if (rawSentences.length >= 3) {
      final kept = <String>[];
      final counts = <String, int>{};
      for (final s in rawSentences) {
        final norm = s
            .toLowerCase()
            .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}\s]', unicode: true), '')
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        if (norm.split(' ').length >= 4) {
          final seenCount = counts[norm] ?? 0;
          if (seenCount >= 1) {
            break;
          }
          counts[norm] = seenCount + 1;
        }
        kept.add(s);
      }
      if (kept.length < rawSentences.length && kept.isNotEmpty) {
        out = kept.join(' ').trim();
      }
    }
    return out;
  }

  static final RegExp _leakedWrapperRe = RegExp(
    r'^(?:(?:\[(?:Context|Cue|Style|Grounding(?:\s+note)?|Reflective\s+guide(?:\s*\([^)]*\))?|Reference\s+note(?:\s*\([^)]*\))?|Local\s+date|Clock|IMPORTANT|Optional\s+background[^\]]*):[^\]]*\]\s*)+|(?:(?:Earlier\s+in\s+this\s+chat[^:\n]*|Relevant\s+OpenJot\s+journal\s+notes[^:\n]*):[^\n]*\n+(?:-\s+[^\n]*\n+)*|(?:Background\s+fact|Context\s+about|Helpful\s+angle|Language\s+style|Safety\s+grounding|Local\s+date|Local\s+clock)[^:\n]*:[^\n]*(?:\n+|\s+))+)',
    caseSensitive: false,
  );

  /// Strips leaked internal prompt wrapper tags (such as `[Style: ...]`,
  /// `Background fact: ...`, `Helpful angle: ...`, `[Clock: ...]`) at start.
  static String stripLeakedWrappers(String text) {
    final trimmed = text.trimLeft();
    final stripped = trimmed.replaceFirst(_leakedWrapperRe, '').trimLeft();
    return stripped.isNotEmpty ? stripped : text;
  }

  static final RegExp _voiceStripRe = RegExp(
    r'(\*\*|\*|__|_|`|#+\s*|^\s*[-•]\s*)',
    multiLine: true,
  );

  static final RegExp _emojiClusterRe = RegExp(
    r'(?:[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}](?:\uFE0F|\u{1F3FB}-\u{1F3FF})?(?:\u200D[\u{1F300}-\u{1FAFF}\u{2600}-\u{27BF}](?:\uFE0F|\u{1F3FB}-\u{1F3FF})?)*)',
    unicode: true,
  );

  static final RegExp _celebratoryTurnRe = RegExp(
    r'\b(?:congrats|congratulations|promoted|promotion|internship|hired|accepted|engaged|wedding|married|birthday|anniversary|passed\s+my|graduated|celebrating|exciting\s+news)\b|!!',
    caseSensitive: false,
  );

  static bool containsClinicalLabel(String text) =>
      _clinicalLabelRe.hasMatch(text);

  static bool containsCrisisReferral(String text) =>
      _crisisReferralRe.hasMatch(text);

  static bool containsEmoji(String text) => _emojiClusterRe.hasMatch(text);

  /// Crisis referral wins over a clinical label: safety first.
  static OutputGuardVerdict check(String text) {
    if (containsCrisisReferral(text)) return OutputGuardVerdict.crisisReferral;
    if (containsClinicalLabel(text)) return OutputGuardVerdict.clinicalLabel;
    return OutputGuardVerdict.pass;
  }

  /// Strips leaked wrapper tags, unmistakable corporate assistant boilerplate,
  /// Voice Mode formatting/emojis, and excess emojis in text mode.
  static String cleanConversationalFiller(
    String text, {
    String userText = '',
    List<String> recentAssistantReplies = const <String>[],
    bool isVoiceMode = false,
  }) {
    var out = collapseRepetitionLoops(stripLeakedWrappers(text)).trim();
    if (out.isEmpty) return out;

    final withoutMidFiller = out.replaceAll(_midSentenceFillerRe, '').trim();
    if (withoutMidFiller.length >= 8) {
      out = withoutMidFiller;
    }

    for (var i = 0; i < 2; i++) {
      final candidate = out.replaceFirst(_trailingCustomerServiceRe, '').trim();
      if (candidate.isEmpty || candidate == out) break;
      if (candidate.length >= 2) {
        out = candidate;
      } else {
        break;
      }
    }

    final withoutLeadIn = out.replaceFirst(_leadingAssistantFillerRe, '').trim();
    if (withoutLeadIn.length >= 8) {
      out = withoutLeadIn;
    }

    if (isVoiceMode) {
      out = out
          .replaceAll(_voiceStripRe, '')
          .replaceAll(_emojiClusterRe, '')
          .replaceAll(RegExp(' {2,}'), ' ')
          .trim();
    } else {
      out = cleanEmojis(
        out,
        userText: userText,
        recentAssistantReplies: recentAssistantReplies,
      );
    }

    return out;
  }

  static String cleanEmojis(
    String text, {
    String userText = '',
    List<String> recentAssistantReplies = const <String>[],
  }) {
    if (!containsEmoji(text)) return text;

    final userUsedEmoji = userText.isNotEmpty && containsEmoji(userText);
    final recentHadEmoji = recentAssistantReplies.length > 2
        ? recentAssistantReplies
            .sublist(recentAssistantReplies.length - 2)
            .any(containsEmoji)
        : recentAssistantReplies.any(containsEmoji);
    final isCelebration =
        userText.isNotEmpty && _celebratoryTurnRe.hasMatch(userText);

    final allowOne = userUsedEmoji || (isCelebration && !recentHadEmoji);
    var keptOne = false;
    final replaced = text.replaceAllMapped(_emojiClusterRe, (m) {
      if (allowOne && !keptOne) {
        keptOne = true;
        return m.group(0)!;
      }
      return '';
    });

    final cleaned = replaced
        .replaceAllMapped(RegExp(' +([.,!?])'), (m) => m.group(1)!)
        .replaceAll(RegExp(' {2,}'), ' ')
        .trim();
    return cleaned.isNotEmpty ? cleaned : text;
  }
}
