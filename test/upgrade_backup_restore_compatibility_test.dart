import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:latlong2/latlong.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/hive/hive_adapters.dart';
import 'package:open_jot/app/core/models/journal_entry.dart';
import 'package:open_jot/app/core/services/crypto_service.dart';
import 'package:open_jot/app/core/services/hive_service.dart';
import 'package:open_jot/app/utils/mood_helper.dart';
import 'package:path/path.dart' as p;
import 'package:pointycastle/api.dart' show InvalidCipherTextException;

/// Simulates a pre-2.0.0 `RecordedAudio` adapter that only wrote 4 fields
/// (`path`, `name`, `duration`, `isShared`), omitting field 4 (`isMusic`).
class _LegacyRecordedAudioAdapter extends TypeAdapter<RecordedAudio> {
  @override
  final int typeId = 1;

  @override
  RecordedAudio read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return RecordedAudio(
      path: fields[0] as String,
      name: fields[1] as String,
      duration: fields[2] as Duration,
      isShared: fields[3] as bool? ?? false,
    );
  }

  @override
  void write(BinaryWriter writer, RecordedAudio obj) {
    writer
      ..writeByte(4)
      ..writeByte(0)
      ..write(obj.path)
      ..writeByte(1)
      ..write(obj.name)
      ..writeByte(2)
      ..write(obj.duration)
      ..writeByte(3)
      ..write(obj.isShared);
  }
}

quill.Document _docWithText(String text) {
  return quill.Document.fromJson([
    {'insert': '$text\n'},
  ]);
}

Future<HiveService> _bootFreshService() async {
  if (Get.isRegistered<HiveService>()) {
    await Get.delete<HiveService>(force: true);
  }
  final service = HiveService();
  Get.put<HiveService>(service);
  await service.init(runGC: false);
  return service;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory sandboxRoot;
  late Directory docsDir;
  late Directory tempDir;

  Future<void> resetSandbox() async {
    await Hive.close();
    if (Get.isRegistered<HiveService>()) {
      await Get.delete<HiveService>(force: true);
    }
    if (await docsDir.exists()) {
      await docsDir.delete(recursive: true);
    }
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
    docsDir = Directory(p.join(sandboxRoot.path, 'docs'))..createSync(recursive: true);
    tempDir = Directory(p.join(sandboxRoot.path, 'tmp'))..createSync(recursive: true);
  }

  void _registerAllCurrentAdaptersForSeed() {
    if (!Hive.isAdapterRegistered(0)) Hive.registerAdapter(JournalEntryAdapter());
    if (!Hive.isAdapterRegistered(1)) Hive.registerAdapter(RecordedAudioAdapter());
    if (!Hive.isAdapterRegistered(2)) Hive.registerAdapter(CapturedPhotoAdapter());
    if (!Hive.isAdapterRegistered(3)) Hive.registerAdapter(SelectedLocationAdapter());
    if (!Hive.isAdapterRegistered(4)) Hive.registerAdapter(LatLngAdapter());
    if (!Hive.isAdapterRegistered(5)) Hive.registerAdapter(XFileAdapter());
    if (!Hive.isAdapterRegistered(6)) Hive.registerAdapter(DocumentAdapter());
    if (!Hive.isAdapterRegistered(7)) Hive.registerAdapter(AssetEntityAdapter());
    if (!Hive.isAdapterRegistered(8)) Hive.registerAdapter(DurationAdapter());
  }

  setUp(() async {
    Get.testMode = true;
    sandboxRoot = await Directory.systemTemp.createTemp('openjot_compat_');
    docsDir = Directory(p.join(sandboxRoot.path, 'docs'))..createSync(recursive: true);
    tempDir = Directory(p.join(sandboxRoot.path, 'tmp'))..createSync(recursive: true);

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async {
      switch (call.method) {
        case 'getApplicationDocumentsDirectory':
          return docsDir.path;
        case 'getTemporaryDirectory':
        case 'getApplicationCacheDirectory':
          return tempDir.path;
        default:
          return tempDir.path;
      }
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, null);
    await Hive.close();
    if (Get.isRegistered<HiveService>()) {
      await Get.delete<HiveService>(force: true);
    }
    if (await sandboxRoot.exists()) {
      await sandboxRoot.delete(recursive: true);
    }
  });

  group('Old user upgrade & schema migration safety', () {
    test('reads legacy 4-field RecordedAudio binaries cleanly with isMusic defaulting false', () async {
      Hive.init(docsDir.path);
      if (!Hive.isAdapterRegistered(8)) Hive.registerAdapter(DurationAdapter());
      Hive.registerAdapter(_LegacyRecordedAudioAdapter(), override: true);

      final seedBox = await Hive.openBox<RecordedAudio>('legacy_audio_box');
      await seedBox.put(
        'voice',
        RecordedAudio(
          path: '/old/OpenJot_recording_1.m4a',
          name: 'OpenJot recording (10:00 AM)',
          duration: const Duration(seconds: 18),
          isShared: false,
        ),
      );
      await seedBox.put(
        'shared',
        RecordedAudio(
          path: '/old/song.mp3',
          name: 'Shared Audio (song)',
          duration: const Duration(seconds: 95),
          isShared: true,
        ),
      );
      await seedBox.close();

      Hive.registerAdapter(RecordedAudioAdapter(), override: true);
      final readBox = await Hive.openBox<RecordedAudio>('legacy_audio_box');
      final voice = readBox.get('voice')!;
      final shared = readBox.get('shared')!;

      expect(voice.isMusic, isFalse);
      expect(voice.isVoiceRecording, isTrue);
      expect(voice.duration, equals(const Duration(seconds: 18)));
      expect(shared.isShared, isTrue);
      expect(shared.isMusic, isFalse);
      await readBox.close();
    });

    test('upgrades v1.0.0 user database (5 moods, reminderTime, lock PIN, root media) intact', () async {
      Hive.init(docsDir.path);
      _registerAllCurrentAdaptersForSeed();

      final mediaRootFile = File(p.join(docsDir.path, 'OpenJot_image_legacy.jpg'))
        ..writeAsBytesSync([1, 2, 3, 4, 5]);
      final recMediaDir = Directory(p.join(docsDir.path, 'media'))..createSync();
      File(p.join(recMediaDir.path, 'OpenJot_recording_legacy.m4a'))
        ..writeAsBytesSync([9, 8, 7, 6]);

      final sBox = await Hive.openBox(AppConstants.settingsBoxName);
      await sBox.put(AppConstants.isFirstLaunchKey, false);
      await sBox.put(AppConstants.themeKey, 'Dark');
      await sBox.put(AppConstants.dailyReminderKey, true);
      await sBox.put(AppConstants.reminderTimeKey, '21:15');
      await sBox.put(AppConstants.appLockEnabledKey, true);
      await sBox.put(AppConstants.appLockPinKey, '4321');
      await sBox.close();

      final jBox = await Hive.openBox<JournalEntry>(AppConstants.journalsBoxName);
      for (var m = 0; m < 5; m++) {
        await jBox.put(
          'e$m',
          JournalEntry(
            id: 'e$m',
            content: _docWithText('v1 entry $m'),
            createdAt: DateTime(2025, 1, m + 1),
            moodIndex: m,
            isBookmarked: m == 2,
            cameraPhotos: m == 0
                ? [
                    CapturedPhoto(
                      file: XFile('/old/v1/cache/OpenJot_image_legacy.jpg'),
                      name: 'OpenJot_image_legacy.jpg',
                    ),
                  ]
                : const [],
            recordings: m == 1
                ? [
                    RecordedAudio(
                      path: '/old/v1/path/OpenJot_recording_legacy.m4a',
                      name: 'OpenJot recording (9:00 PM)',
                      duration: const Duration(seconds: 12),
                      isShared: false,
                    ),
                  ]
                : const [],
          ),
        );
      }
      await jBox.close();

      final hive = await _bootFreshService();

      expect(hive.isFirstLaunch, isFalse);
      expect(hive.theme, equals('Dark'));
      expect(hive.shouldShowAppLock, isTrue);
      expect(hive.appLockPin, equals('4321'));
      expect(hive.pitchBlack, isFalse);
      expect(hive.purpleTint, isTrue);
      expect(hive.reminderTimes, equals([const TimeOfDay(hour: 21, minute: 15)]));
      expect(hive.settingsBox.get('mood_schema_version'), equals(2));

      // v1.0.0 5-mood mapping -> 7-mood order: 0->0, 1->1, 2->3, 3->5, 4->6
      expect(hive.journalsBox.get('e0')!.moodIndex, equals(0));
      expect(hive.journalsBox.get('e1')!.moodIndex, equals(1));
      expect(hive.journalsBox.get('e2')!.moodIndex, equals(3));
      expect(hive.journalsBox.get('e3')!.moodIndex, equals(5));
      expect(hive.journalsBox.get('e4')!.moodIndex, equals(6));
      expect(hive.journalsBox.get('e2')!.isBookmarked, isTrue);

      // Media path sanitized from root / old device path into persistentMediaDir/media
      final expectedPhoto = p.join(docsDir.path, 'media', 'OpenJot_image_legacy.jpg');
      expect(hive.journalsBox.get('e0')!.cameraPhotos.single.file.path, equals(expectedPhoto));
      expect(File(expectedPhoto).readAsBytesSync(), equals([1, 2, 3, 4, 5]));
      expect(mediaRootFile.existsSync(), isFalse);

      final expectedRec = p.join(docsDir.path, 'media', 'OpenJot_recording_legacy.m4a');
      expect(hive.journalsBox.get('e1')!.recordings.single.path, equals(expectedRec));
      expect(hive.journalsBox.get('e1')!.recordings.single.isVoiceRecording, isTrue);
    });

    test('upgrades v1.1.0 user database (7-mood old order) accurately and cleans old flags', () async {
      Hive.init(docsDir.path);
      _registerAllCurrentAdaptersForSeed();

      final sBox = await Hive.openBox(AppConstants.settingsBoxName);
      await sBox.put(AppConstants.isFirstLaunchKey, false);
      await sBox.put('hasMigratedMoodsTo7', true);
      await sBox.put('hasMigratedMoodsTo7_v2', true);
      await sBox.put(AppConstants.pitchBlackKey, true);
      await sBox.put(AppConstants.autoDeleteDraftsKey, 30);
      await sBox.close();

      final jBox = await Hive.openBox<JournalEntry>(AppConstants.journalsBoxName);
      for (var m = 0; m < 7; m++) {
        await jBox.put(
          'v11_$m',
          JournalEntry(
            id: 'v11_$m',
            content: _docWithText('v1.1 entry $m'),
            createdAt: DateTime(2025, 2, m + 1),
            moodIndex: m,
          ),
        );
      }
      await jBox.close();

      final hive = await _bootFreshService();
      // v1.1.0 swaps 1<->2 and 4<->5; 0, 3, 6 unchanged
      expect(
        List.generate(7, (m) => hive.journalsBox.get('v11_$m')!.moodIndex),
        equals([0, 2, 1, 3, 5, 4, 6]),
      );
      expect(hive.settingsBox.get('mood_schema_version'), equals(2));
      expect(hive.settingsBox.containsKey('hasMigratedMoodsTo7'), isFalse);
      expect(hive.pitchBlack, isTrue);
      expect(hive.autoDeleteDraftsDays, equals(30));
    });

    test('upgrades fresh-install v1.2.0 user WITHOUT corrupting 7-mood indices (2, 3, 4)', () async {
      // Simulate fresh v1.2.0 install where journalsBox started empty (so v1.2.0 omitted
      // saving mood_schema_version, but wrote reminder_schema_version = 1) and later added entries 2, 3, 4.
      Hive.init(docsDir.path);
      _registerAllCurrentAdaptersForSeed();

      final sBox = await Hive.openBox(AppConstants.settingsBoxName);
      await sBox.put(AppConstants.isFirstLaunchKey, false);
      await sBox.put(AppConstants.reminderSchemaVersionKey, 1);
      await sBox.put(AppConstants.hideHomeStatsKey, true);
      await sBox.close();

      final jBox = await Hive.openBox<JournalEntry>(AppConstants.journalsBoxName);
      for (final m in [2, 3, 4]) {
        await jBox.put(
          'v12_$m',
          JournalEntry(
            id: 'v12_$m',
            content: _docWithText('v1.2 entry $m'),
            createdAt: DateTime(2025, 6, m + 1),
            moodIndex: m,
            recordings: m == 3
                ? [
                    RecordedAudio(
                      path: p.join(docsDir.path, 'media', 'song.mp3'),
                      name: 'Shared Track',
                      duration: const Duration(minutes: 2),
                      isShared: true,
                    ),
                    RecordedAudio(
                      path: p.join(docsDir.path, 'media', 'OpenJot_recording_v12.m4a'),
                      name: 'OpenJot recording (5:00 PM)',
                      duration: const Duration(seconds: 25),
                      isShared: false,
                    ),
                  ]
                : const [],
          ),
        );
      }
      await jBox.close();

      final hive = await _bootFreshService();

      expect(hive.settingsBox.get('mood_schema_version'), equals(2));
      expect(hive.hideHomeStats, isTrue);
      // Mood indices 2, 3, 4 MUST remain untouched (NOT shifted to 3, 5, 6)!
      expect(hive.journalsBox.get('v12_2')!.moodIndex, equals(2));
      expect(hive.journalsBox.get('v12_3')!.moodIndex, equals(3));
      expect(hive.journalsBox.get('v12_4')!.moodIndex, equals(4));

      // Audio kinds cleanly differentiated on v1.2.0 -> 2.0.0 upgrade
      final recs = hive.journalsBox.get('v12_3')!.recordings;
      expect(recs[0].isMusic, isTrue);
      expect(recs[0].isVoiceRecording, isFalse);
      expect(recs[1].isMusic, isFalse);
      expect(recs[1].isVoiceRecording, isTrue);
    });
  });

  group('Backup & Restore integrity across plain .zip, encrypted .openjot, and legacy formats', () {
    test('plain .zip backup & restore preserves all entries, moods, media, waveforms, palettes, and settings', () async {
      final hive = await _bootFreshService();
      await hive.setFirstLaunch(false);
      await hive.setTheme('Dark');
      await hive.setPitchBlack(true);
      await hive.setPurpleTint(false);
      await hive.setAutoDeleteDraftsDays(-1);
      await hive.setHideHomeStats(true);
      await hive.setHideInsightsStats(true);
      await hive.setLocaleCode('hi');
      await hive.setExcludedOnThisDayEntries(['entry-full']);
      await hive.setReminderTimes([const TimeOfDay(hour: 9, minute: 45)]);
      await hive.setCustomMoodPalettes({
        2: const MoodPalette(
          dark: '#112233',
          accent: '#223344',
          mid: '#334455',
          light: '#445566',
          veryLight: '#556677',
          name: 'Custom Ocean',
        ).toMap(),
      });
      await hive.setAppLock(true);
      await hive.setAppLockPin('8888');

      final mediaDir = Directory(p.join(docsDir.path, 'media'))..createSync(recursive: true);
      final photoFile = File(p.join(mediaDir.path, 'photo_one.jpg'))
        ..writeAsBytesSync([10, 20, 30, 40]);
      final voiceFile = File(p.join(mediaDir.path, 'OpenJot_recording_rec1.m4a'))
        ..writeAsBytesSync([50, 60, 70]);
      final musicFile = File(p.join(mediaDir.path, 'track_one.mp3'))
        ..writeAsBytesSync([80, 90, 100, 110]);

      await hive.settingsBox.put('audio_waveform_OpenJot_recording_rec1.m4a', [0.1, 0.5, 0.9]);

      await hive.addJournalEntry(
        JournalEntry(
          id: 'entry-full',
          content: _docWithText('Full featured memory'),
          createdAt: DateTime(2026, 3, 15, 14, 30),
          isBookmarked: true,
          isReflection: true,
          moodIndex: 2,
          location: SelectedLocation(
            coordinates: const LatLng(12.9716, 77.5946),
            link: 'https://osm.org/?mlat=12.9716&mlon=77.5946',
          ),
          cameraPhotos: [CapturedPhoto(file: XFile(photoFile.path), name: 'photo_one.jpg')],
          recordings: [
            RecordedAudio(
              path: voiceFile.path,
              name: 'OpenJot.rec.1',
              duration: const Duration(seconds: 42),
              isShared: false,
              isMusic: false,
            ),
            RecordedAudio(
              path: musicFile.path,
              name: 'Favorite Song',
              duration: const Duration(seconds: 185),
              isShared: false,
              isMusic: true,
            ),
          ],
          isDraft: true,
          tags: const ['gratitude', 'travel'],
          useRtl: true,
        ),
      );

      final archive = await hive.createBackupArchiveFile();
      expect(archive, isNotNull);
      expect(archive!.path.endsWith('.zip'), isTrue);
      final copiedBackup = File(p.join(sandboxRoot.path, 'saved_backup.zip'));
      await archive.copy(copiedBackup.path);
      await archive.delete();

      // Simulate fresh install / wiped device and restore
      await resetSandbox();
      final targetHive = await _bootFreshService();
      expect(targetHive.journalsBox.isEmpty, isTrue);

      final restored = await targetHive.restoreFromBackupFile(copiedBackup);
      expect(restored, isTrue);

      expect(targetHive.isFirstLaunch, isFalse);
      expect(targetHive.theme, equals('Dark'));
      expect(targetHive.pitchBlack, isTrue);
      expect(targetHive.purpleTint, isFalse);
      expect(targetHive.autoDeleteDraftsDays, equals(-1));
      expect(targetHive.hideHomeStats, isTrue);
      expect(targetHive.hideInsightsStats, isTrue);
      expect(targetHive.localeCode, equals('hi'));
      expect(targetHive.excludedOnThisDayEntries, equals(['entry-full']));
      expect(targetHive.reminderTimes, equals([const TimeOfDay(hour: 9, minute: 45)]));
      expect(targetHive.customMoodPalettes?[2]?['accent'], equals('#223344'));
      expect(targetHive.customMoodPalettes?[2]?['dark'], equals('#112233'));
      // Non-portable device lock keys must not leak across backups
      expect(targetHive.appLockEnabled, isFalse);
      expect(targetHive.appLockPin, isNull);

      final restoredEntry = targetHive.journalsBox.get('entry-full')!;
      expect(restoredEntry.content.toPlainText().trim(), equals('Full featured memory'));
      expect(restoredEntry.moodIndex, equals(2));
      expect(restoredEntry.isBookmarked, isTrue);
      expect(restoredEntry.isReflection, isTrue);
      expect(restoredEntry.isDraft, isTrue);
      expect(restoredEntry.useRtl, isTrue);
      expect(restoredEntry.tags, equals(['gratitude', 'travel']));
      expect(restoredEntry.location!.coordinates.latitude, closeTo(12.9716, 0.0001));

      expect(restoredEntry.cameraPhotos, hasLength(1));
      expect(
        File(restoredEntry.cameraPhotos.single.file.path).readAsBytesSync(),
        equals([10, 20, 30, 40]),
      );

      expect(restoredEntry.recordings, hasLength(2));
      expect(restoredEntry.recordings[0].isVoiceRecording, isTrue);
      expect(restoredEntry.recordings[0].duration, equals(const Duration(seconds: 42)));
      expect(File(restoredEntry.recordings[0].path).readAsBytesSync(), equals([50, 60, 70]));
      expect(restoredEntry.recordings[1].isMusic, isTrue);
      expect(restoredEntry.recordings[1].isVoiceRecording, isFalse);

      final wfKey = 'audio_waveform_${p.basename(restoredEntry.recordings[0].path)}';
      expect(targetHive.settingsBox.get(wfKey), equals([0.1, 0.5, 0.9]));

      // Second backup roundtrip must keep filename prefix stable (no entry-full-entry-full-)
      final secondArchive = await targetHive.createBackupArchiveFile();
      expect(secondArchive, isNotNull);
      expect(
        p.basename(restoredEntry.cameraPhotos.single.file.path),
        equals('entry-full-photo_one.jpg'),
      );
      await secondArchive!.delete();
    });

    test('.openjot encrypted backup & restore handles password verification and keeps encrypted target DB locked with target DEK', () async {
      final sourceHive = await _bootFreshService();
      await sourceHive.setFirstLaunch(false);
      await sourceHive.enableDatabaseEncryption(masterPassword: 'SourceDbPassword#1');

      final mediaDir = Directory(p.join(docsDir.path, 'media'))..createSync(recursive: true);
      final photoFile = File(p.join(mediaDir.path, 'secret_pic.jpg'))
        ..writeAsBytesSync([7, 7, 7, 9]);

      await sourceHive.addJournalEntry(
        JournalEntry(
          id: 'enc-1',
          content: _docWithText('Encrypted vault entry'),
          createdAt: DateTime(2026, 5, 1),
          moodIndex: 5,
          cameraPhotos: [CapturedPhoto(file: XFile(photoFile.path), name: 'secret_pic.jpg')],
        ),
      );

      final encArchive = await sourceHive.createBackupArchiveFile(
        encryptionPassword: 'BackupExportPass#2026',
      );
      expect(encArchive, isNotNull);
      expect(encArchive!.path.endsWith(AppConstants.encryptedBackupFileExtension), isTrue);
      expect(
        CryptoService.isEncryptedHeaderPrefix(encArchive.readAsBytesSync().sublist(0, 16)),
        isTrue,
      );
      final savedOpenJot = File(p.join(sandboxRoot.path, 'vault.openjot'));
      await encArchive.copy(savedOpenJot.path);
      await encArchive.delete();

      // Target device already has its own database encryption enabled
      await resetSandbox();
      final targetHive = await _bootFreshService();
      await targetHive.enableDatabaseEncryption(masterPassword: 'TargetDevicePass#2');
      await targetHive.addJournalEntry(
        JournalEntry(
          id: 'dummy-old',
          content: _docWithText('Old local entry'),
          createdAt: DateTime(2026, 4, 1),
          moodIndex: 0,
        ),
      );

      var promptCalls = 0;
      String? lastErrorPrompt;
      final restored = await targetHive.restoreFromBackupFile(
        savedOpenJot,
        onRequestBackupPassword: ({String? initialError}) async {
          promptCalls++;
          lastErrorPrompt = initialError;
          // Reject wrong password on 1st attempt, supply correct on 2nd attempt
          return promptCalls == 1 ? 'WrongPass!' : 'BackupExportPass#2026';
        },
      );

      expect(restored, isTrue);
      expect(promptCalls, equals(2));
      expect(lastErrorPrompt, isNotNull);
      expect(targetHive.dbEncryptionEnabled, isTrue);
      expect(targetHive.journalsBox.get('enc-1')!.content.toPlainText().trim(), equals('Encrypted vault entry'));
      expect(targetHive.journalsBox.get('enc-1')!.moodIndex, equals(5));
      expect(targetHive.journalsBox.get('dummy-old'), isNull);
      expect(
        File(targetHive.journalsBox.get('enc-1')!.cameraPhotos.single.file.path).readAsBytesSync(),
        equals([7, 7, 7, 9]),
      );

      // Verify restored DB on disk is STILL encrypted under TargetDevicePass#2 (not source key or plaintext)
      await targetHive.lockJournalsBox();
      final encryptedHiveBytes = File(
        p.join(docsDir.path, '${AppConstants.journalsBoxName}${AppConstants.hiveExtension}'),
      ).readAsBytesSync();
      expect(
        String.fromCharCodes(encryptedHiveBytes),
        isNot(contains('Encrypted vault entry')),
      );
      await expectLater(
        () => CryptoService.unwrapDekWithPassword(
          password: 'SourceDbPassword#1',
          saltB64: targetHive.encryptionKdfSalt!,
          wrappedDekB64: targetHive.encryptionWrappedDek!,
          iterations: targetHive.encryptionKdfIterations,
        ),
        throwsA(isA<InvalidCipherTextException>()),
      );
      final targetDek = await CryptoService.unwrapDekWithPassword(
        password: 'TargetDevicePass#2',
        saltB64: targetHive.encryptionKdfSalt!,
        wrappedDekB64: targetHive.encryptionWrappedDek!,
        iterations: targetHive.encryptionKdfIterations,
      );
      await targetHive.unlockJournalsBox(targetDek, runGC: false);
      expect(targetHive.journalsBox.get('enc-1')!.moodIndex, equals(5));
      CryptoService.zeroBytes(targetDek);
    });

    test('restores legacy backup without media_manifest.json (v1 archive layout + v1.2.0 entries)', () async {
      // Seed legacy boxes into a staging folder and pack into a manifest-less zip
      final legacySeedDir = Directory(p.join(sandboxRoot.path, 'legacy_seed'))..createSync();
      Hive.init(legacySeedDir.path);
      _registerAllCurrentAdaptersForSeed();

      final sBox = await Hive.openBox(AppConstants.settingsBoxName);
      await sBox.put(AppConstants.isFirstLaunchKey, false);
      await sBox.put(AppConstants.themeKey, 'Light');
      await sBox.put('mood_schema_version', 2);
      await sBox.close();

      final jBox = await Hive.openBox<JournalEntry>(AppConstants.journalsBoxName);
      await jBox.put(
        'leg-1',
        JournalEntry(
          id: 'leg-1',
          content: _docWithText('Legacy manifest-less backup'),
          createdAt: DateTime(2024, 11, 20),
          moodIndex: 2,
          cameraPhotos: [
            CapturedPhoto(file: XFile('/old/phone/legacy_photo.jpg'), name: 'legacy_photo.jpg'),
          ],
          recordings: [
            RecordedAudio(
              path: '/old/phone/OpenJot_recording_old.m4a',
              name: 'OpenJot recording (legacy)',
              duration: const Duration(seconds: 9),
              isShared: false,
            ),
          ],
        ),
      );
      await jBox.close();
      await Hive.close();

      final camBytes = File(p.join(legacySeedDir.path, 'leg-1-legacy_photo.jpg'))
        ..writeAsBytesSync([21, 22, 23]);
      final recBytes = File(p.join(legacySeedDir.path, 'leg-1-OpenJot_recording_old.m4a'))
        ..writeAsBytesSync([31, 32, 33]);
      final extraSongBytes = File(p.join(legacySeedDir.path, 'leg-1-extra_track.mp3'))
        ..writeAsBytesSync([41, 42, 43]);

      final legacyZipPath = p.join(sandboxRoot.path, 'legacy_no_manifest.zip');
      await HiveService.createZipInIsolate(legacyZipPath, [
        (p.join(legacySeedDir.path, '${AppConstants.journalsBoxName}${AppConstants.hiveExtension}'),
         '${AppConstants.journalsBoxName}${AppConstants.hiveExtension}'),
        (p.join(legacySeedDir.path, '${AppConstants.settingsBoxName}${AppConstants.hiveExtension}'),
         '${AppConstants.settingsBoxName}${AppConstants.hiveExtension}'),
        (camBytes.path, 'media/leg-1-legacy_photo.jpg'),
        (recBytes.path, 'media/leg-1-OpenJot_recording_old.m4a'),
        (extraSongBytes.path, 'media/leg-1-extra_track.mp3'),
      ]);

      await resetSandbox();
      final hive = await _bootFreshService();
      final ok = await hive.restoreFromBackupFile(File(legacyZipPath));
      expect(ok, isTrue);

      expect(hive.theme, equals('Light'));
      final e = hive.journalsBox.get('leg-1')!;
      expect(e.moodIndex, equals(2));
      expect(e.cameraPhotos, hasLength(1));
      expect(File(e.cameraPhotos.single.file.path).readAsBytesSync(), equals([21, 22, 23]));
      expect(e.recordings, hasLength(2));
      expect(e.recordings[0].isVoiceRecording, isTrue);
      expect(File(e.recordings[0].path).readAsBytesSync(), equals([31, 32, 33]));
      expect(e.recordings[1].isMusic, isTrue);
      expect(File(e.recordings[1].path).readAsBytesSync(), equals([41, 42, 43]));

      await MoodHelper.reloadFromSettings();
    });
  });

  group('Voice recording sequential naming', () {
    test('increments OpenJot.rec number across entries, drafts, gaps, and edits', () async {
      final hive = await _bootFreshService();

      // Empty DB starts at 01
      expect(
        HiveService.resolveNextRecordingName(pendingRecordings: const []),
        equals('OpenJot.rec.01'),
      );

      // Existing entry with 01 + music track (music must not inflate voice count)
      await hive.addJournalEntry(
        JournalEntry(
          id: 'r1',
          content: _docWithText('First recording'),
          createdAt: DateTime(2026, 6, 1),
          recordings: [
            RecordedAudio(
              path: '/tmp/a.m4a',
              name: 'OpenJot.rec.01',
              duration: const Duration(seconds: 5),
            ),
            RecordedAudio(
              path: '/tmp/song.mp3',
              name: 'Song',
              duration: const Duration(seconds: 120),
              isMusic: true,
            ),
          ],
        ),
      );
      expect(
        HiveService.resolveNextRecordingName(pendingRecordings: const []),
        equals('OpenJot.rec.02'),
      );

      // Pending unsaved recordings inside the active composer also advance cleanly
      expect(
        HiveService.resolveNextRecordingName(
          pendingRecordings: [
            RecordedAudio(
              path: '/tmp/b.m4a',
              name: 'OpenJot.rec.02',
              duration: const Duration(seconds: 7),
            ),
          ],
        ),
        equals('OpenJot.rec.03'),
      );

      // Even if earlier recordings share duplicate legacy names ('OpenJot.rec.01') or gaps ('05')
      await hive.addJournalEntry(
        JournalEntry(
          id: 'r2',
          content: _docWithText('Second entry legacy duplicate name'),
          createdAt: DateTime(2026, 6, 2),
          recordings: [
            RecordedAudio(
              path: '/tmp/c.m4a',
              name: 'OpenJot.rec.01',
              duration: const Duration(seconds: 8),
            ),
          ],
        ),
      );
      expect(
        HiveService.resolveNextRecordingName(pendingRecordings: const []),
        equals('OpenJot.rec.03'),
      );

      await hive.addJournalEntry(
        JournalEntry(
          id: 'r3',
          content: _docWithText('Higher numbered gap'),
          createdAt: DateTime(2026, 6, 3),
          recordings: [
            RecordedAudio(
              path: '/tmp/d.m4a',
              name: 'OpenJot.rec.05',
              duration: const Duration(seconds: 8),
            ),
          ],
        ),
      );
      expect(
        HiveService.resolveNextRecordingName(pendingRecordings: const []),
        equals('OpenJot.rec.06'),
      );

      // Editing r1 ignores saved r1 copy and uses live pending list
      expect(
        HiveService.resolveNextRecordingName(
          pendingRecordings: [
            RecordedAudio(
              path: '/tmp/a.m4a',
              name: 'OpenJot.rec.01',
              duration: const Duration(seconds: 5),
            ),
          ],
          editingEntryId: 'r1',
        ),
        equals('OpenJot.rec.06'),
      );
    });
  });
}
