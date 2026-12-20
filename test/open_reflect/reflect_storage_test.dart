import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/models/reflect_chat.dart';
import 'package:open_jot/app/core/services/hive_service.dart';
import 'package:open_jot/app/core/services/open_reflect/reflect_chat_repository.dart';
import 'package:path/path.dart' as p;

ReflectChatSession sessionFixture(
  String id, {
  String title = 'A chat',
  DateTime? updatedAt,
  String? mood,
  List<String> userTexts = const <String>['hello'],
}) {
  final t = updatedAt ?? DateTime(2026, 12, 1, 10);
  return ReflectChatSession(
    id: id,
    title: title,
    createdAt: t.subtract(const Duration(minutes: 5)),
    updatedAt: t,
    moodTag: mood,
    messages: <ReflectChatMessage>[
      for (var i = 0; i < userTexts.length; i++) ...<ReflectChatMessage>[
        ReflectChatMessage(
          id: '$id-u$i',
          role: ReflectRole.user,
          text: userTexts[i],
          createdAt: t,
        ),
        ReflectChatMessage(
          id: '$id-a$i',
          role: ReflectRole.assistant,
          text: 'reply $i',
          createdAt: t,
        ),
      ],
    ],
  );
}

Future<HiveService> bootFreshService() async {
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

  setUp(() async {
    Get.testMode = true;
    sandboxRoot = await Directory.systemTemp.createTemp('openjot_reflect_');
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

  test('adapters round-trip every field', () async {
    final hive = await bootFreshService();
    final original = sessionFixture('s1', mood: 'Reflective').copyWith(
      crisisLocked: true,
      moodClassifiedAtUserTurns: 4,
      titleSummarizedAtUserTurns: 2,
      messages: <ReflectChatMessage>[
        ReflectChatMessage(
          id: 'm1',
          role: ReflectRole.support,
          text: 'card',
          createdAt: DateTime(2026, 12, 2),
          crisisTrack: 1,
        ),
      ],
    );
    await hive.reflectChatsBox!.put(original.id, original);
    await Hive.close();

    final reopened = await bootFreshService();
    final got = reopened.reflectChatsBox!.get('s1')!;
    expect(got.title, original.title);
    expect(got.moodTag, 'Reflective');
    expect(got.crisisLocked, isTrue);
    expect(got.moodClassifiedAtUserTurns, 4);
    expect(got.titleSummarizedAtUserTurns, 2);
    expect(got.updatedAt, original.updatedAt);
    expect(got.messages.single.role, ReflectRole.support);
    expect(got.messages.single.crisisTrack, 1);
  });

  test('model metadata adapter round-trips', () async {
    await bootFreshService();
    final box = await Hive.openBox<ReflectModelInfo>(AppConstants.reflectModelsBoxName);
    await box.put(
      'qwen',
      const ReflectModelInfo(
        id: 'qwen',
        kind: 'llm',
        fileName: 'q.gguf',
        sizeBytes: 123,
        sha256: 'abc',
        state: 'downloaded',
        taskId: 't1',
      ),
    );
    await Hive.close();
    Hive.init(docsDir.path);
    final again = await Hive.openBox<ReflectModelInfo>(AppConstants.reflectModelsBoxName);
    final m = again.get('qwen')!;
    expect(m.fileName, 'q.gguf');
    expect(m.sizeBytes, 123);
    expect(m.state, 'downloaded');
    expect(m.taskId, 't1');
  });

  group('repository', () {
    test('sorting, search, delete, auto-delete', () async {
      final hive = await bootFreshService();
      final repo = ReflectChatRepository(() => hive.reflectChatsBox);
      await repo.save(sessionFixture('old', title: 'Exam week',
          updatedAt: DateTime(2026, 8, 1), userTexts: <String>['so stressed']));
      await repo.save(sessionFixture('new', title: 'Sunday',
          updatedAt: DateTime(2026, 12, 10), mood: 'Grateful',
          userTexts: <String>['lovely walk with amma']));

      expect(repo.all().map((s) => s.id), <String>['new', 'old']);
      expect(repo.search('exam').single.id, 'old');
      expect(repo.search('AMMA').single.id, 'new', reason: 'message text');
      expect(repo.search('grateful').single.id, 'new', reason: 'mood tag');
      expect(repo.search('').length, 2);

      expect(await repo.deleteOlderThan(0, now: DateTime(2026, 12, 11)), 0,
          reason: 'never');
      expect(await repo.deleteOlderThan(30, now: DateTime(2026, 12, 11)), 1);
      expect(repo.all().single.id, 'new');

      await repo.delete('new');
      expect(repo.all(), isEmpty);
    });

    test('support card text is not searchable', () async {
      final hive = await bootFreshService();
      final repo = ReflectChatRepository(() => hive.reflectChatsBox);
      await repo.save(sessionFixture('s').copyWith(messages: <ReflectChatMessage>[
        ReflectChatMessage(
          id: 'c',
          role: ReflectRole.support,
          text: 'helpline',
          createdAt: DateTime(2026, 12, 1),
        ),
      ]));
      expect(repo.search('helpline'), isEmpty);
    });

    test('temporary chat never touches Hive', () async {
      final hive = await bootFreshService();
      final temp = TempChatStore()..put(sessionFixture('tmp'));
      expect(temp.session, isNotNull);
      expect(hive.reflectChatsBox!.isEmpty, isTrue);
      temp.clear();
      expect(temp.session, isNull);
    });
  });

  group('encryption follows the journals box', () {
    test('chats survive enable, lock/unlock and disable of database encryption',
        () async {
      final hive = await bootFreshService();
      await hive.setFirstLaunch(false);
      await hive.reflectChatsBox!.put('s1', sessionFixture('s1', title: 'private'));

      final dek = await hive.enableDatabaseEncryption(masterPassword: 'Pass#2026word');
      expect(hive.reflectChatsBox!.get('s1')!.title, 'private');

      final raw = File(p.join(docsDir.path,
              '${AppConstants.reflectChatsBoxName}${AppConstants.hiveExtension}'))
          .readAsBytesSync();
      expect(String.fromCharCodes(raw).contains('private'), isFalse,
          reason: 'chat text must not be readable on disk once encrypted');

      await hive.lockJournalsBox();
      expect(hive.reflectChatsBox, isNull, reason: 'locked with journals');

      await hive.unlockJournalsBox(dek, runGC: false);
      expect(hive.reflectChatsBox!.get('s1')!.title, 'private');

      await hive.disableDatabaseEncryption(masterPassword: 'Pass#2026word');
      expect(hive.reflectChatsBox!.get('s1')!.title, 'private');
    });

    test('interrupted key switch is finished on next open, nothing lost',
        () async {
      final hive = await bootFreshService();
      await hive.setFirstLaunch(false);
      await hive.reflectChatsBox!.put('s1', sessionFixture('s1', title: 'kept'));
      final dek = await hive.enableDatabaseEncryption(masterPassword: 'Pass#2026word');
      await Hive.close();

      // Simulate a crash after journals were re-keyed but before chats were:
      // write the chats file back in plain form.
      Hive.init(docsDir.path);
      await Hive.deleteBoxFromDisk(AppConstants.reflectChatsBoxName);
      final plain = await Hive.openBox<ReflectChatSession>(AppConstants.reflectChatsBoxName);
      await plain.put('s1', sessionFixture('s1', title: 'kept'));
      await Hive.close();

      final reopened = await bootFreshService();
      await reopened.unlockJournalsBox(dek, runGC: false);
      expect(reopened.reflectChatsBox!.get('s1')!.title, 'kept');
      final raw = File(p.join(docsDir.path,
              '${AppConstants.reflectChatsBoxName}${AppConstants.hiveExtension}'))
          .readAsBytesSync();
      expect(String.fromCharCodes(raw).contains('kept'), isFalse,
          reason: 'plain leftover is re-encrypted');
    });
  });
}
