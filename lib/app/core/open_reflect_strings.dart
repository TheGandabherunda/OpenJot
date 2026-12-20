/// Every user-facing OpenReflect string. Each value is also its translation
/// key (same convention as AppConstants) and is registered in
/// allTranslationKeys. Helpline names and numbers come from
/// assets/safety/helplines_v1.json and are not translated.
class ReflectStrings {
  ReflectStrings._();

  // Main Settings
  static const String openReflect = 'OpenReflect';
  static const String enableOpenReflect = 'Enable OpenReflect';
  static const String enableOpenReflectSubtitle =
      'Hold the + button to talk things through with an on-device reflection companion';
  static const String openReflectUnsupported =
      'OpenReflect needs a 64-bit phone with Android 8 or newer.';

  // Sheet header
  static const String newChat = 'New chat';
  static const String chatHistory = 'Chat history';
  static const String temporaryChat = 'Temporary chat';
  static const String temporaryChatBadge = 'Temporary — not saved';
  static const String autoSpeak = 'Read replies aloud';
  static const String contextLookupTitle = 'Online topic context';
  static const String contextLookupSubtitle =
      'Optional lookup for unfamiliar terms or festivals across all languages via Wikipedia, Wikidata, DuckDuckGo Instant Answer, and Free Dictionary. Sends only a short 1–3 word topic phrase—never your chat or journal text.';
  static const String getSupport = 'Get support';

  // Chat
  static const String newChatGreeting = 'What is on your mind today?';
  static const String newChatHint =
      'Type or speak. Everything stays on this phone.';
  static const String temporaryChatHint =
      'This chat is kept in memory only and disappears when you close it.';
  static const String messageHint = 'Write how you feel…';
  static const String send = 'Send';
  static const String stop = 'Stop';
  static const String startVoiceInput = 'Speak';
  static const String stopVoiceInput = 'Stop listening';
  static const String voiceMode = 'Voice mode';
  static const String playReply = 'Play reply';
  static const String stopPlayback = 'Stop playback';
  static const String thinking = 'Reflecting…';
  static const String aiDisclosure =
      'OpenReflect is an AI running on your phone, not a person. It can be wrong.';
  static const String noModelTitle = 'Download a model to start';
  static const String noModelBody =
      'OpenReflect needs a language model on this phone. It is downloaded once and then works offline.';
  static const String openModelManager = 'Choose a model';
  static const String modelLoading = 'Loading the model…';
  static const String replyFailed = 'Something went wrong. Please try again.';
  static const String modelLoadFailed =
      "Couldn't load the model. Close other apps or choose a smaller model.";
  static const String replyTimedOut =
      'This is taking too long. Try again, or choose a smaller model.';
  static const String tryAgain = 'Try again';

  // Support card
  static const String supportTitle = 'You deserve support right now';
  static const String medicalSupportTitle = 'Get urgent medical help right now';
  static const String supportSelfText =
      'It sounds like you are carrying an overwhelming amount of pain right now, and you do not have to hold it alone. Because OpenReflect is an offline journaling tool, I am pausing our regular chat so you can connect with real human support right away. Please reach out right now to a trusted friend or family member you feel safe with, or contact a free, confidential government-provided mental health center or crisis helpline near you using the buttons below. You do not need the right words to start—just calling or sitting with someone you trust is enough for this moment.';
  static const String supportOthersText =
      "What you are describing sounds intense and urgent, and everyone's safety matters most right now. OpenReflect is an offline journaling tool and cannot safely continue regular reflection when there are urges to hurt someone or active danger. Please take a step back from any immediate situation or anything that could cause harm, and reach out right now—without fear of judgment—to a trusted family member or close friend, a government-provided mental health center or crisis helpline near you, or your local emergency services using the direct buttons below.";
  static const String supportMedicalText =
      'What you are describing could be an urgent medical emergency. OpenReflect is an offline AI journaling tool and cannot assess symptoms or give medical advice. Please call your local emergency number right away, ask someone nearby to stay with you, or go to the nearest emergency room.';
  static const String supportSelfSpoken =
      'It sounds like you are carrying a very heavy amount of pain right now, and you do not have to face this alone. I am pausing our regular reflection chat so you can connect with real human support right away. Please reach out to a trusted family member or close friend, or tap the button on your screen to call the government mental health helpline in your area. Someone trained to listen without judgment is ready to talk with you now.';
  static const String supportOthersSpoken =
      'What you are feeling sounds very intense right now, and keeping you and everyone around you safe is what matters most. I am pausing our regular chat right away. Please step back from the immediate situation and reach out right now to a trusted family member or friend, or tap the screen to call your local government mental health helpline or emergency services for calm, immediate human support.';
  static const String supportMedicalSpoken =
      'This could be a medical emergency, and I cannot assess symptoms or give medical advice. Please tap the screen to call emergency services right away or get help from someone nearby immediately.';
  static const String callTrustedContact = 'Call your trusted contact';
  static const String reachTrustedPerson =
      'Call or message a trusted friend or family member';
  static const String callHelpline = 'Call';
  static const String emergencyServices = 'Emergency services';
  static const String findNearbyCentre =
      'Find a government mental health centre nearby';
  static const String findAHelpline = 'Find a helpline online';
  static const String requiresInternet = 'Requires internet';
  static const String numberCopied = 'Number copied: %s';
  static const String callingFeelsHard =
      "Calling can feel overwhelming—you don't need to know what to say, and you can also just sit with or message one trusted friend or family member right now.";
  static const String iAmSafe =
      'I am safe right now and want to return to journaling';
  static const String changeCountry = 'Change country';
  static const String helplineFallbackNote =
      'No local helpline is stored for this region. Call your local emergency number, or look one up online.';

  // History drawer
  static const String searchChats = 'Search chats…';
  static const String noChatsYet = 'No chats yet';
  static const String noChatsMatch = 'No chats match your search';
  static const String deleteChatTitle = 'Delete this chat?';
  static const String deleteChatMessage =
      'This chat will be removed from this phone. This cannot be undone.';
  static const String allChats = 'All chats';
  static const String otherChats = 'Other';
  static const String olderChats = 'Older';
  static const String thisWeek = 'This week';

  // Mood tags (fixed set the classifier may choose from)
  static const String moodAnxious = 'Anxious';
  static const String moodReflective = 'Reflective';
  static const String moodStressed = 'Stressed';
  static const String moodGrateful = 'Grateful';
  static const String moodVenting = 'Venting';
  static const String moodUnmotivated = 'Unmotivated';
  static const String moodSad = 'Sad';
  static const String moodHopeful = 'Hopeful';

  // OpenReflect settings
  static const String reflectSettings = 'OpenReflect settings';
  static const String moodOrganization = 'AI mood organization';
  static const String moodOrganizationSubtitle =
      'Tag and group chats by mood after a few messages';
  static const String defaultTemporary = 'Start in temporary chat';
  static const String autoDeleteChats = 'Auto-delete old chats';
  static const String after30Days = 'After 30 days';
  static const String after90Days = 'After 90 days';
  static const String deleteAllHistory = 'Delete all chat history';
  static const String deleteAllHistoryMessage =
      'Every saved OpenReflect chat will be removed from this phone. This cannot be undone.';
  static const String historyDeleted = 'Chat history deleted';
  static const String helplineRegion = 'Helpline region';
  static const String automatic = 'Automatic';
  static const String detectedRegion = 'Detected: %s';
  static const String trustedContact = 'Trusted contact';
  static const String trustedContactSubtitle =
      'Optional. Stays on this phone and is never included in backups.';
  static const String trustedContactHint = 'Phone number';
  static const String notSet = 'Not set';
  static const String modelsAndVoices = 'Models and voices';
  static const String privacyTitle = 'Privacy';
  static const String privacyBody =
      'Chats are stored only on this phone and follow your journal encryption. Models are downloaded once from the internet and then run offline.';

  // Speech notice
  static const String speechNoticeTitle = 'About voice input';
  static const String speechNoticeBody =
      "Voice input uses your phone's speech recognition. OpenReflect asks for on-device recognition, but some phones may still send audio to their speech service. Typing always stays on this phone.";
  static const String speechUnavailable =
      'Speech recognition is not available on this phone.';
  static const String micPermissionNeeded =
      'Microphone access is needed for voice input.';
  static const String kannadaVoiceMissing =
      'Install a Kannada voice in your phone’s text-to-speech settings to hear replies in Kannada.';
  static const String listening = 'Listening…';
  static const String speaking = 'Speaking…';
  static const String tapToEndVoice = 'Tap to end voice mode';

  // Model manager
  static const String deviceRam = 'This phone has %s of memory';
  static const String recommended = 'Recommended';
  static const String notRecommendedLowRam =
      'May be slow or unstable on this phone';
  static const String lowRamWarning =
      'This phone has little memory. OpenReflect may be slow or unstable.';
  static const String download = 'Download';
  static const String pause = 'Pause';
  static const String resume = 'Resume';
  static const String downloaded = 'Downloaded';
  static const String inUse = 'In use';
  static const String useThisModel = 'Use this model';
  static const String verifying = 'Checking the file…';
  static const String downloadFailed = 'Download failed';
  static const String checksumFailed =
      'The downloaded file did not match. It was removed; please try again.';
  static const String notEnoughStorage =
      'Not enough free storage. %s is needed.';
  static const String deleteModelTitle = 'Delete this model?';
  static const String deleteModelMessage =
      'The file will be removed from this phone. You can download it again later.';
  static const String downloadNotice =
      'Downloads use the internet once. After that, OpenReflect works fully offline.';
  static const String languageModels = 'Language models';
  static const String offlineVoicePacks = 'Offline voice packs (optional)';
  static const String offlineVoicePackSubtitle =
      'Extra offline speech voices. Not needed if your phone already has the voice you want.';
  static const String licence = 'Licence: %s';

  // GENERATED: all strings (tr_merge.py)
  static const List<String> all = <String>[
    openReflect,
    enableOpenReflect,
    enableOpenReflectSubtitle,
    openReflectUnsupported,
    newChat,
    chatHistory,
    temporaryChat,
    temporaryChatBadge,
    autoSpeak,
    getSupport,
    newChatGreeting,
    newChatHint,
    temporaryChatHint,
    messageHint,
    send,
    stop,
    startVoiceInput,
    stopVoiceInput,
    voiceMode,
    playReply,
    stopPlayback,
    thinking,
    aiDisclosure,
    noModelTitle,
    noModelBody,
    openModelManager,
    modelLoading,
    replyFailed,
    modelLoadFailed,
    replyTimedOut,
    tryAgain,
    supportTitle,
    medicalSupportTitle,
    supportSelfText,
    supportOthersText,
    supportMedicalText,
    supportSelfSpoken,
    supportOthersSpoken,
    supportMedicalSpoken,
    callTrustedContact,
    reachTrustedPerson,
    callHelpline,
    emergencyServices,
    findNearbyCentre,
    findAHelpline,
    requiresInternet,
    numberCopied,
    callingFeelsHard,
    iAmSafe,
    changeCountry,
    helplineFallbackNote,
    searchChats,
    noChatsYet,
    noChatsMatch,
    deleteChatTitle,
    deleteChatMessage,
    allChats,
    otherChats,
    olderChats,
    thisWeek,
    moodAnxious,
    moodReflective,
    moodStressed,
    moodGrateful,
    moodVenting,
    moodUnmotivated,
    moodSad,
    moodHopeful,
    reflectSettings,
    moodOrganization,
    moodOrganizationSubtitle,
    contextLookupTitle,
    contextLookupSubtitle,
    defaultTemporary,
    autoDeleteChats,
    after30Days,
    after90Days,
    deleteAllHistory,
    deleteAllHistoryMessage,
    historyDeleted,
    helplineRegion,
    automatic,
    detectedRegion,
    trustedContact,
    trustedContactSubtitle,
    trustedContactHint,
    notSet,
    modelsAndVoices,
    privacyTitle,
    privacyBody,
    speechNoticeTitle,
    speechNoticeBody,
    speechUnavailable,
    micPermissionNeeded,
    kannadaVoiceMissing,
    listening,
    speaking,
    tapToEndVoice,
    deviceRam,
    recommended,
    notRecommendedLowRam,
    lowRamWarning,
    download,
    pause,
    resume,
    downloaded,
    inUse,
    useThisModel,
    verifying,
    downloadFailed,
    checksumFailed,
    notEnoughStorage,
    deleteModelTitle,
    deleteModelMessage,
    downloadNotice,
    languageModels,
    offlineVoicePacks,
    offlineVoicePackSubtitle,
    licence,
  ];
}
