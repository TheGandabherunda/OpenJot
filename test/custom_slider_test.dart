import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

    testWidgets(
        'commitOnStop defers mood updates until release or tap-up and tracks last selected stop',
        (tester) async {
      final changes = <double>[];
      final ends = <double>[];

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
                  initialValue: 2,
                  markLastSelected: true,
                  commitOnStop: true,
                  showValueTooltip: false,
                  minLabel: 'Very Unpleasant',
                  maxLabel: 'Very Pleasant',
                  onChanged: changes.add,
                  onChangeEnd: ends.add,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sliderBox = tester.getRect(find.byType(CustomSliderWithTooltip));
      final semanticsFinder = find.descendant(
        of: find.byType(CustomSliderWithTooltip),
        matching: find.byWidgetPredicate((w) => w is Semantics),
      );
      expect(
        tester.widget<Semantics>(semanticsFinder).properties.value,
        equals('2'),
      );

      // Drag from stop ~2 rightwards toward stop ~5 without lifting.
      final startX = sliderBox.left + (sliderBox.width * (2 / 6));
      final dragGesture =
          await tester.startGesture(Offset(startX, sliderBox.top + 25));
      await tester.pump();
      await dragGesture.moveBy(const Offset(140, 0));
      await tester.pump();

      // Mood must NOT update while sliding.
      expect(changes, isEmpty);
      expect(ends, isEmpty);
      expect(
        tester.widget<Semantics>(semanticsFinder).properties.value,
        equals('2'),
      );

      // Stopping (releasing) at the target commits the snapped stop.
      await dragGesture.up();
      await tester.pumpAndSettle();
      expect(changes, hasLength(1));
      expect(ends, hasLength(1));
      expect(changes.single, equals(ends.single));
      expect(changes.single, greaterThanOrEqualTo(4.0));
      expect(changes.single, equals(changes.single.roundToDouble()));

      // Tap near min edge commits only on tapUp.
      changes.clear();
      ends.clear();
      final tapGesture =
          await tester.startGesture(Offset(sliderBox.left + 20, sliderBox.top + 25));
      await tester.pump(const Duration(milliseconds: 80));
      expect(changes, isEmpty);
      await tapGesture.up();
      await tester.pumpAndSettle();
      expect(changes, equals([0.0]));
      expect(ends, equals([0.0]));
    });

    testWidgets(
        'markLastSelected keeps hollow ring at previous stop after committing a new mood',
        (tester) async {
      final boundaryKey = GlobalKey();
      double committed = 2.0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: boundaryKey,
                child: SizedBox(
                  width: 348,
                  child: CustomSliderWithTooltip(
                    min: 0,
                    max: 6,
                    divisions: 6,
                    initialValue: committed,
                    markLastSelected: true,
                    commitOnStop: true,
                    showValueTooltip: false,
                    activeColor: Colors.white,
                    unfocusedActiveColor: Colors.white,
                    inactiveColor: const Color(0xFF404040),
                    inactiveDotColor: const Color(0xFFAAAAAA),
                    unfocusedTrackHeight: 48,
                    focusedTrackHeight: 48,
                    onChanged: (v) => committed = v,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Drag from stop 2 (x = 124) to stop 5 (x = 274) and release.
      final box = tester.getRect(find.byType(CustomSliderWithTooltip));
      final gesture = await tester.startGesture(
        Offset(box.left + 124, box.top + 24),
      );
      await tester.pump();
      await gesture.moveTo(Offset(box.left + 274, box.top + 24));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(committed, equals(5.0));

      Future<int> redAt(ByteData bytes, int width, int x, int y) async =>
          bytes.getUint8((y * width + x) * 4);

      await tester.runAsync(() async {
        final boundary = boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1.0);
        final bytes =
            (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
        final w = image.width;

        // Stop 2 (x = 124) stays a hollow ring: bright white center, darker ring perimeter.
        expect(await redAt(bytes, w, 124, 24), greaterThan(240));
        expect(await redAt(bytes, w, 128, 24), lessThan(220));

        // Stop 3 (x = 174) is a plain solid dot: dark center pixel.
        expect(await redAt(bytes, w, 174, 24), lessThan(220));

        image.dispose();
      });
    });
  });
}
