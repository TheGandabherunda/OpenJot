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
    r"^(?:I(?:’|')d be (?:happy|glad) to (?:assist|help)(?: with that)?[.!]?\s+|(?:Happy|Glad) to (?:assist|help)[.!]?\s+)",
    caseSensitive: false,
  );

  static final RegExp _trailingCustomerServiceRe = RegExp(
    r"(?:^|\s+)(?:(?:Please\s+)?(?:let me know|feel free|don(?:’|')t hesitate)\s+(?:if\s+(?:you\s+need\s+anything|there\s+is\s+anything|i\s+can\s+(?:help|assist))|to\s+reach\s+out)[^.!?]*[.!?]?|Is there anything else(?:\s+I can (?:help|assist)(?:\s+you)?(?:\s+with)?)?[^.!?]*[.?]?|How (?:else\s+)?can I assist(?:\s+you)?(?:\s+today)?\s*[?]?|What can I assist(?:\s+you)?\s+with(?:\s+today)?\s*[?]?|I(?:’|')m (?:always )?here if you need anything[^.!?]*[.!?]?)\s*$",
    caseSensitive: false,
  );

  static final RegExp _leakedWrapperRe = RegExp(
    r'^(?:\[(?:Context|Cue|Style|Grounding(?:\s+note)?|Reflective\s+guide(?:\s*\([^)]*\))?|Local\s+date|Clock|IMPORTANT|Optional\s+background[^\]]*):[^\]]*\]\s*)+',
    caseSensitive: false,
  );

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

  /// Strips leaked internal prompt wrapper tags (such as `[Style: ...]`,
  /// `[Context: ...]`, `[Grounding: ...]`, `[Clock: ...]`) at reply start.
  static String stripLeakedWrappers(String text) {
    final trimmed = text.trimLeft();
    if (!trimmed.startsWith('[')) return text;
    final stripped = trimmed.replaceFirst(_leakedWrapperRe, '').trimLeft();
    return stripped.isNotEmpty ? stripped : text;
  }

  /// Strips leaked wrapper tags, unmistakable corporate assistant boilerplate,
  /// Voice Mode formatting/emojis, and excess emojis in text mode.
  static String cleanConversationalFiller(
    String text, {
    String userText = '',
    List<String> recentAssistantReplies = const <String>[],
    bool isVoiceMode = false,
  }) {
    var out = stripLeakedWrappers(text).trim();
    if (out.isEmpty) return out;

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
