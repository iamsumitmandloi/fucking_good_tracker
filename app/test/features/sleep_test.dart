import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';

import '../support/test_harness.dart';

void main() {
  final seeded = [
    // Overlapping 14.6h rows waking on 25 Nov
    const Event(
      id: 's-ov1',
      date: '2026-11-24',
      time: '23:00',
      endTime: '06:50',
      type: EventType.sleep,
      qty: 7.8,
    ),
    const Event(
      id: 's-ov2',
      date: '2026-11-25',
      time: '00:15',
      endTime: '07:00',
      type: EventType.sleep,
      qty: 6.8,
    ),
    // Timed nights in Dec
    const Event(
      id: 's-1',
      date: '2026-12-01',
      time: '23:30',
      endTime: '07:00',
      type: EventType.sleep,
      qty: 7.5,
    ),
    const Event(
      id: 's-2',
      date: '2026-12-05',
      time: '00:30',
      endTime: '08:00',
      type: EventType.sleep,
      qty: 7.5,
    ),
    // Afternoon nap on 6 Dec — must stay out of night sleep
    const Event(
      id: 'n-dec6',
      date: '2026-12-06',
      time: '17:00',
      endTime: '18:30',
      type: EventType.nap,
      qty: 1.5,
      unit: 'h',
      label: 'Afternoon nap',
    ),
  ];

  testWidgets(
    'Sleep excludes naps from nightly sleep, flags 14.6h overlaps, and shows Month bedtime dots',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: seeded,
      );
      await h.pump(tester, '/sleep');

      // Switch to Month view: December shows Dec 6 nap in Naps (not Dec 7 sleep bar) + bedtime dots.
      await tester.tap(find.byKey(const Key('period-kind-month')));
      await h.settle(tester);
      expect(find.byKey(const Key('bed-dot-2026-12-02')), findsOneWidget);
      expect(find.byKey(const Key('bed-dot-2026-12-05')), findsOneWidget);
      expect(find.byKey(const Key('bar-2026-12-07')), findsNothing);

      await tester.scrollUntilVisible(
        find.text('1h 30m'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('Afternoon nap'), findsOneWidget);
      expect(find.text('1h 30m'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('period-prev')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      // Step back to November: 25 Nov overlap appears under Data to check.
      await tester.tap(find.byKey(const Key('period-prev')));
      await h.settle(tester);
      await tester.scrollUntilVisible(
        find.text('Data to check'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Data to check'), findsOneWidget);
      expect(find.textContaining('Two sleep rows overlap'), findsOneWidget);

      await h.dispose(tester);
    },
  );
}
