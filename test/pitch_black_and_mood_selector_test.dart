import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/colors.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/core/widgets/custom_slider.dart';
import 'package:open_jot/app/core/widgets/progressive_edge_blur.dart';
import 'package:open_jot/app/core/widgets/write_journal_toolbar.dart';
import 'package:open_jot/app/core/widgets/write_journal_toolbar_content.dart';
import 'package:open_jot/app/modules/settings/widgets/grouped_settings_components.dart';

void main() {
  setUp(() {
    Get.testMode = true;
  });

  Widget wrapWidget(Widget child, {ThemeData? theme}) {
    return ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      builder: (_, __) => MaterialApp(
        theme: theme ?? AppTheme.darkTheme(isPitchBlack: true),
        home: Scaffold(body: child),
      ),
    );
  }

  group('Purple Tint & Pitch Black theme across Light/Dark & Normal/PitchBlack', () {
    test('darkTheme defaults to Purple Tint ON in both normal and pitch black', () {
      final normalDefault = AppTheme.darkTheme();
      final pitchDefault = AppTheme.darkTheme(isPitchBlack: true);

      expect(
        normalDefault.extension<AppThemeColors>()!.grey6,
        equals(AppColors.darkGrey6),
      );
      expect(
        pitchDefault.extension<AppThemeColors>()!.grey6,
        equals(AppColors.darkPitchPurpleSurface),
      );
      expect(
        pitchDefault.extension<AppThemeColors>()!.grey10,
        equals(AppColors.darkGrey10),
      );
    });

    test('darkTheme uses pure R=G=B neutral grayscale when purpleTint is false',
        () {
      for (final isPitchBlack in [false, true]) {
        final pureDark = AppTheme.darkTheme(
          isPitchBlack: isPitchBlack,
          usePurpleTint: false,
        );
        final colors = pureDark.extension<AppThemeColors>()!;

        expect(
          pureDark.scaffoldBackgroundColor,
          equals(isPitchBlack ? Colors.black : AppColors.darkNormalNeutralGrey7),
        );
        for (final c in [
          colors.grey1,
          colors.grey2,
          colors.grey3,
          colors.grey4,
          colors.grey5,
          colors.grey6,
          colors.grey7,
          colors.grey10,
        ]) {
          expect(c.r, equals(c.g), reason: 'Expected neutral grayscale color $c');
          expect(c.g, equals(c.b), reason: 'Expected neutral grayscale color $c');
        }
      }
    });

    test('lightTheme switches cleanly between subtle purple tint and pure R=G=B neutral grays',
        () {
      final defaultLight = AppTheme.lightTheme();
      expect(
        defaultLight.extension<AppThemeColors>()!.grey6,
        equals(AppColors.lightPurpleGrey6),
      );

      for (final isPitchBlack in [false, true]) {
        final pureLight = AppTheme.lightTheme(
          isPitchBlack: isPitchBlack,
          usePurpleTint: false,
        );
        final colors = pureLight.extension<AppThemeColors>()!;
        expect(colors.grey7, equals(Colors.white));
        for (final c in [
          colors.grey1,
          colors.grey2,
          colors.grey3,
          colors.grey4,
          colors.grey5,
          colors.grey6,
          colors.grey7,
          colors.grey10,
        ]) {
          expect(c.r, equals(c.g), reason: 'Expected neutral grayscale color $c');
          expect(c.g, equals(c.b), reason: 'Expected neutral grayscale color $c');
        }
      }
    });

    testWidgets('GroupedSettingsPalette switches cleanly between pure neutral and purple tint in Light and Dark',
        (tester) async {
      late GroupedSettingsPalette darkPurePalette;
      late GroupedSettingsPalette darkTintedPalette;
      late GroupedSettingsPalette lightPurePalette;
      late GroupedSettingsPalette lightTintedPalette;

      await tester.pumpWidget(
        wrapWidget(
          Builder(
            builder: (context) {
              darkPurePalette = GroupedSettingsPalette.resolve(
                context,
                isPitchBlack: true,
                usePurpleTint: false,
              );
              darkTintedPalette = GroupedSettingsPalette.resolve(
                context,
                isPitchBlack: true,
                usePurpleTint: true,
              );
              return const SizedBox.shrink();
            },
          ),
          theme: AppTheme.darkTheme(isPitchBlack: true, usePurpleTint: false),
        ),
      );

      expect(darkPurePalette.sheetBackground, equals(Colors.black));
      expect(darkPurePalette.cardBackground, equals(const Color(0xFF141414)));
      expect(darkPurePalette.primaryText, equals(Colors.white));

      expect(darkTintedPalette.sheetBackground, equals(Colors.black));
      expect(darkTintedPalette.cardBackground, equals(const Color(0xFF141418)));
      expect(darkTintedPalette.controlTrack, equals(const Color(0xFF1F1F26)));

      await tester.pumpWidget(
        KeyedSubtree(
          key: const ValueKey('light'),
          child: wrapWidget(
            Builder(
              builder: (context) {
                lightPurePalette = GroupedSettingsPalette.resolve(
                  context,
                  isPitchBlack: false,
                  usePurpleTint: false,
                );
                lightTintedPalette = GroupedSettingsPalette.resolve(
                  context,
                  isPitchBlack: false,
                  usePurpleTint: true,
                );
                return const SizedBox.shrink();
              },
            ),
            theme: AppTheme.lightTheme(usePurpleTint: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(lightPurePalette.sheetBackground, equals(AppColors.lightGrey6));
      expect(lightTintedPalette.badgeIcon, equals(const Color(0xFF1C1C24)));
      expect(lightPurePalette.badgeIcon, equals(const Color(0xFF1C1C1C)));
    });
  });

  group('MoodSelectorView in Pitch Black mode', () {
    testWidgets('keeps vibrant mood radial gradient backdrop instead of solid black',
        (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = ScrollController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        wrapWidget(
          MoodSelectorView(
            scrollController: controller,
            initialMoodIndex: 0,
            isPitchBlack: true,
          ),
          theme: AppTheme.darkTheme(isPitchBlack: true, usePurpleTint: false),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      final decorFinder = find.descendant(
        of: find.byType(MoodSelectorView),
        matching: find.byWidgetPredicate(
          (w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).gradient is RadialGradient &&
              ((w.decoration as BoxDecoration).gradient! as RadialGradient)
                      .colors
                      .first !=
                  Colors.black,
        ),
      );
      // Outer mood backdrop + lightweight radial halo behind Bloub
      expect(decorFinder, findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'MoodSelectorView previews mood inside modal while dragging and commits outside only upon stop',
        (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final controller = ScrollController();
      addTearDown(controller.dispose);
      final reportedMoods = <int?>[];

      await tester.pumpWidget(
        wrapWidget(
          MoodSelectorView(
            scrollController: controller,
            initialMoodIndex: 2,
            onMoodChanged: reportedMoods.add,
          ),
          theme: AppTheme.darkTheme(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text(AppConstants.slightlyUnpleasant), findsOneWidget);

      final sliderBox = tester.getRect(find.byType(CustomSliderWithTooltip));
      final gesture = await tester.startGesture(
        Offset(sliderBox.left + (sliderBox.width * (2 / 6)), sliderBox.top + 25),
      );
      await tester.pump();
      await gesture.moveBy(const Offset(160, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      // Outside callback must NOT update while sliding, while inside the modal
      // the preview already switches away from Slightly Unpleasant.
      expect(reportedMoods, isEmpty);
      expect(find.text(AppConstants.slightlyUnpleasant), findsNothing);
      expect(
        find.text(AppConstants.moods[5]['label']!).evaluate().isNotEmpty ||
            find.text(AppConstants.moods[4]['label']!).evaluate().isNotEmpty ||
            find.text(AppConstants.moods[6]['label']!).evaluate().isNotEmpty,
        isTrue,
      );

      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(reportedMoods, hasLength(1));
      final committed = reportedMoods.single!;
      expect(committed, greaterThanOrEqualTo(4));
      expect(find.text(AppConstants.moods[committed]['label']!), findsOneWidget);
      expect(find.text(AppConstants.slightlyUnpleasant), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ProgressiveEdgeBlur builds fallback cleanly when disabled',
        (tester) async {
      await tester.pumpWidget(
        wrapWidget(
          const SizedBox(
            width: 300,
            height: 80,
            child: ProgressiveEdgeBlur(
              edge: ProgressiveBlurEdge.top,
              tint: Color(0x44000000),
              enabled: false,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'Home top blur Obx reads reactive entries unconditionally when unscrolled',
        (tester) async {
      final isScrolled = ValueNotifier<bool>(false);
      addTearDown(isScrolled.dispose);
      final entries = <String>[].obs;

      await tester.pumpWidget(
        wrapWidget(
          SizedBox(
            width: 300,
            height: 120,
            child: Obx(() {
              final hasEntries = entries.isNotEmpty;
              return ValueListenableBuilder<bool>(
                valueListenable: isScrolled,
                builder: (context, scrolled, _) {
                  return ProgressiveEdgeBlur(
                    edge: ProgressiveBlurEdge.top,
                    tint: const Color(0x47030006),
                    enabled: scrolled && hasEntries,
                  );
                },
              );
            }),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);

      entries.add('entry-1');
      isScrolled.value = true;
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
    });

    testWidgets(
        'WriteJournalToolbar uses primary and onPrimary colors on selected icon',
        (tester) async {
      final theme = AppTheme.darkTheme(isPitchBlack: true);
      final appColors = theme.extension<AppThemeColors>()!;

      await tester.pumpWidget(
        wrapWidget(
          WriteJournalToolbar(
            toolbarIcons: const [
              Icons.image_rounded,
              Icons.sentiment_satisfied_alt_rounded,
            ],
            selectedToolbarIcon: Icons.sentiment_satisfied_alt_rounded,
            isDraggableSheetActive: true,
            onToolbarItemTap: (_) {},
            isRtlActive: false,
            onRtlToggle: () {},
          ),
          theme: theme,
        ),
      );
      await tester.pumpAndSettle();

      final selectedIcon = tester.widget<Icon>(
        find.byIcon(Icons.sentiment_satisfied_alt_rounded),
      );
      final unselectedIcon = tester.widget<Icon>(
        find.byIcon(Icons.image_rounded),
      );
      expect(selectedIcon.color, equals(appColors.onPrimary));
      expect(unselectedIcon.color, equals(appColors.grey1));

      final containers = tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .toList();
      expect(containers, hasLength(2));
      expect(
        (containers[0].decoration! as BoxDecoration).color,
        equals(appColors.grey5),
      );
      expect(
        (containers[1].decoration! as BoxDecoration).color,
        equals(appColors.primary),
      );
    });
  });
}
