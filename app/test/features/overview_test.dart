import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';
import 'package:starting_again/features/viewer/day/day_screen.dart';
import 'package:starting_again/features/viewer/widgets/day_row.dart';

import '../support/test_harness.dart';

void main() {
  final seeded = [
    const Event(
      id: 'c1',
      date: '2026-11-11',
      type: EventType.cigarette,
      qty: 4,
    ),
    const Event(
      id: 's1',
      date: '2026-11-11',
      time: '23:00',
      endTime: '06:30',
      type: EventType.sleep,
      qty: 7.5,
    ),
    const Event(
      id: 'm1',
      date: '2026-11-11',
      type: EventType.spend,
      amountInr: 300,
      category: 'food.eating_out',
    ),
    const Event(
      id: 'st1',
      date: '2026-11-11',
      type: EventType.steps,
      qty: 8000,
    ),
    const Event(
      id: 'c2',
      date: '2026-12-01',
      type: EventType.cigarette,
      qty: 6,
    ),
    const Event(
      id: 'c3',
      date: '2026-12-06',
      type: EventType.cigarette,
      qty: 9,
    ),
    const Event(
      id: 'm2',
      date: '2026-12-06',
      type: EventType.spend,
      amountInr: 450,
      category: 'tobacco',
    ),
    const Event(
      id: 'c4',
      date: '2026-12-07',
      type: EventType.cigarette,
      qty: 5,
    ),
    const Event(
      id: 's2',
      date: '2026-12-06',
      time: '23:30',
      endTime: '07:00',
      type: EventType.sleep,
      qty: 7.5,
    ),
    const Event(
      id: 'm3',
      date: '2026-12-07',
      type: EventType.spend,
      amountInr: 200,
      category: 'food.tea_coffee',
    ),
    const Event(
      id: 'st2',
      date: '2026-12-07',
      type: EventType.steps,
      qty: 9500,
    ),
  ];

  testWidgets(
    'Overview shows 7 DayRows, Month heatmap + Spend legend, and hides missing prev delta',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: seeded,
      );
      await h.pump(tester, '/overview');

      expect(find.byType(DayRow), findsNWidgets(7));
      expect(find.text('Using the last 27 days'), findsOneWidget);

      await tester.tap(find.byKey(const Key('period-kind-month')));
      await h.settle(tester);
      expect(find.text('December 2026'), findsOneWidget);
      for (var d = 1; d <= 31; d++) {
        expect(
          find.byKey(Key('cal-2026-12-${d.toString().padLeft(2, '0')}')),
          findsOneWidget,
        );
      }

      await tester.tap(find.byKey(const Key('metric-chip-spend')));
      await h.settle(tester);
      expect(find.textContaining('₹'), findsWidgets);

      // Step back to November: no previous period, so no "vs last" comparison.
      await tester.tap(find.byKey(const Key('period-prev')));
      await h.settle(tester);
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.textContaining('vs last'), findsNothing);

      // Switch back to current week and tap a tracked DayRow -> opens DayScreen.
      await tester.tap(find.byKey(const Key('period-kind-week')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('day-row-2026-12-07')));
      await h.settle(tester);
      expect(find.byType(DayScreen), findsOneWidget);

      await h.dispose(tester);
    },
  );

  testWidgets(
    'Overview fallback shows exact N days for 9-15 Nov week starting 11 Nov',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: seeded,
      );
      await h.pump(tester, '/overview');

      // Step back from 7-13 Dec -> 30 Nov-6 Dec -> 23-29 Nov -> 16-22 Nov -> 9-15 Nov.
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byKey(const Key('period-prev')));
        await h.settle(tester);
      }
      expect(find.text('9 – 15 Nov'), findsOneWidget);
      expect(find.text('Using the last 5 days'), findsOneWidget);

      await h.dispose(tester);
    },
  );

  testWidgets(
    'Overview with no events shows dashes in all 4 cards and no zero',
    (tester) async {
      final h = TestAppHarness.create(clock: FixedClock.ist(2026, 12, 7, 23));
      await h.pump(tester, '/overview');

      expect(find.text('—'), findsAtLeastNWidgets(4));
      expect(find.text('0'), findsNothing);
      await h.dispose(tester);
    },
  );
}
