import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/app/router.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/commitment.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';
import 'package:starting_again/domain/journal.dart';
import 'package:starting_again/domain/review.dart';
import 'package:starting_again/domain/viewer/day_view.dart';
import 'package:starting_again/features/auth/sign_in_screen.dart';
import 'package:starting_again/features/viewer/day/day_screen.dart';
import 'package:starting_again/features/viewer/overview/overview_screen.dart';
import 'package:starting_again/features/viewer/reflect/reflect_screen.dart';
import 'package:starting_again/features/viewer/sleep/sleep_screen.dart';
import 'package:starting_again/features/viewer/widgets/day_ribbon.dart';

import '../support/test_harness.dart';

Map<String, dynamic> row(
  String id,
  String date,
  String type, {
  String time = '',
  String end = '',
  String qty = '',
  String amount = '',
  String category = '',
  String label = '',
  String approx = 'FALSE',
  String source = 'chat',
}) => {
  'id': id,
  'date': date,
  'time': time,
  'end_time': end,
  'type': type,
  'qty': qty,
  'unit': '',
  'label': label,
  'amount_inr': amount,
  'category': category,
  'approx': approx,
  'source': source,
  'note': '',
  'created_at': '2026-11-17T00:00:00.000Z',
};

final synthetic = [
  row(
    's',
    '2026-11-16',
    'sleep',
    time: '22:30',
    end: '06:00',
    qty: '7.5',
    approx: 'TRUE',
  ),
  row('c1', '2026-11-17', 'cigarette', time: '14:00', qty: '2'),
  row('t1', '2026-11-17', 'tea', time: '14:00', qty: '1', label: 'Tea'),
  row(
    'p1',
    '2026-11-17',
    'spend',
    time: '14:00',
    amount: '45',
    category: 'tobacco',
    label: '2 cigarettes + tea',
  ),
  row('b1', '2026-11-17', 'bus_board', time: '09:20'),
  row('a1', '2026-11-17', 'bus_arrive', time: '10:40'),
  row('c2', '2026-11-17', 'cigarette', qty: '1'),
  row('c3', '2026-11-16', 'cigarette', qty: '3'),
  row('test-1', '2026-11-17', 'cigarette', qty: '40'),
];

List<Event> parseRows(List<Map<String, dynamic>> rows) => [
  for (final r in rows) ?Event.fromSheetRow(r),
];

final _fixture = File('fixtures/events_backfill.json');

void main() {
  testWidgets('Auth gate: signed-out user sees SignInScreen and signs in', (
    tester,
  ) async {
    final h = TestAppHarness.create(user: null);
    await h.pump(tester, '/day');
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);

    await tester.tap(find.text('Continue with Google'));
    await h.settle(tester);
    expect(find.byType(DayScreen), findsOneWidget);
    await h.dispose(tester);
  });

  group('Navigation shell', () {
    test('startLocation switches at 720px breakpoint', () {
      expect(startLocation(719), '/day');
      expect(startLocation(720), '/overview');
    });

    testWidgets('desktop 1280x900 opens Overview with 10 rail screens', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final h = TestAppHarness.create(events: parseRows(synthetic));
      await h.pump(tester, null);
      expect(find.byType(OverviewScreen), findsOneWidget);
      for (final label in const [
        'Day',
        'Overview',
        'Smoking',
        'Sleep',
        'Food',
        'Money',
        'Body',
        'Work & study',
        'Notes & energy',
        'Reflect',
        'Settings',
      ]) {
        expect(find.text(label), findsWidgets);
      }
      await h.dispose(tester);
    });

    testWidgets(
      'phone 390x844 opens Day with 5 bottom items and More -> Reflect & Sleep',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final h = TestAppHarness.create(events: parseRows(synthetic));
        await h.pump(tester, null);
        expect(find.byType(DayScreen), findsOneWidget);
        final bottom = find.byType(BottomNav);
        expect(bottom, findsOneWidget);
        for (final label in const [
          'Day',
          'Overview',
          'Smoking',
          'Money',
          'More',
        ]) {
          expect(
            find.descendant(of: bottom, matching: find.text(label)),
            findsOneWidget,
          );
        }
        expect(
          find.descendant(of: bottom, matching: find.text('Reflect')),
          findsNothing,
        );
        await tester.tap(
          find.descendant(of: bottom, matching: find.text('More')),
        );
        await h.settle(tester);
        await tester.tap(find.text('Reflect'));
        await h.settle(tester);
        expect(find.byType(ReflectScreen), findsOneWidget);

        await tester.tap(
          find.descendant(of: bottom, matching: find.text('More')),
        );
        await h.settle(tester);
        await tester.tap(find.text('Sleep'));
        await h.settle(tester);
        expect(find.byType(SleepScreen), findsOneWidget);
        await h.dispose(tester);
      },
    );

    testWidgets(
      'All screens render without overflow on 390x844 phone across periods',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final h = TestAppHarness.create(events: parseRows(synthetic));
        await h.pump(tester, '/overview');
        for (final route in const [
          '/overview',
          '/smoking',
          '/sleep',
          '/food',
          '/money',
          '/body',
          '/work',
          '/notes',
        ]) {
          await tester.tap(find.byKey(const Key('period-kind-week')));
          await h.settle(tester);
          await tester.tap(find.byKey(const Key('period-kind-month')));
          await h.settle(tester);
          await tester.tap(find.byKey(const Key('period-kind-year')));
          await h.settle(tester);
          expect(tester.takeException(), isNull, reason: '$route phone');
          if (route == '/overview') {
            await tester.tap(find.text('Smoking').last);
          } else if (route == '/smoking') {
            await tester.tap(find.text('More').last);
            await h.settle(tester);
            await tester.tap(find.text('Sleep'));
          } else if (route == '/sleep') {
            await tester.tap(find.text('More').last);
            await h.settle(tester);
            await tester.tap(find.text('Food'));
          } else if (route == '/food') {
            await tester.tap(find.text('Money').last);
          } else if (route == '/money') {
            await tester.tap(find.text('More').last);
            await h.settle(tester);
            await tester.tap(find.text('Body'));
          } else if (route == '/body') {
            await tester.tap(find.text('More').last);
            await h.settle(tester);
            await tester.tap(find.text('Work & study'));
          } else if (route == '/work') {
            await tester.tap(find.text('More').last);
            await h.settle(tester);
            await tester.tap(find.text('Notes & energy'));
          }
          await h.settle(tester);
        }
        await tester.tap(find.text('More').last);
        await h.settle(tester);
        await tester.tap(find.text('Reflect'));
        await h.settle(tester);
        expect(tester.takeException(), isNull, reason: '/reflect phone');
        await h.dispose(tester);
      },
    );

    testWidgets(
      'All screens render without overflow on 1280x900 desktop across periods',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final h = TestAppHarness.create(events: parseRows(synthetic));
        await h.pump(tester, null);
        for (final label in const [
          'Overview',
          'Smoking',
          'Sleep',
          'Food',
          'Money',
          'Body',
          'Work & study',
          'Notes & energy',
        ]) {
          await tester.tap(find.text(label).first);
          await h.settle(tester);
          for (final pk in const ['week', 'month', 'year']) {
            await tester.tap(find.byKey(Key('period-kind-$pk')));
            await h.settle(tester);
            expect(tester.takeException(), isNull, reason: '$label $pk');
          }
        }
        await tester.tap(find.text('Reflect').first);
        await h.settle(tester);
        expect(tester.takeException(), isNull, reason: 'Reflect desktop');
        await h.dispose(tester);
      },
    );
  });

  testWidgets(
    'Pure viewer shell: 10 screens and zero in-app write entry points',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final h = TestAppHarness.create(events: parseRows(synthetic));
      await h.pump(tester, '/day');

      void noWrites() {
        expect(find.byType(FloatingActionButton), findsNothing);
        expect(find.text('+1'), findsNothing);
        expect(find.text('Board'), findsNothing);
        expect(find.text('Arrived'), findsNothing);
        expect(find.text('Undo'), findsNothing);
      }

      for (final t in [
        'Day',
        'Overview',
        'Smoking',
        'Sleep',
        'Food',
        'Money',
        'Body',
        'Work & study',
        'Notes & energy',
        'Reflect',
      ]) {
        expect(find.text(t), findsWidgets);
      }
      expect(find.text('Today'), findsNothing);

      for (final t in [
        'Day',
        'Overview',
        'Smoking',
        'Sleep',
        'Food',
        'Money',
        'Body',
        'Work & study',
        'Notes & energy',
        'Reflect',
      ]) {
        await tester.tap(find.text(t).first);
        await h.settle(tester);
        noWrites();
        await tester.longPress(find.byType(ListView).first);
        await h.settle(tester);
        noWrites();
      }
      await h.dispose(tester);
    },
  );

  testWidgets('Day: ribbon tap shows the detail line', (tester) async {
    final h = TestAppHarness.create(events: parseRows(synthetic));
    await h.pump(tester, '/day');

    expect(find.text('Tue 17 Nov'), findsOneWidget);
    expect(find.text('3'), findsWidgets);
    expect(find.text('~7.5 h'), findsOneWidget);
    expect(find.text('1 cigarette with no time'), findsOneWidget);
    expect(
      find.text('Tap any mark on the ribbon to see what and when.'),
      findsOneWidget,
    );

    final ribbon = find.byType(DayRibbon);
    await tester.ensureVisible(ribbon);
    await tester.pump();
    Offset at(Lane lane, int minute) {
      final r = tester.getRect(ribbon);
      final trackW = r.width - DayRibbon.labelW;
      return Offset(
        r.left + DayRibbon.labelW + minute / 1440 * trackW,
        r.top + DayRibbon.laneTop(lane) + DayRibbon.laneH[lane.index] / 2,
      );
    }

    await tester.tapAt(at(Lane.smoke, 14 * 60) + const Offset(4, 0));
    await tester.pump();
    expect(find.text('14:00 · 2 cigarettes'), findsOneWidget);

    await tester.tapAt(at(Lane.bus, 10 * 60));
    await tester.pump();
    expect(
      find.text(
        'To office 09:20 → 10:40 · 1h 20m door to door (Bus 09:20→10:40)',
      ),
      findsOneWidget,
    );

    await tester.tapAt(at(Lane.money, 14 * 60));
    await tester.pump();
    expect(find.text('14:00 · ₹45 · 2 cigarettes + tea'), findsOneWidget);

    await tester.tapAt(at(Lane.sleep, 3 * 60));
    await tester.pump();
    expect(find.text('Asleep 22:30 → 06:00 · ~7.5 h'), findsOneWidget);

    await h.dispose(tester);
  });

  testWidgets('Day: ‹ › switches days; › stops at today', (tester) async {
    final h = TestAppHarness.create(events: parseRows(synthetic));
    await h.pump(tester, '/day');
    expect(find.text('Tue 17 Nov'), findsOneWidget);

    await tester.tap(find.byKey(const Key('day-next')));
    await h.settle(tester);
    expect(find.text('Tue 17 Nov'), findsOneWidget);

    await tester.tap(find.byKey(const Key('day-prev')));
    await h.settle(tester);
    expect(find.text('Mon 16 Nov'), findsOneWidget);
    expect(find.text('3 cigarettes with no time'), findsOneWidget);

    await tester.tap(find.byKey(const Key('day-prev')));
    await h.settle(tester);
    expect(find.text('Mon 16 Nov'), findsOneWidget);

    await tester.tap(find.byKey(const Key('day-next')));
    await h.settle(tester);
    expect(find.text('Tue 17 Nov'), findsOneWidget);
    await h.dispose(tester);
  });

  testWidgets('An empty day and empty money show dashes, not zeros', (
    tester,
  ) async {
    final h = TestAppHarness.create();
    await h.pump(tester, '/day');
    expect(find.text('Nothing logged yet today'), findsOneWidget);
    await tester.tap(find.text('Money').last);
    await h.settle(tester);
    expect(find.text('No spend rows in this period.'), findsOneWidget);
    expect(find.text('₹0'), findsNothing);
    await h.dispose(tester);
  });

  testWidgets('Settings: generates and revokes MCP tokens', (tester) async {
    final h = TestAppHarness.create();
    await h.pump(tester, '/settings');

    expect(find.text('AI Agent Connection (MCP)'), findsOneWidget);
    expect(find.text('Import JSON'), findsNothing);
    expect(find.text('Delete all data'), findsNothing);
    expect(find.text('test@startingagain.app'), findsNothing);
    expect(find.text('Not set'), findsWidgets);
    await tester.tap(find.text('New token'));
    await h.settle(tester);

    expect(
      find.text('Copy this Bearer token now — it will not be shown again:'),
      findsOneWidget,
    );
    expect(find.text('Revoke'), findsOneWidget);

    await tester.ensureVisible(find.text('Revoke'));
    await tester.pump();
    await tester.tap(find.text('Revoke'));
    await h.settle(tester);
    expect(find.text('Revoke'), findsNothing);

    await h.dispose(tester);
  });

  final skip = _fixture.existsSync()
      ? false
      : 'fixtures/events_backfill.json missing';

  testWidgets('Numbers on screen equal the 7.2 table (live backfill)', (
    tester,
  ) async {
    // This check uses the desktop rail to switch directly between screens.
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final rows = (jsonDecode(_fixture.readAsStringSync()) as List)
        .cast<Map<String, dynamic>>();
    final h = TestAppHarness.create(events: parseRows(rows));

    Future<Finder> see(Finder f) async {
      await tester.scrollUntilVisible(
        f,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      return f;
    }

    await h.pump(tester, '/overview');
    await tester.tap(find.byKey(const Key('period-kind-month')));
    await h.settle(tester);
    expect(find.text('November 2026'), findsOneWidget);
    expect(
      await see(find.textContaining('7.1', findRichText: true)),
      findsWidgets,
    );
    expect(
      await see(find.textContaining('6.5', findRichText: true)),
      findsWidgets,
    );
    expect(
      await see(find.textContaining('₹980', findRichText: true)),
      findsWidgets,
    );

    await tester.tap(find.text('Smoking').first);
    await h.settle(tester);
    expect(await see(find.text('50 cigarettes in total')), findsOneWidget);
    expect(await see(find.text('17 of 50 have a time')), findsOneWidget);

    await tester.tap(find.text('Sleep').first);
    await h.settle(tester);
    expect(
      await see(find.textContaining('6.5', findRichText: true)),
      findsWidgets,
    );
    expect(await see(find.text('2 of 7')), findsWidgets);

    await tester.tap(find.text('Money').first);
    await h.settle(tester);
    expect(await see(find.text('Delivery apps')), findsOneWidget);
    expect(await see(find.text('₹1,821')), findsOneWidget);
    expect(
      await see(find.text('Zepto, Blink, Zomato · 3 charges')),
      findsOneWidget,
    );

    await tester.tap(find.text('Day').first);
    await h.settle(tester);
    expect(await see(find.text('▼ 1.1 vs 7-day avg 7.1')), findsOneWidget);
    expect(await see(find.text('~7.5 h')), findsOneWidget);
    expect(await see(find.text('₹404')), findsOneWidget);
    expect(await see(find.text('2h 50m')), findsOneWidget);
    await h.dispose(tester);
  }, skip: skip != false);

  testWidgets(
    'Day Hybrid redesign: carry-over Focus, UsualBands, Vitals strip, filtered ledger, Today jump & desktop split',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final events = [
        // 5 baseline days so UsualBand (needs >= 4 days) populates cleanly.
        const Event(
          id: 'b-c1',
          date: '2026-11-12',
          type: EventType.cigarette,
          qty: 5,
        ),
        const Event(
          id: 'b-c2',
          date: '2026-11-13',
          type: EventType.cigarette,
          qty: 4,
        ),
        const Event(
          id: 'b-c3',
          date: '2026-11-14',
          type: EventType.cigarette,
          qty: 6,
        ),
        const Event(
          id: 'b-c4',
          date: '2026-11-15',
          type: EventType.cigarette,
          qty: 5,
        ),
        const Event(
          id: 'b-c5',
          date: '2026-11-16',
          type: EventType.cigarette,
          qty: 4,
        ),
        // Today (2026-11-17) events across lanes, vitals & one-off spend.
        const Event(
          id: 's-today',
          date: '2026-11-16',
          type: EventType.sleep,
          time: '23:00',
          endTime: '06:30',
        ),
        const Event(
          id: 't-coffee',
          date: '2026-11-17',
          type: EventType.coffee,
          time: '08:40',
          label: 'Black coffee',
        ),
        const Event(
          id: 't-bus1',
          date: '2026-11-17',
          type: EventType.busBoard,
          time: '09:20',
        ),
        const Event(
          id: 't-bus2',
          date: '2026-11-17',
          type: EventType.busArrive,
          time: '10:40',
        ),
        const Event(
          id: 't-cig1',
          date: '2026-11-17',
          type: EventType.cigarette,
          time: '11:10',
          qty: 1,
          trigger: 'stress',
          note: 'Post standup break',
        ),
        const Event(
          id: 't-meal',
          date: '2026-11-17',
          type: EventType.meal,
          time: '13:15',
          label: 'Canteen thali',
        ),
        const Event(
          id: 't-spend',
          date: '2026-11-17',
          type: EventType.spend,
          time: '14:00',
          amountInr: 140,
          category: 'food_delivery',
          merchant: 'Zepto',
          label: 'Snacks & chai',
        ),
        const Event(
          id: 't-oneoff',
          date: '2026-11-17',
          type: EventType.spend,
          time: '15:00',
          amountInr: 1200,
          category: 'one_off',
          bucket: 'non_monthly',
          label: 'Chair cushion',
        ),
        const Event(
          id: 't-work',
          date: '2026-11-17',
          type: EventType.work,
          time: '16:30',
          label: 'starting_again',
          category: 'feature',
        ),
        const Event(
          id: 't-cig-ut',
          date: '2026-11-17',
          type: EventType.cigarette,
          qty: 1,
        ),
        const Event(
          id: 'v-steps',
          date: '2026-11-17',
          type: EventType.steps,
          qty: 8420,
        ),
        const Event(
          id: 'v-water',
          date: '2026-11-17',
          type: EventType.waterMl,
          qty: 2500,
        ),
        const Event(
          id: 'v-study',
          date: '2026-11-17',
          type: EventType.study,
          qty: 45,
        ),
      ];

      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 11, 17, 17, 30),
        events: events,
        commitments: [
          Commitment(
            id: 'cm1',
            weekStart: '2026-11-16',
            text: 'No phone in bed',
            status: CommitmentStatus.active,
            createdAt: DateTime.utc(2026, 11, 16),
          ),
        ],
        reviews: const [
          Review(
            id: 'daily_2026-11-16_2026-11-16',
            level: ReviewLevel.daily,
            periodStart: '2026-11-16',
            periodEnd: '2026-11-16',
            writtenBy: 'mcp',
            hasJournal: true,
            body: 'Good focus.',
            oneThing: 'Protect 90m before Slack',
          ),
        ],
        journals: [
          JournalEntry(
            id: 'j-yest',
            date: '2026-11-16',
            input: JournalInputKind.voice,
            app: 'claude',
            summary: 'Calm night.',
            plan: const JournalPlan(
              when: 'Leaving standup',
              then: 'Brew ginger tea first',
            ),
            createdAt: DateTime.utc(2026, 11, 16, 17, 0),
          ),
          JournalEntry(
            id: 'j-today',
            date: '2026-11-17',
            input: JournalInputKind.text,
            app: 'codex',
            summary: 'Solid wrap.',
            mood: 8,
            createdAt: DateTime.utc(2026, 11, 17, 17, 0),
          ),
        ],
      );

      await h.pump(tester, '/day');

      // Carry-over Focus + Standing commitment + Cig budget + One-off badge + UsualBand.
      expect(find.byKey(const Key('day-focus-strip')), findsOneWidget);
      expect(find.text('Protect 90m before Slack'), findsOneWidget);
      expect(
        find.text('Cue: Leaving standup → Brew ginger tea first'),
        findsOneWidget,
      );
      expect(find.text('No phone in bed'), findsOneWidget);
      expect(find.text('of 5 budget'), findsOneWidget);
      expect(find.text('+₹1,200 one-off'), findsOneWidget);
      expect(find.textContaining('usual'), findsWidgets);

      // Promoted Vitals + separated missing-time alert + Ribbon "Now" playhead.
      expect(find.byKey(const Key('day-vitals-card')), findsOneWidget);
      expect(find.text('8,420'), findsOneWidget);
      expect(find.text('2.5 L'), findsOneWidget);
      expect(find.text('45m'), findsOneWidget);
      expect(find.text('1 cigarette with no time'), findsOneWidget);
      expect(find.text('Now 17:30 · tap a mark'), findsOneWidget);

      // Tonight's yap copy & zero dead ledger footer.
      expect(find.text("TONIGHT'S YAP"), findsOneWidget);
      expect(find.text('All timed entries shown'), findsNothing);

      // Filter ledger to Smoke and expand cigarette detail.
      await tester.ensureVisible(
        find.byKey(const Key('metric-chip-day-filter-smoke')),
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('metric-chip-day-filter-smoke')));
      await h.settle(tester);
      expect(find.text('1 cigarette'), findsOneWidget);
      expect(find.text('Snacks & chai'), findsNothing);
      await tester.tap(find.byKey(const Key('day-ledger-row-0')));
      await h.settle(tester);
      expect(find.text('Post standup break'), findsOneWidget);

      // Step back a day -> Today jump appears & THIS DAY'S YAP replaces TONIGHT'S YAP.
      await tester.scrollUntilVisible(
        find.byKey(const Key('day-prev')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('day-prev')));
      await h.settle(tester);
      expect(find.text('Mon 16 Nov'), findsOneWidget);
      expect(find.byKey(const Key('day-jump-today')), findsOneWidget);
      expect(find.text("THIS DAY'S YAP"), findsOneWidget);

      // Jump straight back to Today.
      await tester.tap(find.byKey(const Key('day-jump-today')));
      await h.settle(tester);
      expect(find.text('Tue 17 Nov'), findsOneWidget);
      expect(find.byKey(const Key('day-jump-today')), findsNothing);

      // Desktop split width (1280x900) renders without overflow.
      tester.view.physicalSize = const Size(1280, 900);
      await h.settle(tester);
      expect(find.byKey(const Key('day-ledger-card')), findsOneWidget);
      expect(find.byKey(const Key('day-focus-strip')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await h.dispose(tester);
    },
  );
}
