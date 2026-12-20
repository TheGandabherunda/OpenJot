import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/services/open_reflect/model_catalog.dart';
import 'package:open_jot/app/core/services/open_reflect/model_download_service.dart';

void main() {
  group('catalog', () {
    test('every model is a pinned on-demand download', () {
      final ids = <String>{};
      for (final m in ReflectModelCatalog.languageModels) {
        expect(ids.add(m.id), isTrue, reason: 'unique id ${m.id}');
        expect(m.url, startsWith('https://huggingface.co/'));
        expect(m.url, endsWith('/${m.fileName}'));
        expect(m.fileName, endsWith('.gguf'));
        expect(m.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(m.sizeBytes, greaterThan(100 * 1024 * 1024));
        expect(m.quant, anyOf('Q4_K_M', 'Q5_K_M'), reason: 'quantization floor');
        expect(m.licence, isNotEmpty);
        expect(m.chatTemplate, anyOf('llama3', 'chatml', 'chatml_kv', 'chatml_plain'));
      }
      expect(ReflectModelCatalog.languageModels.map((m) => m.family).toSet(),
          containsAll(<String>['LFM2.5', 'Qwen3.5', 'Qwen3', 'Llama 3.2']));
    });

    test('nothing is bundled: no model files or voice runtime in the app', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('.gguf')));
      expect(pubspec, isNot(contains('sherpa_onnx')));
      expect(pubspec, isNot(contains('.onnx')));
    });

    test('compact and balanced models are recommended by RAM tier', () {
      expect(ReflectModelCatalog.defaultFamily, 'LFM2.5');
      expect(ReflectModelCatalog.recommendedFor(2900), isNull, reason: '3 GB');
      expect(ReflectModelCatalog.recommendedFor(3700)!.id, 'qwen35-0.8b-q4km', reason: '4 GB');
      expect(ReflectModelCatalog.recommendedFor(5700)!.id, 'lfm25-1.2b-q4km', reason: '6 GB');
      expect(ReflectModelCatalog.recommendedFor(7600)!.id, 'qwen3-1.7b-q4km', reason: '8 GB');
      expect(ReflectModelCatalog.recommendedFor(11500)!.id, 'qwen3-4b-q4km', reason: '12 GB');
      expect(ReflectModelCatalog.recommendedFor(7600, family: 'LFM2.5')!.id, 'lfm25-1.2b-q4km');
      expect(ReflectModelCatalog.marketedRamGb(5700), 6);
    });

    test('compact recommended models are listed before legacy/manual alternatives', () {
      final families = ReflectModelCatalog.languageModels.map((m) => m.family).toList();
      final firstLlama = families.indexOf('Llama 3.2');
      expect(families.first, 'LFM2.5');
      expect(families, contains('Qwen3.5'));
      expect(families.sublist(firstLlama).every((f) => f == 'Llama 3.2'), isTrue);
      expect(ReflectModelCatalog.languageModels
          .where((m) => m.family == 'Qwen3')
          .every((m) => m.chatTemplate == 'chatml'), isTrue);
      expect(ReflectModelCatalog.byId('qwen35-0.8b-q4km')!.chatTemplate, 'chatml_kv');
      expect(ReflectModelCatalog.byId('lfm25-1.2b-q4km')!.chatTemplate, 'chatml_plain');
    });

    test('small models get the compact prompt', () {
      expect(ReflectModelCatalog.byId('qwen35-0.8b-q4km')!.isSmall, isTrue);
      expect(ReflectModelCatalog.byId('lfm25-1.2b-q4km')!.isSmall, isTrue);
      expect(ReflectModelCatalog.byId('qwen3-0.6b-q4km')!.isSmall, isTrue);
      expect(ReflectModelCatalog.byId('qwen3-1.7b-q4km')!.isSmall, isFalse);
      expect(ReflectModelCatalog.byId('qwen3-4b-q4km')!.isSmall, isFalse);
      expect(ReflectModelCatalog.byId('nope'), isNull);
    });
  });

  group('downloads', () {
    test('free-space check keeps a 500 MB margin and counts partial files', () {
      const gb = 1024 * 1024 * 1024;
      final tight = ModelDownloadService.checkStorage(freeBytes: 2 * gb, fileBytes: 2 * gb);
      expect(tight.enough, isFalse);
      expect(tight.neededBytes, 2 * gb + ModelDownloadService.safetyMarginBytes);

      final ok = ModelDownloadService.checkStorage(freeBytes: 3 * gb, fileBytes: 2 * gb);
      expect(ok.enough, isTrue);

      final resumed = ModelDownloadService.checkStorage(
          freeBytes: gb, fileBytes: 2 * gb, alreadyHave: (1.8 * gb).round());
      expect(resumed.enough, isTrue, reason: 'only the missing part is needed');
    });

    test('checksum verification accepts the right file and rejects a tampered one', () async {
      final dir = await Directory.systemTemp.createTemp('openjot_sha_');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/m.gguf');
      await file.writeAsBytes(List<int>.generate(3 * 1024 * 1024, (i) => i % 251));
      final good = sha256.convert(await file.readAsBytes()).toString();

      expect(await sha256MatchesForTest(file.path, good), isTrue);
      expect(await sha256MatchesForTest(file.path, good.toUpperCase()), isTrue);
      await file.writeAsBytes(<int>[1, 2, 3], mode: FileMode.append);
      expect(await sha256MatchesForTest(file.path, good), isFalse);
      expect(await sha256MatchesForTest('${dir.path}/missing.gguf', good), isFalse);
    });

    test('parses legacy and generation-scoped task IDs', () {
      expect(
        ModelDownloadService.entryIdFromTaskId('openreflect-qwen3-1.7b-q4km'),
        'qwen3-1.7b-q4km',
      );
      expect(
        ModelDownloadService.entryIdFromTaskId('openreflect-qwen3-1.7b-q4km#4'),
        'qwen3-1.7b-q4km',
      );
    });

    test('canceled or superseded download tasks ignore late progress and status updates',
        () async {
      final svc = ModelDownloadService();
      final entry = ReflectModelCatalog.byId('qwen3-0.6b-q4km')!;
      final activeTask = DownloadTask(
        taskId: ModelDownloadService.taskIdFor(entry.id, 2),
        url: entry.url,
        filename: entry.fileName,
        directory: ModelDownloadService.modelsDirName,
        baseDirectory: BaseDirectory.applicationSupport,
        group: ModelDownloadService.group,
      );
      final staleTask = DownloadTask(
        taskId: ModelDownloadService.taskIdFor(entry.id, 1),
        url: entry.url,
        filename: entry.fileName,
        directory: ModelDownloadService.modelsDirName,
        baseDirectory: BaseDirectory.applicationSupport,
        group: ModelDownloadService.group,
      );

      // Register generation 2 as active, send a progress update for it.
      svc.trackTaskForTest(entry.id, taskId: activeTask.taskId);
      await svc.handleTaskUpdateForTest(TaskProgressUpdate(activeTask, 0.4));
      expect(svc.statusOf(entry.id).state, ReflectDownloadState.downloading);
      expect(svc.statusOf(entry.id).progress, 0.4);

      // An older task (#1) cannot overwrite state or progress.
      await svc.handleTaskUpdateForTest(TaskProgressUpdate(staleTask, 0.9));
      await svc.handleTaskUpdateForTest(TaskStatusUpdate(staleTask, TaskStatus.paused));
      expect(svc.statusOf(entry.id).state, ReflectDownloadState.downloading);
      expect(svc.statusOf(entry.id).progress, 0.4);

      // Native cancellation resets state to none; subsequent late events from
      // either task ID must never resurrect downloading or paused states.
      await svc.handleTaskUpdateForTest(TaskStatusUpdate(activeTask, TaskStatus.canceled));
      expect(svc.statusOf(entry.id).state, ReflectDownloadState.notDownloaded);

      for (final lateStatus in <TaskStatus>[
        TaskStatus.running,
        TaskStatus.enqueued,
        TaskStatus.waitingToRetry,
        TaskStatus.paused,
      ]) {
        await svc.handleTaskUpdateForTest(TaskStatusUpdate(activeTask, lateStatus));
        expect(svc.statusOf(entry.id).state, ReflectDownloadState.notDownloaded);
      }
      await svc.handleTaskUpdateForTest(TaskProgressUpdate(activeTask, 0.75));
      expect(svc.statusOf(entry.id).state, ReflectDownloadState.notDownloaded);
    });
  });
}
