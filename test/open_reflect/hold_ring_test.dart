import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_jot/app/modules/open_reflect/widgets/reflect_hold_ring.dart';

/// Stand-in for the Home "+" button: paints a background (so it can be hit)
/// and counts taps the way CustomIconButton does.
class _Plus extends StatelessWidget {
  final VoidCallback onTap;
  const _Plus({required this.onTap});

  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: const ColoredBox(
          key: Key('plus'),
          color: Color(0xFF6750A4),
          child: SizedBox(width: 56, height: 56),
        ),
      );
}

class _Harness {
  int taps = 0;
  int holds = 0;
}

Future<_Harness> pumpRing(WidgetTester tester, {required bool enabled}) async {
  final h = _Harness();
  await tester.pumpWidget(MaterialApp(
    home: Center(
      child: ReflectHoldRing(
        enabled: enabled,
        ringColor: const Color(0xFF6750A4),
        onHoldComplete: () => h.holds++,
        child: _Plus(onTap: () => h.taps++),
      ),
    ),
  ));
  return h;
}

Finder get plus => find.byKey(const Key('plus'));

/// True while the ring painter would draw something (animation value > 0).
double ringValue(WidgetTester tester) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(of: find.byType(ReflectHoldRing), matching: find.byType(CustomPaint)).first,
  );
  final painter = paint.foregroundPainter;
  if (painter == null) return -1;
  // ignore: avoid_dynamic_calls
  return ((painter as dynamic).progress as Animation<double>).value;
}

void main() {
  group('OpenReflect off: identical to standard OpenJot', () {
    testWidgets('no long-press recognizer and no painter are added', (tester) async {
      await pumpRing(tester, enabled: false);
      final detector = tester.widget<RawGestureDetector>(
        find.descendant(of: find.byType(ReflectHoldRing), matching: find.byType(RawGestureDetector)).first,
      );
      expect(detector.gestures, isEmpty);
      expect(ringValue(tester), -1, reason: 'no ring painter at all');
    });

    testWidgets('a quick tap opens Quick Entry', (tester) async {
      final h = await pumpRing(tester, enabled: false);
      await tester.tap(plus);
      await tester.pump();
      expect(h.taps, 1);
      expect(h.holds, 0);
    });

    testWidgets('a long press does nothing extra (and never opens OpenReflect)', (tester) async {
      final h = await pumpRing(tester, enabled: false);
      await tester.longPress(plus);
      await tester.pumpAndSettle();
      expect(h.holds, 0);
    });
  });

  group('OpenReflect on', () {
    testWidgets('a quick tap opens Quick Entry and the ring never appears', (tester) async {
      final h = await pumpRing(tester, enabled: true);
      final g = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(const Duration(milliseconds: 80));
      expect(ringValue(tester), 0, reason: 'no flash on a quick tap');
      await g.up();
      await tester.pumpAndSettle();
      expect(h.taps, 1);
      expect(h.holds, 0);
    });

    testWidgets('a slower tap (300 ms) still opens Quick Entry', (tester) async {
      final h = await pumpRing(tester, enabled: true);
      final g = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(const Duration(milliseconds: 300));
      await g.up();
      await tester.pumpAndSettle();
      expect(h.taps, 1);
      expect(h.holds, 0);
    });

    testWidgets('holding fills the ring, then opens OpenReflect once and does not tap', (tester) async {
      final h = await pumpRing(tester, enabled: true);
      final g = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 150));
      expect(ringValue(tester), greaterThan(0), reason: 'ring is filling');
      expect(h.holds, 0, reason: 'not yet');
      await tester.pump(const Duration(milliseconds: 300));
      expect(h.holds, 1);
      await g.up();
      await tester.pumpAndSettle();
      expect(h.holds, 1);
      expect(h.taps, 0);
      expect(ringValue(tester), 0, reason: 'ring cleared after opening');
    });

    testWidgets('letting go early fades the ring and opens nothing (no stuck ring)', (tester) async {
      final h = await pumpRing(tester, enabled: true);
      final g = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 120));
      expect(ringValue(tester), greaterThan(0));
      await g.up();
      await tester.pumpAndSettle();
      expect(ringValue(tester), 0);
      expect(h.holds, 0);
      expect(h.taps, 0);
    });

    testWidgets('dragging away cancels cleanly (no stuck ring)', (tester) async {
      final h = await pumpRing(tester, enabled: true);
      final g = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(const Duration(milliseconds: 50));
      await g.moveBy(const Offset(0, -80));
      await tester.pump(const Duration(milliseconds: 900));
      await g.up();
      await tester.pumpAndSettle();
      expect(ringValue(tester), 0);
      expect(h.holds, 0);
    });

    testWidgets('turning OpenReflect off mid-hold clears the ring and keeps the button', (tester) async {
      var enabled = true;
      late StateSetter set;
      var holds = 0;
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: StatefulBuilder(builder: (context, setState) {
            set = setState;
            return ReflectHoldRing(
              enabled: enabled,
              ringColor: const Color(0xFF6750A4),
              onHoldComplete: () => holds++,
              child: _Plus(onTap: () {}),
            );
          }),
        ),
      ));
      final plusElement = tester.element(plus);
      final g = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      set(() => enabled = false);
      await tester.pump();
      expect(tester.element(plus), same(plusElement), reason: 'button not recreated');
      await tester.pump(const Duration(milliseconds: 500));
      await g.up();
      await tester.pumpAndSettle();
      expect(holds, 0);
      expect(ringValue(tester), -1);
    });

    testWidgets('dots effect expands monotonically while holding', (tester) async {
      final h = await pumpRing(tester, enabled: true);
      final g = await tester.startGesture(tester.getCenter(plus));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 20));
      await tester.pump(const Duration(milliseconds: 90));
      final early = ringValue(tester);
      await tester.pump(const Duration(milliseconds: 140));
      final later = ringValue(tester);
      expect(early, greaterThan(0));
      expect(later, greaterThan(early));
      expect(tester.takeException(), isNull);
      await g.up();
      await tester.pumpAndSettle();
      expect(h.holds, 0);
    });
  });
}
