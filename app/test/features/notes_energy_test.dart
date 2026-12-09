import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';

import '../support/test_harness.dart';

void main() {
  testWidgets(
    'Notes & energy hides private cd entries, renders notes/energy and shows Mood empty state',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: const [
          Event(
            id: 'cd1',
            date: '2026-12-07',
            time: '23:15',
            type: EventType.cd,
            qty: 1,
          ),
          Event(
            id: 'n-cd-time',
            date: '2026-12-07',
            time: '23:15',
            type: EventType.note,
            label: 'Private time note',
          ),
          Event(
            id: 'n-cd-word',
            date: '2026-12-07',
            time: '11:00',
            type: EventType.note,
            label: 'Mentioned cd word',
          ),
          Event(
            id: 'n-ok',
            date: '2026-12-07',
            time: '14:00',
            type: EventType.note,
            label: 'Booked ticket',
          ),
          Event(
            id: 'e1',
            date: '2026-12-07',
            time: '19:45',
            type: EventType.energy,
            label: 'Low energy',
          ),
        ],
      );
      await h.pump(tester, '/notes');

      expect(find.text('Notes & energy'), findsWidgets);
      expect(find.text('hidden'), findsOneWidget);
      expect(find.text('not logged yet'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Booked ticket'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Booked ticket'), findsOneWidget);
      expect(find.text('Private time note'), findsNothing);
      expect(find.text('Mentioned cd word'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Low energy'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Low energy'), findsOneWidget);

      await h.dispose(tester);
    },
  );
}
