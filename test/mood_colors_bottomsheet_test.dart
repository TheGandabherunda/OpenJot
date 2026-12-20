import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/modules/settings/mood_colors_bottomsheet.dart';
import 'package:open_jot/app/utils/bloub_mood.dart';
import 'package:open_jot/app/utils/mood_helper.dart';

void main() {
  setUp(() {
    Get.testMode = true;
  });

  Widget wrapSheet({required ThemeData theme, int initialMoodIndex = 0}) {
    return ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      builder: (_, __) => MaterialApp(
        theme: theme,
        home: MoodColorsBottomSheet(initialMoodIndex: initialMoodIndex),
      ),
    );
  }

  group('MoodColorsBottomSheet', () {
    testWidgets('renders enlarged centered hero emote with spotlight and color-blended containers',
        (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        wrapSheet(theme: AppTheme.darkTheme(), initialMoodIndex: 0),
      );
      await tester.pump(const Duration(milliseconds: 450));

      final hero = tester.widget<AnimatedBloubMood>(
        find.byType(AnimatedBloubMood),
      );
      expect(hero.size, greaterThanOrEqualTo(196.0));
      expect(find.text(AppConstants.veryUnpleasant), findsOneWidget);
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      expect(
        scaffold.backgroundColor,
        equals(AppTheme.darkTheme().extension<AppThemeColors>()!.grey7),
      );
      final spotlightPositioned = tester
          .widgetList<Positioned>(find.byType(Positioned))
          .where((p) => p.top == 0 && p.height != null)
          .single;
      expect(spotlightPositioned.height, closeTo(844 * 0.52, 2.0));
      expect(tester.takeException(), isNull);

      // Locate the enclosing colors card (rectangular AnimatedContainer above swatches).
      final colorsCardFinder = find.ancestor(
        of: find.byWidgetPredicate(
          (w) =>
              w is AnimatedContainer &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).shape == BoxShape.circle,
        ),
        matching: find.byWidgetPredicate(
          (w) =>
              w is AnimatedContainer &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).shape == BoxShape.rectangle,
        ),
      );
      final swatchCardBefore =
          (tester.widget<AnimatedContainer>(colorsCardFinder.first).decoration!
                  as BoxDecoration)
              .color!;

      // Assert zero strokes across all containers and swatches on the sheet.
      for (final animatedContainer
          in tester.widgetList<AnimatedContainer>(find.byType(AnimatedContainer))) {
        final dec = animatedContainer.decoration;
        if (dec is BoxDecoration) {
          expect(dec.border, isNull);
        }
      }

      // Switch to Green swatch -> container theme shifts into green spectrum.
      await tester.tap(
        find.byWidgetPredicate(
          (w) =>
              w is AnimatedContainer &&
              w.decoration is BoxDecoration &&
              (w.decoration! as BoxDecoration).shape == BoxShape.circle &&
              (w.decoration! as BoxDecoration).color?.toARGB32() == 0xFF34C759,
        ),
      );
      await tester.pump(const Duration(milliseconds: 450));

      final swatchCardAfter =
          (tester.widget<AnimatedContainer>(colorsCardFinder.first).decoration!
                  as BoxDecoration)
              .color!;

      expect(swatchCardAfter, isNot(equals(swatchCardBefore)));
      expect((swatchCardAfter.g * 255).round(), greaterThan((swatchCardAfter.r * 255).round()));
      expect(tester.takeException(), isNull);
    });

    testWidgets('switching mood uses exact MoodSelectorView colors and mood label tint',
        (tester) async {
      tester.view.physicalSize = const Size(390 * 2, 844 * 2);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final lightTheme = AppTheme.lightTheme();
      final appColors = lightTheme.extension<AppThemeColors>()!;
      final tealColors = MoodHelper.resolvePaletteThemeColors(
        3,
        MoodHelper.defaultPalettes[3],
        appColors,
        false,
      );
      final yellowColors = MoodHelper.resolvePaletteThemeColors(
        6,
        MoodHelper.defaultPalettes[6],
        appColors,
        false,
      );

      await tester.pumpWidget(
        wrapSheet(theme: lightTheme, initialMoodIndex: 3),
      );
      await tester.pump(const Duration(milliseconds: 450));

      final neutralText = tester.widget<Text>(find.text(AppConstants.neutral));
      expect(neutralText.style?.color, equals(tealColors[0]));

      // Tap last mood pill (index 6: Very Pleasant)
      final stripGestureTargets = find.descendant(
        of: find.byType(Row).first,
        matching: find.byType(GestureDetector),
      );
      await tester.tap(stripGestureTargets.last);
      await tester.pump(const Duration(milliseconds: 450));

      final greatText = tester.widget<Text>(find.text(AppConstants.veryPleasant));
      expect(greatText.style?.color, equals(yellowColors[0]));
      final hero = tester.widget<AnimatedBloubMood>(
        find.byType(AnimatedBloubMood),
      );
      expect(hero.moodProgress, equals(6.0));
      expect(tester.takeException(), isNull);
    });
  });
}
