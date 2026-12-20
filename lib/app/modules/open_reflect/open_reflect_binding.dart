import 'dart:async';

import 'package:get/get.dart';

import '../../core/models/reflect_chat.dart';
import '../../core/services/hive_service.dart';
import '../../core/services/open_reflect/chat_title_generator.dart';
import '../../core/services/open_reflect/context_lookup_service.dart';
import '../../core/services/open_reflect/journal_context_service.dart';
import '../../core/services/open_reflect/llama_engine.dart';
import '../../core/services/open_reflect/llm_engine.dart';
import '../../core/services/open_reflect/model_catalog.dart';
import '../../core/services/open_reflect/model_download_service.dart';
import '../../core/services/open_reflect/mood_classifier.dart';
import '../../core/services/open_reflect/reflect_chat_repository.dart';
import '../../core/services/open_reflect/speech_service.dart';
import '../../core/services/open_reflect/tts_service.dart';
import '../../core/translations/app_translations.dart';
import 'controllers/chat_history_controller.dart';
import 'controllers/model_manager_controller.dart';
import 'controllers/open_reflect_controller.dart';
import 'controllers/reflect_settings_controller.dart';
import 'controllers/voice_mode_controller.dart';

/// Wires OpenReflect's controllers. Called only when the sheet opens, so a
/// user who never enables OpenReflect never creates any of it.
///
/// Everything is registered once and kept (permanent) for the rest of the
/// app session. Controllers are never deleted while a sheet that reads them
/// may still be on screen (deleting them during the closing animation was a
/// source of red error screens). Closing the sheet instead resets state and
/// releases the model, which is what holds memory and CPU.
class OpenReflectBinding {
  OpenReflectBinding._();

  static void ensure() {
    final hive = Get.find<HiveService>();

    if (!Get.isRegistered<LlmEngine>()) {
      Get.put<LlmEngine>(LlamaEngine(), permanent: true);
    }
    if (!Get.isRegistered<ModelDownloadService>()) {
      Get.put<ModelDownloadService>(ModelDownloadService(), permanent: true);
    }
    if (!Get.isRegistered<SpeechService>()) {
      Get.put<SpeechService>(SpeechService(), permanent: true);
    }
    if (!Get.isRegistered<TtsService>()) {
      Get.put<TtsService>(TtsService(), permanent: true);
    }
    final engine = Get.find<LlmEngine>();
    final repository = ReflectChatRepository(() => hive.reflectChatsBox);

    if (!Get.isRegistered<ModelManagerController>()) {
      Get.put<ModelManagerController>(
        ModelManagerController(
          hive: hive,
          engine: engine,
          downloads: Get.find<ModelDownloadService>(),
        ),
        permanent: true,
      );
    }
    final models = Get.find<ModelManagerController>();

    if (!Get.isRegistered<ChatHistoryController>()) {
      Get.put<ChatHistoryController>(
        ChatHistoryController(
          repository: repository,
          moodOrganizationEnabled: () => hive.openReflectMoodOrganization,
          autoDeleteDays: () => hive.openReflectAutoDeleteDays,
          lastAutoDelete: () => hive.openReflectLastAutoDelete,
          setLastAutoDelete: hive.setOpenReflectLastAutoDelete,
        ),
        permanent: true,
      );
    }
    final history = Get.find<ChatHistoryController>();

    if (!Get.isRegistered<ReflectSettingsController>()) {
      Get.put<ReflectSettingsController>(
        ReflectSettingsController(hive: hive, history: history),
        permanent: true,
      );
    }
    final settings = Get.find<ReflectSettingsController>();
    final contextLookupService = ReflectContextLookupService();

    if (!Get.isRegistered<OpenReflectController>()) {
      Get.put<OpenReflectController>(
        OpenReflectController(
          repository: repository,
          engine: engine,
          defaultTemporary: () => hive.openReflectDefaultTemporary,
          useCompactPrompt: () => models.selected?.isSmall ?? false,
          prepareModel: models.ensureLoaded,
          countryName: () {
            final country = settings.helplines.country.trim();
            return country.isEmpty ? null : country;
          },
          journalEntries: () => hive.isJournalsBoxOpen
              ? ReflectJournalRetriever.fromEntries(hive.journalsBox.values)
              : const <ReflectJournalSnippet>[],
          contextLookup: (userText) => hive.openReflectContextLookup
              ? contextLookupService.lookupForMessage(
                  userText,
                  langCode: AppTranslations.resolveLocale(hive.localeCode)
                      .languageCode,
                  useWikipedia: hive.openReflectLookupWikipedia,
                  useWikidata: hive.openReflectLookupWikidata,
                  useDuckDuckGo: hive.openReflectLookupDuckDuckGo,
                  useDictionary: hive.openReflectLookupDictionary,
                )
              : Future<ReflectReferenceNote?>.value(null),
          onReplyFinished: (session, {required temporary}) => unawaited(
            _enqueueAfterTurn(session, temporary, engine, repository, history),
          ),
        ),
        permanent: true,
      );
    }
    final chat = Get.find<OpenReflectController>();

    if (!Get.isRegistered<VoiceModeController>()) {
      Get.put<VoiceModeController>(
        VoiceModeController(
          chat: chat,
          speech: Get.find<SpeechService>(),
          tts: Get.find<TtsService>(),
          speechLocale: () => settings.speechLocale,
          latinVoiceLanguage: () => settings.latinVoiceLanguage,
        ),
        permanent: true,
      );
    }
    history.refreshList();
  }

  static Future<void> _postTurnQueue = Future<void>.value();

  static Future<void> _enqueueAfterTurn(
    ReflectChatSession session,
    bool temporary,
    LlmEngine engine,
    ReflectChatRepository repository,
    ChatHistoryController history,
  ) {
    final next = _postTurnQueue.then(
      (_) => _afterTurn(session, temporary, engine, repository, history),
    );
    _postTurnQueue = next.catchError((Object _) {});
    return next;
  }

  /// Post-reply background metadata: chat summary title (both saved and
  /// in-memory temporary chats) and optional mood tagging (saved chats only).
  /// Runs only while the model is still loaded and merges results onto the
  /// latest session state so concurrent messages are never overwritten.
  static Future<void> _afterTurn(
    ReflectChatSession session,
    bool temporary,
    LlmEngine engine,
    ReflectChatRepository repository,
    ChatHistoryController history,
  ) async {
    if (!temporary) history.refreshList();
    if (!engine.isLoaded) return;

    // Brief cooldown after generation so background metadata never piles onto
    // peak CPU heat right as a user reply finishes.
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!engine.isLoaded) return;

    final chat = Get.isRegistered<OpenReflectController>()
        ? Get.find<OpenReflectController>()
        : null;
    if (chat != null && chat.isGenerating.value) return;
    final current = (chat != null &&
                chat.isTemporary.value == temporary &&
                chat.session.value?.id == session.id
            ? chat.session.value
            : null) ??
        (!temporary ? repository.get(session.id) : null) ??
        session;

    if (ChatTitleGenerator.isDue(current)) {
      try {
        if (chat != null && chat.isGenerating.value) return;
        final summarized = await ChatTitleGenerator.summarize(current, engine);
        if (summarized != null) {
          if (temporary) {
            if (chat != null &&
                chat.isTemporary.value &&
                chat.session.value?.id == session.id) {
              await chat.applySessionMetadata(
                sessionId: session.id,
                title: summarized.title,
                titleSummarizedAtUserTurns: summarized.titleSummarizedAtUserTurns,
              );
            }
          } else {
            await _saveMetadata(
              sessionId: session.id,
              repository: repository,
              chat: chat,
              title: summarized.title,
              titleSummarizedAtUserTurns: summarized.titleSummarizedAtUserTurns,
            );
            history.refreshList();
          }
        }
      } catch (_) {
        // Title generation is best-effort and never surfaces errors.
      }
    }

    if (temporary ||
        !Get.isRegistered<HiveService>() ||
        !Get.find<HiveService>().openReflectMoodOrganization ||
        !engine.isLoaded) {
      return;
    }
    try {
      if (chat != null && chat.isGenerating.value) return;
      final latest = (chat != null &&
                  !chat.isTemporary.value &&
                  chat.session.value?.id == session.id
              ? chat.session.value
              : null) ??
          repository.get(session.id) ??
          session;
      final updated = await MoodClassifier.classify(latest, engine);
      if (updated == null) return;
      await _saveMetadata(
        sessionId: session.id,
        repository: repository,
        chat: chat,
        moodTag: updated.moodTag,
        moodClassifiedAtUserTurns: updated.moodClassifiedAtUserTurns,
      );
      history.refreshList();
    } catch (_) {
      // Mood tags are optional; a failure here must never surface.
    }
  }

  static Future<void> _saveMetadata({
    required String sessionId,
    required ReflectChatRepository repository,
    required OpenReflectController? chat,
    String? title,
    int? titleSummarizedAtUserTurns,
    String? moodTag,
    int? moodClassifiedAtUserTurns,
  }) async {
    final isLiveActive = chat != null &&
        !chat.isTemporary.value &&
        chat.session.value?.id == sessionId;
    if (isLiveActive) {
      await chat.applySessionMetadata(
        sessionId: sessionId,
        title: title,
        titleSummarizedAtUserTurns: titleSummarizedAtUserTurns,
        moodTag: moodTag,
        moodClassifiedAtUserTurns: moodClassifiedAtUserTurns,
      );
      return;
    }
    final stored = repository.get(sessionId);
    if (stored == null || stored.crisisLocked) return;
    await repository.save(stored.copyWith(
      title: title,
      titleSummarizedAtUserTurns: titleSummarizedAtUserTurns,
      moodTag: moodTag,
      moodClassifiedAtUserTurns: moodClassifiedAtUserTurns,
    ));
  }

  /// Sheet closed: stop any reply, speech and voice mode, and release the
  /// model right away. Controllers stay registered. The temporary chat is
  /// wiped by [wipeTemporary] once the closing animation has finished.
  static Future<void> release() async {
    if (Get.isRegistered<OpenReflectController>()) {
      Get.find<OpenReflectController>().cancelForClose();
    }
    if (Get.isRegistered<VoiceModeController>()) {
      await Get.find<VoiceModeController>().stop();
    }
    if (Get.isRegistered<TtsService>()) {
      await Get.find<TtsService>().stop();
    }
    if (Get.isRegistered<SpeechService>()) {
      try {
        await Get.find<SpeechService>().cancel();
      } catch (_) {}
    }
    if (Get.isRegistered<ModelManagerController>()) {
      await Get.find<ModelManagerController>().releaseModel();
    }
  }

  /// Removes a temporary chat from memory after the sheet has gone.
  static void wipeTemporary() {
    if (Get.isRegistered<OpenReflectController>()) {
      Get.find<OpenReflectController>().onSheetClosed();
    }
  }

  /// For tests and the catalog page.
  static List<ReflectCatalogEntry> get catalog => ReflectModelCatalog.languageModels;
}
