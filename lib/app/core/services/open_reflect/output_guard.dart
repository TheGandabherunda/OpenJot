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
      "That sounds like a lot to hold right now, and it makes sense that it's "
      "weighing on you. What feels most important to put into words about it?";

  static bool containsClinicalLabel(String text) =>
      _clinicalLabelRe.hasMatch(text);

  static bool containsCrisisReferral(String text) =>
      _crisisReferralRe.hasMatch(text);

  /// Crisis referral wins over a clinical label: safety first.
  static OutputGuardVerdict check(String text) {
    if (containsCrisisReferral(text)) return OutputGuardVerdict.crisisReferral;
    if (containsClinicalLabel(text)) return OutputGuardVerdict.clinicalLabel;
    return OutputGuardVerdict.pass;
  }
}
