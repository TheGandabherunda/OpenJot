import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';

import '../../../core/services/hive_service.dart';
import '../../../core/services/open_reflect/device_capability_service.dart';
import '../../../core/services/open_reflect/llm_engine.dart';
import '../../../core/services/open_reflect/model_catalog.dart';
import '../../../core/services/open_reflect/model_download_service.dart';

/// Which model is selected, whether it is loaded, and when to free its memory.
///
/// The model is loaded lazily on the first message and unloaded 60 s after
/// the sheet closes, or right away when Android reports memory pressure.
class ModelManagerController extends GetxController {
  final HiveService hive;
  final LlmEngine engine;
  final ModelDownloadService downloads;

  ModelManagerController({
    required this.hive,
    required this.engine,
    required this.downloads,
  });

  static const Duration idleUnload = Duration(seconds: 60);

  final RxnString selectedId = RxnString();
  final RxBool loading = false.obs;
  final RxInt totalRamMb = 0.obs;
  final Rx<Map<String, ReflectDownloadStatus>> statuses =
      Rx<Map<String, ReflectDownloadStatus>>(<String, ReflectDownloadStatus>{});

  Timer? _idleTimer;

  ReflectCatalogEntry? get selected => ReflectModelCatalog.byId(selectedId.value);

  ReflectCatalogEntry? get recommended =>
      ReflectModelCatalog.recommendedFor(totalRamMb.value);

  bool get hasUsableModel => selected != null && downloads.isReady(selected!.id);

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

  /// Loads the selected model if needed. Returns false when there is none.
  Future<bool> ensureLoaded() async {
    cancelIdleUnload();
    final entry = selected;
    if (entry == null || !downloads.isReady(entry.id)) return false;
    final path = await ModelDownloadService.pathFor(entry);
    if (engine.loadedModelPath == path) return true;
    if (!await File(path).exists()) return false;
    loading.value = true;
    try {
      await engine.load(path, chatTemplate: entry.chatTemplate);
      return true;
    } finally {
      loading.value = false;
    }
  }

  /// The sheet closed: free the model's memory if it is not reopened soon.
  void scheduleIdleUnload() {
    _idleTimer?.cancel();
    _idleTimer = Timer(idleUnload, () => unawaited(engine.unload()));
  }

  void cancelIdleUnload() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  /// Android memory pressure: drop the model now.
  Future<void> onLowMemory() async {
    cancelIdleUnload();
    await engine.unload();
  }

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
    _idleTimer?.cancel();
    unawaited(engine.unload());
    super.onClose();
  }
}
