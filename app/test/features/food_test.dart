import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';

import '../support/test_harness.dart';

void main() {
  testWidgets(
    'Food shows meals, teas, late eating, spend split and honest empty state',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: const [
          Event(
            id: 'm1',
            date: '2026-12-07',
            time: '13:00',
            type: EventType.meal,
            label: 'Lunch',
          ),
          Event(
            id: 'm2',
            date: '2026-12-07',
            time: '22:30',
            type: EventType.snack,
            label: 'Late snack',
          ),
          Event(
            id: 't1',
            date: '2026-12-07',
            time: '16:00',
            type: EventType.tea,
            qty: 2,
          ),
          Event(
            id: 'sp1',
            date: '2026-12-07',
            type: EventType.spend,
            amountInr: 300,
            category: 'food.delivery_meal',
            bucket: 'flex',
          ),
          Event(
            id: 'sp2',
            date: '2026-12-07',
            type: EventType.spend,
            amountInr: 100,
            category: 'food.groceries',
            bucket: 'flex',
          ),
        ],
      );
      await h.pump(tester, '/food');

      expect(find.text('Meals and snacks'), findsOneWidget);
      expect(find.text('1 meals, 1 snacks'), findsOneWidget);
      expect(find.text('2 teas, 0 coffees'), findsOneWidget);
      expect(find.text('₹400'), findsWidgets);

      await tester.scrollUntilVisible(
        find.text('Where food money went'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Delivered meals'), findsOneWidget);
      expect(
        find.textContaining('75% was cooked by someone else.'),
        findsOneWidget,
      );

      await tester.scrollUntilVisible(
        find.text('1 time after 22:00'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('1 time after 22:00'), findsOneWidget);

      await h.dispose(tester);
    },
  );

  testWidgets('Food empty period shows dashes and no zeros', (tester) async {
    final h = TestAppHarness.create(clock: FixedClock.ist(2026, 12, 7, 23));
    await h.pump(tester, '/food');

    expect(
      find.text('No meals or snacks logged in this period.'),
      findsOneWidget,
    );
    expect(find.text('No food spend in this period.'), findsOneWidget);
    expect(find.text('₹0'), findsNothing);
    await h.dispose(tester);
  });
}
