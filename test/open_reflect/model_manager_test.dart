import 'dart:io';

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
        expect(m.chatTemplate, anyOf('llama3', 'chatml'));
      }
      expect(ReflectModelCatalog.languageModels.map((m) => m.family).toSet(),
          containsAll(<String>['Llama 3.2', 'Qwen3']));
    });

    test('nothing is bundled: no model files or voice runtime in the app', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('.gguf')));
      expect(pubspec, isNot(contains('sherpa_onnx')));
      expect(pubspec, isNot(contains('.onnx')));
    });

    test('Qwen3 is the default on every RAM tier (phones report a little less than marketed)', () {
      expect(ReflectModelCatalog.defaultFamily, 'Qwen3');
      expect(ReflectModelCatalog.recommendedFor(2900), isNull, reason: '3 GB');
      expect(ReflectModelCatalog.recommendedFor(3700)!.id, 'qwen3-0.6b-q4km', reason: '4 GB');
      expect(ReflectModelCatalog.recommendedFor(5700)!.id, 'qwen3-1.7b-q4km', reason: '6 GB');
      expect(ReflectModelCatalog.recommendedFor(7600)!.id, 'qwen3-4b-q4km', reason: '8 GB');
      expect(ReflectModelCatalog.recommendedFor(11500)!.id, 'qwen3-4b-q4km', reason: '12 GB');
      for (final ram in <int>[3700, 5700, 7600, 11500, 15500]) {
        expect(ReflectModelCatalog.recommendedFor(ram)!.family, 'Qwen3', reason: '$ram MB');
      }
      expect(ReflectModelCatalog.marketedRamGb(5700), 6);
    });

    test('Qwen3 is the default: listed first, Llama only as manual options at the end', () {
      final families = ReflectModelCatalog.languageModels.map((m) => m.family).toList();
      final firstLlama = families.indexOf('Llama 3.2');
      expect(families.sublist(0, firstLlama).every((f) => f == 'Qwen3'), isTrue);
      expect(families.sublist(firstLlama).every((f) => f == 'Llama 3.2'), isTrue);
      expect(ReflectModelCatalog.languageModels
          .where((m) => m.family == 'Qwen3')
          .every((m) => m.chatTemplate == 'chatml'), isTrue);
    });

    test('small models get the compact prompt', () {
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
  });
}
