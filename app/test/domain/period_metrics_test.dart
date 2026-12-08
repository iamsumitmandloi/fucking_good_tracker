import 'package:flutter_test/flutter_test.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';
import 'package:starting_again/domain/viewer/day_view.dart';
import 'package:starting_again/domain/viewer/period.dart';
import 'package:starting_again/domain/viewer/period_metrics.dart';

Event _ev(
  String id,
  String date,
  EventType type, {
  String? time,
  String? end,
  double? qty,
  double? amount,
  String? category,
  String? label,
  String? channel,
  String? bucket,
  String? place,
  String? note,
  String source = 'mcp',
}) => Event(
  id: id,
  date: date,
  type: type,
  time: time,
  endTime: end,
  qty: qty,
  amountInr: amount,
  category: category,
  label: label,
  channel: channel,
  bucket: bucket,
  place: place,
  note: note,
  source: source,
);

void main() {
  group('usualRange & perDayDelta', () {
    test('computes linear-interpolated IQR and rejects < 4 logged days', () {
      final r = usualRange([1, 2, 3, 4, 5, 6, 7, 8]);
      expect(r, isNotNull);
      expect(r!.low, closeTo(2.75, 1e-9));
      expect(r.high, closeTo(6.25, 1e-9));

      expect(usualRange([null, 3, null]), isNull);
      expect(usualRange([1, 2, null, 3]), isNull);
    });

    test('perDayDelta handles missing values safely', () {
      expect(perDayDelta(8.9, 6.2), closeTo(2.7, 1e-9));
      expect(perDayDelta(null, 3), isNull);
      expect(perDayDelta(3, null), isNull);
    });
  });

  group('periodView & monthsOfYear', () {
    test('clips month metrics to firstDate and omits null previous period', () {
      final events = [
        _ev('c1', '2026-11-11', EventType.cigarette, qty: 4),
        _ev('c2', '2026-11-12', EventType.cigarette, qty: 6),
      ];
      final nov = Period.containing(PeriodKind.month, '2026-11-20');
      final view = periodView(
        events,
        nov,
        firstDate: '2026-11-11',
        today: '2026-12-07',
      );
      expect(view.tracked.length, 20);
      expect(view.metrics.cigTotal, 10);
      expect(view.previous, isNull);
    });

    test('uses 30-day fallback when period has fewer than 14 tracked days', () {
      final events = [
        _ev('c0', '2026-11-11', EventType.cigarette, qty: 3),
        _ev('c1', '2026-12-07', EventType.cigarette, qty: 5),
      ];
      final decWeek = Period.containing(PeriodKind.week, '2026-12-07');
      final view = periodView(
        events,
        decWeek,
        firstDate: '2026-11-11',
        today: '2026-12-07',
      );
      expect(view.tracked.length, 1);
      expect(view.patternFallback, isTrue);
      expect(view.patternDays.length, 27);
      expect(view.patternDays.first, '2026-11-11');
      expect(view.patternDays.last, '2026-12-07');
    });

    test('keeps tracked days for patternDays when >= 14 days', () {
      final events = [_ev('c0', '2026-11-11', EventType.cigarette, qty: 3)];
      final nov = Period.containing(PeriodKind.month, '2026-11-20');
      final view = periodView(
        events,
        nov,
        firstDate: '2026-11-11',
        today: '2026-12-07',
      );
      expect(view.patternFallback, isFalse);
      expect(view.patternDays, view.tracked);
    });

    test('monthsOfYear marks months without tracked days as null', () {
      final events = [
        _ev('c0', '2026-11-11', EventType.cigarette, qty: 3),
        _ev('c1', '2026-12-07', EventType.cigarette, qty: 5),
      ];
      final ms = monthsOfYear(
        events,
        2026,
        firstDate: '2026-11-11',
        today: '2026-12-07',
      );
      expect(ms.length, 12);
      for (var i = 0; i < 10; i++) {
        expect(ms[i], isNull);
      }
      expect(ms[10], isNotNull);
      expect(ms[11], isNotNull);
      expect(ms[10]!.cigTotal, 3);
      expect(ms[11]!.cigTotal, 5);
    });
  });

  group('Phase 3 Money, Smoking blocks/patterns & Sleep audit', () {
    test('computes vice, convenience, channels, fixed/nonMonthly, places and ignores transfers', () {
      final events = [
        _ev(
          's1',
          '2026-12-01',
          EventType.spend,
          amount: 240,
          category: 'tobacco',
          channel: 'quick_commerce',
          bucket: 'flex',
        ),
        _ev(
          's2',
          '2026-12-01',
          EventType.spend,
          amount: 900,
          category: 'alcohol',
          bucket: 'flex',
        ),
        _ev(
          's3',
          '2026-12-01',
          EventType.spend,
          amount: 120,
          category: 'transport.ride',
          channel: 'ride_app',
          bucket: 'flex',
        ),
        _ev(
          's4',
          '2026-12-01',
          EventType.spend,
          amount: 300,
          category: 'food.delivery_meal',
          channel: 'food_delivery',
          bucket: 'flex',
        ),
        _ev(
          's5',
          '2026-12-01',
          EventType.spend,
          amount: 25,
          category: 'fees_tips.tips',
          channel: 'ride_app',
          bucket: 'flex',
        ),
        _ev(
          's6',
          '2026-12-01',
          EventType.spend,
          amount: 1537,
          category: 'bills.electricity',
          bucket: 'fixed',
          place: 'dewas_home',
          label: 'Dewas electricity',
        ),
        _ev(
          's7',
          '2026-12-02',
          EventType.spend,
          amount: 1090,
          category: 'bills.electricity',
          bucket: 'fixed',
          place: 'thane_room',
          label: 'Thane electricity',
        ),
        _ev(
          's8',
          '2026-12-02',
          EventType.spend,
          amount: 500,
          category: 'shopping.clothing_footwear',
          bucket: 'non_monthly',
          label: 'Shirt',
        ),
        _ev(
          'x1',
          '2026-12-02',
          EventType.transfer,
          amount: 5000,
          category: 'to_person',
        ),
      ];
      final m = computeMoneyBreakdown(events, ['2026-12-01', '2026-12-02']);
      expect(m.tobacco, 240);
      expect(m.alcohol, 900);
      expect(m.viceTotal, 1140);
      expect(m.convenienceTotal, 120 + 300 + 25);
      expect(m.fixedTotal, 1537 + 1090);
      expect(m.nonMonthlyTotal, 500);
      expect(m.byPlace['dewas_home'], 1537);
      expect(m.byPlace['thane_room'], 1090);
      expect(m.byChannel['shop'], 900);
      expect(m.byChannel['quick_commerce'], 240);
      expect(m.byChannel['food_delivery'], 300);
      expect(m.byChannel['ride_app'], 145);
    });

    test(
      'byChannel counts only day-to-day spend and ignores rent and bills',
      () {
        final events = [
          _ev(
            'rent',
            '2026-12-01',
            EventType.spend,
            amount: 5000,
            category: 'housing.rent',
            bucket: 'fixed',
          ),
          _ev(
            'bill',
            '2026-12-01',
            EventType.spend,
            amount: 800,
            category: 'bills',
          ),
          _ev(
            'shop',
            '2026-12-02',
            EventType.spend,
            amount: 200,
            category: 'food.groceries',
            bucket: 'flex',
          ),
        ];
        final m = computeMoneyBreakdown(events, ['2026-12-01', '2026-12-02']);
        expect(m.byChannel['shop'], 200);
        expect(m.fixedTotal, 5800);
      },
    );

    test('computes time blocks, >=3 day patterns and sleep overlap checks', () {
      final events = [
        _ev('c1', '2026-12-01', EventType.cigarette, time: '09:00', qty: 1),
        _ev('c2', '2026-12-01', EventType.cigarette, time: '14:00', qty: 2),
        _ev('c3', '2026-12-01', EventType.cigarette, time: '18:00', qty: 3),
        _ev('c4', '2026-12-01', EventType.cigarette, time: '22:00', qty: 4),
        _ev(
          's1',
          '2026-11-24',
          EventType.sleep,
          time: '23:00',
          end: '06:50',
          qty: 7.8,
        ),
        _ev(
          's2',
          '2026-11-25',
          EventType.sleep,
          time: '00:15',
          end: '07:00',
          qty: 6.8,
        ),
        _ev(
          'n1',
          '2026-12-01',
          EventType.nap,
          time: '15:00',
          end: '16:00',
          qty: 1,
          label: 'Nap',
        ),
      ];
      final blocks = smokingTimeBlocks(events, ['2026-12-01']);
      expect(blocks.morning, 1);
      expect(blocks.afternoon, 2);
      expect(blocks.evening, 3);
      expect(blocks.night, 4);

      final issues = detectSleepIssues(events, ['2026-11-25']);
      expect(issues.length, 1);
      expect(issues.first.wakeDate, '2026-11-25');

      final naps = napsIn(events, ['2026-12-01']);
      expect(naps.length, 1);
      expect(naps.first.minutes, 60);
    });

    test('hides private cd entries and cd-related notes from DayView', () {
      final events = [
        _ev('cd1', '2026-12-01', EventType.cd, time: '23:30', qty: 1),
        _ev(
          'n1',
          '2026-12-01',
          EventType.note,
          time: '23:30',
          label: 'Private note same minute',
        ),
        _ev(
          'n2',
          '2026-12-01',
          EventType.note,
          time: '10:00',
          label: 'Mentioned cd here',
        ),
        _ev(
          'n3',
          '2026-12-01',
          EventType.note,
          time: '14:00',
          label: 'Normal health note',
        ),
        _ev('cd2', '2026-12-01', EventType.cd, qty: 1),
      ];
      final d = dayView(events, '2026-12-01');
      expect(d.entries.map((e) => e.text), ['Normal health note']);
      expect(d.untimed, isEmpty);
    });

    test(
      'periodInsightCards suppresses comparisons with < 3 days per side',
      () {
        final events = [
          _ev('c1', '2026-12-01', EventType.cigarette, qty: 8),
          _ev('b1', '2026-12-01', EventType.busBoard, time: '09:00'),
          _ev('b2', '2026-12-01', EventType.busArrive, time: '10:00'),
          _ev('c2', '2026-12-02', EventType.cigarette, qty: 4),
        ];
        final v = periodView(
          events,
          Period.containing(PeriodKind.week, '2026-12-01'),
          firstDate: '2026-12-01',
          today: '2026-12-07',
        );
        expect(periodInsightCards(events, v), isEmpty);
      },
    );
  });
}
