import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';

import '../support/test_harness.dart';

void main() {
  final seeded = [
    const Event(
      id: 'c1',
      date: '2026-11-30',
      type: EventType.cigarette,
      qty: 6,
      time: '10:00',
    ),
    const Event(
      id: 'c2',
      date: '2026-12-01',
      type: EventType.cigarette,
      qty: 4,
      time: '14:00',
    ),
    const Event(
      id: 'b1',
      date: '2026-12-01',
      type: EventType.busBoard,
      time: '09:00',
    ),
    const Event(
      id: 'b2',
      date: '2026-12-01',
      type: EventType.busArrive,
      time: '10:00',
    ),
    const Event(
      id: 'c3',
      date: '2026-12-02',
      type: EventType.cigarette,
      qty: 7,
      time: '17:00',
    ),
    const Event(
      id: 'b3',
      date: '2026-12-02',
      type: EventType.busBoard,
      time: '09:00',
    ),
    const Event(
      id: 'b4',
      date: '2026-12-02',
      type: EventType.busArrive,
      time: '10:00',
    ),
    const Event(
      id: 'c4',
      date: '2026-12-03',
      type: EventType.cigarette,
      qty: 5,
      time: '18:00',
    ),
    const Event(
      id: 'c5',
      date: '2026-12-04',
      type: EventType.cigarette,
      qty: 8,
      time: '21:00',
    ),
    const Event(
      id: 'c6',
      date: '2026-12-05',
      type: EventType.cigarette,
      qty: 6,
      time: '16:30',
    ),
    const Event(
      id: 't1',
      date: '2026-12-07',
      type: EventType.spend,
      amountInr: 340,
      category: 'tobacco',
    ),
    const Event(
      id: 'c7',
      date: '2026-12-07',
      type: EventType.cigarette,
      qty: 5,
      time: '17:30',
    ),
  ];

  testWidgets(
    'Smoking shows left budget label, clipped Dec week bar, real tobacco spend and hides <3-day pattern bars',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: seeded,
      );
      await h.pump(tester, '/smoking');

      // Tobacco spend comes from real rows (₹340), never cigPrice=25.
      expect(find.text('₹340'), findsOneWidget);

      // Budget label sits at the left edge of the chart.
      final budgetLbl = find.text('budget 5');
      expect(budgetLbl, findsOneWidget);
      final lblRect = tester.getRect(budgetLbl);
      final barRect = tester.getRect(find.byKey(const Key('bar-2026-12-07')));
      expect(lblRect.left < barRect.right, isTrue);

      // Office pattern has only 2 office days -> comparison bars hidden.
      await tester.scrollUntilVisible(
        find.text('What goes with it'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('last 8 days · patterns, not causes'), findsOneWidget);
      expect(find.text('Needs 3+ days on each side.'), findsWidgets);
      expect(find.textContaining(' /day'), findsNothing);

      // Scroll back up to Month tab.
      await tester.scrollUntilVisible(
        find.byKey(const Key('period-kind-month')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      // Month view clips 30 Nov – 6 Dec to 1–6 Dec.
      await tester.tap(find.byKey(const Key('period-kind-month')));
      await h.settle(tester);
      expect(find.text('1–6 Dec'), findsOneWidget);
      expect(find.text('30 Nov–6 Dec'), findsNothing);

      await h.dispose(tester);
    },
  );
}
