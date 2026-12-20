import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';

import '../../../core/services/hive_service.dart';
import '../../../core/services/open_reflect/device_capability_service.dart';
import '../../../core/services/open_reflect/inference_guard.dart';
import '../../../core/services/open_reflect/llama_engine.dart';
import '../../../core/services/open_reflect/llm_engine.dart';
import '../../../core/services/open_reflect/model_catalog.dart';
import '../../../core/services/open_reflect/model_download_service.dart';
import '../../../core/services/open_reflect/prompt_builder.dart';

/// Which model is selected, whether it is loaded, and when to free its memory.
///
/// The model is loaded lazily on the first message and released as soon as
/// the sheet closes or Android reports memory pressure.
class ModelManagerController extends GetxController {
  final HiveService hive;
  final LlmEngine engine;
  final ModelDownloadService downloads;

  ModelManagerController({
    required this.hive,
    required this.engine,
    required this.downloads,
  });

  final RxnString selectedId = RxnString();
  final RxBool loading = false.obs;
  final RxInt totalRamMb = 0.obs;
  final Rx<Map<String, ReflectDownloadStatus>> statuses =
      Rx<Map<String, ReflectDownloadStatus>>(<String, ReflectDownloadStatus>{});

  ReflectCatalogEntry? get selected => ReflectModelCatalog.byId(selectedId.value);

  ReflectCatalogEntry? get recommended =>
      ReflectModelCatalog.recommendedFor(totalRamMb.value);

  bool get hasUsableModel =>
      selected != null &&
      (statuses.value[selected!.id]?.state ==
              ReflectDownloadState.downloaded ||
          downloads.isReady(selected!.id));

  /// Downloaded language models ready to select inline from the composer.
  List<ReflectCatalogEntry> get availableModels {
    final map = statuses.value;
    return ReflectModelCatalog.languageModels
        .where(
          (m) =>
              (map[m.id]?.state ?? downloads.statusOf(m.id).state) ==
              ReflectDownloadState.downloaded,
        )
        .toList();
  }

  @override
  void onInit() {
    super.onInit();
    selectedId.value = hive.openReflectSelectedModel;
    downloads.statuses.addListener(_syncStatuses);
    unawaited(_init());
  }

  Future<void> _init() async {
    totalRamMb.value = (await DeviceCapability.detect()).totalRamMb;
    await downloads.start();
    _syncStatuses();
  }

  void _syncStatuses() {
    final next = downloads.statuses.value;
    statuses.value = next;
    // Auto-select the first model that finishes, so a new user can start
    // chatting without an extra tap.
    if (selected == null) {
      for (final m in ReflectModelCatalog.languageModels) {
        if (next[m.id]?.state == ReflectDownloadState.downloaded) {
          unawaited(select(m));
          break;
        }
      }
    }
  }

  Future<void> select(ReflectCatalogEntry entry) async {
    if (selectedId.value == entry.id) return;
    selectedId.value = entry.id;
    await hive.setOpenReflectSelectedModel(entry.id);
    if (engine.isLoaded) await engine.unload();
  }

  Future<bool>? _loadingFuture;

  /// Loads the selected model if needed. Returns false when there is none;
  /// throws [ReflectInferenceException] (loadFailed) when loading fails, so
  /// the chat shows an error instead of waiting.
  Future<bool> ensureLoaded() {
    final inFlight = _loadingFuture;
    if (inFlight != null) return inFlight;
    final task = _ensureLoaded();
    _loadingFuture = task;
    return task.whenComplete(() {
      if (identical(_loadingFuture, task)) _loadingFuture = null;
    });
  }

  Future<bool> _ensureLoaded() async {
    final entry = selected;
    if (entry == null || !downloads.isReady(entry.id)) return false;
    final path = await ModelDownloadService.pathFor(entry);
    if (engine.loadedModelPath == path) return true;
    if (!await File(path).exists()) return false;
    loading.value = true;
    try {
      await engine.load(
        path,
        contextSize: LlamaEngine.defaultContextSize,
        chatTemplate: entry.chatTemplate,
        modelFamily: entry.family,
      );
      unawaited(
        engine
            .warmUp(<ReflectPromptMessage>[
              ReflectPromptMessage(
                'system',
                ReflectPromptBuilder.systemPrompt(
                  ReflectMode.text,
                  compactForSmallModel: entry.isSmall,
                  indicCapable: entry.family != 'LFM2.5',
                ),
              ),
            ])
            .catchError((Object _) {}),
      );
      return true;
    } on ReflectInferenceException {
      rethrow;
    } catch (e) {
      throw ReflectInferenceException(ReflectFailure.loadFailed, e);
    } finally {
      loading.value = false;
    }
  }

  /// The sheet closed: stop and release the model right away, so nothing
  /// keeps running (or warming the phone) in the background and its memory
  /// is returned. It loads again on the next message.
  Future<void> releaseModel() async {
    loading.value = false;
    await engine.stop();
    await engine.unload();
  }

  /// Android memory pressure: drop the model now.
  Future<void> onLowMemory() => releaseModel();

  Future<void> deleteModel(ReflectCatalogEntry entry) async {
    if (selectedId.value == entry.id) {
      await engine.unload();
      selectedId.value = null;
      await hive.setOpenReflectSelectedModel(null);
    }
    await downloads.delete(entry);
  }

  @override
  void onClose() {
    downloads.statuses.removeListener(_syncStatuses);
    unawaited(engine.unload());
    super.onClose();
  }
}
