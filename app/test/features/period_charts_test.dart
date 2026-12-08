import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/domain/viewer/period.dart';
import 'package:starting_again/domain/viewer/period_metrics.dart';
import 'package:starting_again/features/viewer/widgets/period_charts.dart';

import '../support/test_harness.dart';

void main() {
  testWidgets('MonthBars renders 10 dashes on 10 nulls and 2 bars', (
    tester,
  ) async {
    final values = <double?>[for (var i = 0; i < 10; i++) null, 6.4, 8.1];
    await tester.pumpWidget(
      MaterialApp(
        theme: testTheme(),
        home: Scaffold(
          body: MonthBars(values: values, color: const Color(0xFFD95926)),
        ),
      ),
    );
    expect(find.text('—'), findsNWidgets(10));
    for (var i = 0; i < 10; i++) {
      expect(find.byKey(Key('month-bar-$i')), findsNothing);
    }
    expect(find.byKey(const Key('month-bar-10')), findsOneWidget);
    expect(find.byKey(const Key('month-bar-11')), findsOneWidget);
  });

  testWidgets(
    'CalendarHeatmap aligns Dec 2026 to Tuesday, enforces >=44px cells and calls onDay',
    (tester) async {
      String? tapped;
      final dec = Period.containing(PeriodKind.month, '2026-12-07');
      await tester.pumpWidget(
        MaterialApp(
          theme: testTheme(),
          home: Scaffold(
            body: CalendarHeatmap(
              month: dec,
              values: const {'2026-12-01': 5, '2026-12-06': 14},
              firstDate: '2026-11-11',
              today: '2026-12-07',
              color: const Color(0xFFD95926),
              onDay: (d) => tapped = d,
            ),
          ),
        ),
      );

      // 31 day cells exist; 1 Dec sits in column index 1 (Tuesday).
      for (var d = 1; d <= 31; d++) {
        final iso = '2026-12-${d.toString().padLeft(2, '0')}';
        final cell = find.byKey(Key('cal-$iso'));
        expect(cell, findsOneWidget);
        final rect = tester.getRect(cell);
        expect(
          rect.width >= 44 && rect.height >= 44,
          isTrue,
          reason: '$iso $rect',
        );
      }
      final dec1 = tester.getRect(find.byKey(const Key('cal-2026-12-01')));
      final dec2 = tester.getRect(find.byKey(const Key('cal-2026-12-02')));
      final dec7 = tester.getRect(find.byKey(const Key('cal-2026-12-07')));
      expect(dec1.top, closeTo(dec2.top, 0.1));
      expect(dec7.left < dec1.left, isTrue);

      await tester.tap(find.byKey(const Key('cal-2026-12-06')));
      await tester.pump();
      expect(tapped, '2026-12-06');
    },
  );

  testWidgets(
    'DailyBars omits bars for null days and draws left budget label',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: testTheme(),
          home: const Scaffold(
            body: DailyBars(
              days: ['2026-12-01', '2026-12-02', '2026-12-03'],
              values: [6, null, 4],
              color: Color(0xFFD95926),
              budget: 5,
              budgetLabel: 'budget 5',
              usual: UsualRange(4, 7),
            ),
          ),
        ),
      );
      expect(find.byKey(const Key('bar-2026-12-01')), findsOneWidget);
      expect(find.byKey(const Key('bar-2026-12-02')), findsNothing);
      expect(find.byKey(const Key('bar-2026-12-03')), findsOneWidget);
      expect(find.text('budget 5'), findsOneWidget);
    },
  );
}
