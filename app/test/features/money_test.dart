import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';
import 'package:starting_again/features/viewer/widgets/viewer_page.dart';

import '../support/test_harness.dart';

void main() {
  final seeded = [
    const Event(
      id: 'nov-lp',
      date: '2026-11-15',
      type: EventType.spend,
      amountInr: 500,
      category: 'food.groceries',
      channel: 'quick_commerce',
      merchant: 'Zepto',
      bucket: 'flex',
      source: 'lazypay',
    ),
    const Event(
      id: 'nov-bill',
      date: '2026-11-16',
      type: EventType.spend,
      amountInr: 1537,
      category: 'bills.electricity',
      bucket: 'fixed',
      place: 'dewas_home',
      label: 'Dewas electricity',
    ),
    const Event(
      id: 'dec-tob',
      date: '2026-12-07',
      type: EventType.spend,
      amountInr: 240,
      category: 'tobacco',
      channel: 'quick_commerce',
      merchant: 'Zepto',
      bucket: 'flex',
      source: 'lazypay',
    ),
    const Event(
      id: 'dec-alc',
      date: '2026-12-07',
      type: EventType.spend,
      amountInr: 900,
      category: 'alcohol',
      bucket: 'flex',
      source: 'lazypay',
    ),
    const Event(
      id: 'dec-ride',
      date: '2026-12-07',
      type: EventType.spend,
      amountInr: 120,
      category: 'transport.ride',
      channel: 'ride_app',
      bucket: 'flex',
      purpose: 'office',
    ),
    const Event(
      id: 'dec-bill',
      date: '2026-12-07',
      type: EventType.spend,
      amountInr: 1090,
      category: 'bills.electricity',
      bucket: 'fixed',
      place: 'thane_room',
      label: 'Thane electricity',
    ),
    const Event(
      id: 'dec-xfer',
      date: '2026-12-07',
      type: EventType.transfer,
      amountInr: 9999,
      category: 'to_person',
    ),
  ];

  testWidgets(
    'Money shows Phase 3 views, differs LazyPay by month, shows 12 Year slots and ignores transfers',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: seeded,
      );
      await h.pump(tester, '/money');

      expect(find.text('Vice cost'), findsOneWidget);
      expect(find.text('₹1,140'), findsWidgets);
      expect(find.text('tobacco ₹240 + alcohol ₹900'), findsOneWidget);
      expect(find.text('Convenience cost'), findsOneWidget);
      expect(find.text('₹120'), findsWidgets);
      expect(find.textContaining('₹9,999'), findsNothing);

      await tester.scrollUntilVisible(
        find.text('Cost per place'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Thane room'), findsOneWidget);
      expect(find.text('₹1,090'), findsWidgets);

      // Month LazyPay: Dec ₹1,140 vs Nov ₹500
      await tester.scrollUntilVisible(
        find.byKey(const Key('period-kind-month')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('period-kind-month')));
      await h.settle(tester);
      await tester.scrollUntilVisible(
        find.text('Pay later · LazyPay'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('₹1,140'), findsWidgets);

      await tester.scrollUntilVisible(
        find.byKey(const Key('period-prev')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('period-prev')));
      await h.settle(tester);
      await tester.scrollUntilVisible(
        find.text('Pay later · LazyPay'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('₹500'), findsWidgets);

      // Year shows 12 month slots with Jan–Oct as —
      await tester.scrollUntilVisible(
        find.byKey(const Key('period-kind-year')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('period-kind-year')));
      await h.settle(tester);
      expect(find.text('—'), findsNWidgets(10));
      expect(find.byKey(const Key('month-bar-10')), findsOneWidget);
      expect(find.byKey(const Key('month-bar-11')), findsOneWidget);

      await h.dispose(tester);
    },
  );

  testWidgets(
    'Ordered vs bought at a shop ignores rent and shows day-to-day spending note',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: const [
          Event(
            id: 'r1',
            date: '2026-12-07',
            type: EventType.spend,
            amountInr: 5000,
            category: 'housing.rent',
            bucket: 'fixed',
            label: 'Rent',
          ),
          Event(
            id: 's1',
            date: '2026-12-07',
            type: EventType.spend,
            amountInr: 200,
            category: 'food.groceries',
            bucket: 'flex',
          ),
        ],
      );
      await h.pump(tester, '/money');

      await tester.scrollUntilVisible(
        find.text('Ordered vs bought at a shop'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('day-to-day spending'), findsOneWidget);
      final card = find.ancestor(
        of: find.text('Ordered vs bought at a shop'),
        matching: find.byType(VCard),
      );
      expect(
        find.descendant(of: card, matching: find.text('₹200')),
        findsWidgets,
      );
      expect(
        find.descendant(of: card, matching: find.text('₹5,000')),
        findsNothing,
      );

      await h.dispose(tester);
    },
  );

  testWidgets('Money shows Travel spend (purpose) and grouped Orders', (
    tester,
  ) async {
    final h = TestAppHarness.create(
      clock: FixedClock.ist(2026, 12, 7, 23),
      events: const [
        Event(
          id: 'tr1',
          date: '2026-12-07',
          time: '09:15',
          type: EventType.spend,
          amountInr: 340,
          category: 'transport.ride',
          channel: 'ride_app',
          purpose: 'office',
          bucket: 'flex',
          label: 'Rapido to office',
        ),
        Event(
          id: 'tr2',
          date: '2026-12-07',
          time: '19:00',
          type: EventType.spend,
          amountInr: 50,
          category: 'transport.public',
          purpose: 'other',
          bucket: 'flex',
          label: 'Metro',
        ),
        Event(
          id: 'z1',
          date: '2026-12-07',
          time: '15:57',
          type: EventType.spend,
          amountInr: 240,
          category: 'tobacco',
          channel: 'quick_commerce',
          merchant: 'Zepto',
          orderRef: 'Z-1207',
          bucket: 'flex',
        ),
        Event(
          id: 'z2',
          date: '2026-12-07',
          time: '15:57',
          type: EventType.spend,
          amountInr: 90,
          category: 'food.snacks_drinks',
          channel: 'quick_commerce',
          merchant: 'Zepto',
          orderRef: 'Z-1207',
          bucket: 'flex',
        ),
      ],
    );
    await h.pump(tester, '/money');

    await tester.scrollUntilVisible(
      find.text('Travel spend'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Travel spend'), findsOneWidget);
    expect(find.text('To or from office'), findsOneWidget);
    expect(find.text('₹390'), findsWidgets);

    await tester.scrollUntilVisible(
      find.text('Orders'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Orders'), findsOneWidget);
    expect(find.text('Zepto · 15:57'), findsOneWidget);
    expect(find.text('tobacco ₹240 · snacks drinks ₹90'), findsOneWidget);
    expect(find.text('₹330'), findsWidgets);

    await h.dispose(tester);
  });
}
