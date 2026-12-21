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
  String? unit,
  double? amount,
  String? category,
  String? label,
  String? channel,
  String? merchant,
  String? bucket,
  String? orderRef,
  String? place,
  String? purpose,
  String? note,
  String source = 'mcp',
}) => Event(
  id: id,
  date: date,
  type: type,
  time: time,
  endTime: end,
  qty: qty,
  unit: unit,
  amountInr: amount,
  category: category,
  label: label,
  channel: channel,
  merchant: merchant,
  bucket: bucket,
  orderRef: orderRef,
  place: place,
  purpose: purpose,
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

  group('Plan C breakdowns: Food, Travel, Orders, Work, Notes', () {
    test('computeFoodBreakdown skips protein gram rows and flags >= 22:00 / < 04:00', () {
      final events = [
        _ev('m1', '2026-12-01', EventType.meal, time: '09:00', label: 'Idli'),
        _ev(
          'p1',
          '2026-12-01',
          EventType.meal,
          time: '09:30',
          qty: 35,
          unit: 'g',
          label: 'Breakfast protein',
        ),
        _ev('s1', '2026-12-01', EventType.snack, time: '22:30', label: 'Roll'),
        _ev(
          'm2',
          '2026-12-02',
          EventType.meal,
          time: '01:15',
          label: 'Late meal',
        ),
        _ev('t1', '2026-12-01', EventType.tea, qty: 2),
        _ev('cf1', '2026-12-02', EventType.coffee, qty: 1),
        _ev('sup1', '2026-12-01', EventType.supplement, label: 'D3'),
        _ev(
          'sp1',
          '2026-12-01',
          EventType.spend,
          amount: 300,
          category: 'food.delivery_meal',
        ),
        _ev(
          'sp2',
          '2026-12-02',
          EventType.spend,
          amount: 100,
          category: 'food.groceries',
        ),
      ];
      final food = computeFoodBreakdown(events, [
        '2026-12-01',
        '2026-12-02',
        '2026-12-03',
      ]);
      expect(food.mealsTotal, 2);
      expect(food.snacksTotal, 1);
      expect(food.teaTotal, 2);
      expect(food.coffeeTotal, 1);
      expect(food.mealsPerDay, closeTo(1.5, 1e-9));
      expect(food.cupsPerDay, closeTo(1.5, 1e-9));
      expect(food.lateIndices, {0, 1});
      expect(food.lateDays.length, 2);
      expect(food.spendTotal, 400);
      expect(food.cookedByOthersPct, 75);
      expect(food.supplementDays, 1);
      expect(food.dailyMealsSnacks[2], isNull);
    });

    test(
      'computeTravelBreakdown separates ride/public and tagged/guessed purpose',
      () {
        final events = [
          _ev(
            'tr1',
            '2026-12-01',
            EventType.spend,
            amount: 300,
            category: 'transport.ride',
            purpose: 'office',
            label: 'Rapido',
          ),
          _ev(
            'tr2',
            '2026-12-01',
            EventType.spend,
            amount: 50,
            category: 'transport.public',
            purpose: 'office',
            label: 'Metro',
          ),
          _ev(
            'tr3',
            '2026-12-02',
            EventType.spend,
            amount: 150,
            category: 'transport.ride',
            label: 'Evening auto to friend place',
          ),
        ];
        final t = computeTravelBreakdown(events, ['2026-12-01', '2026-12-02']);
        expect(t.tripCount, 3);
        expect(t.total, 500);
        expect(t.rideTotal, 450);
        expect(t.publicTotal, 50);
        expect(t.rideAvg, 225);
        expect(t.publicAvg, 50);
        expect(t.officeTotal, 350);
        expect(t.otherTotal, 150);
        expect(t.guessedCount, 1);
      },
    );

    test('computeOrders groups by orderRef, falls back to date|time|merchant, excludes transport/bills/subs/learning', () {
      final events = [
        _ev(
          'o1a',
          '2026-12-06',
          EventType.spend,
          time: '15:57',
          amount: 240,
          category: 'tobacco',
          channel: 'quick_commerce',
          merchant: 'Zepto',
          orderRef: 'Z-1206',
        ),
        _ev(
          'o1b',
          '2026-12-06',
          EventType.spend,
          time: '15:57',
          amount: 13,
          category: 'fees_tips.delivery_handling',
          channel: 'quick_commerce',
          merchant: 'Zepto',
          orderRef: 'Z-1206',
        ),
        _ev(
          'o2',
          '2026-12-05',
          EventType.spend,
          time: '20:05',
          amount: 127,
          category: 'food.delivery_meal',
          channel: 'food_delivery',
          merchant: 'Faasos',
        ),
        _ev(
          'skip-ride',
          '2026-12-06',
          EventType.spend,
          time: '09:00',
          amount: 300,
          category: 'transport.ride',
          channel: 'online',
          merchant: 'Uber',
        ),
        _ev(
          'skip-sub',
          '2026-12-06',
          EventType.spend,
          amount: 1999,
          category: 'subscriptions',
          channel: 'online',
          merchant: 'Anthropic',
        ),
        _ev(
          'skip-bill',
          '2026-12-06',
          EventType.spend,
          amount: 800,
          category: 'bills.phone',
          channel: 'online',
          merchant: 'Airtel',
        ),
        _ev(
          'skip-learn',
          '2026-12-06',
          EventType.spend,
          amount: 2348,
          category: 'learning_career',
          channel: 'online',
          merchant: 'Google Play',
        ),
      ];
      final orders = computeOrders(events, ['2026-12-05', '2026-12-06']);
      expect(orders.length, 2);
      expect(orders.first.merchant, 'Zepto');
      expect(orders.first.total, 253);
      expect(orders.first.items.length, 2);
      expect(orders.last.merchant, 'Faasos');
    });

    test('computeWorkBreakdown keeps unreported study minutes null and avoids double-counting total screen_time', () {
      final events = [
        _ev('st1', '2026-12-04', EventType.study, label: 'Interview prep'),
        _ev(
          'jb1',
          '2026-12-04',
          EventType.jobAction,
          label: 'interview',
          note: 'Acme',
        ),
        _ev('wk1', '2026-12-04', EventType.work, label: 'Fixed search UI'),
        _ev(
          'sc1',
          '2026-12-04',
          EventType.screenTime,
          qty: 40,
          label: 'instagram',
        ),
        _ev(
          'sc2',
          '2026-12-04',
          EventType.screenTime,
          qty: 180,
          label: 'total',
        ),
      ];
      final w = computeWorkBreakdown(events, ['2026-12-04']);
      expect(w.studySessions.length, 1);
      expect(w.studyMinutesTotal, isNull);
      expect(w.jobActions.length, 1);
      expect(w.workNotes.length, 1);
      expect(w.screenTimeAvgMin, 180);

      final withMin = computeWorkBreakdown(
        [_ev('st2', '2026-12-04', EventType.study, qty: 45, label: 'BLoC')],
        ['2026-12-04'],
      );
      expect(withMin.studyMinutesTotal, 45);
    });

    test('computeWorkBreakdown groups structured work logs by project and keeps legacy work summaries intact', () {
      final events = [
        _ev(
          'wk-legacy',
          '2026-12-04',
          EventType.work,
          label: 'Shipped Plan C views',
        ),
        _ev(
          'wk-1',
          '2026-12-05',
          EventType.work,
          time: '11:00',
          label: 'starting_again',
          category: 'feature',
          note: 'Added structured work log',
          source: 'mcp_vscode',
        ),
        _ev(
          'wk-2',
          '2026-12-05',
          EventType.work,
          time: '16:30',
          label: 'starting_again',
          category: 'deploy',
          note: 'Deployed worker and rules',
          source: 'mcp_claude',
        ),
        _ev(
          'wk-3',
          '2026-12-05',
          EventType.work,
          time: '18:00',
          label: 'payments_api',
          category: 'bugfix',
          note: 'Fixed webhook retry idempotency',
          source: 'mcp_vscode',
        ),
      ];

      final w = computeWorkBreakdown(events, ['2026-12-04', '2026-12-05']);
      expect(w.workByProject, {
        'starting_again': 2,
        'payments_api': 1,
        'general': 1,
      });
      expect(w.workNotes.first.summary, 'Fixed webhook retry idempotency');
      expect(w.workNotes.first.project, 'payments_api');
      expect(w.workNotes.first.category, 'bugfix');
      expect(w.workNotes.first.source, 'mcp_vscode');
      expect(w.workNotes.last.summary, 'Shipped Plan C views');
      expect(w.workNotes.last.project, isNull);

      final day = dayView(events, '2026-12-05');
      final workRows = day.entries.map((x) => x.text).toList();
      expect(workRows, contains('starting_again · Added structured work log'));
      expect(
        workRows,
        contains('payments_api · Fixed webhook retry idempotency'),
      );
    });

    test(
      'computeNotesBreakdown filters private cd entries and cd-adjacent notes',
      () {
        final events = [
          _ev('cd1', '2026-12-01', EventType.cd, time: '23:10', qty: 1),
          _ev(
            'n-same',
            '2026-12-01',
            EventType.note,
            time: '23:10',
            label: 'Same time note',
          ),
          _ev(
            'n-word',
            '2026-12-01',
            EventType.note,
            time: '12:00',
            label: 'Talked about cd',
          ),
          _ev(
            'n-ok',
            '2026-12-01',
            EventType.note,
            time: '15:00',
            label: 'Bought charger',
          ),
          _ev('en1', '2026-12-01', EventType.energy, label: 'Low energy'),
          _ev('md1', '2026-12-01', EventType.mood, qty: 7, label: 'Steady'),
        ];
        final n = computeNotesBreakdown(events, ['2026-12-01']);
        expect(n.notes.map((e) => e.text), ['Bought charger']);
        expect(n.noteDays, 1);
        expect(n.energyEntries.length, 1);
        expect(n.moodEntries.length, 1);
        expect(n.moodAvg, 7);
      },
    );

    test('smokingPatterns treats Rapido-only and office transport spend days as office days', () {
      final events = [
        // Office day via bus
        _ev('b1', '2026-12-14', EventType.busBoard, time: '09:00'),
        _ev('b2', '2026-12-14', EventType.busArrive, time: '09:40'),
        _ev('c1', '2026-12-14', EventType.cigarette, qty: 4),
        // Office day via Rapido commute event (Mon 15 Dec 2026)
        _ev(
          'r1',
          '2026-12-15',
          EventType.commute,
          time: '09:10',
          end: '09:45',
          label: 'Rapido to office',
        ),
        _ev('c2', '2026-12-15', EventType.cigarette, qty: 6),
        // Office day via transport.* spend with purpose=office (Mon 21 Dec 2026)
        _ev(
          's1',
          '2026-12-21',
          EventType.spend,
          time: '09:15',
          amount: 180,
          category: 'transport.rapido',
          purpose: 'office',
        ),
        _ev('c3', '2026-12-21', EventType.cigarette, qty: 5),
        // Off day with personal transport spend purpose=other
        _ev(
          's2',
          '2026-12-20',
          EventType.spend,
          time: '14:00',
          amount: 210,
          category: 'transport.cab',
          purpose: 'other',
        ),
        _ev('c4', '2026-12-20', EventType.cigarette, qty: 2),
      ];

      final pat = smokingPatterns(events, [
        '2026-12-14',
        '2026-12-15',
        '2026-12-20',
        '2026-12-21',
      ]);
      final row = pat.firstWhere((r) => r.title == 'Office vs off day');
      // Office mean = (4 + 6 + 5) / 3 = 5.0; off day = 2.0
      expect(row.avgA, closeTo(5.0, 1e-9));
      expect(row.avgB, closeTo(2.0, 1e-9));
      expect(row.countA, 3);
      expect(row.countB, 1);
    });
  });
}
