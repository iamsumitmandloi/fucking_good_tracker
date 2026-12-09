import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';
import 'package:starting_again/domain/project.dart';

import '../support/test_harness.dart';

void main() {
  testWidgets(
    'Work & study shows study minutes/topic, job actions, work log and always-visible Screen time empty state',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 7, 23),
        events: const [
          Event(
            id: 'st1',
            date: '2026-12-07',
            time: '16:00',
            type: EventType.study,
            qty: 45,
            unit: 'min',
            label: 'Isolates',
          ),
          Event(
            id: 'jb1',
            date: '2026-12-07',
            time: '19:30',
            type: EventType.jobAction,
            label: 'interview',
            note: 'GoCharting',
          ),
          Event(
            id: 'wk1',
            date: '2026-12-07',
            time: '11:00',
            type: EventType.work,
            label: 'Shipped Plan C views',
          ),
        ],
      );
      await h.pump(tester, '/work');

      expect(find.text('Work & study'), findsWidgets);
      expect(find.text('45 min total'), findsOneWidget);
      expect(find.text('Screen time'), findsWidgets);
      expect(find.text('not logged yet'), findsOneWidget);
      expect(find.textContaining('No projects yet.'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Isolates'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Isolates'), findsOneWidget);
      expect(find.text('GoCharting'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Shipped Plan C views'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Shipped Plan C views'), findsOneWidget);

      await h.dispose(tester);
    },
  );

  testWidgets(
    'Work & study renders Active Projects, project breakdown bars, and filters work log by project tap',
    (tester) async {
      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 12, 9, 23),
        projects: const [
          Project(
            id: 'starting_again',
            name: 'Starting Again Tracker',
            kind: ProjectKind.personal,
            status: ProjectStatus.active,
            currentWork: 'Projects + Work log UI',
            nextStep: 'Deploy Worker & Hosting',
            lastWorkedDate: '2026-12-09',
          ),
          Project(
            id: 'payments_api',
            name: 'Payments Gateway',
            kind: ProjectKind.office,
            status: ProjectStatus.paused,
            currentWork: 'Webhook retries',
            blockers: 'Waiting for QA credentials',
            lastWorkedDate: '2026-12-08',
          ),
        ],
        events: const [
          Event(
            id: 'w1',
            date: '2026-12-09',
            time: '10:30',
            type: EventType.work,
            label: 'starting_again',
            category: 'feature',
            note: 'Shipped structured work tools',
            source: 'mcp_vscode',
          ),
          Event(
            id: 'w2',
            date: '2026-12-08',
            time: '17:00',
            type: EventType.work,
            label: 'payments_api',
            category: 'bugfix',
            note: 'Fixed duplicate charge guard',
            source: 'mcp_claude',
          ),
        ],
      );
      await h.pump(tester, '/work');

      expect(find.text('1 active project'), findsOneWidget);
      expect(find.text('Starting Again Tracker'), findsOneWidget);
      expect(find.text('Payments Gateway'), findsOneWidget);
      expect(find.text('Personal · Active'), findsOneWidget);
      expect(find.text('Office · Paused'), findsOneWidget);

      // Tap Payments Gateway card to filter the work log below.
      await tester.tap(find.text('Payments Gateway'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Where work went'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('1 item'), findsWidgets);

      await tester.scrollUntilVisible(
        find.text('Fixed duplicate charge guard'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Fixed duplicate charge guard'), findsOneWidget);
      expect(find.text('Shipped structured work tools'), findsNothing);

      // Clear filter chip and verify both work entries return.
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.text('Shipped structured work tools'), findsOneWidget);
      expect(find.text('Fixed duplicate charge guard'), findsOneWidget);

      await h.dispose(tester);
    },
  );
}
