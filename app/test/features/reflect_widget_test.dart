import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:starting_again/core/clock.dart';
import 'package:starting_again/domain/commitment.dart';
import 'package:starting_again/domain/event.dart';
import 'package:starting_again/domain/event_type.dart';
import 'package:starting_again/domain/journal.dart';
import 'package:starting_again/domain/profile_fact.dart';
import 'package:starting_again/domain/review.dart';

import '../support/test_harness.dart';

void main() {
  final sampleJournal = JournalEntry(
    id: 'j1',
    date: '2026-11-17',
    input: JournalInputKind.voice,
    app: 'claude',
    summary: 'Heavy commute but got the core viewer layout shipped cleanly.',
    quotes: const ['Just take the bus on time tomorrow and rest early.'],
    plan: const JournalPlan(
      when: 'after coffee at 9am',
      then: 'start on Reflect tests first',
    ),
    mood: 7,
    topics: const ['work', 'commute'],
    proposedEvents: const [
      JournalProposedEvent(
        text: 'Evening walk for 25 min',
        status: ProposedEventStatus.pending,
      ),
      JournalProposedEvent(
        text: 'Slept at 23:45',
        status: ProposedEventStatus.logged,
        eventId: 'ev-sleep',
      ),
    ],
    transcript: const [
      JournalTurn(role: 'user', text: 'Long bus day, feeling okay though.'),
      JournalTurn(
        role: 'assistant',
        text: 'What felt worth carrying tomorrow?',
      ),
    ],
    lens: 'CBT noticed all-or-nothing framing.',
    createdAt: DateTime.utc(2026, 11, 17, 17, 50),
  );

  final dailyReview = Review(
    id: 'daily_2026-11-17_2026-11-17',
    level: ReviewLevel.daily,
    periodStart: '2026-11-17',
    periodEnd: '2026-11-17',
    writtenAt: DateTime.utc(2026, 11, 17, 17, 15),
    writtenBy: 'mcp',
    body: 'Steady day despite bus fatigue.',
    sections: const [
      ReviewSection(
        label: 'What stood out',
        text: 'Kept scope tight all afternoon.',
      ),
      ReviewSection(label: 'Watch for', text: 'Late night screen drift.'),
    ],
    numbers: const {'cigs': 4, 'sleepH': 7.5},
    oneThing: 'Close laptop by 22:30 sharp.',
    hasJournal: true,
    inputs: const ReviewInputs(eventCount: 12, journalIds: ['j1']),
  );

  const weeklyReview1 = Review(
    id: 'weekly_2026-11-09_2026-11-15',
    level: ReviewLevel.weekly,
    periodStart: '2026-11-09',
    periodEnd: '2026-11-15',
    writtenBy: 'sheet_migration',
    body: 'Sheet weekly review body.',
    oneThing: 'Keep cigs under 5.',
    hasJournal: false,
    migratedFromSheet: true,
    inputs: ReviewInputs(eventCount: 40),
  );

  const weeklyReview2 = Review(
    id: 'weekly_2026-11-02_2026-11-08',
    level: ReviewLevel.weekly,
    periodStart: '2026-11-02',
    periodEnd: '2026-11-08',
    writtenBy: 'sheet_migration',
    body: 'Earlier week body.',
    oneThing: 'Drink 2.5L water daily.',
    hasJournal: false,
    migratedFromSheet: true,
  );

  const monthlyReview = Review(
    id: 'monthly_2026-11-01_2026-11-30',
    level: ReviewLevel.monthly,
    periodStart: '2026-11-01',
    periodEnd: '2026-11-30',
    writtenBy: 'mcp',
    body: 'Solid November baseline.',
    oneThing: 'Protect morning focus.',
    hasJournal: false,
  );

  const factsSeed = [
    ProfileFact(
      id: 'f-goal',
      section: ProfileFactSection.goals,
      text: 'Bring smoking under 3/day sustainably.',
      kind: ProfileFactKind.stated,
      status: ProfileFactStatus.confirmed,
      source: FactSource(type: 'yap', id: 'j1', date: '2026-11-17'),
      timesSeen: 2,
    ),
    ProfileFact(
      id: 'f-pref',
      section: ProfileFactSection.preferences,
      text: 'Blunt feedback, no motivational padding.',
      kind: ProfileFactKind.stated,
      status: ProfileFactStatus.confirmed,
      confidence: ProfileFactConfidence.high,
      note: 'Stated preference.',
      source: FactSource(type: 'chat', date: '2026-12-16'),
    ),
    ProfileFact(
      id: 'f-guess-1',
      section: ProfileFactSection.triggers,
      text: 'Afternoon slump around 4pm drives extra smoking.',
      kind: ProfileFactKind.inferred,
      status: ProfileFactStatus.proposed,
      confidence: ProfileFactConfidence.medium,
      note: 'Exceptions on off days.',
      source: FactSource(type: 'review', date: '2026-11-17'),
      evidence: ['2026-11-15', '2026-11-17'],
    ),
    ProfileFact(
      id: 'f-guess-2',
      section: ProfileFactSection.patterns,
      text: 'Skips dinner when late from Thane commute.',
      kind: ProfileFactKind.inferred,
      status: ProfileFactStatus.proposed,
      source: FactSource(type: 'review', date: '2026-11-17'),
    ),
    ProfileFact(
      id: 'f-old',
      section: ProfileFactSection.whatHelps,
      text: 'Late night black coffee helped focus.',
      kind: ProfileFactKind.inferred,
      status: ProfileFactStatus.retired,
      source: FactSource(type: 'chat', date: '2026-10-20'),
      validFrom: '2026-10-20',
      validTo: '2026-11-10',
      retiredReason: 'Hurt sleep quality.',
    ),
  ];

  testWidgets(
    'Day screen renders Review and Yap cards and opens detail flows incl. transcript, export & delete',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? copiedClipboard;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedClipboard = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 11, 17, 23, 30),
        reviews: [dailyReview],
        journals: [sampleJournal],
      );
      await h.pump(tester, '/day');

      expect(find.text('REVIEW OF THIS DAY'), findsOneWidget);
      expect(find.text('Close laptop by 22:30 sharp.'), findsOneWidget);
      expect(find.text("LAST NIGHT'S YAP"), findsOneWidget);
      expect(find.text('Mood 7/9'), findsOneWidget);
      expect(find.textContaining('after coffee at 9am'), findsOneWidget);
      expect(find.text('Waiting for your ok: 1 item'), findsOneWidget);

      await tester.tap(find.byKey(const Key('day-open-review')));
      await h.settle(tester);

      expect(find.text('ONE THING FOR TODAY'), findsOneWidget);
      expect(find.text('Close laptop by 22:30 sharp.'), findsWidgets);
      expect(find.text('Kept scope tight all afternoon.'), findsOneWidget);

      // Verify review body & section prose use normal weight (not bold) while headers stay bold
      final sectionText = tester.widget<SelectableText>(
        find.byWidgetPredicate(
          (w) =>
              w is SelectableText &&
              w.data == 'Kept scope tight all afternoon.',
        ),
      );
      expect(sectionText.style?.fontWeight, FontWeight.w400);
      final sectionHeading = tester.widget<Text>(find.text('WHAT STOOD OUT'));
      expect(sectionHeading.style?.fontWeight, FontWeight.w600);

      await tester.scrollUntilVisible(
        find.byKey(const Key('open-linked-yap')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('open-linked-yap')));
      await h.settle(tester);

      expect(find.text('Mood 7 / 9'), findsOneWidget);
      expect(find.text('YOUR WORDS'), findsOneWidget);
      expect(find.text('PLAN FOR TOMORROW'), findsOneWidget);
      expect(find.text('THINGS YOU MENTIONED'), findsOneWidget);
      expect(find.text('Edit (later)'), findsNothing);
      expect(find.text('Open 17 Nov in Day'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const Key('yap-transcript-toggle')),
      );
      await h.settle(tester);
      expect(find.text('Long bus day, feeling okay though.'), findsNothing);
      await tester.tap(find.byKey(const Key('yap-transcript-toggle')));
      await h.settle(tester);
      expect(find.text('Long bus day, feeling okay though.'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('yap-export-btn')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('yap-export-btn')));
      await h.settle(tester);
      expect(copiedClipboard, isNotNull);
      final parsed = jsonDecode(copiedClipboard!) as Map<String, dynamic>;
      expect(parsed['id'], 'j1');

      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .hideCurrentSnackBar();
      await h.settle(tester);

      await tester.ensureVisible(find.byKey(const Key('yap-delete-btn')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('yap-delete-btn')));
      await h.settle(tester);
      expect(find.text('Delete this yap?'), findsOneWidget);
      await tester.tap(find.text('Delete').last);
      await h.settle(tester);

      // Should pop back to ReviewDetailScreen ('Day' back button) or Day, with yap gone.
      expect(find.text('Open the yap it used'), findsNothing);
      await h.dispose(tester);
    },
  );

  testWidgets(
    'Reflect Reviews hides empty levels, supports migrated sheet banner, and switches desktop split pane to Yaps',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final h = TestAppHarness.create(
        reviews: [dailyReview, weeklyReview1, weeklyReview2, monthlyReview],
        journals: [sampleJournal],
      );
      await h.pump(tester, '/reflect');

      expect(find.text('Daily · 1'), findsOneWidget);
      expect(find.text('Weekly · 2'), findsOneWidget);
      expect(find.text('Monthly · 1'), findsOneWidget);
      // Empty levels must be hidden.
      expect(find.textContaining('Bi-weekly'), findsNothing);
      expect(find.textContaining('Quarterly'), findsNothing);
      expect(find.textContaining('Half-yearly'), findsNothing);
      expect(find.textContaining('Yearly'), findsNothing);

      // Switch to Weekly to verify Sheet migration indicator and "Migrated from sheet" meta without fake time.
      await tester.tap(
        find.byKey(const Key('metric-chip-review-level-weekly')),
      );
      await h.settle(tester);
      expect(
        find.text('Migrated from the old Google Sheet — preserved verbatim.'),
        findsOneWidget,
      );
      expect(find.text('Migrated from sheet'), findsOneWidget);
      final sheetBody = tester.widget<SelectableText>(
        find.byWidgetPredicate(
          (w) => w is SelectableText && w.data == 'Sheet weekly review body.',
        ),
      );
      expect(sheetBody.style?.fontWeight, FontWeight.w400);

      // Switch back to Daily and click "Open the yap it used".
      await tester.tap(find.byKey(const Key('metric-chip-review-level-daily')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('open-linked-yap')));
      await h.settle(tester);
      expect(
        find.textContaining('End-of-day chats & voice dumps'),
        findsOneWidget,
      );
      expect(find.text('Mood 7 / 9'), findsOneWidget);
      await h.dispose(tester);
    },
  );

  testWidgets(
    'Reflect Me confirms, corrects with real story, edits, retires & deletes facts; Principles empty & filled',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final h = TestAppHarness.create(
        profileFacts: factsSeed,
        profileSummary: const ProfileSummary(
          text: 'Focused on cutting cigarettes while shipping Reflect v1.',
          factCount: 1,
        ),
        principles: const [],
      );
      await h.pump(tester, '/reflect');

      await tester.tap(find.byKey(const Key('reflect-tab-me')));
      await h.settle(tester);

      expect(
        find.textContaining('You are a lot more than this page.'),
        findsOneWidget,
      );
      expect(
        find.text('Focused on cutting cigarettes while shipping Reflect v1.'),
        findsOneWidget,
      );
      expect(find.text('GOALS'), findsOneWidget);
      // Empty confirmed section hidden.
      expect(find.text('LIMITS'), findsNothing);

      // Switch to Guesses tab on phone.
      expect(find.text('Guesses · 2'), findsOneWidget);
      await tester.tap(find.byKey(const Key('me-subtab-guesses')));
      await h.settle(tester);

      // Tap "Not sure" on first guess.
      await tester.ensureVisible(
        find.byKey(const Key('guess-unsure-f-guess-1')),
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('guess-unsure-f-guess-1')));
      await h.settle(tester);
      expect(
        find.textContaining('AI will revisit once it sees more evidence.'),
        findsOneWidget,
      );

      // Confirm first guess ("Yes").
      await tester.ensureVisible(find.byKey(const Key('guess-yes-f-guess-1')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('guess-yes-f-guess-1')));
      await h.settle(tester);
      expect(find.text('Guesses · 1'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .hideCurrentSnackBar();
      await h.settle(tester);

      // Reject second guess ("No") with correction story.
      await tester.ensureVisible(find.byKey(const Key('guess-no-f-guess-2')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('guess-no-f-guess-2')));
      await h.settle(tester);
      await tester.enterText(
        find.byKey(const Key('guess-correction-input-f-guess-2')),
        'Always eat by 9pm now.',
      );
      await tester.ensureVisible(
        find.byKey(const Key('guess-retire-f-guess-2')),
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('guess-retire-f-guess-2')));
      await h.settle(tester);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .hideCurrentSnackBar();
      await h.settle(tester);

      // Check Confirmed now has replacement stated fact.
      await tester.ensureVisible(find.byKey(const Key('me-subtab-confirmed')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('me-subtab-confirmed')));
      await h.settle(tester);
      expect(find.text('Always eat by 9pm now.'), findsOneWidget);

      // Edit existing goal fact via overflow menu.
      await tester.ensureVisible(find.byKey(const Key('fact-menu-f-goal')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('fact-menu-f-goal')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('fact-edit-f-goal')));
      await h.settle(tester);
      await tester.enterText(
        find.byType(TextField).last,
        'Bring smoking down to 0 cigarettes.',
      );
      await tester.tap(find.text('Save'));
      await h.settle(tester);
      expect(find.text('Bring smoking down to 0 cigarettes.'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .hideCurrentSnackBar();
      await h.settle(tester);

      // Delete a confirmed fact cleanly via overflow menu.
      await tester.ensureVisible(find.byKey(const Key('fact-menu-f-goal')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('fact-menu-f-goal')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('fact-delete-f-goal')));
      await h.settle(tester);
      await tester.tap(find.text('Delete').last);
      await h.settle(tester);
      expect(find.text('Bring smoking down to 0 cigarettes.'), findsNothing);

      // Check History contains both seeded retired item and replaced guess.
      await tester.ensureVisible(find.byKey(const Key('me-subtab-history')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('me-subtab-history')));
      await h.settle(tester);
      expect(
        find.textContaining('Used to: Late night black coffee helped focus.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Corrected by user: Always eat by 9pm now.'),
        findsOneWidget,
      );

      // Principles empty state -> then live principle added.
      await tester.scrollUntilVisible(
        find.byKey(const Key('reflect-tab-principles')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const Key('reflect-tab-principles')));
      await h.settle(tester);
      expect(find.text('No principles saved yet'), findsOneWidget);

      h.reflectStore.setPrinciples(TestAppHarness.defaultUser.uid, [
        const Principle(
          id: 'pr1',
          text: 'Never trade tomorrow morning for tonight.',
          source: FactSource(type: 'yap', date: '2026-11-17', label: 'yap'),
        ),
      ]);
      await h.settle(tester);
      expect(
        find.text('Never trade tomorrow morning for tonight.'),
        findsOneWidget,
      );

      await h.dispose(tester);
    },
  );

  testWidgets(
    'Reflect empty Reviews/Yaps states, phone Yap detail push, desktop Me split, Retire & Export all',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      String? copiedClipboard;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'Clipboard.setData') {
              copiedClipboard = (call.arguments as Map)['text'] as String?;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null);
      });

      final h = TestAppHarness.create(
        profileFacts: factsSeed,
        profileSummary: const ProfileSummary(
          text: 'Focused on cutting cigarettes while shipping Reflect v1.',
          factCount: 1,
        ),
      );
      await h.pump(tester, '/reflect');
      expect(find.text('No reviews written yet'), findsOneWidget);

      await tester.tap(find.byKey(const Key('reflect-tab-yaps')));
      await h.settle(tester);
      expect(find.text('No yaps saved yet'), findsOneWidget);

      // Seed one journal and verify phone Yaps list -> push YapDetailScreen
      h.reflectStore.setJournals(TestAppHarness.defaultUser.uid, [
        sampleJournal,
      ]);
      await h.settle(tester);
      await tester.ensureVisible(find.byKey(const Key('yap-row-j1')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('yap-row-j1')));
      await h.settle(tester);
      expect(find.text('Mood 7 / 9'), findsOneWidget);
      await tester.tap(find.text('Reflect'));
      await h.settle(tester);

      // Switch to Desktop width to verify Me split pane (Confirmed + Guesses + History) + Retire + Export all
      tester.view.physicalSize = const Size(1280, 900);
      await h.settle(tester);
      await tester.ensureVisible(find.byKey(const Key('reflect-tab-me')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('reflect-tab-me')));
      await h.settle(tester);

      // Phone SegmentedBar is hidden on desktop split; all three sections visible together
      expect(find.byKey(const Key('me-subtab-confirmed')), findsNothing);
      expect(find.text('GOALS'), findsOneWidget);
      expect(find.text('PREFERENCES'), findsOneWidget);
      expect(find.text('Stated preference.'), findsOneWidget);
      expect(find.text('medium conf'), findsOneWidget);
      expect(find.text('Exceptions on off days.'), findsOneWidget);
      expect(find.text('Guesses'), findsOneWidget);
      expect(find.text('History'), findsOneWidget);

      // Export all profile JSON
      await tester.tap(find.byKey(const Key('me-export-all')));
      await h.settle(tester);
      expect(copiedClipboard, isNotNull);
      final exported = jsonDecode(copiedClipboard!) as Map<String, dynamic>;
      expect((exported['facts'] as List).length, factsSeed.length);

      // Retire confirmed fact into History with reason via overflow menu
      await tester.ensureVisible(find.byKey(const Key('fact-menu-f-goal')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('fact-menu-f-goal')));
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('fact-retire-f-goal')));
      await h.settle(tester);
      await tester.enterText(
        find.byType(TextField).last,
        'Target met this month',
      );
      await tester.tap(find.text('Move to history'));
      await h.settle(tester);
      expect(
        find.textContaining('Used to: Bring smoking under 3/day sustainably.'),
        findsOneWidget,
      );
      expect(find.text('Target met this month'), findsOneWidget);

      await h.dispose(tester);
    },
  );

  testWidgets(
    'Reflect renders PulseStrip, Commitments, Review scorecard & DailyBars, Yaps Mood & Rhythm, next-day proof, drill-down & numbered Principles',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final secondJournal = JournalEntry(
        id: 'j2',
        date: '2026-11-16',
        input: JournalInputKind.text,
        app: 'codex',
        summary: 'Calm night focused on reading and earlier lights-out.',
        mood: 5,
        topics: const ['sleep'],
        createdAt: DateTime.utc(2026, 11, 16, 17, 30),
      );

      final weeklyWithLinks = Review(
        id: 'weekly_2026-11-11_2026-11-17',
        level: ReviewLevel.weekly,
        periodStart: '2026-11-11',
        periodEnd: '2026-11-17',
        writtenBy: 'mcp',
        writtenAt: DateTime.utc(2026, 11, 17, 17, 45),
        hasJournal: true,
        body: 'Better evenings once phones stayed in the hallway.',
        sections: const [
          ReviewSection(
            label: 'Previous change done?',
            text: 'Done: hit earlier cutoff on 5 of 7 nights.',
          ),
        ],
        oneThing: 'Protect the 22:30 shutdown ritual.',
        inputs: const ReviewInputs(
          eventCount: 28,
          journalIds: ['j1', 'j2'],
          lowerReviewIds: ['daily_2026-11-17_2026-11-17'],
        ),
      );

      const events = [
        Event(
          id: 's1',
          date: '2026-11-16',
          type: EventType.sleep,
          time: '23:30',
          endTime: '07:00',
        ),
        Event(id: 'c1', date: '2026-11-16', type: EventType.cigarette, qty: 4),
        Event(
          id: 's2',
          date: '2026-11-17',
          type: EventType.sleep,
          time: '23:00',
          endTime: '06:30',
        ),
        Event(id: 'c2', date: '2026-11-17', type: EventType.cigarette, qty: 3),
        Event(
          id: 'sp1',
          date: '2026-11-17',
          type: EventType.spend,
          amountInr: 420,
          category: 'food',
        ),
        // Next-day proof events on 2026-11-18 after j1 (2026-11-17)
        Event(
          id: 's3',
          date: '2026-11-18',
          type: EventType.sleep,
          time: '23:15',
          endTime: '07:15',
        ),
        Event(id: 'c3', date: '2026-11-18', type: EventType.cigarette, qty: 2),
        Event(id: 'st1', date: '2026-11-18', type: EventType.study, qty: 45),
      ];

      final extendedFacts = [
        ...factsSeed,
        const ProfileFact(
          id: 'f-new',
          section: ProfileFactSection.patterns,
          text: 'Takes a 20m walk right after lunch.',
          kind: ProfileFactKind.stated,
          status: ProfileFactStatus.confirmed,
          source: FactSource(type: 'chat', date: '2026-11-18'),
        ),
        const ProfileFact(
          id: 'f-old-sup',
          section: ProfileFactSection.patterns,
          text: 'Scrolled feeds after lunch.',
          kind: ProfileFactKind.inferred,
          status: ProfileFactStatus.retired,
          supersededBy: 'f-new',
          source: FactSource(type: 'review', date: '2026-11-10'),
        ),
      ];

      final h = TestAppHarness.create(
        clock: FixedClock.ist(2026, 11, 18, 23),
        events: events,
        reviews: [weeklyWithLinks, dailyReview],
        journals: [sampleJournal, secondJournal],
        profileFacts: extendedFacts,
        profileSummary: const ProfileSummary(
          text: 'Tightening evening shutdown routines.',
          factCount: 2,
        ),
        principles: const [
          Principle(
            id: 'pr1',
            text: 'Protect the first 90 minutes of the morning.',
            source: FactSource(type: 'yap', id: 'j1', date: '2026-11-17'),
          ),
          Principle(
            id: 'pr2',
            text: 'Never smoke after midnight.',
            source: FactSource(type: 'chat', date: '2026-11-18'),
          ),
        ],
        commitments: [
          Commitment(
            id: 'com1',
            text: 'No screens after 22:30',
            status: CommitmentStatus.active,
            weekStart: '2026-11-16',
            createdAt: DateTime.utc(2026, 11, 16, 10, 0),
          ),
        ],
      );

      await h.pump(tester, '/reflect');

      // PulseStrip + ActiveCommitmentsStrip visible at top.
      expect(find.byKey(const Key('reflect-commitments-card')), findsOneWidget);
      expect(find.text('No screens after 22:30'), findsOneWidget);
      expect(find.byKey(const Key('pulse-guesses')), findsOneWidget);
      expect(find.byKey(const Key('pulse-mentions')), findsOneWidget);

      // Weekly detail shows Scorecard + DailyBars + Outcome pill + Lower review chip.
      await tester.tap(
        find.byKey(const Key('metric-chip-review-level-weekly')),
      );
      await h.settle(tester);
      expect(find.text('Prior change: done'), findsWidgets);
      expect(find.text('Smoking avg'), findsOneWidget);
      expect(find.byKey(const Key('review-period-chart')), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('metric-chip-review-chart-sleep')),
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('metric-chip-review-chart-sleep')));
      await h.settle(tester);
      expect(find.text('Night sleep'), findsOneWidget);
      await tester.tap(find.byKey(const Key('metric-chip-review-chart-spend')));
      await h.settle(tester);
      expect(find.text('Day-to-day spend'), findsOneWidget);

      // Drill down into linked daily review via lowerReviewIds chip.
      final lowerChip = find.byKey(
        const Key('open-lower-review-daily_2026-11-17_2026-11-17'),
      );
      await tester.ensureVisible(lowerChip);
      await h.settle(tester);
      await tester.tap(lowerChip);
      await h.settle(tester);
      expect(find.text('ONE THING FOR TODAY'), findsOneWidget);
      expect(find.text('Close laptop by 22:30 sharp.'), findsWidgets);

      // Tap Pulse mentions -> jumps to Yaps filtered to pending mention.
      await tester.scrollUntilVisible(
        find.byKey(const Key('pulse-mentions')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('pulse-mentions')));
      await h.settle(tester);
      expect(find.byKey(const Key('yap-mood-rhythm-card')), findsOneWidget);
      expect(find.byKey(const Key('yap-row-j1')), findsOneWidget);
      expect(find.byKey(const Key('yap-row-j2')), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('7.5 h sleep'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('7.5 h sleep'), findsOneWidget);
      expect(find.textContaining('45m study'), findsOneWidget);

      // Filter by topic 'sleep' shows only j2.
      await tester.scrollUntilVisible(
        find.byKey(const Key('metric-chip-yap-filter-sleep')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('metric-chip-yap-filter-sleep')));
      await h.settle(tester);
      expect(find.byKey(const Key('yap-row-j2')), findsOneWidget);
      expect(find.byKey(const Key('yap-row-j1')), findsNothing);

      // Check Me -> History replacement + Evidence chips; then test phone pulse-guesses jump.
      await tester.scrollUntilVisible(
        find.byKey(const Key('pulse-guesses')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('pulse-guesses')));
      await h.settle(tester);
      expect(
        find.text('Replaced by: Takes a 20m walk right after lunch.'),
        findsOneWidget,
      );
      expect(find.text('15 Nov'), findsOneWidget);
      expect(find.text('17 Nov'), findsWidgets);

      // Switch to Principles -> 2-column numbered cards ('01', '02').
      await tester.scrollUntilVisible(
        find.byKey(const Key('reflect-tab-principles')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('reflect-tab-principles')));
      await h.settle(tester);
      expect(find.text('01'), findsOneWidget);
      expect(find.text('02'), findsOneWidget);
      expect(
        find.text('Protect the first 90 minutes of the morning.'),
        findsOneWidget,
      );

      // Phone width: tapping pulse-guesses jumps straight to Guesses mobile subtab.
      tester.view.physicalSize = const Size(390, 844);
      await h.settle(tester);
      await tester.scrollUntilVisible(
        find.byKey(const Key('pulse-guesses')),
        -200,
        scrollable: find.byType(Scrollable).first,
      );
      await h.settle(tester);
      await tester.tap(find.byKey(const Key('pulse-guesses')));
      await h.settle(tester);
      expect(find.byKey(const Key('guess-yes-f-guess-1')), findsOneWidget);

      await h.dispose(tester);
    },
  );
}
