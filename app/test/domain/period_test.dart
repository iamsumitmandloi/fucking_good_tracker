import 'package:flutter_test/flutter_test.dart';
import 'package:starting_again/domain/viewer/period.dart';

void main() {
  group('Period', () {
    test('week starts on Monday and ends on Sunday', () {
      final p = Period.containing(PeriodKind.week, '2026-12-07');
      expect(p.start, '2026-12-07');
      expect(p.end, '2026-12-13');
      expect(p.label, '7 – 13 Dec');
      expect(p.days.length, 7);
    });

    test('partial first week clips tracked days to firstDate and today', () {
      final p = Period.containing(PeriodKind.week, '2026-11-11');
      expect(p.start, '2026-11-09');
      expect(p.end, '2026-11-15');
      expect(p.tracked('2026-11-11', '2026-12-07'), [
        '2026-11-11',
        '2026-11-12',
        '2026-11-13',
        '2026-11-14',
        '2026-11-15',
      ]);
    });

    test(
      'week crossing year end stays a single week and labels both months',
      () {
        final p = Period.containing(PeriodKind.week, '2026-12-31');
        expect(p.start, '2026-12-28');
        expect(p.end, '2027-01-03');
        expect(p.label, '28 Dec – 3 Jan');
      },
    );

    test('month and year boundaries and labels', () {
      final m = Period.containing(PeriodKind.month, '2026-12-07');
      expect(m.start, '2026-12-01');
      expect(m.end, '2026-12-31');
      expect(m.label, 'December 2026');
      expect(m.tracked('2026-11-11', '2026-12-07').length, 7);

      final nov = Period.containing(PeriodKind.month, '2026-11-20');
      expect(nov.tracked('2026-11-11', '2026-12-07').first, '2026-11-11');
      expect(nov.tracked('2026-11-11', '2026-12-07').length, 20);

      final y = Period.containing(PeriodKind.year, '2026-12-07');
      expect(y.start, '2026-01-01');
      expect(y.end, '2026-12-31');
      expect(y.label, '2026');
      expect(y.days.length, 365);
    });

    test('shift steps cleanly across weeks, months and years', () {
      final decWeek = Period.containing(PeriodKind.week, '2026-12-07');
      expect(decWeek.shift(-4).start, '2026-11-09');

      final janMonth = Period.containing(PeriodKind.month, '2027-01-15');
      final prevMonth = janMonth.shift(-1);
      expect(prevMonth.start, '2026-12-01');
      expect(prevMonth.end, '2026-12-31');
      expect(prevMonth.label, 'December 2026');

      final year2026 = Period.containing(PeriodKind.year, '2026-12-07');
      expect(year2026.shift(-1).label, '2025');
      expect(year2026.shift(1).label, '2027');
    });

    test('hasPrev and hasNext stop at firstDate and today', () {
      final firstWeek = Period.containing(PeriodKind.week, '2026-11-11');
      expect(firstWeek.hasPrev('2026-11-11'), isFalse);
      expect(firstWeek.hasNext('2026-12-07'), isTrue);

      final curWeek = Period.containing(PeriodKind.week, '2026-12-07');
      expect(curWeek.hasPrev('2026-11-11'), isTrue);
      expect(curWeek.hasNext('2026-12-07'), isFalse);

      final curMonth = Period.containing(PeriodKind.month, '2026-12-07');
      expect(curMonth.hasNext('2026-12-07'), isFalse);

      final curYear = Period.containing(PeriodKind.year, '2026-12-07');
      expect(curYear.hasNext('2026-12-07'), isFalse);
    });

    test(
      'period entirely before tracking or in future has empty tracked list',
      () {
        final before = Period.containing(PeriodKind.week, '2026-11-01');
        expect(before.tracked('2026-11-11', '2026-12-07'), isEmpty);

        final future = Period.containing(PeriodKind.week, '2026-12-21');
        expect(future.tracked('2026-11-11', '2026-12-07'), isEmpty);
      },
    );
  });
}
