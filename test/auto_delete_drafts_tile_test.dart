import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/constants.dart';
import 'package:open_jot/app/core/theme.dart';
import 'package:open_jot/app/modules/settings/widgets/auto_delete_drafts_tile.dart';
import 'package:open_jot/app/modules/settings/widgets/grouped_settings_components.dart';

void main() {
  Widget wrapTile({
    required int days,
    required AutoDeleteDaysChanged onDaysChanged,
    ThemeData? theme,
  }) {
    return ScreenUtilInit(
      designSize: const Size(390, 844),
      minTextAdapt: true,
      builder: (_, __) => MaterialApp(
        theme: theme ?? AppTheme.lightTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) {
              final palette = GroupedSettingsPalette.resolve(
                context,
                isPitchBlack: false,
              );
              return Padding(
                padding: EdgeInsets.all(16.w),
                child: GroupedSettingsSection(
                  header: AppConstants.drafts,
                  palette: palette,
                  children: [
                    AutoDeleteDraftsTile(
                      days: days,
                      palette: palette,
                      onDaysChanged: onDaysChanged,
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  group('AutoDeleteDraftsTile', () {
    testWidgets('switches between 7 Days, Never, and Custom inline without popups',
        (tester) async {
      final recorded = <int>[];
      var currentDays = 7;

      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return wrapTile(
              days: currentDays,
              onDaysChanged: (next, {debounceReload = false}) {
                recorded.add(next);
                setState(() => currentDays = next);
              },
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate((w) => w is CupertinoSlidingSegmentedControl),
        findsOneWidget,
      );
      expect(find.text(AppConstants.days7), findsNWidgets(2));
      expect(find.byType(TextField), findsNothing);

      // Switch to Never inline
      await tester.tap(find.text(AppConstants.never));
      await tester.pumpAndSettle();
      expect(recorded.last, equals(-1));
      expect(find.text(AppConstants.never), findsNWidgets(2));
      expect(find.byType(TextField), findsNothing);

      // Switch to Custom inline (reveals stepper & text field in tile)
      await tester.tap(find.text('Custom'));
      await tester.pumpAndSettle();
      expect(recorded.last, equals(14));
      expect(find.byType(TextField), findsOneWidget);
      expect(find.byIcon(Icons.add_rounded), findsOneWidget);
      expect(find.byIcon(Icons.remove_rounded), findsOneWidget);

      // Increment via '+' stepper
      await tester.tap(find.byIcon(Icons.add_rounded));
      await tester.pumpAndSettle();
      expect(recorded.last, equals(15));
      expect(find.text('15 ${AppConstants.days}'), findsOneWidget);

      // Step down across 7 stays in Custom mode without collapsing
      currentDays = 8;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) {
            return wrapTile(
              days: currentDays,
              onDaysChanged: (next, {debounceReload = false}) {
                recorded.add(next);
                setState(() => currentDays = next);
              },
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.remove_rounded));
      await tester.pumpAndSettle();
      expect(recorded.last, equals(7));
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('uses monochrome badge shades and non-green active toggle tracks',
        (tester) async {
      for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
        await tester.pumpWidget(
          ScreenUtilInit(
            designSize: const Size(390, 844),
            minTextAdapt: true,
            builder: (_, __) => MaterialApp(
              theme: theme,
              home: Scaffold(
                body: Builder(
                  builder: (context) {
                    final palette = GroupedSettingsPalette.resolve(
                      context,
                      isPitchBlack: false,
                    );
                    return GroupedSettingsToggleRow(
                      title: AppConstants.databaseEncryption,
                      icon: Icons.enhanced_encryption_rounded,
                      palette: palette,
                      value: true,
                      onChanged: (_) {},
                    );
                  },
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final toggle = tester.widget<CupertinoSwitch>(
          find.byType(CupertinoSwitch),
        );
        final activeTrack = toggle.activeTrackColor!;
        expect(activeTrack.toARGB32(), isNot(equals(0xFF34C759)));
        expect(activeTrack.toARGB32(), isNot(equals(0xFF30D158)));
        // Active toggle track stays balanced neutral rather than vivid green.
        expect(
          ((activeTrack.g - activeTrack.r) * 255).abs(),
          lessThanOrEqualTo(10),
        );

        final badge = tester.widget<GroupedSettingsIconBadge>(
          find.byType(GroupedSettingsIconBadge),
        );
        expect(
          ((badge.color.r - badge.color.g) * 255).abs(),
          lessThanOrEqualTo(10),
        );
      }
    });
  });
}
