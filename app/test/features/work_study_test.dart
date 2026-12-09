import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';

import '../support/test_harness.dart';

void main() {
  testWidgets(
    'Work & study shows study minutes/topic, job actions, work log and always-visible Screen time empty state',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: const [
          Event(
            id: 'st1',
            date: '2026-12-07',
            time: '16:00',
            type: EventType.study,
            qty: 45,
            unit: 'min',
            label: 'Isolates',
          ),
          Event(
            id: 'jb1',
            date: '2026-12-07',
            time: '19:30',
            type: EventType.jobAction,
            label: 'interview',
            note: 'GoCharting',
          ),
          Event(
            id: 'wk1',
            date: '2026-12-07',
            time: '11:00',
            type: EventType.work,
            label: 'Shipped Plan C views',
          ),
        ],
      );
      await h.pump(tester, '/work');

      expect(find.text('Work & study'), findsWidgets);
      expect(find.text('45 min total'), findsOneWidget);
      expect(find.text('Screen time'), findsWidgets);
      expect(find.text('not logged yet'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Isolates'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Isolates'), findsOneWidget);
      expect(find.text('GoCharting'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Shipped Plan C views'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Shipped Plan C views'), findsOneWidget);

      await h.dispose(tester);
    },
  );
}
