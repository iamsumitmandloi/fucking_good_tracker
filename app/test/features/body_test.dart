import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';

import '../support/test_harness.dart';

void main() {
  testWidgets(
    'Body always shows Water and Breakfast protein as not logged yet when absent',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: const [
          Event(
            id: 'st1',
            date: '2026-12-07',
            type: EventType.steps,
            qty: 4000,
          ),
          Event(
            id: 'st2',
            date: '2026-12-07',
            type: EventType.steps,
            qty: 9200,
          ),
          Event(
            id: 'w1',
            date: '2026-12-07',
            type: EventType.weight,
            qty: 87.4,
          ),
          Event(
            id: 'ex1',
            date: '2026-12-07',
            time: '07:30',
            type: EventType.exercise,
            label: 'Upper body push',
          ),
        ],
      );
      await h.pump(tester, '/body');

      expect(find.text('Water'), findsWidgets);
      expect(find.text('Breakfast protein'), findsOneWidget);
      expect(find.textContaining('not logged yet'), findsNWidgets(2));
      expect(find.textContaining('9,200', findRichText: true), findsOneWidget);
      expect(find.textContaining('87.4', findRichText: true), findsWidgets);
      await tester.scrollUntilVisible(
        find.text('Upper body push'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Upper body push'), findsOneWidget);

      await h.dispose(tester);
    },
  );
}
