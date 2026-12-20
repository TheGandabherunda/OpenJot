import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:open_jot/app/core/services/open_reflect/device_capability_service.dart';
import 'package:open_jot/app/core/services/open_reflect/helpline_directory.dart';
import 'package:open_jot/app/core/services/open_reflect/llm_engine.dart';
import 'package:open_jot/app/core/services/open_reflect/model_download_service.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/model_manager_controller.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/open_reflect_controller.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/reflect_settings_controller.dart';
import 'package:open_jot/app/modules/open_reflect/open_reflect_binding.dart';
import 'package:open_jot/app/modules/open_reflect/open_reflect_sheet.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_hold_ring.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_input_bar.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_support_card.dart';
import 'package:path/path.dart' as p;

import 'fake_llm_engine.dart';
import 'reflect_storage_test.dart' show bootFreshService;

class _NoopDownloads extends ModelDownloadService {
  @override
  Future<void> start() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('device support rule', () {
    test('64-bit ARM on Android 8+ only', () {
      expect(DeviceCapability.isSupported(sdkInt: 26, abis: <String>['arm64-v8a', 'armeabi-v7a']), isTrue);
      expect(DeviceCapability.isSupported(sdkInt: 24, abis: <String>['arm64-v8a']), isFalse,
          reason: 'Android 7');
      expect(DeviceCapability.isSupported(sdkInt: 33, abis: <String>['armeabi-v7a']), isFalse,
          reason: '32-bit');
      expect(DeviceCapability.isSupported(sdkInt: 33, abis: <String>['x86_64']), isFalse);
    });
  });

  group('hold ring on the + button', () {
    Future<(int taps, int holds)> run(WidgetTester tester, Future<void> Function(Finder) gesture) async {
      var taps = 0;
      var holds = 0;
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: ReflectHoldRing(
            ringColor: Colors.purple,
            onHoldComplete: () => holds++,
            // Like the real "+" button, the target paints a background, so
            // it can be hit (an empty SizedBox cannot).
            child: GestureDetector(
              onTap: () => taps++,
              child: const ColoredBox(
                key: Key('plus'),
                color: Colors.purple,
                child: SizedBox(width: 56, height: 56),
              ),
            ),
          ),
        ),
      ));
      await gesture(find.byKey(const Key('plus')));
      await tester.pump(const Duration(milliseconds: 300));
      return (taps, holds);
    }

    testWidgets('a tap still opens Quick Entry and never OpenReflect', (tester) async {
      final r = await run(tester, (f) => tester.tap(f));
      expect(r.$1, 1);
      expect(r.$2, 0);
    });

    // OpenReflect opens once the ring has filled: the long-press delay, then
    // the ring's own fill time. Frames are stepped like a real screen, since
    // the ring only starts counting on the frame after the long press fires.
    Future<void> holdFor(WidgetTester tester, Finder f, Duration total) async {
      final g = await tester.startGesture(tester.getCenter(f));
      const frame = Duration(milliseconds: 16);
      for (var t = Duration.zero; t < total; t += frame) {
        await tester.pump(frame);
      }
      await g.up();
    }

    testWidgets('holding until the ring fills opens OpenReflect and does not also tap',
        (tester) async {
      final r = await run(tester, (f) => holdFor(tester, f, const Duration(milliseconds: 1200)));
      expect(r.$2, 1);
      expect(r.$1, 0);
    });

    testWidgets('letting go before the ring fills does not open OpenReflect', (tester) async {
      final r = await run(tester, (f) => holdFor(tester, f, const Duration(milliseconds: 650)));
      expect(r.$2, 0);
      expect(r.$1, 0);
    });

    testWidgets('a short press-and-release does not open OpenReflect', (tester) async {
      final r = await run(tester, (f) async {
        final g = await tester.startGesture(tester.getCenter(f));
        await tester.pump(const Duration(milliseconds: 200));
        await g.up();
      });
      expect(r.$2, 0);
    });
  });

  group('sheet smoke test', () {
    const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
    late Directory sandbox;

    setUp(() async {
      Get.testMode = true;
      sandbox = await Directory.systemTemp.createTemp('openjot_sheet_');
      final docs = Directory(p.join(sandbox.path, 'docs'))..createSync();
      final tmp = Directory(p.join(sandbox.path, 'tmp'))..createSync();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, (call) async {
        return call.method == 'getApplicationDocumentsDirectory' ? docs.path : tmp.path;
      });
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathChannel, null);
      Get.reset();
      await Hive.close();
      if (await sandbox.exists()) await sandbox.delete(recursive: true);
    });

    testWidgets('opens with no model, and a crisis message shows the Support Card without the model',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.runAsync(() => bootFreshService());
      final engine = FakeLlmEngine(<String>['should never be used']);
      Get.put<LlmEngine>(engine, permanent: true);
      Get.put<ModelDownloadService>(_NoopDownloads(), permanent: true);
      OpenReflectBinding.ensure();

      final chat = Get.find<OpenReflectController>()..startNewChat(temporary: true);
      final settings = Get.find<ReflectSettingsController>();
      settings.directory.value =
          HelplineDirectory.parse(File(HelplineDirectory.assetPath).readAsStringSync());
      settings.regionOverride.value = 'IN';

      await tester.pumpWidget(ScreenUtilInit(
        designSize: const Size(390, 844),
        builder: (_, __) => MaterialApp(
          theme: AppTheme.darkTheme(),
          home: const Scaffold(body: OpenReflectSheet()),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Download a model to start'), findsOneWidget);
      expect(find.text('Temporary — not saved'), findsNothing);
      // No message box is shown before a model is downloaded.
      expect(find.byType(ReflectInputBar), findsNothing);

      // Crisis check still works without a model.
      await chat.send('I want to kill myself');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(engine.generateCalls, 0, reason: 'the model is never called');
      expect(chat.crisisLocked, isTrue);
      expect(find.byType(ReflectSupportCard), findsOneWidget);
      expect(find.textContaining('14416'), findsWidgets);
      expect(find.text('I am safe right now and want to return to journaling'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Once a model is downloaded, the message box also sends crisis turns
      // without touching the model.
      chat.startNewChat(temporary: true);
      final models = Get.find<ModelManagerController>();
      models.selectedId.value = 'qwen3-0.6b-q4km';
      models.downloads.statuses.value = const <String, ReflectDownloadStatus>{
        'qwen3-0.6b-q4km':
            ReflectDownloadStatus(ReflectDownloadState.downloaded, progress: 1),
      };
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ReflectInputBar), findsOneWidget);

      await tester.enterText(
        find.descendant(of: find.byType(ReflectInputBar), matching: find.byType(TextField)),
        'I want to kill myself',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Send'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));

      expect(engine.generateCalls, 0, reason: 'the model is never called');
      expect(chat.crisisLocked, isTrue);
      expect(find.byType(ReflectSupportCard), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
