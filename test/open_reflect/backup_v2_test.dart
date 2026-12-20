import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/models/journal_entry.dart';
import 'package:open_jot/app/core/services/hive_service.dart';
import 'package:path/path.dart' as p;

import 'reflect_storage_test.dart' show sessionFixture, bootFreshService;

JournalEntry entryFixture(String id) => JournalEntry(
      id: id,
      content: quill.Document.fromJson(<dynamic>[
        <String, dynamic>{'insert': 'entry $id\n'},
      ]),
      createdAt: DateTime(2026, 11, 1),
      moodIndex: 3,
    );

Archive readZip(File f) => ZipDecoder().decodeBytes(f.readAsBytesSync());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory sandboxRoot;
  late Directory docsDir;
  late Directory tempDir;

  Future<void> wipeDevice() async {
    await Hive.close();
    if (Get.isRegistered<HiveService>()) {
      await Get.delete<HiveService>(force: true);
    }
    await docsDir.delete(recursive: true);
    await tempDir.delete(recursive: true);
    docsDir.createSync(recursive: true);
    tempDir.createSync(recursive: true);
  }

  setUp(() async {
    Get.testMode = true;
    sandboxRoot = await Directory.systemTemp.createTemp('openjot_backup_v2_');
    docsDir = Directory(p.join(sandboxRoot.path, 'docs'))..createSync(recursive: true);
    tempDir = Directory(p.join(sandboxRoot.path, 'tmp'))..createSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathChannel, (call) async {
      return call.method == 'getApplicationDocumentsDirectory'
          ? docsDir.path
          : tempDir.path;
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

  test('backup includes chat history, version 2.0.0, and restores it', () async {
    final hive = await bootFreshService();
    await hive.setFirstLaunch(false);
    await hive.addJournalEntry(entryFixture('e1'));
    await hive.reflectChatsBox!
        .put('c1', sessionFixture('c1', title: 'Exam week', mood: 'Stressed'));
    await hive.setOpenReflectEnabled(true);
    await hive.setOpenReflectTrustedContact('+91 98450 12345');

    final archive = await hive.createBackupArchiveFile();
    final saved = await archive!.copy(p.join(sandboxRoot.path, 'b.zip'));
    final zip = readZip(saved);
    expect(zip.findFile('openreflect_chats.hive'), isNotNull);
    final manifest = jsonDecode(
        utf8.decode(zip.findFile('media_manifest.json')!.content as List<int>));
    expect(manifest['version'], AppConstants.backupFormatVersion);

    await wipeDevice();
    final target = await bootFreshService();
    expect(await target.restoreFromBackupFile(saved), isTrue);

    final chat = target.reflectChatsBox!.get('c1')!;
    expect(chat.title, 'Exam week');
    expect(chat.moodTag, 'Stressed');
    expect(chat.messages, hasLength(2));
    expect(target.journalsBox.get('e1'), isNotNull);
    expect(target.openReflectEnabled, isTrue, reason: 'portable setting');
    expect(target.openReflectTrustedContact, isNull,
        reason: 'trusted contact never leaves the phone');
  });

  test('no chats -> no chat file in the backup', () async {
    final hive = await bootFreshService();
    await hive.setFirstLaunch(false);
    await hive.addJournalEntry(entryFixture('e1'));
    final archive = await hive.createBackupArchiveFile();
    expect(readZip(archive!).findFile('openreflect_chats.hive'), isNull);
  });

  test('old backup without chats keeps this phone\'s chats', () async {
    // An older backup: journals + settings only.
    final source = await bootFreshService();
    await source.setFirstLaunch(false);
    await source.addJournalEntry(entryFixture('old-entry'));
    final oldArchive = await source.createBackupArchiveFile();
    final saved = await oldArchive!.copy(p.join(sandboxRoot.path, 'old.zip'));
    expect(readZip(saved).findFile('openreflect_chats.hive'), isNull);

    await wipeDevice();
    final target = await bootFreshService();
    await target.setFirstLaunch(false);
    await target.reflectChatsBox!.put('mine', sessionFixture('mine', title: 'Mine'));

    expect(await target.restoreFromBackupFile(saved), isTrue);
    expect(target.journalsBox.get('old-entry'), isNotNull);
    expect(target.reflectChatsBox!.get('mine')!.title, 'Mine');
  });

  test('old backup restored over an encrypted phone keeps the chats readable',
      () async {
    final source = await bootFreshService();
    await source.setFirstLaunch(false);
    await source.addJournalEntry(entryFixture('old-entry'));
    final saved = await (await source.createBackupArchiveFile())!
        .copy(p.join(sandboxRoot.path, 'old.zip'));

    await wipeDevice();
    final target = await bootFreshService();
    await target.setFirstLaunch(false);
    await target.reflectChatsBox!.put('mine', sessionFixture('mine', title: 'Mine'));
    await target.enableDatabaseEncryption(masterPassword: 'Pass#2026word');

    expect(await target.restoreFromBackupFile(saved), isTrue);
    expect(target.reflectChatsBox!.get('mine')!.title, 'Mine');
    final leftovers = docsDir
        .listSync()
        .map((f) => p.basename(f.path))
        .where((n) => n.contains('restore_keep'));
    expect(leftovers, isEmpty);
  });

  test('backup taken while encrypted still contains readable chats', () async {
    final hive = await bootFreshService();
    await hive.setFirstLaunch(false);
    await hive.reflectChatsBox!.put('c1', sessionFixture('c1', title: 'Enc'));
    await hive.enableDatabaseEncryption(masterPassword: 'Pass#2026word');
    final saved = await (await hive.createBackupArchiveFile())!
        .copy(p.join(sandboxRoot.path, 'enc.zip'));

    await wipeDevice();
    final target = await bootFreshService();
    expect(await target.restoreFromBackupFile(saved), isTrue);
    expect(target.reflectChatsBox!.get('c1')!.title, 'Enc');
  });
}
