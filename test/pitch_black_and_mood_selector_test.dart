import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/colors.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/core/widgets/progressive_edge_blur.dart';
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

  group('Pitch Black & Purple Tint theme', () {
    test('darkTheme uses pure R=G=B neutral black/grays when purpleTint is false',
        () {
      final pureDark =
          AppTheme.darkTheme(isPitchBlack: true, usePurpleTint: false);
      final colors = pureDark.extension<AppThemeColors>()!;

      expect(pureDark.scaffoldBackgroundColor, equals(Colors.black));
      expect(colors.grey7, equals(Colors.black));
      expect(colors.grey6, equals(AppColors.darkNeutralGrey6));
      expect(colors.grey10, equals(Colors.white));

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
    });

    test('darkTheme applies purple-tinted surfaces when purpleTint is true', () {
      final tintedDark =
          AppTheme.darkTheme(isPitchBlack: true, usePurpleTint: true);
      final colors = tintedDark.extension<AppThemeColors>()!;

      expect(tintedDark.scaffoldBackgroundColor, equals(Colors.black));
      expect(colors.grey6, equals(AppColors.darkPitchPurpleSurface));
      expect(colors.grey5, equals(AppColors.darkPitchPurpleElevated));
      expect(colors.grey10, equals(AppColors.darkGrey10));
    });

    testWidgets('GroupedSettingsPalette switches cleanly between pure black and purple tint',
        (tester) async {
      late GroupedSettingsPalette purePalette;
      late GroupedSettingsPalette tintedPalette;

      await tester.pumpWidget(
        wrapWidget(
          Builder(
            builder: (context) {
              purePalette = GroupedSettingsPalette.resolve(
                context,
                isPitchBlack: true,
                usePurpleTint: false,
              );
              tintedPalette = GroupedSettingsPalette.resolve(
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

      expect(purePalette.sheetBackground, equals(Colors.black));
      expect(purePalette.cardBackground, equals(const Color(0xFF141414)));
      expect(purePalette.primaryText, equals(Colors.white));

      expect(tintedPalette.sheetBackground, equals(Colors.black));
      expect(tintedPalette.cardBackground, equals(const Color(0xFF141418)));
      expect(tintedPalette.controlTrack, equals(const Color(0xFF1F1F26)));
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
  });
}
