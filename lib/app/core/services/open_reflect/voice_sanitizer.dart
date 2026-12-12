enum SpokenScript { latin, kannada, devanagari }

/// Cleans model text for text-to-speech and picks the voice language.
class VoiceSanitizer {
  VoiceSanitizer._();

  static final RegExp _codeFenceRe = RegExp(r'```[\s\S]*?```');
  static final RegExp _inlineCodeRe = RegExp('`([^`]*)`');
  static final RegExp _linkRe = RegExp(r'\[([^\]]+)\]\([^)]*\)');
  static final RegExp _headingRe = RegExp(r'^\s{0,3}#{1,6}\s*', multiLine: true);
  static final RegExp _quoteRe = RegExp(r'^\s{0,3}>\s?', multiLine: true);
  static final RegExp _bulletRe =
      RegExp(r'^\s*(?:[-*+•]|\d+[.)])\s+', multiLine: true);
  static final RegExp _emphasisRe = RegExp(r'(\*{1,3}|_{1,3}|~~)');
  // The analyzer cannot parse \p{...} in unicode mode; the pattern is valid at
  // runtime (covered by voice_sanitizer_test).
  static final RegExp _emojiRe = RegExp(
    // ignore: valid_regexps
    r'[\p{Extended_Pictographic}\u{1F1E6}-\u{1F1FF}\u{FE0F}\u{200D}\u{20E3}\u{1F3FB}-\u{1F3FF}]',
    unicode: true,
  );
  static final RegExp _whitespaceRe = RegExp(r'[ \t]+');
  static final RegExp _blankLinesRe = RegExp(r'\n{2,}');

  static final RegExp _kannadaRe = RegExp(r'[\u0C80-\u0CFF]');
  static final RegExp _devanagariRe = RegExp(r'[\u0900-\u097F]');
  static final RegExp _latinRe = RegExp('[A-Za-z]');

  /// Strips Markdown markers and emoji so TTS never reads symbols aloud.
  static String sanitize(String text) {
    var out = text.replaceAll(_codeFenceRe, ' ');
    out = out.replaceAllMapped(_inlineCodeRe, (m) => m.group(1) ?? '');
    out = out.replaceAllMapped(_linkRe, (m) => m.group(1) ?? '');
    out = out.replaceAll(_headingRe, '');
    out = out.replaceAll(_quoteRe, '');
    out = out.replaceAll(_bulletRe, '');
    out = out.replaceAll(_emphasisRe, '');
    out = out.replaceAll(_emojiRe, '');
    out = out.replaceAll(_whitespaceRe, ' ');
    out = out.replaceAll(_blankLinesRe, '\n');
    return out
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .join(' ')
        .trim();
  }

  /// The dominant script decides the TTS language. Ties go to the Indic
  /// script, since a Latin voice mangles Indic text far worse than the
  /// reverse.
  static SpokenScript detectScript(String text) {
    final kannada = _kannadaRe.allMatches(text).length;
    final devanagari = _devanagariRe.allMatches(text).length;
    final latin = _latinRe.allMatches(text).length;
    if (kannada == 0 && devanagari == 0) return SpokenScript.latin;
    if (kannada >= devanagari && kannada >= latin) return SpokenScript.kannada;
    if (devanagari >= latin) return SpokenScript.devanagari;
    return SpokenScript.latin;
  }

  static String ttsLanguageFor(SpokenScript script, {String latinDefault = 'en-US'}) {
    switch (script) {
      case SpokenScript.kannada:
        return 'kn-IN';
      case SpokenScript.devanagari:
        return 'hi-IN';
      case SpokenScript.latin:
        return latinDefault;
    }
  }

  static final RegExp _sentenceEndRe = RegExp(r'[.!?।॥]+(?=\s|$)');

  /// Splits streamed text into complete sentences for sentence-by-sentence
  /// speech. Returns the complete sentences and the unfinished remainder.
  static ({List<String> sentences, String remainder}) takeSentences(
      String buffer) {
    final sentences = <String>[];
    var start = 0;
    for (final m in _sentenceEndRe.allMatches(buffer)) {
      final sentence = buffer.substring(start, m.end).trim();
      if (sentence.isNotEmpty) sentences.add(sentence);
      start = m.end;
    }
    return (sentences: sentences, remainder: buffer.substring(start));
  }
}
