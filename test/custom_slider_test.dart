import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/core/widgets/custom_slider.dart';

void main() {
  group('CustomSliderWithTooltip', () {
    testWidgets('snaps taps across discrete stops in LTR and preserves interactions on drag', (tester) async {
      final changes = <double>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 340,
                child: CustomSliderWithTooltip(
                  min: 0,
                  max: 6,
                  divisions: 6,
                  initialValue: 3,
                  defaultValue: 3,
                  showValueTooltip: false,
                  minLabel: 'Very Unpleasant',
                  maxLabel: 'Very Pleasant',
                  onChanged: changes.add,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Very Unpleasant'), findsOneWidget);
      expect(find.text('Very Pleasant'), findsOneWidget);

      final sliderBox = tester.getRect(find.byType(CustomSliderWithTooltip));
      // Tap near the right edge to select max stop (6).
      await tester.tapAt(Offset(sliderBox.right - 20, sliderBox.top + 25));
      await tester.pumpAndSettle();
      expect(changes, isNotEmpty);
      expect(changes.last, equals(6.0));

      // Tap near the left edge to select min stop (0).
      await tester.tapAt(Offset(sliderBox.left + 20, sliderBox.top + 25));
      await tester.pumpAndSettle();
      expect(changes.last, equals(0.0));

      // Drag from left toward midpoint (~3) and verify intermediate + snapped release.
      changes.clear();
      final gesture = await tester.startGesture(
        Offset(sliderBox.left + 25, sliderBox.top + 25),
      );
      await tester.pump();
      await gesture.moveBy(const Offset(145, 0));
      await tester.pump();
      expect(changes.any((v) => v > 0.0 && v < 6.0), isTrue);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(changes.last, equals(changes.last.roundToDouble()));
    });

    testWidgets('reverses direction properly in RTL and handles bright accent colors + tooltip', (tester) async {
      double latest = 3.0;

      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 340,
                  child: CustomSliderWithTooltip(
                    min: 0,
                    max: 6,
                    divisions: 6,
                    initialValue: 3,
                    defaultValue: 3,
                    showValueTooltip: true,
                    activeColor: const Color(0xFFEAB308),
                    unfocusedActiveColor: const Color(0xFFEAB308),
                    minLabel: 'Start',
                    maxLabel: 'End',
                    onChanged: (val) => latest = val,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sliderBox = tester.getRect(find.byType(CustomSliderWithTooltip));
      // In RTL, left end is max (6.0) and right end is min (0.0).
      await tester.tapAt(Offset(sliderBox.left + 20, sliderBox.center.dy));
      await tester.pumpAndSettle();
      expect(latest, equals(6.0));

      await tester.tapAt(Offset(sliderBox.right - 20, sliderBox.center.dy));
      await tester.pumpAndSettle();
      expect(latest, equals(0.0));
    });

    testWidgets('lays out cleanly inside SliverFillRemaining without intrinsic layout exceptions', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const Expanded(child: SizedBox()),
                        CustomSliderWithTooltip(
                          min: 0,
                          max: 6,
                          divisions: 6,
                          initialValue: 3,
                          defaultValue: 3,
                          showValueTooltip: false,
                          minLabel: 'Very Unpleasant',
                          maxLabel: 'Very Pleasant',
                          onChanged: (_) {},
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CustomSliderWithTooltip), findsOneWidget);
      expect(find.text('Very Unpleasant'), findsOneWidget);
    });
  });
}
