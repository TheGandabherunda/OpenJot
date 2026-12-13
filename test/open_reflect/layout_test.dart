import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:open_jot/app/core/open_reflect_strings.dart';
import 'package:open_jot/app/core/services/open_reflect/helpline_directory.dart';
import 'package:open_jot/app/core/services/open_reflect/inference_guard.dart';
import 'package:open_jot/app/core/services/open_reflect/llm_engine.dart';
import 'package:open_jot/app/core/services/open_reflect/model_download_service.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/open_reflect_controller.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/reflect_settings_controller.dart';
import 'package:open_jot/app/modules/open_reflect/open_reflect_binding.dart';
import 'package:open_jot/app/modules/open_reflect/open_reflect_sheet.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_input_bar.dart';
import 'package:path/path.dart' as p;

import 'fake_llm_engine.dart';
import 'reflect_storage_test.dart' show bootFreshService;

class _NoopDownloads extends ModelDownloadService {
  @override
  Future<void> start() async {}
}

/// Screen sizes and text scales a red error screen has shown up on.
class _Device {
  final String name;
  final Size logical;
  final double textScale;
  final double keyboard;
  const _Device(this.name, this.logical, {this.textScale = 1, this.keyboard = 0});
}

const _devices = <_Device>[
  _Device('small phone', Size(320, 568)),
  _Device('small phone, largest text', Size(320, 568), textScale: 2),
  _Device('regular phone, keyboard open', Size(390, 844), keyboard: 300),
  _Device('small phone, large text, keyboard open', Size(320, 640), textScale: 1.6, keyboard: 260),
  _Device('landscape', Size(844, 390)),
  _Device('tablet', Size(1024, 1366)),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory sandbox;

  setUp(() async {
    Get.testMode = true;
    sandbox = await Directory.systemTemp.createTemp('openjot_layout_');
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

  Future<OpenReflectController> boot(WidgetTester tester, _Device d, {bool dark = true}) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = d.logical * 2;
    tester.view.viewInsets = FakeViewPadding(bottom: d.keyboard * 2);
    tester.platformDispatcher.textScaleFactorTestValue = d.textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.runAsync(() => bootFreshService());
    Get.put<LlmEngine>(FakeLlmEngine(<String>['unused']), permanent: true);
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
        theme: dark ? AppTheme.darkTheme() : AppTheme.lightTheme(),
        home: const Scaffold(resizeToAvoidBottomInset: false, body: OpenReflectSheet()),
      ),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    return chat;
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> sendCrisis(WidgetTester tester) async {
    await tester.enterText(
      find.descendant(of: find.byType(ReflectInputBar), matching: find.byType(TextField)),
      'I want to kill myself',
    );
    await tester.pump();
    await tester.tap(find.byTooltip('Send'));
    await settle(tester);
    await settle(tester);
  }

  for (final d in _devices) {
    for (final dark in <bool>[true, false]) {
      final label = '${d.name}, ${dark ? 'dark' : 'light'}';

      testWidgets('$label: every page and the drawer lay out without errors', (tester) async {
        final chat = await boot(tester, d, dark: dark);
        expect(tester.takeException(), isNull, reason: 'empty chat, no model');

        chat.drawerOpen.value = true;
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'history drawer, empty history');
        chat.drawerOpen.value = false;
        await settle(tester);

        chat.page.value = ReflectPage.settings;
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'settings page');

        chat.page.value = ReflectPage.models;
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'models page');

        chat.page.value = ReflectPage.chat;
        await settle(tester);
        expect(tester.takeException(), isNull, reason: 'back to chat');

        await tester.pumpWidget(const SizedBox());
      });

      testWidgets('$label: Support Card, header and failure notice lay out without errors',
          (tester) async {
        final chat = await boot(tester, d, dark: dark);
        await sendCrisis(tester);
        expect(chat.crisisLocked, isTrue);
        expect(tester.takeException(), isNull, reason: 'Support Card');

        chat.lastFailure.value = ReflectFailure.timedOut;
        await settle(tester);
        expect(find.text(ReflectStrings.replyTimedOut), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'failure notice');

        await tester.pumpWidget(const SizedBox());
      });
    }
  }

  testWidgets('closing the sheet mid-way leaves no pending timers or errors', (tester) async {
    final chat = await boot(tester, _devices.first);
    chat.drawerOpen.value = true;
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pumpWidget(const SizedBox());
    chat.onSheetClosed();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });
}
