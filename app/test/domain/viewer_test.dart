import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';
import 'package:starting_again/domain/viewer/day_view.dart';
import 'package:starting_again/domain/viewer/insights.dart';
import 'package:starting_again/domain/viewer/metrics.dart';
import 'package:starting_again/domain/viewer/nights.dart';
import 'package:starting_again/domain/viewer/viewer_events.dart';

/// The live Events tab exported by `dart run tool/export_events.dart`
/// (gitignored: personal data).
final _fixture = File('fixtures/events_backfill.json');

List<Event> _load() => viewerEvents([
  for (final r in (jsonDecode(_fixture.readAsStringSync()) as List))
    ?Event.fromSheetRow(r as Map<String, dynamic>),
]);

Event ev(
  String id,
  String date,
  EventType type, {
  String? time,
  String? end,
  double? qty,
  double? amount,
  String? category,
  String? label,
  String? purpose,
  String source = 'chat',
  bool approx = false,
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
  purpose: purpose,
  source: source,
  approx: approx,
);

void main() {
  final week = daysEnding('2026-11-17');

  group('11–17 Nov from the live backfill (brief §7.2 table)', () {
    final skip = _fixture.existsSync()
        ? false
        : 'fixtures/events_backfill.json missing: run `dart run tool/export_events.dart`';
    late List<Event> events;
    late WeekMetrics m;
    setUpAll(() {
      if (skip != false) return;
      events = _load();
      m = weekMetrics(events, week);
    });

    test('cigarettes per day, total, average, timed', () {
      expect(m.cigs, [13, 5, 11, 6, 5, 4, 6]);
      expect(m.cigTotal, 50);
      expect(m.cigAvg, closeTo(7.14, 0.005));
      expect(m.timedTotal, 17);
    }, skip: skip);

    test('tea pairing 8 of 17 timed', () {
      expect(m.paired, 8);
    }, skip: skip);

    test('office vs off days: 7.8 vs 5.5', () {
      expect(m.office.avg, closeTo(7.8, 1e-9));
      expect(m.office.days, 5);
      expect(m.off.avg, closeTo(5.5, 1e-9));
      expect(m.off.days, 2);
    }, skip: skip);

    test('sleep by wake date, bedtime mean and spread', () {
      expect(m.sleep, [6, 7.6, 6, 6, 6.1, 6, 7.5]);
      expect(m.sleepAvg, closeTo(6.46, 0.005));
      expect(m.longNights, 2);
      final b = m.bedtime!;
      expect(hhmmOf(b.meanMin), '00:43');
      expect(b.sdMin.round(), 99);
      expect(hhmmOf(b.earliest.bedMin!), '22:30');
      expect(hhmmOf(b.latest.bedMin!), '04:00');
    }, skip: skip);

    test('commute minutes and office-day average', () {
      expect(m.commute, [150, 145, 140, null, null, 175, 170]);
      expect(m.commuteAvg, 156);
    }, skip: skip);

    test('day-to-day spend, one-offs, categories, pay later', () {
      expect(
        [for (final v in m.dayToDay) double.parse(v!.toStringAsFixed(2))],
        [1654, 225, 1010, 1467.14, 1583, 515, 404],
      );
      expect(m.dayToDayTotal, closeTo(6858.14, 0.001));
      expect(m.burnAvg!.round(), 980);
      expect(
        [for (final o in m.oneOffs) (o.date, o.amount, o.category)],
        [('2026-11-12', 2347.51, 'one_off'), ('2026-11-15', 1537.14, 'bills')],
      );
      expect(
        {
          for (final c in m.categories)
            c.category: double.parse(c.amount.toStringAsFixed(2)),
        },
        {
          'quick_commerce': 4134,
          'food_out': 1553.14,
          'tobacco': 716,
          'transport': 195,
          'groceries': 100,
          'tea': 80,
          'personal_care': 80,
        },
      );
      expect(m.categories.first.category, 'quick_commerce');
      expect(m.categories.first.orders, 6);
      expect(m.categories.first.weekend, 2442);
      expect(m.payLater, closeTo(1821.14, 0.001));
      expect(m.payLaterCount, 3);
      expect(m.payLaterMerchants, ['Zepto', 'Blink', 'Zomato']);
    }, skip: skip);

    test('weight and steps', () {
      expect(m.weight.avg, closeTo(88.12, 0.005));
      expect((m.weight.lo, m.weight.hi), (86, 90));
      expect(m.steps.whereType<double>().length, 6);
      expect(m.steps[3], isNull); // Sat
      expect(m.stepsAvg!.round(), 9779);
    }, skip: skip);

    test('hour histogram and peaks', () {
      expect(m.hours, {10: 1, 11: 2, 14: 4, 16: 4, 18: 2, 19: 1, 20: 1, 22: 2});
      expect(peakHours(m.hours), [14, 16]);
      expect(
        peakSentence(m),
        const Takeaway(
          'Peaks at 14:00 and 16:00',
          ', after lunch and at evening tea.',
        ),
      );
    }, skip: skip);

    test('coverage grid', () {
      String row(String name) {
        final r = m.coverage.firstWhere((r) => r.name == name);
        return '${r.cells.map((c) => c.name[0]).join()} ${r.note}';
      }

      expect(row('Sleep'), 'lllllll 7/7');
      expect(row('Weight'), 'lllllll 7/7');
      expect(row('Spending'), 'lllllll 7/7');
      expect(row('Cigarettes'), 'plppppl 17/50 timed');
      expect(row('Steps'), 'lllmlll 6/7');
      expect(row('Water'), 'mmmmmmm 0/7');
      expect(row('Bkfst protein'), 'mmmmmmm 0/7');
      expect(row('Study'), 'mmmmmmm 0/7');
    }, skip: skip);

    test('insight cards and week takeaways', () {
      final cards = insightCards(m);
      expect(cards.map((c) => (c.title, c.confidence)), [
        ('Tea and cigarettes go together', 3),
        ('More cigarettes on office days', 1),
        ('Fewer after a 7h+ night', 1),
        ('Sunday 15 stands out', 1),
      ]);
      expect(
        cards[1].body,
        '7.8 a day across 5 office days vs 5.5 across 2 off days. Too few days to trust yet.',
      );
      expect(
        cards[2].body,
        '5.5 the next day after 2 longer nights vs 7.8 after 5 shorter ones. '
        'Both long nights were before office days, so it overlaps the card above.',
      );
      expect(
        cards[3].body,
        'Asleep 04:00 to 10:07, 2,096 steps, ₹1,583 spent. One day, so it is a note, not a pattern.',
      );
      expect(weekTakeaways(m), const [
        Takeaway(
          'Smoking clusters after lunch and at evening tea.',
          'On the days with times, 8 of 17 cigarettes sit at 14:00–16:30.',
        ),
        Takeaway(
          'Only 17 of 50 cigarettes have a time.',
          'Wed and Sun have none, so their rows look empty. Ask the logging agent for a time on every entry.',
        ),
      ]);
      expect(
        sleepSentence(m),
        const Takeaway(
          'Bedtime ranged 22:30 → 04:00.',
          ' Usual is about 00:45. Saturday night was the outlier.',
        ),
      );
    }, skip: skip);

    test('Day view for Tue 17 Nov', () {
      final d = dayView(events, '2026-11-17');
      expect(
        [for (final k in d.kpis) '${k.value} | ${k.delta}'],
        [
          '6 | ▼ 1.1 vs 7-day avg 7.1',
          '~7.5 h | ▲ 1.0 h vs avg 6.5',
          '₹404 | ₹576 under avg ₹980',
          '2h 50m | ▲ 14 min vs office avg',
        ],
      );
      expect(d.untimedCigs, 0);
      final sleep = d.marks.where((x) => x.lane == Lane.sleep).toList();
      expect([for (final s in sleep) (s.start, s.end)], [(0, 360)]);
      expect(sleep.single.detail, 'Asleep 22:30 → 06:00 · ~7.5 h');
      final smoke = d.marks.where((x) => x.lane == Lane.smoke).toList();
      expect(
        [for (final s in smoke) (hhmmOf(s.start), s.size)],
        [('11:00', 1), ('14:00', 2), ('16:30', 1), ('19:30', 1), ('22:00', 1)],
      );
      expect(smoke[1].detail, '14:00 · 2 cigarettes');
      final bus = d.marks.where((x) => x.lane == Lane.bus).toList();
      expect(
        bus.first.detail,
        'To office 09:20 → 10:40 · 1h 20m door to door (Bus 09:20→10:40)',
      );
      // Notes appear in the list only (06:00 health note), then the bus.
      expect(d.entries.first.kind, EntryKind.other);
      expect(d.entries.first.minute, 360);
      expect(d.entries[1].kind, EntryKind.bus);
    }, skip: skip);

    test('Day view for Mon 16: two sleep segments, one-off free', () {
      final d = dayView(events, '2026-11-16');
      final sleep = d.marks.where((x) => x.lane == Lane.sleep);
      expect(
        [for (final s in sleep) (s.start, s.end)],
        [(120, 480), (1350, 1440)],
      );
      expect(d.kpis[0].value, '4');
      expect(d.untimedCigs, 1);
    }, skip: skip);

    test('Day view for Wed 11: untimed cigarettes and payments', () {
      final d = dayView(events, '2026-11-11');
      expect(d.untimedCigs, 13);
      expect(d.marks.where((x) => x.lane == Lane.smoke), isEmpty);
      expect(d.untimedSpendCount, greaterThan(0));
      expect(d.untimed, contains('87.1 kg'));
    }, skip: skip);
  });

  group('rules on small synthetic data', () {
    test('test- ids, dev- ids and voided rows are ignored', () {
      final es = viewerEvents([
        ev('test-1', '2026-11-17', EventType.cigarette, qty: 9),
        ev('dev-1', '2026-11-17', EventType.cigarette, qty: 9),
        ev('a', '2026-11-17', EventType.cigarette, qty: 2),
        ev('b', '2026-11-17', EventType.cigarette, qty: 3),
        ev('v', '2026-11-17', EventType.voidEvent, label: 'b'),
      ]);
      expect(weekMetrics(es, week).cigs.last, 2);
    });

    test('steps: two rows on one day take the max, not the sum', () {
      final es = [
        ev('a', '2026-11-17', EventType.steps, qty: 4000),
        ev('b', '2026-11-17', EventType.steps, qty: 9000),
      ];
      expect(weekMetrics(es, week).steps.last, 9000);
    });

    test('missing days are null, never zero; averages skip them', () {
      final es = [
        ev('a', '2026-11-11', EventType.cigarette, qty: 4),
        ev('b', '2026-11-13', EventType.cigarette, qty: 8),
      ];
      final m = weekMetrics(es, week);
      expect(m.cigs, [4, null, 8, null, null, null, null]);
      expect(m.cigAvg, 6);
      expect(m.sleep, everyElement(isNull));
      expect(m.dayToDay, everyElement(isNull));
      expect(m.burnAvg, isNull);
    });

    test('untimed rows count in totals but not on the time axis', () {
      final es = [
        ev('a', '2026-11-17', EventType.cigarette, qty: 2),
        ev('b', '2026-11-17', EventType.cigarette, qty: 1, time: '10:00'),
      ];
      final m = weekMetrics(es, week);
      expect(m.cigs.last, 3);
      expect(m.cigsTimed.last, 1);
      expect(m.hours, {10: 1});
      final d = dayView(es, '2026-11-17');
      expect(d.marks.where((x) => x.lane == Lane.smoke).length, 1);
      expect(d.untimedCigs, 2);
    });

    test(
      'a bedtime after noon crosses midnight; the night is the wake date',
      () {
        final ns = nights([
          ev('s', '2026-11-16', EventType.sleep, time: '23:00', end: '06:30'),
        ]);
        expect(ns.single.wakeDate, '2026-11-17');
        expect(ns.single.hours, 7.5); // computed: no qty
        expect(sleepByWakeDate(ns, ['2026-11-16', '2026-11-17']), [null, 7.5]);
        expect(ns.single.segmentOn('2026-11-16'), (1380, 1440));
        expect(ns.single.segmentOn('2026-11-17'), (0, 390));
      },
    );

    test('bus legs pair in time order; a lone arrival is a point', () {
      final legs = legsOn([
        ev('x', '2026-11-17', EventType.busArrive, time: '08:00'),
        ev('b2', '2026-11-17', EventType.busBoard, time: '20:15'),
        ev('a1', '2026-11-17', EventType.busArrive, time: '10:40'),
        ev('b1', '2026-11-17', EventType.busBoard, time: '09:20'),
        ev('a2', '2026-11-17', EventType.busArrive, time: '21:45'),
      ]);
      expect(legs.first.isPoint, isTrue);
      expect([for (final l in legs) l.minutes], [0, 80, 90]);
    });

    test('money only on spend rows; bills and one-offs leave the burn', () {
      final es = [
        ev('c', '2026-11-17', EventType.cigarette, qty: 1, amount: 25),
        ev(
          's1',
          '2026-11-17',
          EventType.spend,
          amount: 45,
          category: 'tobacco',
        ),
        ev('s2', '2026-11-17', EventType.spend, amount: 999, category: 'bills'),
        ev(
          's3',
          '2026-11-17',
          EventType.spend,
          amount: 100,
          category: 'food_out',
          source: 'lazypay',
          label: 'Zomato: Dinner',
        ),
      ];
      final m = weekMetrics(es, week);
      expect(m.dayToDay.last, 145);
      expect(m.oneOffTotal, 999);
      expect(m.payLater, 100);
      expect(m.payLaterMerchants, ['Zomato']);
    });

    test(
      'spend system rows: bucket decides the burn, transfers never count',
      () {
        const fixedRent = Event(
          id: 'rent',
          date: '2026-11-17',
          type: EventType.spend,
          amountInr: 9000,
          category: 'housing.rent',
          bucket: 'fixed',
          place: 'thane_room',
        );
        const pack = Event(
          id: 'z1',
          date: '2026-11-17',
          type: EventType.spend,
          amountInr: 240,
          category: 'tobacco',
          bucket: 'flex',
          channel: 'quick_commerce',
          merchant: 'Zepto',
          orderRef: 'Z-1',
        );
        const haircut = Event(
          id: 'hc',
          date: '2026-11-17',
          type: EventType.spend,
          amountInr: 150,
          category: 'personal_care',
          bucket: 'non_monthly',
        );
        const sentHome = Event(
          id: 't1',
          date: '2026-11-17',
          type: EventType.transfer,
          amountInr: 2000,
          category: 'to_person',
        );
        final m = weekMetrics([fixedRent, pack, haircut, sentHome], week);
        expect(m.dayToDay.last, 240);
        expect(m.oneOffTotal, 9150);
      },
    );

    test('spend system fields survive Firestore and JSON round-trips', () {
      const e = Event(
        id: 'z1',
        date: '2026-11-17',
        type: EventType.spend,
        amountInr: 240,
        category: 'tobacco',
        bucket: 'flex',
        channel: 'quick_commerce',
        merchant: 'Zepto',
        orderRef: 'Z-1',
        payRef: 'UPI1',
      );
      expect(Event.fromFirestore(e.toFirestore()), e);
      expect(Event.fromJson(e.toJson()), e);
      expect(e.toJson()['order_ref'], 'Z-1');
      expect(e.toFirestore()['payRef'], 'UPI1');
      expect(EventType.fromWire('transfer'), EventType.transfer);
      expect(SpendCat.name('food.tea_coffee'), 'Food · tea coffee');
    });

    test('notes never count; an empty day says so', () {
      final es = [ev('n', '2026-11-17', EventType.note, label: 'hello')];
      final m = weekMetrics(es, week);
      expect(m.daysLogged, 0);
      expect(dayView(es, '2026-11-16').isEmpty, isTrue);
      expect(dayView(es, '2026-11-17').entries, isEmpty);
    });

    test('confidence levels', () {
      expect(confidence(2), 1);
      expect(confidence(5), 2);
      expect(confidence(10), 3);
      expect(confidence(1, direct: true), 3);
      expect(confidence(21, consistent: true), 4);
      expect(confidence(42, consistent: true), 5);
    });

    test(
      'daytime naps never enter night sleep, bedtime stats, or outlierNight',
      () {
        final w = daysEnding('2026-12-07');
        final es = [
          ev(
            'n1',
            '2026-12-01',
            EventType.sleep,
            time: '01:00',
            end: '08:30',
            qty: 7.5,
          ),
          ev(
            'n2',
            '2026-12-02',
            EventType.sleep,
            time: '00:00',
            end: '08:00',
            qty: 8,
          ),
          ev(
            'n3',
            '2026-12-03',
            EventType.sleep,
            time: '01:00',
            end: '07:00',
            qty: 6,
          ),
          ev(
            'n4',
            '2026-12-04',
            EventType.sleep,
            time: '00:00',
            end: '09:00',
            qty: 9,
          ),
          ev(
            'nap4',
            '2026-12-04',
            EventType.nap,
            label: 'Afternoon nap',
            approx: true,
          ),
          ev(
            'n5',
            '2026-12-05',
            EventType.sleep,
            time: '01:00',
            end: '09:00',
            qty: 8,
          ),
          ev(
            'n6',
            '2026-12-06',
            EventType.sleep,
            time: '00:00',
            end: '06:00',
            qty: 6,
          ),
          ev(
            'nap6',
            '2026-12-06',
            EventType.nap,
            time: '17:00',
            end: '18:30',
            qty: 1.5,
            label: 'Afternoon nap',
            approx: true,
          ),
          ev(
            'n7',
            '2026-12-07',
            EventType.sleep,
            time: '00:30',
            end: '08:00',
            qty: 7.5,
          ),
        ];

        final m = weekMetrics(es, w);
        // Monday 7 Dec has ONLY its 7.5h night sleep (17:00 nap does not spill into Mon 7).
        expect(m.sleep.last, 7.5);
        expect(m.nights.length, 7);
        expect(m.bedtime?.count, 7);
        expect(outlierNight(m), isNull);
        expect(
          insightCards(m).where((c) => c.title.contains('stands out')),
          isEmpty,
        );

        // Timed nap shows on its own day ribbon (Sun 6) + entry list.
        final sun = dayView(es, '2026-12-06');
        final sunSleepMarks = sun.marks
            .where((x) => x.lane == Lane.sleep)
            .toList();
        expect(
          sunSleepMarks.any(
            (x) =>
                x.start == 1020 &&
                x.end == 1110 &&
                x.detail == 'Nap 17:00 → 18:30 · ~1.5 h',
          ),
          isTrue,
        );
        expect(
          sun.entries.any(
            (x) =>
                x.minute == 1020 &&
                x.kind == EntryKind.sleep &&
                x.text == 'Afternoon nap · ~1.5 h',
          ),
          isTrue,
        );

        // Untimed nap goes to untimed chips on its day (Thu 4).
        final thu = dayView(es, '2026-12-04');
        expect(thu.untimed, contains('Afternoon nap'));
      },
    );

    group('door-to-door commute', () {
      final cases = jsonDecode(
        File('../test_data/commute.json').readAsStringSync(),
      ) as List;
      for (final c in cases) {
        final date = c['date'] as String;
        test('$date → ${c['kpi']}', () {
          final events = [
            for (final (i, row)
                in (c['rows'] as List).cast<Map<String, dynamic>>().indexed)
              ev(
                'leg$i',
                row['date'] as String? ?? date,
                EventType.fromWire(row['type'] as String?)!,
                time: row['time'] as String?,
                end: row['endTime'] as String?,
                label: row['label'] as String?,
              ),
          ];
          final w = weekMetrics(events, daysEnding(date));
          final trips = w.trips.last;
          expect(trips.map((t) => t.minutes), c['durations']);
          expect(trips.map((t) => t.waitMinutes), c['wait']);
          expect(w.commute.last, c['minutes']);
          expect(w.commuteAvg, c['minutes']);
          expect(w.commutePartial.last, c['partial']);
          expect(trips.last.open, c['partial']);
          final view = dayView(events, date);
          expect(view.kpis[3].value, c['kpi']);
          final marks = view.marks.where((m) => m.lane == Lane.bus);
          expect(marks.length, trips.length);
          expect(view.entries.length, w.legs.last.length);
          if (c['partial'] == true) {
            expect(view.kpis[3].delta, contains('home time not logged'));
          }
          if (date == '2026-12-22') {
            expect(
              marks.single.detail,
              'To office 07:04 → 08:40 · 1h 36m door to door (Rapido bike 07:04 · Bus 07:20→08:40 · wait 16 min)',
            );
          }
          if (date == '2026-12-16') {
            expect(hhmmOf(trips.last.end), '21:05');
            expect(trips.first.open, isFalse);
          }
          if (events.first.type == EventType.depart) {
            expect(trips.single.direction, 'office');
            expect(view.entries.first.text, 'Left flat');
            expect(view.entries.last.text, 'Reached office');
          }
          if (events.last.date != date) {
            expect(trips.single.end, 1480);
            expect(marks.single.end, 1440);
            final next = weekMetrics(events, [events.last.date]);
            expect(next.trips.single, isEmpty);
            expect(next.commute.single, isNull);
          }
        });
      }

      const date = '2026-12-05';
      test('lone markers and untimed rows never invent a duration', () {
        final board = ev('b', date, EventType.busBoard, time: '08:00');
        expect(tripsOn([board]).single.open, isTrue);
        expect(weekMetrics([board], [date]).commute.single, isNull);
        final ride = ev('r', date, EventType.commute, time: '07:30');
        final arrival = ev('a', date, EventType.busArrive, time: '09:00');
        final trip = tripsOn([arrival, ride]).single;
        expect(trip.open, isFalse);
        expect(trip.minutes, 90);
        expect(
          dayView([ride, board], date).kpis[3].delta,
          contains('office time not logged'),
        );
        final unknown = [ev('u', date, EventType.commute)];
        expect(isOfficeDay(unknown), isTrue);
        expect(dayView(unknown, date).kpis[3].value, '—');
        expect(
          dayView(unknown, date).kpis[3].delta,
          'office day, times not logged',
        );
        expect(dayView([], date).kpis[3].value, 'Off day');
      });

      test('only gaps above two hours split trips, markers override gaps', () {
        final trips = tripsOn([
          ev('1', date, EventType.commute, time: '07:00', end: '08:00'),
          ev('2', date, EventType.commute, time: '10:00', end: '10:30'),
          ev('3', date, EventType.commute, time: '12:31', end: '13:00'),
          ev('4', date, EventType.depart, time: '13:01', label: 'office'),
          ev('5', date, EventType.reach, time: '13:11', label: 'flat'),
          ev('6', date, EventType.commute, time: '13:12', end: '13:30'),
        ]);
        expect(trips.map((t) => t.minutes), [210, 29, 10, 18]);
        expect(trips[2].direction, 'home');
      });

      test('non-office walk has trip minutes but no office KPI or average', () {
        final walk = [
          ev('d', date, EventType.depart, time: '08:00', label: 'flat'),
          ev('r', date, EventType.reach, time: '08:10', label: 'park'),
        ];
        final week = weekMetrics(walk, [date]);
        expect(week.commute.single, 10);
        expect(week.commuteAvg, isNull);
        expect(dayView(walk, date).kpis[3].value, 'Off day');
      });
    });

    group('office-day detection & commute KPI', () {
      final decWeek = daysEnding('2026-12-21');

      test(
        'Rapido-only day with time+end_time -> office day, minutes counted',
        () {
          final es = [
            ev(
              'r1',
              '2026-12-15',
              EventType.commute,
              time: '09:15',
              end: '09:50',
              label: 'rapido_bike',
            ),
            ev(
              'r2',
              '2026-12-15',
              EventType.commute,
              time: '19:00',
              end: '19:45',
              label: 'rapido_bike',
            ),
            ev('c1', '2026-12-15', EventType.cigarette, qty: 4),
          ];
          expect(isOfficeDay(es), isTrue);
          final w = weekMetrics(es, daysEnding('2026-12-15'));
          expect(w.officeDays.last, isTrue);
          expect(w.commute.last, 80);
          expect(w.commuteAvg, 80);
          expect(w.office.avg, 4);
          expect(w.office.days, 1);

          final d = dayView(es, '2026-12-15');
          expect(d.kpis[3].label, 'Commute');
          expect(d.kpis[3].value, '1h 20m');
        },
      );

      test('Rapido-only day without end_time + transport spend purpose office -> office day, em-dash commute, counted in office cigs', () {
        final es = [
          ev(
            'r-open',
            '2026-12-21',
            EventType.commute,
            time: '09:30',
            label: 'rapido_bike',
          ),
          ev(
            's-office',
            '2026-12-21',
            EventType.spend,
            amount: 140,
            category: 'transport.ride',
            purpose: 'office',
          ),
          ev('c-office', '2026-12-21', EventType.cigarette, qty: 6),
          // Separate day with timed bus leg so commuteAvg stays computed only over timed office days.
          ev('b1', '2026-12-18', EventType.busBoard, time: '09:00'),
          ev('a1', '2026-12-18', EventType.busArrive, time: '10:00'),
          ev('c-bus', '2026-12-18', EventType.cigarette, qty: 4),
          // Purpose-office spend alone (no commute event at all) also marks office day.
          ev(
            's-only',
            '2026-12-19',
            EventType.spend,
            amount: 95,
            category: 'transport.public',
            purpose: 'office',
          ),
          ev('c-spend', '2026-12-19', EventType.cigarette, qty: 5),
        ];
        expect(
          isOfficeDay([
            ev(
              's-only',
              '2026-12-19',
              EventType.spend,
              amount: 95,
              category: 'transport.public',
              purpose: 'office',
            ),
          ]),
          isTrue,
        );

        final w = weekMetrics(es, decWeek);
        expect(w.officeDays, [false, false, false, true, true, false, true]);
        expect(w.commute, [null, null, null, 60, null, null, null]);
        expect(w.commuteAvg, 60);
        expect(w.office.days, 3);
        expect(w.office.avg, closeTo(5.0, 1e-9));
        expect(w.off.days, 0);

        final d = dayView(es, '2026-12-21');
        expect(d.kpis[3].label, 'Commute');
        expect(d.kpis[3].value, '—');
        expect(d.kpis[3].delta, 'office day, times not logged');
      });

      test('day with only a transport spend purpose "other" -> off day', () {
        final es = [
          ev(
            's-other',
            '2026-12-20',
            EventType.spend,
            amount: 120,
            category: 'transport.ride',
            purpose: 'other',
          ),
          ev('c-off', '2026-12-20', EventType.cigarette, qty: 3),
        ];
        expect(isOfficeDay(es), isFalse);
        final w = weekMetrics(es, decWeek);
        final sunIdx = decWeek.indexOf('2026-12-20');
        expect(w.officeDays[sunIdx], isFalse);
        expect(w.commute[sunIdx], isNull);
        expect(w.off.days, 1);
        expect(w.off.avg, 3);
        expect(w.office.days, 0);

        final d = dayView(es, '2026-12-20');
        expect(d.kpis[3].label, 'Commute');
        expect(d.kpis[3].value, 'Off day');
        expect(d.kpis[3].delta, 'no commute logged');
      });

      test(
        'bus day unchanged: paired bus legs count as office day + minutes',
        () {
          final es = [
            ev('b1', '2026-12-16', EventType.busBoard, time: '09:20'),
            ev('a1', '2026-12-16', EventType.busArrive, time: '10:40'),
            ev('b2', '2026-12-16', EventType.busBoard, time: '19:10'),
            ev('a2', '2026-12-16', EventType.busArrive, time: '20:40'),
            ev('c1', '2026-12-16', EventType.cigarette, qty: 7),
          ];
          expect(isOfficeDay(es), isTrue);
          final w = weekMetrics(es, decWeek);
          final idx = decWeek.indexOf('2026-12-16');
          expect(w.officeDays[idx], isTrue);
          expect(w.commute[idx], 170);
          expect(w.commuteAvg, 170);
          expect(w.office.avg, 7);
          expect(dayView(es, '2026-12-16').kpis[3].value, '2h 50m');
        },
      );

      test('untimed bus_board is still ignored for minutes (no crash)', () {
        final es = [
          ev('b-untimed', '2026-12-17', EventType.busBoard),
          ev('c1', '2026-12-17', EventType.cigarette, qty: 2),
        ];
        expect(legsOn(es), isEmpty);
        expect(isOfficeDay(es), isFalse);
        final w = weekMetrics(es, decWeek);
        final idx = decWeek.indexOf('2026-12-17');
        expect(w.commute[idx], isNull);
        expect(w.officeDays[idx], isFalse);
        final d = dayView(es, '2026-12-17');
        expect(d.kpis[3].value, 'Off day');
        expect(d.kpis[3].delta, 'no commute logged');
      });
    });

    group('DayVitals, untimedAlerts & enriched DayEntry ledger', () {
      test('promotes vitals out of untimedAlerts while keeping non-vital alerts and rich ledger metadata', () {
        final es = [
          ev('st1', '2026-11-17', EventType.steps, qty: 3200),
          ev('st2', '2026-11-17', EventType.steps, qty: 8420),
          ev('wa1', '2026-11-17', EventType.waterMl, qty: 1000),
          ev('wa2', '2026-11-17', EventType.waterMl, qty: 1500),
          ev('wt1', '2026-11-17', EventType.weight, qty: 88.2),
          ev('md1', '2026-11-17', EventType.mood, qty: 7),
          const Event(
            id: 'en1',
            date: '2026-11-17',
            type: EventType.energy,
            qty: 7,
            unit: '/10',
          ),
          const Event(
            id: 'sc1',
            date: '2026-11-17',
            type: EventType.screenTime,
            time: '21:00',
            qty: 95,
            label: 'YouTube',
          ),
          const Event(
            id: 'sc-tot',
            date: '2026-11-17',
            type: EventType.screenTime,
            qty: 190,
            label: 'total',
          ),
          const Event(
            id: 'wk1',
            date: '2026-11-17',
            type: EventType.work,
            time: '16:30',
            label: 'starting_again',
            category: 'feature',
            note: 'Shipped Day hybrid layout',
          ),
          const Event(
            id: 'stu1',
            date: '2026-11-17',
            type: EventType.study,
            time: '18:00',
            qty: 45,
            label: 'Flutter tests',
          ),
          const Event(
            id: 'sp1',
            date: '2026-11-17',
            type: EventType.spend,
            time: '14:00',
            amountInr: 140,
            category: 'food_delivery',
            channel: 'quick_commerce',
            merchant: 'Zepto',
            label: 'Snacks',
            note: 'Evening order',
          ),
          const Event(
            id: 'cg1',
            date: '2026-11-17',
            type: EventType.cigarette,
            time: '11:10',
            qty: 1,
            trigger: 'stress',
            note: 'Post standup',
          ),
          const Event(
            id: 'np1',
            date: '2026-11-17',
            type: EventType.nap,
            time: '15:00',
            endTime: '15:25',
          ),
          // Untimed non-vital row stays in untimedAlerts
          ev('tea-ut', '2026-11-17', EventType.tea, label: 'Ginger tea'),
        ];

        final d = dayView(es, '2026-11-17');
        expect(d.vitals.steps, 8420);
        expect(d.vitals.waterMl, 2500);
        expect(d.vitals.weightKg, 88.2);
        expect(d.vitals.mood, 7);
        expect(d.vitals.energy, '7/10');
        expect(d.vitals.screenTimeMinutes, 190);
        expect(d.vitals.workCount, 1);
        expect(d.vitals.studyMinutes, 45);
        expect(d.vitals.napMinutes, 25);

        // Cumulative vitals present in untimed for backward compat, excluded from untimedAlerts
        expect(d.untimed, contains('88.2 kg'));
        expect(d.untimedAlerts, ['Ginger tea']);

        final spendRow = d.entries.firstWhere((e) => e.kind == EntryKind.money);
        expect(spendRow.tag, 'Zepto');
        expect(spendRow.detail, contains('Evening order'));

        final cigRow = d.entries.firstWhere((e) => e.kind == EntryKind.smoke);
        expect(cigRow.tag, 'stress');
        expect(cigRow.detail, 'Post standup');

        final workRows = d.entries.where((e) => e.isWork).toList();
        expect(workRows.length, 3); // screenTime + work + study
      });
    });
  });
}
