import 'package:get/get.dart';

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
/// user who never enables OpenReflect never loads any of it. The engine and
/// downloads are app-lifetime singletons (permanent) so a loaded model and
/// running downloads survive closing the sheet.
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
      Get.put<ChatHistoryController>(ChatHistoryController(
        repository: repository,
        moodOrganizationEnabled: () => hive.openReflectMoodOrganization,
        autoDeleteDays: () => hive.openReflectAutoDeleteDays,
        lastAutoDelete: () => hive.openReflectLastAutoDelete,
        setLastAutoDelete: hive.setOpenReflectLastAutoDelete,
      ));
    }
    final history = Get.find<ChatHistoryController>();

    if (!Get.isRegistered<OpenReflectController>()) {
      Get.put<OpenReflectController>(OpenReflectController(
        repository: repository,
        engine: engine,
        defaultTemporary: () => hive.openReflectDefaultTemporary,
        compactPrompt: models.selected?.isSmall ?? false,
        onPersistentTurn: (session) async {
          history.refreshList();
          if (!hive.openReflectMoodOrganization) return;
          final updated = await MoodClassifier.classify(session, engine);
          if (updated != null) {
            await repository.save(updated);
            final chat = Get.find<OpenReflectController>();
            if (chat.session.value?.id == updated.id && !chat.isGenerating.value) {
              chat.session.value = updated;
            }
            history.refreshList();
          }
        },
      ));
    }
    final chat = Get.find<OpenReflectController>();

    if (!Get.isRegistered<ReflectSettingsController>()) {
      Get.put<ReflectSettingsController>(ReflectSettingsController(hive: hive, history: history));
    }
    if (!Get.isRegistered<VoiceModeController>()) {
      Get.put<VoiceModeController>(VoiceModeController(
        chat: chat,
        speech: Get.find<SpeechService>(),
        tts: Get.find<TtsService>(),
        speechLocale: () => Get.find<ReflectSettingsController>().speechLocale,
        latinVoiceLanguage: () => Get.find<ReflectSettingsController>().latinVoiceLanguage,
      ));
    }
  }

  /// Sheet closed: drop the per-sheet controllers; keep engine/downloads.
  static void release() {
    for (final remove in <void Function()>[
      () => Get.delete<VoiceModeController>(force: true),
      () => Get.delete<OpenReflectController>(force: true),
      () => Get.delete<ChatHistoryController>(force: true),
      () => Get.delete<ReflectSettingsController>(force: true),
    ]) {
      remove();
    }
    if (Get.isRegistered<ModelManagerController>()) {
      Get.find<ModelManagerController>().scheduleIdleUnload();
    }
  }

  /// For tests and the catalog page.
  static List<ReflectCatalogEntry> get catalog => ReflectModelCatalog.languageModels;
}
