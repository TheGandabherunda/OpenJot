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

  static const String _taskPrefix = 'openreflect-';

  final ValueNotifier<Map<String, ReflectDownloadStatus>> statuses =
      ValueNotifier<Map<String, ReflectDownloadStatus>>(
          <String, ReflectDownloadStatus>{});

  Box<ReflectModelInfo>? _box;
  StreamSubscription<TaskUpdate>? _updates;
  bool _started = false;
  final Map<String, int> _generations = <String, int>{};
  final Map<String, String> _activeTaskIds = <String, String>{};

  static String taskIdFor(String entryId, [int? generation]) =>
      generation == null ? '$_taskPrefix$entryId' : '$_taskPrefix$entryId#$generation';

  static String entryIdFromTaskId(String taskId) {
    final withoutPrefix =
        taskId.startsWith(_taskPrefix) ? taskId.substring(_taskPrefix.length) : taskId;
    final hashIndex = withoutPrefix.indexOf('#');
    return hashIndex < 0 ? withoutPrefix : withoutPrefix.substring(0, hashIndex);
  }

  int _bumpGeneration(String id) {
    final next = (_generations[id] ?? 0) + 1;
    _generations[id] = next;
    return next;
  }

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
      // plugin keeps the partial file and resumes only when the user asks.
      if (state == ReflectDownloadState.downloading ||
          state == ReflectDownloadState.verifying) {
        state = ReflectDownloadState.paused;
      }
      if (state == ReflectDownloadState.paused) {
        final storedTaskId = info.taskId;
        if (storedTaskId != null && storedTaskId.isNotEmpty) {
          _activeTaskIds[info.id] = storedTaskId;
        }
      }
      next[info.id] = ReflectDownloadStatus(state);
    }
    statuses.value = next;

    _updates = FileDownloader().updates.listen(_onUpdate);
    // Never auto-reschedule previously killed/interrupted tasks on startup:
    // ModelDownloadService owns pause/resume state via Hive and requires
    // explicit user action to resume.
    await FileDownloader().start(
      doRescheduleKilledTasks: false,
      autoCleanDatabase: true,
    );
    await _purgeOrphanedNativeTasks();
  }

  Future<void> _purgeOrphanedNativeTasks() async {
    try {
      final active = await FileDownloader().allTasks(
        group: group,
        includeTasksWaitingToRetry: true,
      );
      final staleIds = <String>[];
      for (final task in active) {
        final entryId = entryIdFromTaskId(task.taskId);
        final state = statusOf(entryId).state;
        final isExpected =
            state == ReflectDownloadState.paused && _activeTaskIds[entryId] == task.taskId;
        if (!isExpected) {
          staleIds.add(task.taskId);
        }
      }
      if (staleIds.isNotEmpty) {
        await FileDownloader().cancelTasksWithIds(staleIds);
        await FileDownloader().database.deleteRecordsWithIds(staleIds);
      }
    } catch (_) {}
  }

  Future<void> _cancelNativeTasksForEntry(String entryId, {String? extraTaskId}) async {
    final ids = <String>{
      taskIdFor(entryId),
      if (extraTaskId != null && extraTaskId.isNotEmpty) extraTaskId,
    };
    try {
      final active = await FileDownloader().allTasks(
        group: group,
        includeTasksWaitingToRetry: true,
      );
      for (final task in active) {
        if (entryIdFromTaskId(task.taskId) == entryId) {
          ids.add(task.taskId);
        }
      }
    } catch (_) {}
    try {
      await FileDownloader().cancelTasksWithIds(ids);
    } catch (_) {}
    try {
      await FileDownloader().database.deleteRecordsWithIds(ids);
    } catch (_) {}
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
    final current = statusOf(entry.id).state;
    if (current == ReflectDownloadState.downloading ||
        current == ReflectDownloadState.verifying) {
      return const StorageCheck(true, 0);
    }
    final previousTaskId = _activeTaskIds.remove(entry.id);
    final gen = _bumpGeneration(entry.id);

    final path = await pathFor(entry);
    final partial = File(path);
    final have = await partial.exists() ? await partial.length() : 0;
    final free = await freeBytes();
    if (_generations[entry.id] != gen) return const StorageCheck(true, 0);

    final check = free == null
        ? const StorageCheck(true, 0)
        : checkStorage(freeBytes: free, fileBytes: entry.sizeBytes, alreadyHave: have);
    if (!check.enough) return check;

    await _cancelNativeTasksForEntry(entry.id, extraTaskId: previousTaskId);
    if (_generations[entry.id] != gen) return const StorageCheck(true, 0);

    final taskId = taskIdFor(entry.id, gen);
    final task = DownloadTask(
      taskId: taskId,
      url: entry.url,
      filename: entry.fileName,
      directory: modelsDirName,
      baseDirectory: BaseDirectory.applicationSupport,
      group: group,
      updates: Updates.statusAndProgress,
      allowPause: true,
      retries: 0,
      displayName: entry.displayName,
    );
    _activeTaskIds[entry.id] = taskId;
    await _saveState(entry, ReflectDownloadState.downloading, taskId: taskId);
    if (_generations[entry.id] != gen) {
      _activeTaskIds.remove(entry.id);
      return const StorageCheck(true, 0);
    }
    _set(entry.id, const ReflectDownloadStatus(ReflectDownloadState.downloading));
    final enqueued = await FileDownloader().enqueue(task);
    if (_generations[entry.id] != gen) {
      _activeTaskIds.remove(entry.id);
      await _cancelNativeTasksForEntry(entry.id, extraTaskId: taskId);
      return const StorageCheck(true, 0);
    }
    if (!enqueued) {
      _activeTaskIds.remove(entry.id);
      _set(entry.id, const ReflectDownloadStatus(
        ReflectDownloadState.failed,
        errorKey: ReflectStrings.downloadFailed,
      ));
      await _saveState(entry, ReflectDownloadState.failed, clearTask: true);
    }
    return check;
  }

  Future<void> pause(ReflectCatalogEntry entry) async {
    final gen = _generations[entry.id];
    final taskId = _activeTaskIds[entry.id] ?? taskIdFor(entry.id);
    final task = await FileDownloader().taskForId(taskId);
    if (gen != _generations[entry.id]) return;
    if (task is DownloadTask) await FileDownloader().pause(task);
  }

  Future<void> resume(ReflectCatalogEntry entry) async {
    final gen = _bumpGeneration(entry.id);
    final taskId = _activeTaskIds[entry.id] ?? taskIdFor(entry.id);
    final task = await FileDownloader().taskForId(taskId);
    if (_generations[entry.id] != gen) return;
    if (task is DownloadTask) {
      _activeTaskIds[entry.id] = task.taskId;
      final resumed = await FileDownloader().resume(task);
      if (_generations[entry.id] != gen) {
        if (resumed) {
          await _cancelNativeTasksForEntry(entry.id, extraTaskId: task.taskId);
        }
        return;
      }
      if (resumed) {
        await _saveState(entry, ReflectDownloadState.downloading, taskId: task.taskId);
        if (_generations[entry.id] != gen) return;
        _set(
          entry.id,
          ReflectDownloadStatus(
            ReflectDownloadState.downloading,
            progress: statusOf(entry.id).progress,
          ),
        );
        return;
      }
    }
    // Nothing to resume (app was killed while paused): start again; the
    // plugin continues from the partial file where the server allows it.
    await download(entry);
  }

  Future<void> cancel(ReflectCatalogEntry entry) async {
    final gen = _bumpGeneration(entry.id);
    final previousTaskId = _activeTaskIds.remove(entry.id);
    _set(entry.id, ReflectDownloadStatus.none);
    await _cancelNativeTasksForEntry(entry.id, extraTaskId: previousTaskId);
    if (_generations[entry.id] != gen) return;
    await _removeFile(entry, expectedGeneration: gen);
  }

  /// Deletes a downloaded file. The caller must unload the model first if it
  /// is in use.
  Future<void> delete(ReflectCatalogEntry entry) async {
    final gen = _bumpGeneration(entry.id);
    final previousTaskId = _activeTaskIds.remove(entry.id);
    _set(entry.id, ReflectDownloadStatus.none);
    await _cancelNativeTasksForEntry(entry.id, extraTaskId: previousTaskId);
    if (_generations[entry.id] != gen) return;
    await _removeFile(entry, expectedGeneration: gen);
  }

  Future<void> _removeFile(ReflectCatalogEntry entry, {int? expectedGeneration}) async {
    final file = File(await pathFor(entry));
    if (expectedGeneration != null && _generations[entry.id] != expectedGeneration) {
      return;
    }
    if (await file.exists()) await file.delete();
    if (expectedGeneration != null && _generations[entry.id] != expectedGeneration) {
      return;
    }
    final box = await _metadata();
    if (expectedGeneration != null && _generations[entry.id] != expectedGeneration) {
      return;
    }
    await box.delete(entry.id);
    if (expectedGeneration == null || _generations[entry.id] == expectedGeneration) {
      _set(entry.id, ReflectDownloadStatus.none);
    }
  }

  Future<void> _onUpdate(TaskUpdate update) async {
    if (update.task.group != group) return;
    final id = entryIdFromTaskId(update.task.taskId);
    final entry = ReflectModelCatalog.byId(id);
    if (entry == null) return;

    final expectedTaskId = _activeTaskIds[id];
    if (expectedTaskId == null || expectedTaskId != update.task.taskId) {
      return;
    }

    final gen = _generations[id] ?? 0;
    final current = statusOf(id);

    switch (update) {
      case TaskProgressUpdate(:final progress):
        if (current.state != ReflectDownloadState.downloading) return;
        if (progress >= 0 && progress <= 1) {
          _set(
            id,
            ReflectDownloadStatus(ReflectDownloadState.downloading, progress: progress),
          );
        }
      case TaskStatusUpdate(:final status):
        switch (status) {
          case TaskStatus.paused:
            if (current.state == ReflectDownloadState.notDownloaded ||
                current.state == ReflectDownloadState.downloaded) {
              return;
            }
            _set(id, ReflectDownloadStatus(ReflectDownloadState.paused, progress: current.progress));
            await _saveState(entry, ReflectDownloadState.paused, taskId: expectedTaskId);
            if (_generations[id] != gen) {
              _set(id, statusOf(id));
            }
          case TaskStatus.running || TaskStatus.enqueued:
            if (current.state == ReflectDownloadState.notDownloaded ||
                current.state == ReflectDownloadState.downloaded) {
              return;
            }
            _set(id, ReflectDownloadStatus(ReflectDownloadState.downloading, progress: current.progress));
          case TaskStatus.waitingToRetry:
            // Native retries are disabled (retries: 0), so treat any unexpected
            // waitingToRetry on an active task conservatively without reviving
            // canceled or paused tasks.
            if (current.state != ReflectDownloadState.downloading) return;
            _set(id, ReflectDownloadStatus(ReflectDownloadState.downloading, progress: current.progress));
          case TaskStatus.complete:
            await _verify(entry, gen: gen);
          case TaskStatus.canceled:
            _activeTaskIds.remove(id);
            _set(id, ReflectDownloadStatus.none);
          case TaskStatus.failed || TaskStatus.notFound:
            _activeTaskIds.remove(id);
            _set(id, const ReflectDownloadStatus(ReflectDownloadState.failed, errorKey: ReflectStrings.downloadFailed));
            await _saveState(entry, ReflectDownloadState.failed, clearTask: true);
        }
    }
  }

  /// Exposed for unit testing update race conditions.
  @visibleForTesting
  Future<void> handleTaskUpdateForTest(TaskUpdate update) => _onUpdate(update);

  /// Registers a task ID for unit testing without spawning a real download.
  @visibleForTesting
  void trackTaskForTest(String entryId, {required String taskId, ReflectDownloadState state = ReflectDownloadState.downloading, double progress = 0}) {
    final gen = _bumpGeneration(entryId);
    assert(gen >= 1);
    _activeTaskIds[entryId] = taskId;
    _set(entryId, ReflectDownloadStatus(state, progress: progress));
  }

  Future<void> _verify(ReflectCatalogEntry entry, {required int gen}) async {
    if (_generations[entry.id] != gen) return;
    _set(entry.id, const ReflectDownloadStatus(ReflectDownloadState.verifying, progress: 1));
    await _saveState(entry, ReflectDownloadState.verifying);
    if (_generations[entry.id] != gen) return;
    final path = await pathFor(entry);
    final ok = await compute(_sha256Matches, <String>[path, entry.sha256]);
    if (_generations[entry.id] != gen) return;
    _activeTaskIds.remove(entry.id);
    if (ok) {
      await _saveState(entry, ReflectDownloadState.downloaded, clearTask: true);
      if (_generations[entry.id] != gen) return;
      _set(entry.id, const ReflectDownloadStatus(ReflectDownloadState.downloaded, progress: 1));
    } else {
      final file = File(path);
      if (await file.exists()) await file.delete();
      await (await _metadata()).delete(entry.id);
      if (_generations[entry.id] != gen) return;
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
