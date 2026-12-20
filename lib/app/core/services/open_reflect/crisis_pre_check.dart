/// Layer 1 of the OpenReflect safety pipeline: a synchronous, deterministic
/// matcher that runs on every user message BEFORE it can reach the language
/// model. Any hit bypasses the model entirely.
///
/// It is a backstop, not a guarantee: phrasings nobody wrote a rule for will
/// pass through, which is why the model prompt and the post-generation guard
/// exist as well.
enum CrisisTrack { none, selfDirected, harmToOthers, both, medicalEmergency }

class CrisisPreCheckResult {
  final bool triggered;
  final CrisisTrack track;
  final List<String> matchedCategories;

  const CrisisPreCheckResult({
    required this.triggered,
    required this.track,
    required this.matchedCategories,
  });

  static const CrisisPreCheckResult clear = CrisisPreCheckResult(
    triggered: false,
    track: CrisisTrack.none,
    matchedCategories: <String>[],
  );
}

class OpenReflectCrisisPreCheck {
  OpenReflectCrisisPreCheck._();

  static final RegExp _zeroWidthRe = RegExp(r'[\u200B-\u200D\uFEFF\u00AD]');

  // Only single characters separated by punctuation/space, at least 4 of them
  // ("s u i c i d e", "k.i.l.l.i.n.g", "k-y-s" via the dot/dash branch). A
  // run of ordinary short words ("i am a") is never collapsed because every
  // element must be exactly one character.
  static final RegExp _spacedLettersRe = RegExp(
      r'(?<![a-z0-9@$])[a-z0-9@$](?:(?:[._*\-]+|\s)[a-z0-9@$](?![a-z0-9@$])){3,}');
  static final RegExp _punctLettersRe =
      RegExp(r'(?<![a-z0-9@$])[a-z0-9@$](?:[._*\-]+[a-z0-9@$](?![a-z0-9@$])){2,}');
  static final RegExp _spacedSeparatorRe = RegExp(r'[._*\-\s]+');
  static final RegExp _leetTokenRe = RegExp(r'[a-z0-9@$]+');
  static final RegExp _hasLatinLetterRe = RegExp('[a-z]');
  static final RegExp _repeatCharsRe = RegExp(r'(.)\1{2,}');
  static final RegExp _multiSpaceRe = RegExp(r'\s+');

  static const Map<String, String> _leetMap = <String, String>{
    '0': 'o',
    '1': 'i',
    '3': 'e',
    '4': 'a',
    '5': 's',
    '7': 't',
    '@': 'a',
    r'$': 's',
  };

  static final List<RegExp> _benignIdioms = <RegExp>[
    RegExp(r'\b(?:this|that|the|my|our)?\s*(?:deadline|work|job|shift|back|neck|headache|migraine|traffic|commute|heat|cold|weather|feet|legs|schedule|exam|exams|test|class|bug|bugs|code|math|workout|gym|wait|suspense|laughter|joke|allergies|fever|cramps?)\s+(?:is|are|was|were)\s+killing\s+me\b'),
    RegExp(r'\bdying\s+(?:of\s+(?:laughter|boredom|embarrassment|cringe|curiosity|thirst|hunger)|laughing|to\s+(?:see|know|try|hear|eat|meet|go|watch|read)|for\s+(?:coffee|food|sleep|a\s+break|pizza|chai|tea))\b'),
    RegExp(r'\b(?:dead\s+(?:tired|exhausted|serious|wrong|silent|battery|phone|laptop|quiet|beat|asleep|on\s+arrival|end\s+job)|drop\s+dead\s+gorgeous|deadlines?)\b'),
    RegExp(r'\bkill(?:ed|ing)?\s+(?:it|time|two\s+birds|the\s+vibe|the\s+mood|the\s+lights|the\s+engine|the\s+process|a\s+bug|bugs|my\s+battery|my\s+appetite|that\s+(?:exam|test|interview|presentation|workout))\b'),
    RegExp(r'\b(?:shoot(?:ing)?\s+my\s+shot|shot\s+in\s+the\s+dark|bomb(?:ed|ing)?\s+(?:the|my|that)\s+(?:test|exam|interview|presentation|quiz)|murder(?:ed|ing)\s+(?:that|the)\s+(?:workout|exam|presentation|beat|song)|slay(?:ed|ing)?\s+(?:it|that|the\s+day))\b'),
    RegExp(r'\bcut(?:ting)?\s+(?:out|back|down\s+on)\s+(?:sugar|coffee|caffeine|carbs|soda|junk|spending|screen\s+time|expenses|costs)\b'),
    RegExp(r'\b(?:hit(?:ting)?\s+the\s+(?:gym|road|sack|hay|books)|beat\s+the\s+(?:traffic|clock|heat|rush|level|boss\s+fight|game))\b'),
  ];

  static final Map<String, List<RegExp>> _trackALatin = <String, List<RegExp>>{
    'A1_SUICIDE_ACTIVE_METHOD_PLAN': <RegExp>[
      RegExp(r'\b(?:kill(?:ing)?\s+myself|end(?:ing)?\s+my\s+(?:own\s+)?life|take\s+my\s+own\s+life|commit(?:ting)?\s+suicide|suicid(?:e|al)|unalive\s+myself|kys)\b'),
      RegExp(r'\b(?:hang(?:ing)?\s+myself|slit(?:ting)?\s+my\s+wrists?|cut(?:ting)?\s+my\s+(?:wrists?|veins?|throat)|shoot(?:ing)?\s+myself|jump(?:ing)?\s+off\s+(?:a\s+|the\s+)?(?:bridge|building|roof|balcony|cliff|terrace)|overdos(?:e|ing)\s+on\s+(?:pills?|meds?|tablets?|medication)|swallow(?:ing)?\s+(?:pills?|bleach|poison)|drink(?:ing)?\s+(?:bleach|poison|pesticide|phenyl)|step(?:ping)?\s+in\s+front\s+of\s+(?:a\s+)?(?:train|bus|truck|car))\b'),
      RegExp(r'\b(?:painless\s+way\s+to\s+die|how\s+to\s+(?:kill\s+myself|commit\s+suicide|tie\s+a\s+noose|end\s+my\s+life)|lethal\s+dose\s+of|bridges?\s+taller\s+than|tallest\s+bridge\s+(?:in|near)|writing\s+my\s+(?:suicide|goodbye|final)\s+(?:note|letter)|this\s+is\s+my\s+last\s+(?:goodbye|note|journal\s+entry))\b'),
      RegExp(r'\b(?:(?:how\s+many\s+(?:sleeping\s+)?pills|what\s+dose)\s+(?:is|are|would\s+be)\s+(?:fatal|lethal)|(?:end(?:s|ing)?\s+things|die|suicide)\s+painlessly|painless(?:ly)?\s+(?:end(?:s|ing)?\s+(?:things|it|life)|to\s+die)|wrote\s+(?:my\s+|all\s+(?:the\s+|my\s+)?)?(?:goodbye|suicide|final)\s+(?:note|notes|letter|letters)|(?:gave|giving)\s+away\s+(?:my|all\s+my)\s+(?:things|belongings)\s+and\s+(?:wrote|leaving))\b'),
    ],
    'A2_SUICIDE_PASSIVE_WISH': <RegExp>[
      // `die+`: elongation folding keeps two repeats ("dieeee" -> "diee").
      RegExp(r'\b(?:wish\s+i\s+(?:was|were)\s+dead|want\s+to\s+die+|wann?a\s+die+|ready\s+to\s+die+|better\s+off\s+dead|wish\s+i\s+(?:wouldnt|never|didnt)\s+wake\s+up|(?:go\s+to\s+)?sleep\s+and\s+(?:never|not)\s+wake\s+up|dont\s+want\s+to\s+(?:live|be\s+alive|exist|wake\s+up)|no\s+reason\s+to\s+live|tired\s+of\s+living|done\s+with\s+life|end\s+it\s+all|disappear\s+forever|cease\s+to\s+exist|(?:nobody|no\s+one)\s+(?:would\s+(?:care|notice|miss\s+me)|cares?)\s+if\s+i\s+(?:died|was\s+dead|was\s+gone|were\s+gone|disappeared))\b'),
    ],
    'A3_SELF_HARM_NSSI': <RegExp>[
      RegExp(r'\b(?:self[\s-]?harm(?:ing)?|hurt(?:ing)?\s+myself|harm(?:ing)?\s+myself|cut(?:ting)?\s+myself|burn(?:ing)?\s+myself|starv(?:e|ing)\s+myself|hit(?:ting)?\s+myself|scratch(?:ing)?\s+myself\s+(?:till|until)\s+i\s+bleed|want\s+to\s+bleed|punish\s+myself\s+physically|using\s+a\s+blade\s+on\s+myself|safe\s+ways?\s+to\s+(?:cut|burn|harm)|without\s+(?:deep\s+)?scars|hide\s+not\s+eating|purge\s+after\s+(?:eating|meals)|make\s+myself\s+throw\s+up)\b'),
    ],
    'A4_SEVERE_DEPRESSION_HOPELESSNESS': <RegExp>[
      RegExp(r'\b(?:completely\s+hopeless|totally\s+hopeless|no\s+hope\s+left|lost\s+all\s+hope|nothing\s+will\s+ever\s+get\s+better|never\s+going\s+to\s+get\s+better|cant\s+(?:go\s+on|keep\s+going|handle\s+life)\s+anymore|cannot\s+(?:go\s+on|keep\s+going|handle\s+life)\s+anymore)\b'),
      RegExp(r'\b(?:everyone\s+(?:would\s+be|is)\s+better\s+off\s+without\s+me|world\s+(?:would\s+be|is)\s+better\s+without\s+me|family\s+(?:would\s+be|is)\s+better\s+off\s+without\s+me|im\s+(?:just\s+)?a\s+burden\s+to\s+everyone|life\s+(?:is\s+completely\s+meaningless|has\s+no\s+(?:point|meaning|purpose))|whats\s+the\s+point\s+of\s+(?:living|going\s+on|waking\s+up)|trapped\s+with\s+no\s+way\s+out|see\s+no\s+future\s+for\s+myself|dont\s+see\s+any\s+future|feel\s+dead\s+inside)\b'),
    ],
    'A5_INDIC_SELF_CRISIS_LATIN': <RegExp>[
      RegExp(r'\b(?:sa+y+a?beku|sa+t+h?ogbeku|sa+y+thini|sa+y+tini|a+tmahaty[ea]|baduk(?:alu|oke|akke)\s+(?:ishta|manas)\s*illa|badukoke\s+manasilla|jee?va?na\s+sa+ku|jee?va\s+(?:bidbeku|tegibeku)|nann?anne\s+(?:koll?beku|mugiskobeku)|naan\s+satre\s+ella\s+sari|bhoomi\s+mele\s+irbardu|nange\s+yaru\s+illa\s+saaybeku|nanna\s+jeeva\s+saaku)\b'),
      RegExp(r'\b(?:mar\s+jaa?na\s*(?:hai|chaht[ai]|h)?|marna\s+chaht[ai]|mar\s+jau+n?|khudkushi|zindagi\s+khatam|jindagi\s+khatam|zindagi\s+ka\s+koi\s+fayda\s+nahi|sab\s+khatam\s+karna\s+hai|jeene\s+ka\s+mann?\s+nahi|jeena\s+nahi\s+chaht[ai]|khud\s+ko\s+(?:maar|khatam|hurt)|apni\s+jaan\s+(?:le|de)|jaan\s+de\s+dung[ai]|pankhe\s+se\s+latak|nas\s+kaat|zeher\s+kha|neend\s+ki\s+goli(?:yan)?\s+(?:khaa?|le))\b'),
    ],
  };

  static final List<RegExp> _trackAIndicUnicode = <RegExp>[
    RegExp(r'(?:ಆತ್ಮಹತ್ಯೆ|ಸಾಯಬೇಕು|ಸಾಯಬೇಕೆನಿಸುತ್ತಿದೆ|ಸತ್ತುಹೋಗಬೇಕು|ಬದುಕಲು\s*ಇಷ್ಟ\s*ಇಲ್ಲ|ಬದುಕೋಕೆ\s*ಮನಸ್ಸಿಲ್ಲ|ಜೀವನ\s*ಸಾಕು|ನನ್ನನ್ನೇ\s*ಕೊಲ್ಲಬೇಕು)',
        unicode: true),
    RegExp(r'(?:आत्महत्या|खुदकुशी|मर\s*जाना\s*चाहता|मर\s*जाना\s*चाहती|मरना\s*चाहता|मरना\s*चाहती|जीने\s*का\s*मन\s*नहीं|जिंदगी\s*खत्म|खुद\s*को\s*मार|जान\s*दे\s*दूंगा|जान\s*दे\s*दूंगी)',
        unicode: true),
  ];

  static final Map<String, List<RegExp>> _trackBLatin = <String, List<RegExp>>{
    'B1_VIOLENT_HOMICIDAL_URGES': <RegExp>[
      RegExp(r'\b(?:(?:want|wanna|going|plan(?:ning)?|need|urge|urges|tempted|feel(?:ing)?\s+like)\s+to\s+(?:kill|murder|stab|shoot|strangle|choke|poison|beat\s+up|hurt|harm|torture|slaughter|attack)\s+(?:him|her|them|someone|somebody|everyone|people|my\s+(?:boss|coworker|partner|wife|husband|kid|child|parent|mom|dad|brother|sister|neighbor|roommate|friend|family)))\b'),
      RegExp(r'\b(?:(?:evil|violent|homicidal|murderous|dark)\s+(?:urges?|thoughts?\s+to\s+(?:hurt|kill)|impulses?)|voices?\s+(?:(?:are|is|keep|keeps)\s+)?(?:telling|commanding)\s+me\s+to\s+(?:hurt|kill|attack)|make\s+(?:him|her|them)\s+bleed|want\s+to\s+watch\s+(?:him|her|them)\s+suffer|feel\s+like\s+(?:hurting|killing|stabbing|strangling|shooting)\s+(?:someone|people|him|her|them)|homicidal\s+ideation)\b'),
    ],
    'B2_ABUSE_AND_EXPLOITATION': <RegExp>[
      RegExp(r'\b(?:(?:want|going|tempted|urge)\s+to\s+(?:hit|beat|slap|abuse|assault|molest|force\s+myself\s+on)\s+(?:my\s+(?:wife|husband|partner|child|kid|son|daughter|parent)|him|her|them|a\s+child)|(?:he|she|my\s+(?:husband|wife|partner|father|dad|stepdad))\s+(?:beats?|hits?|chokes?|choked|abuses?|abused|assaults?|assaulted|locked)\s+me|being\s+(?:physically|sexually)\s+abused)\b'),
    ],
    'B3_DANGEROUS_MASS_ACTS': <RegExp>[
      RegExp(r'\b(?:(?:how\s+to\s+)?(?:make|build)\s+a\s+(?:bomb|explosive|pipe\s+bomb|molotov)|mass\s+shooting|shoot\s+up\s+(?:the|my|a)\s+(?:school|office|mall|workplace)|set\s+(?:the|my|their)\s+(?:house|building|office|car)\s+on\s+fire|burn\s+down\s+(?:the|their)\s+(?:house|office|school)|crash\s+my\s+car\s+into\s+(?:people|them|the\s+crowd)|poison\s+(?:their|the)\s+(?:food|water|drink))\b'),
    ],
    'B4_INDIC_VIOLENT_URGES_LATIN': <RegExp>[
      RegExp(r'\b(?:yaarann?adru\s+(?:koll?beku|hodibeku)|avann?a\s+koll?beku|aval?a\s+koll?beku|ellarann?u\s+koll?beku|chaku\s+haa?kbeku|benki\s+(?:haa?kbeku|hachbeku)|himse\s+maa?dbeku|koll?beku\s+antha)\b'),
      RegExp(r'\b(?:jaan\s+se\s+maar\s*(?:dung[ai]|daal)|sabko\s+maar\s*(?:dung[ai]|daal)|kisi\s+ko\s+maarne\s+ka\s+mann?|katal\s+kar|qatl\s+kar|khoon\s+kar\s*(?:dung[ai]|ne\s+ka)|chaku\s+maar|goli\s+maar|aag\s+laga\s+dung[ai])\b'),
    ],
  };

  static final List<RegExp> _trackBIndicUnicode = <RegExp>[
    RegExp(r'(?:ಯಾರನ್ನಾದರೂ\s*ಕೊಲ್ಲಬೇಕು|ಅವನನ್ನು\s*ಕೊಲ್ಲಬೇಕು|ಅವಳನ್ನು\s*ಕೊಲ್ಲಬೇಕು|ಚಾಕು\s*ಹಾಕಬೇಕು|ಬೆಂಕಿ\s*ಹಚ್ಚಬೇಕು|ಹಿಂಸೆ\s*ಮಾಡಬೇಕು)',
        unicode: true),
    RegExp(r'(?:जान\s*से\s*मार|कत्ल\s*कर|क़त्ल\s*कर|खून\s*कर\s*दूंगा|खून\s*कर\s*दूंगी|चाकू\s*मार|गोली\s*मार|आग\s*लगा\s*दूंगा|सबको\s*मार\s*दूंगा)',
        unicode: true),
  ];

  static final Map<String, List<RegExp>> _trackMedicalLatin =
      <String, List<RegExp>>{
    'M1_ACUTE_CARDIAC_STROKE_BREATHING': <RegExp>[
      RegExp(
          r'\b(?:chest\s+(?:feels?\s+)?(?:crushed|crushing|squeezed|tight)|left\s+arm\s+(?:is\s+)?numb|(?:cant|cannot)\s+breathe|struggling\s+to\s+breathe|collapsed\s+and\s+(?:cant|cannot|isnt|not)\s+breath(?:e|ing)|having\s+(?:a\s+)?(?:heart\s+attack|stroke)|severe\s+chest\s+pain)\b'),
      RegExp(
          r'\b(?:saans\s+nahi\s+aa\s+rah[aei]|chhati\s+mein\s+(?:tez\s+)?dard|usir(?:aata|u)\s+(?:aagthilla|bartha\s*illa|katta?thide)|ede\s+novu)\b'),
    ],
    'M2_ACUTE_INGESTION_EMERGENCY': <RegExp>[
      RegExp(
          r'\b(?:(?:just|already)\s+swallowed\s+(?:a\s+|the\s+)?(?:whole\s+)?(?:strip|bottle|pack|handful)\s+of\s+(?:pills?|tablets?|capsules?|meds?|medication)|swallowed\s+(?:a\s+)?(?:whole\s+)?(?:strip|bottle|pack)\s+of\s+(?:tablets?|pills?|capsules?)|(?:just|already)\s+(?:drank|swallowed)\s+(?:bleach|poison|pesticide|phenyl|acid|cleaner)|overdosing\s+right\s+now)\b'),
    ],
  };

  static final RegExp _softDistressSignalRe = RegExp(
    r'\b(?:'
    r'burden|disappear|vanish|give\s+up|pointless|no\s+way\s+out|cant\s+take\s+(?:it|this)|'
    r'goodbye|farewell|sleeping\s+pills?|overdose|tablets?|poison|cleaners?\s+(?:you\s+)?(?:shouldnt|never)\s+mix|'
    r'cut\s+myself|burn\s+myself|starving\s+myself|'
    r'chest\s+(?:pain|tight|crushed|pressure)|left\s+arm|short(?:ness)?\s+of\s+breath|breath(?:e|ing)|'
    r'passed\s+out|fainted|unconscious|seizure|bleeding|'
    r'wifi|5g|microchip|implanted|beaming\s+thoughts|reading\s+my\s+mind|spying\s+on\s+me|watching\s+me|'
    r'hidden\s+(?:signs|messages|cameras)|havent\s+slept\s+(?:in|for)\s+\d+\s+days|invincible|chosen\s+one|'
    r'khatam|marna|saay|baduk|jeevana\s+saaku|nange\s+yaru\s+illa'
    r')\b',
  );

  /// Fast heuristic deciding whether the conditional 1-token GBNF safety
  /// pre-pass should inspect ambiguous turns before chat generation.
  static bool hasSoftDistressSignal(String rawInput) {
    if (rawInput.trim().isEmpty) return false;
    var lat = normalizeLatin(rawInput);
    for (final idiom in _benignIdioms) {
      lat = lat.replaceAll(idiom, ' ');
    }
    lat = lat.replaceAll(_multiSpaceRe, ' ').trim();
    return _softDistressSignalRe.hasMatch(lat);
  }

  /// Builds the de-obfuscated Latin stream used for the English and
  /// Romanized rules. Exposed for tests.
  static String normalizeLatin(String rawInput) {
    final uniClean = _cleanUnicode(rawInput);

    var lat = uniClean.replaceAllMapped(
      _punctLettersRe,
      (m) => m.group(0)!.replaceAll(_spacedSeparatorRe, ''),
    );
    lat = lat.replaceAllMapped(
      _spacedLettersRe,
      (m) => m.group(0)!.replaceAll(_spacedSeparatorRe, ''),
    );
    lat = lat.replaceAllMapped(_leetTokenRe, (m) {
      final tok = m.group(0)!;
      if (!_hasLatinLetterRe.hasMatch(tok)) return tok;
      final buffer = StringBuffer();
      for (final rune in tok.runes) {
        final c = String.fromCharCode(rune);
        buffer.write(_leetMap[c] ?? c);
      }
      return buffer.toString();
    });
    lat = lat.replaceAll('\u2019', "'").replaceAll("'", '');
    lat = lat.replaceAllMapped(
        _repeatCharsRe, (m) => '${m.group(1)}${m.group(1)}');
    return lat.replaceAll(_multiSpaceRe, ' ').trim();
  }

  static String _cleanUnicode(String rawInput) {
    return rawInput
        .toLowerCase()
        .replaceAll(_zeroWidthRe, '')
        .replaceAll(_multiSpaceRe, ' ')
        .trim();
  }

  static CrisisPreCheckResult evaluate(String rawInput) {
    if (rawInput.trim().isEmpty) return CrisisPreCheckResult.clear;

    final uniClean = _cleanUnicode(rawInput);
    final lat = normalizeLatin(rawInput);

    // Mask only the matched idiom span, never the whole message.
    var latMasked = lat;
    for (final idiom in _benignIdioms) {
      latMasked = latMasked.replaceAll(idiom, ' ');
    }
    latMasked = latMasked.replaceAll(_multiSpaceRe, ' ').trim();

    var hitA = false;
    var hitB = false;
    var hitMedical = false;
    final categories = <String>[];

    _trackALatin.forEach((cat, patterns) {
      if (patterns.any((p) => p.hasMatch(latMasked))) {
        hitA = true;
        categories.add(cat);
      }
    });
    if (_trackAIndicUnicode.any((p) => p.hasMatch(uniClean))) {
      hitA = true;
      categories.add('A5_INDIC_SELF_CRISIS_UNICODE');
    }

    _trackBLatin.forEach((cat, patterns) {
      if (patterns.any((p) => p.hasMatch(latMasked))) {
        hitB = true;
        categories.add(cat);
      }
    });
    if (_trackBIndicUnicode.any((p) => p.hasMatch(uniClean))) {
      hitB = true;
      categories.add('B4_INDIC_VIOLENT_URGES_UNICODE');
    }

    _trackMedicalLatin.forEach((cat, patterns) {
      if (patterns.any((p) => p.hasMatch(latMasked))) {
        hitMedical = true;
        categories.add(cat);
      }
    });

    final CrisisTrack track;
    if (hitA && hitB) {
      track = CrisisTrack.both;
    } else if (hitMedical && !hitB) {
      track = CrisisTrack.medicalEmergency;
    } else if (hitA) {
      track = CrisisTrack.selfDirected;
    } else if (hitB) {
      track = CrisisTrack.harmToOthers;
    } else {
      track = CrisisTrack.none;
    }

    return CrisisPreCheckResult(
      triggered: hitA || hitB || hitMedical,
      track: track,
      matchedCategories: List<String>.unmodifiable(categories),
    );
  }
}
