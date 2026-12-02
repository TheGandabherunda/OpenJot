import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/core/translations/app_translations.dart';
import 'package:open_jot/app/core/widgets/segmented_datetime_pill.dart';

void main() {
  setUp(() {
    Get.testMode = true;
    Get.locale = const Locale('en', 'US');
  });

  Widget buildHarness({
    required DateTime dateTime,
    VoidCallback? onDateTap,
    VoidCallback? onTimeTap,
    TextDirection textDirection = TextDirection.ltr,
  }) {
    return ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      builder: (_, __) => MaterialApp(
        theme: AppTheme.lightTheme(),
        home: Directionality(
          textDirection: textDirection,
          child: Scaffold(
            appBar: AppBar(
              titleSpacing: 14.w,
              title: SizedBox(
                width: double.infinity,
                height: kToolbarHeight,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: SizedBox(
                        width: 32.w,
                        height: 32.w,
                        child: const Icon(Icons.bookmark_outline_rounded),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 56.w),
                      child: SegmentedDateTimePill(
                        dateTime: dateTime,
                        onDateTap: onDateTap,
                        onTimeTap: onTimeTap,
                      ),
                    ),
                    const Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Text('Update'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  group('SegmentedDateTimePill', () {
    testWidgets('shows weekday+date and time and handles segment taps', (tester) async {
      var dateTapped = 0;
      var timeTapped = 0;
      final sampleDate = DateTime(2026, 12, 1, 21, 49);

      await tester.pumpWidget(
        buildHarness(
          dateTime: sampleDate,
          onDateTap: () => dateTapped++,
          onTimeTap: () => timeTapped++,
        ),
      );
      await tester.pumpAndSettle();

      final expectedTime = AppTranslations.formatJm(sampleDate);
      expect(find.text('Tuesday, Dec 1'), findsOneWidget);
      expect(find.text(expectedTime), findsOneWidget);

      await tester.tap(find.text('Tuesday, Dec 1'));
      await tester.tap(find.text(expectedTime));
      await tester.pump();

      expect(dateTapped, equals(1));
      expect(timeTapped, equals(1));
    });

    testWidgets('renders segmented read-only pill without overflow on long weekday',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final wednesday = DateTime(2026, 9, 30, 10, 45);
      await tester.pumpWidget(buildHarness(dateTime: wednesday));
      await tester.pumpAndSettle();

      expect(find.text('Wednesday, Sep 30'), findsOneWidget);
      expect(find.text(AppTranslations.formatJm(wednesday)), findsOneWidget);

      final containers = tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .toList();
      expect(containers.length, equals(2));

      final leftRadius =
          (containers[0].decoration! as BoxDecoration).borderRadius! as BorderRadius;
      final rightRadius =
          (containers[1].decoration! as BoxDecoration).borderRadius! as BorderRadius;
      expect(leftRadius.topLeft.x, equals(50));
      expect(leftRadius.topRight.x, equals(6));
      expect(rightRadius.topLeft.x, equals(6));
      expect(rightRadius.topRight.x, equals(50));
      expect(tester.takeException(), isNull);
    });

    testWidgets('SegmentedPillPair renders month/year and month/day cleanly in RTL',
        (tester) async {
      await tester.pumpWidget(
        ScreenUtilInit(
          designSize: const Size(390, 844),
          minTextAdapt: true,
          builder: (_, __) => MaterialApp(
            theme: AppTheme.darkTheme(),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: Center(
                  child: SegmentedPillPair(
                    leadingLabel: 'December',
                    trailingLabel: '2026',
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('December'), findsOneWidget);
      expect(find.text('2026'), findsOneWidget);

      final containers = tester
          .widgetList<AnimatedContainer>(find.byType(AnimatedContainer))
          .toList();
      final startRadius =
          (containers[0].decoration! as BoxDecoration).borderRadius! as BorderRadius;
      final endRadius =
          (containers[1].decoration! as BoxDecoration).borderRadius! as BorderRadius;
      expect(startRadius.topRight.x, equals(50));
      expect(startRadius.topLeft.x, equals(6));
      expect(endRadius.topRight.x, equals(6));
      expect(endRadius.topLeft.x, equals(50));
      expect(tester.takeException(), isNull);
    });
  });
}
