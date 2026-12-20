import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/models/reflect_chat.dart';
import 'package:open_jot/app/core/open_reflect_strings.dart';
import 'package:open_jot/app/core/services/hive_service.dart';
import 'package:open_jot/app/core/services/open_reflect/helpline_directory.dart';
import 'package:open_jot/app/core/services/open_reflect/inference_guard.dart';
import 'package:open_jot/app/core/services/open_reflect/llm_engine.dart';
import 'package:open_jot/app/core/services/open_reflect/model_catalog.dart';
import 'package:open_jot/app/core/services/open_reflect/model_download_service.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/core/widgets/app_alert_dialog.dart';
import 'package:open_jot/app/core/widgets/progressive_edge_blur.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/chat_history_controller.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/model_manager_controller.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/open_reflect_controller.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/reflect_settings_controller.dart';
import 'package:open_jot/app/modules/open_reflect/controllers/voice_mode_controller.dart';
import 'package:open_jot/app/modules/open_reflect/open_reflect_binding.dart';
import 'package:open_jot/app/modules/open_reflect/open_reflect_sheet.dart';
import 'package:open_jot/app/modules/open_reflect/views/reflect_history_drawer.dart';
import 'package:open_jot/app/modules/open_reflect/views/reflect_model_manager_view.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/chat_dashed_icon.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_breathing_orb.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_input_bar.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_message_bubble.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_palette.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_support_card.dart';
import 'package:path/path.dart' as p;

import 'fake_llm_engine.dart';
import 'reflect_storage_test.dart' show bootFreshService;

class _NoopDownloads extends ModelDownloadService {
  @override
  Future<void> start() async {}
}

class _TestModelManager extends ModelManagerController {
  _TestModelManager({
    required super.hive,
    required super.engine,
    required super.downloads,
  });

  @override
  Future<void> select(ReflectCatalogEntry entry) async {
    if (selectedId.value == entry.id) return;
    selectedId.value = entry.id;
    if (engine.isLoaded) await engine.unload();
  }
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
    final engine = Get.put<LlmEngine>(FakeLlmEngine(<String>['unused']), permanent: true);
    final downloads = Get.put<ModelDownloadService>(_NoopDownloads(), permanent: true);
    Get.put<ModelManagerController>(
      _TestModelManager(
        hive: Get.find<HiveService>(),
        engine: engine,
        downloads: downloads,
      ),
      permanent: true,
    );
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

  void markModelReady() {
    final models = Get.find<ModelManagerController>();
    // Set selectedId before statuses so _syncStatuses does not trigger an
    // unawaited Hive write in FakeAsync.
    models.selectedId.value = 'qwen3-0.6b-q4km';
    models.downloads.statuses.value = const <String, ReflectDownloadStatus>{
      'qwen3-0.6b-q4km':
          ReflectDownloadStatus(ReflectDownloadState.downloaded, progress: 1),
    };
  }

  Future<void> sendCrisis(WidgetTester tester) async {
    markModelReady();
    await settle(tester);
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
        expect(find.byType(ReflectInputBar), findsNothing);
        expect(find.byType(ReflectBreathingOrb), findsNothing);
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

  testWidgets('editing trusted contact disposes controller cleanly after dialog closes',
      (tester) async {
    final chat = await boot(tester, _devices.last);
    chat.page.value = ReflectPage.settings;
    await settle(tester);

    final row = find.text(ReflectStrings.trustedContact);
    await tester.ensureVisible(row);
    await settle(tester);
    await tester.tap(row);
    await settle(tester);

    final dialogField = find.descendant(
      of: find.byType(AppAlertDialog),
      matching: find.byType(TextField),
    );
    expect(dialogField, findsOneWidget);
    await tester.enterText(dialogField, '+919876543210');
    await tester.pump();

    await tester.tap(find.text(AppConstants.cancel));
    // Pump across the 220ms dialog reverse transition where a prematurely
    // disposed TextEditingController used to throw.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(AppAlertDialog), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('composer shows model chip on focus and unfocuses when tapping outside',
      (tester) async {
    final chat = await boot(tester, _devices[2]);
    chat.startNewChat(temporary: false);
    await settle(tester);

    // Before a model is downloaded: simple prompt + choose button, no circle, no input bar.
    expect(find.text(ReflectStrings.noModelTitle), findsOneWidget);
    expect(find.text(ReflectStrings.openModelManager), findsOneWidget);
    expect(find.byType(ReflectBreathingOrb), findsNothing);
    expect(find.byType(ReflectInputBar), findsNothing);
    final activeBlurs = find.byWidgetPredicate(
      (w) => w is ProgressiveEdgeBlur && w.enabled,
    );
    expect(activeBlurs, findsNothing);

    // Once downloaded: input bar appears and empty state hides the choose-model button.
    markModelReady();
    await settle(tester);
    expect(find.byType(ReflectInputBar), findsOneWidget);
    expect(activeBlurs, findsOneWidget);
    expect(find.text(ReflectStrings.newChatGreeting), findsOneWidget);
    expect(find.text(ReflectStrings.openModelManager), findsNothing);
    expect(find.text(ReflectStrings.aiDisclosure), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ReflectInputBar),
        matching: find.byIcon(Icons.add_rounded),
      ),
      findsNothing,
    );
    expect(find.byTooltip(ReflectStrings.voiceMode), findsNothing);
    expect(find.byIcon(Icons.graphic_eq_rounded), findsNothing);
    expect(find.byTooltip(ReflectStrings.startVoiceInput), findsNothing);
    expect(find.byIcon(Icons.mic_none_rounded), findsNothing);
    expect(find.byIcon(Icons.mic_rounded), findsNothing);
    expect(find.text(ReflectStrings.privacyBody), findsOneWidget);
    expect(find.text(ReflectStrings.newChatHint), findsNothing);
    expect(find.byTooltip(ReflectStrings.send), findsOneWidget);
    Get.find<VoiceModeController>().active.value = true;
    await tester.pump();
    expect(find.byType(ReflectBreathingOrb), findsNothing);
    Get.find<VoiceModeController>().active.value = false;
    await tester.pump();

    await tester.tap(
      find.descendant(of: find.byType(ReflectInputBar), matching: find.byType(TextField)),
    );
    await settle(tester);

    // Focused composer shows the single downloaded model with no dropdown chevron.
    expect(
      find.descendant(
        of: find.byType(ReflectInputBar),
        matching: find.text('Qwen3 0.6B'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ReflectInputBar),
        matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
      ),
      findsNothing,
    );

    // Tapping the single model chip does not open the models modal screen.
    await tester.tap(
      find.descendant(
        of: find.byType(ReflectInputBar),
        matching: find.text('Qwen3 0.6B'),
      ),
    );
    await settle(tester);
    expect(find.byType(ReflectModelManagerView), findsNothing);

    // Downloading a second model enables the inline dropdown with only available models.
    final models = Get.find<ModelManagerController>();
    models.downloads.statuses.value = const <String, ReflectDownloadStatus>{
      'qwen3-0.6b-q4km':
          ReflectDownloadStatus(ReflectDownloadState.downloaded, progress: 1),
      'llama-3.2-1b-q4km':
          ReflectDownloadStatus(ReflectDownloadState.downloaded, progress: 1),
    };
    await settle(tester);
    expect(
      find.descendant(
        of: find.byType(ReflectInputBar),
        matching: find.byIcon(Icons.keyboard_arrow_down_rounded),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: find.byType(ReflectInputBar),
        matching: find.text('Qwen3 0.6B'),
      ),
    );
    await settle(tester);
    expect(find.byType(ReflectModelManagerView), findsNothing);
    expect(find.text('Llama 3.2 1B'), findsOneWidget);
    expect(find.text('Qwen3 4B'), findsNothing);

    await tester.tap(find.text('Llama 3.2 1B'));
    await settle(tester);
    expect(models.selectedId.value, 'llama-3.2-1b-q4km');
    expect(find.byType(ReflectModelManagerView), findsNothing);
    expect(
      find.descendant(
        of: find.byType(ReflectInputBar),
        matching: find.text('Llama 3.2 1B'),
      ),
      findsOneWidget,
    );

    // Tapping outside the chat box unfocuses it and hides the model chip.
    await tester.tap(find.text(ReflectStrings.newChatGreeting));
    await settle(tester);
    expect(
      find.descendant(
        of: find.byType(ReflectInputBar),
        matching: find.text('Llama 3.2 1B'),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('temporary chat uses dotted chat icon and header uses horizontal more icon without speaker button',
      (tester) async {
    final chat = await boot(tester, const _Device('regular', Size(390, 844)));
    chat.startNewChat(temporary: true);
    await settle(tester);

    expect(find.byType(ChatDashedIcon), findsWidgets);
    expect(find.text(ReflectStrings.temporaryChatBadge), findsNothing);
    expect(find.byIcon(Icons.more_horiz_rounded), findsOneWidget);
    expect(find.byTooltip(ReflectStrings.autoSpeak), findsNothing);
    expect(find.byIcon(Icons.volume_up_rounded), findsNothing);
    expect(find.byIcon(Icons.volume_off_outlined), findsNothing);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('enabling temporary chat animates icon jump and rotates close icon without header badge',
      (tester) async {
    final chat = await boot(tester, const _Device('regular', Size(390, 844)));
    markModelReady();
    chat.startNewChat(temporary: false);
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 60));

    expect(find.byTooltip(ReflectStrings.temporaryChat), findsOneWidget);
    expect(find.byIcon(Icons.close_rounded), findsNothing);
    final startPos = tester.getCenter(find.byType(ChatDashedIcon).first);

    await tester.tap(find.byTooltip(ReflectStrings.temporaryChat));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(tester.takeException(), isNull);
    expect(find.byType(RotationTransition), findsWidgets);
    expect(find.byType(ChatDashedIcon), findsAtLeastNWidgets(2));
    // Flying icon scales up smoothly with zero tilt while temporary text waits
    // until touchdown.
    final midFlightFinder = find.byType(ChatDashedIcon).last;
    final midFlightPos = tester.getCenter(midFlightFinder);
    expect(midFlightPos.dx, lessThan(startPos.dx));
    final flyScale = tester.widget<Transform>(
      find.ancestor(of: midFlightFinder, matching: find.byType(Transform)).first,
    );
    expect(flyScale.transform.storage[0], lessThan(1.0));
    expect(flyScale.transform.storage[1], equals(0.0));
    final midTextOpacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.text(ReflectStrings.temporaryChat),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(midTextOpacity.opacity, equals(0.0));

    await settle(tester);
    await tester.pump(const Duration(milliseconds: 260));

    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(find.byType(ChatDashedIcon), findsOneWidget);
    expect(find.text(ReflectStrings.temporaryChatBadge), findsNothing);
    final tempButtonMaterial = tester.widget<Material>(
      find.descendant(
        of: find.byTooltip(ReflectStrings.temporaryChat),
        matching: find.byType(Material),
      ),
    );
    final tempButtonSize =
        tester.getSize(find.byTooltip(ReflectStrings.temporaryChat));
    expect(
      tempButtonMaterial.borderRadius,
      equals(BorderRadius.circular(tempButtonSize.width / 2)),
    );
    final endTextOpacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.text(ReflectStrings.temporaryChat),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(endTextOpacity.opacity, equals(1.0));

    // Disabling and re-enabling temporary chat jumps cleanly on repeat clicks.
    await tester.tap(find.byTooltip(ReflectStrings.temporaryChat));
    await settle(tester);
    await tester.tap(find.byTooltip(ReflectStrings.temporaryChat));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    expect(tester.takeException(), isNull);
    expect(find.byType(ChatDashedIcon), findsAtLeastNWidgets(2));
    final repeatMidOpacity = tester.widget<Opacity>(
      find.ancestor(
        of: find.text(ReflectStrings.temporaryChat),
        matching: find.byType(Opacity),
      ).first,
    );
    expect(repeatMidOpacity.opacity, equals(0.0));

    await settle(tester);
    await tester.pump(const Duration(milliseconds: 260));
    expect(find.byIcon(Icons.close_rounded), findsOneWidget);
    expect(find.byType(ChatDashedIcon), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('composer bottom stays monotonic when keyboard opens and closes',
      (tester) async {
    await boot(tester, const _Device('regular', Size(390, 844)));
    tester.view.viewPadding = const FakeViewPadding(bottom: 68);
    markModelReady();
    await settle(tester);

    final baselineTop = tester.getBottomRight(find.byType(ReflectInputBar)).dy;

    // Tiny initial IME inset must never cause a downward drop before rising.
    tester.view.viewInsets = const FakeViewPadding(bottom: 4);
    await tester.pump();
    expect(
      tester.getBottomRight(find.byType(ReflectInputBar)).dy,
      lessThanOrEqualTo(baselineTop),
    );

    tester.view.viewInsets = const FakeViewPadding(bottom: 500);
    await tester.pump();
    final raisedY = tester.getBottomRight(find.byType(ReflectInputBar)).dy;
    expect(raisedY, lessThan(baselineTop));

    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(
      tester.getBottomRight(find.byType(ReflectInputBar)).dy,
      closeTo(baselineTop, 0.01),
    );

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('history drawer omits write-message and models rows and slides closed via drag',
      (tester) async {
    final chat = await boot(tester, const _Device('regular', Size(390, 844)));
    final history = Get.find<ChatHistoryController>();
    final now = DateTime.now();
    await tester.runAsync(() async {
      await chat.repository.save(
        ReflectChatSession(
          id: 'drawer-chat-1',
          title: 'Evening reflection',
          createdAt: now,
          updatedAt: now,
          moodTag: ReflectStrings.moodReflective,
          messages: <ReflectChatMessage>[
            ReflectChatMessage(
              id: 'm1',
              role: ReflectRole.user,
              text: 'Taking a quiet pause after work.',
              createdAt: now,
            ),
          ],
        ),
      );
      await chat.repository.save(
        ReflectChatSession(
          id: 'drawer-chat-2',
          title: 'Morning clarity',
          createdAt: now.subtract(const Duration(hours: 2)),
          updatedAt: now.subtract(const Duration(hours: 2)),
          moodTag: ReflectStrings.moodReflective,
          messages: <ReflectChatMessage>[
            ReflectChatMessage(
              id: 'm2',
              role: ReflectRole.user,
              text: 'Starting the morning grounded.',
              createdAt: now.subtract(const Duration(hours: 2)),
            ),
          ],
        ),
      );
    });
    chat.openChat('drawer-chat-1');
    history.refreshList();

    await tester.tap(find.byTooltip(ReflectStrings.chatHistory));
    await settle(tester);
    expect(chat.drawerOpen.value, isTrue);
    expect(
      find.descendant(
        of: find.byType(ReflectHistoryDrawer),
        matching: find.byWidgetPredicate(
          (w) => w is ProgressiveEdgeBlur && w.enabled,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ReflectHistoryDrawer),
        matching: find.byIcon(Icons.settings_rounded),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ReflectHistoryDrawer),
        matching: find.byIcon(Icons.settings_outlined),
      ),
      findsNothing,
    );
    expect(find.text('Evening reflection'), findsAtLeastNWidgets(1));
    expect(find.text('Morning clarity'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(ReflectHistoryDrawer),
        matching: find.text('Taking a quiet pause after work.'),
      ),
      findsNothing,
    );
    final openedTitle = tester.widget<Text>(
      find.descendant(
        of: find.byType(ReflectHistoryDrawer),
        matching: find.text('Evening reflection'),
      ),
    );
    final closedTitle = tester.widget<Text>(
      find.descendant(
        of: find.byType(ReflectHistoryDrawer),
        matching: find.text('Morning clarity'),
      ),
    );
    expect(openedTitle.style?.fontWeight, equals(FontWeight.w600));
    expect(closedTitle.style?.fontWeight, equals(FontWeight.w400));
    final deleteIcons = find.descendant(
      of: find.byType(ReflectHistoryDrawer),
      matching: find.byIcon(Icons.delete_outline_rounded),
    );
    expect(deleteIcons, findsNWidgets(2));
    final deleteMaterial = tester.widget<Material>(
      find.ancestor(of: deleteIcons.first, matching: find.byType(Material)).first,
    );
    expect(deleteMaterial.shape, isA<CircleBorder>());
    expect(
      find.descendant(
        of: find.byType(ReflectHistoryDrawer),
        matching: find.byIcon(Icons.edit_square),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(ReflectHistoryDrawer),
        matching: find.text(ReflectStrings.modelsAndVoices),
      ),
      findsNothing,
    );

    await tester.fling(
      find.byType(ReflectHistoryDrawer),
      const Offset(-220, 0),
      900,
    );
    await settle(tester);
    expect(chat.drawerOpen.value, isFalse);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('models and downloads modal opens from chat and dismisses cleanly',
      (tester) async {
    await boot(tester, const _Device('regular', Size(390, 844)));
    await tester.tap(find.text(ReflectStrings.openModelManager));
    await settle(tester);

    expect(find.byType(ReflectModelManagerView), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text(ReflectStrings.modelsAndVoices),
      ),
      findsOneWidget,
    );
    expect(find.text('Qwen3 0.6B'), findsOneWidget);
    expect(find.text('Llama 3.2 1B'), findsOneWidget);
    expect(find.text('Licence'), findsWidgets);
    expect(find.textContaining('memory'), findsNothing);
    expect(find.textContaining('Q4_K_M'), findsNothing);
    expect(find.byIcon(Icons.psychology_alt_outlined), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byIcon(Icons.close_rounded),
      ),
    );
    await settle(tester);
    expect(find.byType(ReflectModelManagerView), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('selected downloaded model shows tick mark without In use label',
      (tester) async {
    final chat = await boot(tester, const _Device('regular', Size(390, 844)));
    markModelReady();
    chat.page.value = ReflectPage.models;
    await settle(tester);

    expect(find.text(ReflectStrings.inUse), findsNothing);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    expect(find.byIcon(Icons.psychology_alt_outlined), findsNothing);
    final licenceWidget = tester.widget<Text>(find.text('Licence').first);
    final sizeWidget = tester.widget<Text>(find.textContaining('MB').first);
    expect(licenceWidget.style?.color, equals(sizeWidget.style?.color));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reply bubble shows split-pill actions and waveform dots animate while reflecting',
      (tester) async {
    final chat = await boot(tester, const _Device('regular', Size(390, 844)));
    markModelReady();
    chat.isGenerating.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 180));

    expect(find.text('Reflecting'), findsOneWidget);
    expect(tester.takeException(), isNull);

    chat.isGenerating.value = false;
    final now = DateTime(2026);
    chat.session.value = ReflectChatSession(
      id: 'chat-1',
      title: 'Test',
      createdAt: now,
      updatedAt: now,
      messages: [
        ReflectChatMessage(
          id: 'u1',
          role: ReflectRole.user,
          text: 'How are you?',
          createdAt: now,
        ),
        ReflectChatMessage(
          id: 'a1',
          role: ReflectRole.assistant,
          text: 'Doing well, ready to listen.',
          createdAt: now,
        ),
      ],
    );
    await settle(tester);

    expect(find.byType(ReflectMessageBubble), findsNWidgets(2));
    final replyBubble = find.byType(ReflectMessageBubble).last;
    final replyBox = tester.widget<DecoratedBox>(
      find.descendant(of: replyBubble, matching: find.byType(DecoratedBox)).first,
    );
    final replyShape = (replyBox.decoration as ShapeDecoration).shape as OutlinedBorder;
    expect(replyShape.side, equals(BorderSide.none));
    expect(
      find.descendant(of: replyBubble, matching: find.byIcon(Icons.copy_rounded)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: replyBubble,
        matching: find.byIcon(Icons.volume_up_outlined),
      ),
      findsOneWidget,
    );
    final pillMaterials = tester
        .widgetList<Material>(
          find.descendant(of: replyBubble, matching: find.byType(Material)),
        )
        .toList();
    expect(pillMaterials, hasLength(2));
    for (final m in pillMaterials) {
      expect(m.shape, isNull);
    }
    final inputBox = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(ReflectInputBar),
        matching: find.byType(DecoratedBox),
      ).first,
    );
    final inputDeco = inputBox.decoration as ShapeDecoration;
    final inputShape = inputDeco.shape as OutlinedBorder;
    expect(inputShape.side, equals(BorderSide.none));
    expect(inputDeco.color!.a, closeTo(0.92, 0.02));
    expect(
      find.byWidgetPredicate((w) => w is ProgressiveEdgeBlur && w.enabled),
      findsOneWidget,
    );
    expect(find.text(ReflectStrings.modelLoading), findsNothing);
    final models = Get.find<ModelManagerController>();
    models.loading.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text(ReflectStrings.modelLoading), findsNothing);
    expect(find.byType(ReflectInputBar), findsNothing);
    expect(find.byKey(const ValueKey('model_loading_dots')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('model loading shows 3 dots instead of input bar without moving centered empty state',
      (tester) async {
    final chat = await boot(tester, const _Device('regular', Size(390, 844)));
    final models = Get.find<ModelManagerController>();
    markModelReady();
    chat.startNewChat(temporary: false);
    await settle(tester);

    final greetingFinder = find.text(ReflectStrings.newChatGreeting);
    final readyCenter = tester.getCenter(greetingFinder);
    expect(find.byType(ReflectInputBar), findsOneWidget);

    models.loading.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(find.byKey(const ValueKey('model_loading_dots')), findsOneWidget);
    expect(find.byType(ReflectInputBar), findsNothing);
    expect(find.text(ReflectStrings.modelLoading), findsNothing);
    expect(tester.getCenter(greetingFinder).dy, closeTo(readyCenter.dy, 0.01));

    models.loading.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byType(ReflectInputBar), findsOneWidget);
    expect(find.byKey(const ValueKey('model_loading_dots')), findsNothing);
    expect(tester.getCenter(greetingFinder).dy, closeTo(readyCenter.dy, 0.01));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('light theme surfaces remain clearly differentiable across sheet and bubbles',
      (tester) async {
    await boot(tester, const _Device('regular', Size(390, 844)), dark: false);
    final ctx = tester.element(find.byType(OpenReflectSheet));
    final c = ReflectPalette.of(ctx);
    expect(c.canvas, isNot(equals(c.background)));
    expect(c.raised, isNot(equals(c.canvas)));
    expect(c.raised, isNot(equals(c.background)));
    expect(c.inputBackground, isNot(equals(c.canvas)));
    expect(c.chipFill, isNot(equals(c.inputBackground)));
    expect(c.badgeFill, isNot(equals(c.raised)));
    expect(c.userBubble, isNot(equals(c.replyBubble)));
    expect(c.userBubbleText, isNot(equals(c.userBubble)));

    // Pitch-black light theme keeps clear surface separation too.
    await tester.runAsync(() => Get.find<HiveService>().setPitchBlack(true));
    await settle(tester);
    final pbc = ReflectPalette.of(tester.element(find.byType(OpenReflectSheet)));
    expect(pbc.canvas, isNot(equals(pbc.background)));
    expect(pbc.raised, isNot(equals(pbc.canvas)));
    expect(pbc.inputBackground, isNot(equals(pbc.canvas)));
    expect(pbc.chipFill, isNot(equals(pbc.inputBackground)));
    expect(pbc.badgeFill, isNot(equals(pbc.raised)));

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('opening a past chat lands at top lazily and move-to-bottom button scrolls to end',
      (tester) async {
    final chat = await boot(tester, const _Device('regular', Size(390, 844)));
    markModelReady();
    final now = DateTime.now();
    final longMessages = <ReflectChatMessage>[
      for (var i = 0; i < 24; i++)
        ReflectChatMessage(
          id: 'pm-$i',
          role: i.isEven ? ReflectRole.user : ReflectRole.assistant,
          text: 'Past message $i with enough detail to fill the viewport height comfortably.',
          createdAt: now.add(Duration(minutes: i)),
        ),
    ];
    await tester.runAsync(() async {
      await chat.repository.save(
        ReflectChatSession(
          id: 'long-past',
          title: 'Long past chat',
          createdAt: now.subtract(const Duration(hours: 2)),
          updatedAt: now,
          messages: longMessages,
        ),
      );
      await chat.repository.save(
        ReflectChatSession(
          id: 'short-past',
          title: 'Short past chat',
          createdAt: now.subtract(const Duration(hours: 3)),
          updatedAt: now.subtract(const Duration(hours: 1)),
          messages: <ReflectChatMessage>[
            ReflectChatMessage(
              id: 'sp-0',
              role: ReflectRole.user,
              text: 'Short hello',
              createdAt: now,
            ),
          ],
        ),
      );
    });
    Get.find<ChatHistoryController>().refreshList();
    await settle(tester);

    chat.drawerOpen.value = true;
    await settle(tester);
    await tester.tap(find.text('Long past chat'));
    await settle(tester);

    final chatListFinder = find.byKey(const ValueKey('reflect_chat_list'));
    final listView = tester.widget<ListView>(chatListFinder);
    final controller = listView.controller!;
    expect(controller.offset, 0.0);
    expect(find.textContaining('Past message 0'), findsOneWidget);
    expect(find.textContaining('Past message 23'), findsNothing);
    // Lazy ListView.builder avoids inflating offscreen bubbles on open.
    expect(
      tester.widgetList<ReflectMessageBubble>(find.byType(ReflectMessageBubble)).length,
      lessThan(longMessages.length),
    );
    final scrollBtn = find.byKey(const ValueKey('scroll_to_bottom_button'));
    expect(scrollBtn, findsOneWidget);

    await tester.tap(scrollBtn);
    await tester.pumpAndSettle();

    expect(find.textContaining('Past message 23'), findsOneWidget);
    expect(controller.position.extentAfter, lessThanOrEqualTo(2.0));
    expect(scrollBtn, findsNothing);

    // Switching from a scrolled-down chat to another past chat resets cleanly to top.
    chat.drawerOpen.value = true;
    await settle(tester);
    await tester.tap(find.text('Short past chat'));
    await settle(tester);

    expect(find.text('Short hello'), findsOneWidget);
    expect(tester.widget<ListView>(chatListFinder).controller!.offset, 0.0);
    expect(scrollBtn, findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('OpenReflect and Models modals update surface color when system brightness changes',
      (tester) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    await tester.runAsync(() => bootFreshService());
    final engine = Get.put<LlmEngine>(FakeLlmEngine(<String>['ok']), permanent: true);
    final downloads = Get.put<ModelDownloadService>(_NoopDownloads(), permanent: true);
    final models = Get.put<ModelManagerController>(
      _TestModelManager(
        hive: Get.find<HiveService>(),
        engine: engine,
        downloads: downloads,
      ),
      permanent: true,
    );
    OpenReflectBinding.ensure();
    final settings = Get.find<ReflectSettingsController>();
    settings.directory.value =
        HelplineDirectory.parse(File(HelplineDirectory.assetPath).readAsStringSync());
    settings.regionOverride.value = 'IN';

    await tester.pumpWidget(ScreenUtilInit(
      designSize: const Size(390, 844),
      builder: (_, __) => MaterialApp(
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: ThemeMode.system,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Column(
              children: [
                TextButton(
                  onPressed: () => showOpenReflectSheet(ctx),
                  child: const Text('open_reflect'),
                ),
                TextButton(
                  onPressed: () => ReflectModelManagerView.showModal(
                    ctx,
                    models: models,
                    settings: settings,
                  ),
                  child: const Text('open_models'),
                ),
              ],
            ),
          ),
        ),
      ),
    ));
    await settle(tester);

    // 1. Chat modal follows dark -> light system theme change while open.
    await tester.tap(find.text('open_reflect'));
    await settle(tester);

    final darkExpected =
        AppTheme.darkTheme().extension<AppThemeColors>()!.grey6;
    final lightExpected =
        AppTheme.lightTheme().extension<AppThemeColors>()!.grey6;

    Material sheetMaterial() => tester.widget<Material>(
          find
              .descendant(
                of: find.byType(ReflectModalSurface),
                matching: find.byType(Material),
              )
              .first,
        );

    expect(sheetMaterial().color, darkExpected);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pumpAndSettle();
    expect(sheetMaterial().color, lightExpected);

    Navigator.of(tester.element(find.byType(OpenReflectSheet))).pop();
    await tester.pumpAndSettle();

    // 2. Models & Voices modal follows light -> dark system theme change while open.
    await tester.tap(find.text('open_models'));
    await settle(tester);
    expect(sheetMaterial().color, lightExpected);

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(sheetMaterial().color, darkExpected);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('drawer omits extra support icon and medical Support Card prioritizes emergency',
      (tester) async {
    final chat = await boot(tester, const _Device('regular', Size(390, 844)));
    await tester.tap(find.byTooltip(ReflectStrings.chatHistory));
    await settle(tester);

    expect(
      find.descendant(
        of: find.byType(ReflectHistoryDrawer),
        matching: find.byIcon(Icons.favorite_outline_rounded),
      ),
      findsNothing,
    );

    chat.drawerOpen.value = false;
    await settle(tester);
    await chat.send('My chest feels crushed and my left arm is numb');
    await settle(tester);
    expect(find.byType(ReflectSupportCard), findsOneWidget);
    expect(find.text(ReflectStrings.medicalSupportTitle), findsOneWidget);

    final emergencyY = tester.getTopLeft(find.text(ReflectStrings.emergencyServices).last).dy;
    final helplineY = tester
        .getTopLeft(find.textContaining(ReflectStrings.callHelpline).last)
        .dy;
    expect(emergencyY, lessThan(helplineY));
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
  });
}
