import 'dart:async';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../constants.dart';
import '../../models/reflect_chat.dart';
import '../../open_reflect_strings.dart';
import 'model_catalog.dart';

/// Download states stored in [ReflectModelInfo.state].
enum ReflectDownloadState { notDownloaded, downloading, paused, verifying, downloaded, failed }

/// Live state of one catalog entry for the UI.
class ReflectDownloadStatus {
  final ReflectDownloadState state;

  /// 0..1 while downloading or paused.
  final double progress;

  /// Translation key of the last error, if any.
  final String? errorKey;

  const ReflectDownloadStatus(this.state, {this.progress = 0, this.errorKey});

  static const ReflectDownloadStatus none =
      ReflectDownloadStatus(ReflectDownloadState.notDownloaded);
}

/// Result of the free-space check before a download.
class StorageCheck {
  final bool enough;
  final int neededBytes;
  const StorageCheck(this.enough, this.neededBytes);
}

/// Downloads models and voice packs on request into
/// `getApplicationSupportDirectory()/models/` (never backed up), tracks them in
/// the `openreflect_models` Hive box, and only marks a file usable after its
/// SHA-256 matches the catalog.
class ModelDownloadService {
  static const String group = 'openreflect';
  static const String modelsDirName = 'models';

  /// Space kept free on top of the file itself.
  static const int safetyMarginBytes = 500 * 1024 * 1024;

  static const MethodChannel _device =
      MethodChannel('org.thegandabherunda.openjot/openreflect_device');

  final ValueNotifier<Map<String, ReflectDownloadStatus>> statuses =
      ValueNotifier<Map<String, ReflectDownloadStatus>>(
          <String, ReflectDownloadStatus>{});

  Box<ReflectModelInfo>? _box;
  StreamSubscription<TaskUpdate>? _updates;
  bool _started = false;

  Future<Box<ReflectModelInfo>> _metadata() async {
    final open = _box;
    if (open != null && open.isOpen) return open;
    return _box = await Hive.openBox<ReflectModelInfo>(AppConstants.reflectModelsBoxName);
  }

  static Future<Directory> modelsDirectory() async {
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, modelsDirName));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<String> pathFor(ReflectCatalogEntry entry) async =>
      p.join((await modelsDirectory()).path, entry.fileName);

  /// Pure rule, exposed for tests.
  static StorageCheck checkStorage({required int freeBytes, required int fileBytes, int alreadyHave = 0}) {
    final needed = (fileBytes - alreadyHave).clamp(0, fileBytes) + safetyMarginBytes;
    return StorageCheck(freeBytes >= needed, needed);
  }

  static Future<int?> freeBytes() async {
    try {
      final dir = await modelsDirectory();
      return await _device.invokeMethod<int>('getFreeBytes', <String, String>{'path': dir.path});
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Restores state from Hive and resumes listening for updates. Safe to call
  /// more than once.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    final box = await _metadata();
    final next = <String, ReflectDownloadStatus>{};
    for (final info in box.values) {
      var state = ReflectDownloadState.values.firstWhere(
        (s) => s.name == info.state,
        orElse: () => ReflectDownloadState.notDownloaded,
      );
      final entry = ReflectModelCatalog.byId(info.id);
      if (state == ReflectDownloadState.downloaded && entry != null &&
          !await File(await pathFor(entry)).exists()) {
        state = ReflectDownloadState.notDownloaded;
        await box.delete(info.id);
      }
      // A download interrupted while the app was closed shows as paused; the
      // plugin keeps the partial file and resumes from it.
      if (state == ReflectDownloadState.downloading ||
          state == ReflectDownloadState.verifying) {
        state = ReflectDownloadState.paused;
      }
      next[info.id] = ReflectDownloadStatus(state);
    }
    statuses.value = next;

    _updates = FileDownloader().updates.listen(_onUpdate);
    await FileDownloader().start();
  }

  Future<void> dispose() async {
    await _updates?.cancel();
    _updates = null;
    _started = false;
  }

  ReflectDownloadStatus statusOf(String id) => statuses.value[id] ?? ReflectDownloadStatus.none;

  bool isReady(String id) => statusOf(id).state == ReflectDownloadState.downloaded;

  void _set(String id, ReflectDownloadStatus status) {
    statuses.value = <String, ReflectDownloadStatus>{...statuses.value, id: status};
  }

  Future<void> _saveState(ReflectCatalogEntry entry, ReflectDownloadState state, {String? taskId, bool clearTask = false}) async {
    final box = await _metadata();
    final existing = box.get(entry.id) ??
        ReflectModelInfo(
          id: entry.id,
          kind: entry.kind == ReflectAssetKind.llm ? 'llm' : 'voice',
          fileName: entry.fileName,
          sizeBytes: entry.sizeBytes,
          sha256: entry.sha256,
          state: state.name,
        );
    await box.put(
      entry.id,
      existing.copyWith(
        state: state.name,
        taskId: taskId,
        clearTaskId: clearTask,
        downloadedAt: state == ReflectDownloadState.downloaded ? DateTime.now() : null,
      ),
    );
  }

  /// Starts a download after the free-space check. Returns the check so the
  /// UI can say how much space is needed when it fails.
  Future<StorageCheck> download(ReflectCatalogEntry entry) async {
    final path = await pathFor(entry);
    final partial = File(path);
    final have = await partial.exists() ? await partial.length() : 0;
    final free = await freeBytes();
    final check = free == null
        ? const StorageCheck(true, 0)
        : checkStorage(freeBytes: free, fileBytes: entry.sizeBytes, alreadyHave: have);
    if (!check.enough) return check;

    final task = DownloadTask(
      taskId: 'openreflect-${entry.id}',
      url: entry.url,
      filename: entry.fileName,
      directory: modelsDirName,
      baseDirectory: BaseDirectory.applicationSupport,
      group: group,
      updates: Updates.statusAndProgress,
      allowPause: true,
      retries: 3,
      displayName: entry.displayName,
    );
    await _saveState(entry, ReflectDownloadState.downloading, taskId: task.taskId);
    _set(entry.id, const ReflectDownloadStatus(ReflectDownloadState.downloading));
    await FileDownloader().enqueue(task);
    return check;
  }

  Future<void> pause(ReflectCatalogEntry entry) async {
    final task = await FileDownloader().taskForId('openreflect-${entry.id}');
    if (task is DownloadTask) await FileDownloader().pause(task);
  }

  Future<void> resume(ReflectCatalogEntry entry) async {
    final task = await FileDownloader().taskForId('openreflect-${entry.id}');
    if (task is DownloadTask && await FileDownloader().resume(task)) return;
    // Nothing to resume (app was killed while paused): start again; the
    // plugin continues from the partial file where the server allows it.
    await download(entry);
  }

  Future<void> cancel(ReflectCatalogEntry entry) async {
    await FileDownloader().cancelTaskWithId('openreflect-${entry.id}');
    await _removeFile(entry);
  }

  /// Deletes a downloaded file. The caller must unload the model first if it
  /// is in use.
  Future<void> delete(ReflectCatalogEntry entry) => _removeFile(entry);

  Future<void> _removeFile(ReflectCatalogEntry entry) async {
    final file = File(await pathFor(entry));
    if (await file.exists()) await file.delete();
    final box = await _metadata();
    await box.delete(entry.id);
    _set(entry.id, ReflectDownloadStatus.none);
  }

  Future<void> _onUpdate(TaskUpdate update) async {
    if (update.task.group != group) return;
    final id = update.task.taskId.replaceFirst('openreflect-', '');
    final entry = ReflectModelCatalog.byId(id);
    if (entry == null) return;

    switch (update) {
      case TaskProgressUpdate(:final progress):
        if (progress >= 0 && progress <= 1) {
          final current = statusOf(id).state;
          _set(id, ReflectDownloadStatus(
            current == ReflectDownloadState.paused ? current : ReflectDownloadState.downloading,
            progress: progress,
          ));
        }
      case TaskStatusUpdate(:final status):
        switch (status) {
          case TaskStatus.paused:
            _set(id, ReflectDownloadStatus(ReflectDownloadState.paused, progress: statusOf(id).progress));
            await _saveState(entry, ReflectDownloadState.paused);
          case TaskStatus.running || TaskStatus.enqueued || TaskStatus.waitingToRetry:
            _set(id, ReflectDownloadStatus(ReflectDownloadState.downloading, progress: statusOf(id).progress));
          case TaskStatus.complete:
            await _verify(entry);
          case TaskStatus.canceled:
            _set(id, ReflectDownloadStatus.none);
          case TaskStatus.failed || TaskStatus.notFound:
            _set(id, const ReflectDownloadStatus(ReflectDownloadState.failed, errorKey: ReflectStrings.downloadFailed));
            await _saveState(entry, ReflectDownloadState.failed, clearTask: true);
        }
    }
  }

  Future<void> _verify(ReflectCatalogEntry entry) async {
    _set(entry.id, const ReflectDownloadStatus(ReflectDownloadState.verifying, progress: 1));
    await _saveState(entry, ReflectDownloadState.verifying);
    final path = await pathFor(entry);
    final ok = await compute(_sha256Matches, <String>[path, entry.sha256]);
    if (ok) {
      await _saveState(entry, ReflectDownloadState.downloaded, clearTask: true);
      _set(entry.id, const ReflectDownloadStatus(ReflectDownloadState.downloaded, progress: 1));
    } else {
      final file = File(path);
      if (await file.exists()) await file.delete();
      await (await _metadata()).delete(entry.id);
      _set(entry.id, const ReflectDownloadStatus(
        ReflectDownloadState.failed,
        errorKey: ReflectStrings.checksumFailed,
      ));
    }
  }
}

/// Streams the file through SHA-256 in a background isolate (multi-GB files
/// must never be hashed on the UI thread or loaded into memory at once).
Future<bool> _sha256Matches(List<String> args) async {
  final file = File(args[0]);
  if (!await file.exists()) return false;
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString() == args[1].toLowerCase();
}

/// Exposed for tests.
@visibleForTesting
Future<bool> sha256MatchesForTest(String path, String expected) =>
    _sha256Matches(<String>[path, expected]);
