import 'dart:async';

import 'package:get/get.dart';

import '../../core/models/reflect_chat.dart';
import '../../core/services/hive_service.dart';
import '../../core/services/open_reflect/llama_engine.dart';
import '../../core/services/open_reflect/llm_engine.dart';
import '../../core/services/open_reflect/model_catalog.dart';
import '../../core/services/open_reflect/model_download_service.dart';
import '../../core/services/open_reflect/mood_classifier.dart';
import '../../core/services/open_reflect/reflect_chat_repository.dart';
import '../../core/services/open_reflect/speech_service.dart';
import '../../core/services/open_reflect/tts_service.dart';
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

    if (!Get.isRegistered<OpenReflectController>()) {
      Get.put<OpenReflectController>(
        OpenReflectController(
          repository: repository,
          engine: engine,
          defaultTemporary: () => hive.openReflectDefaultTemporary,
          useCompactPrompt: () => models.selected?.isSmall ?? false,
          prepareModel: models.ensureLoaded,
          onPersistentTurn: (session) => unawaited(_afterTurn(session, engine, repository, history)),
        ),
        permanent: true,
      );
    }
    final chat = Get.find<OpenReflectController>();

    if (!Get.isRegistered<ReflectSettingsController>()) {
      Get.put<ReflectSettingsController>(
        ReflectSettingsController(hive: hive, history: history),
        permanent: true,
      );
    }
    final settings = Get.find<ReflectSettingsController>();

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

  /// Mood tagging after a saved reply. Runs only while the model is still
  /// loaded (never loads it just for this) and is skipped if a new reply has
  /// started in the meantime.
  static Future<void> _afterTurn(
    ReflectChatSession session,
    LlmEngine engine,
    ReflectChatRepository repository,
    ChatHistoryController history,
  ) async {
    history.refreshList();
    if (!Get.isRegistered<HiveService>() ||
        !Get.find<HiveService>().openReflectMoodOrganization ||
        !engine.isLoaded) {
      return;
    }
    try {
      final updated = await MoodClassifier.classify(session, engine);
      if (updated == null) return;
      await repository.save(updated);
      if (Get.isRegistered<OpenReflectController>()) {
        final chat = Get.find<OpenReflectController>();
        if (chat.session.value?.id == updated.id && !chat.isGenerating.value) {
          chat.session.value = updated;
        }
      }
      history.refreshList();
    } catch (_) {
      // Mood tags are optional; a failure here must never surface.
    }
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
