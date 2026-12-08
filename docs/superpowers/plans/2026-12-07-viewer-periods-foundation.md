# Viewer periods foundation — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the fixed "7 days ending today" viewer with Week / Month / Year periods and the new navigation, and rebuild the existing content as the Overview, Smoking, Sleep, Money and Body screens.

**Architecture:** A pure `Period` value (kind, start, end) picks the days; the existing `weekMetrics(events, days)` already works on any list of days, so it becomes the metrics engine for every period. `ViewerCubit` holds one shared period selection for all screens. A responsive `AppShell` (rail ≥ 720 px, bottom bar + More below) hosts category screens that each switch their main chart by period kind.

**Tech Stack:** Flutter 3.47.9 / Dart 3.13.7 via `fvm flutter`, `flutter_bloc`, `go_router`, `equatable`.

**Spec:** `docs/superpowers/specs/2026-12-07-viewer-periods-redesign-design.md` (§5, §6, §7 rows Overview/Smoking/Sleep/Money/Body, §9). Mockup v3 in the brainstorm companion is the visual reference.

**Out of scope (own plans, after this one lands):**
- Plan C: Food, Work & study, Notes & energy screens; Money Travel spend and Orders cards (needs the worker plan's `purpose`).
- Plan D: Reviews screen and commitments strip (needs the other agent's reviews store, #86, and the worker plan's `activeCommitments`).

## Global Constraints

- Week = Monday to Sunday. Month = calendar month. Year = calendar year. Default = the current one.
- Missing data is never 0: "—" in text, gaps in charts. Days before tracking began or after today are not data.
- Dark only: `AppColors`, `AppText`, `AppDims`, `SeriesColors`. Lime (`accent`) never marks data. Text never wears a series colour.
- Touch targets ≥ 44 px: period buttons, ‹ ›, chips, list rows, calendar days, nav items.
- No emoji icons: `AppIcons` only.
- Stats ignore `dev-`/`test-` ids, `void` rows and voided targets (already done by `viewerEvents`).
- Patterns need ≥ 3 days per side; if the period has < 14 tracked days, use the last 30 days and say so.
- Usual range = 25th–75th percentile of all logged days.
- Comparisons: per-day average vs the previous period of the same kind; hidden when there is no previous period.
- Desktop opens on Overview, phone on Day. Lift the 760 px cap on wide screens (new cap 1280 px).
- Gates after every task: `dart format --output=none --set-exit-if-changed lib test` → `fvm flutter analyze` (0 issues) → `fvm flutter test`.
- No commit, push or deploy without asking the owner.

## Review Focus

1. A period with no tracked days (a week before 11 Nov 2026, or a future week) shows "—" everywhere, never 0, and ‹ › stop at the ends. Test in Task 1 and Task 4.
2. A week that crosses a year (Mon 28 Dec 2026 – Sun 3 Jan 2027) labels "28 Dec – 3 Jan" and belongs to that week, not split. Test in Task 1.
3. Midnight passes while the app is open: a "current" selection moves to the new current period; an explicitly chosen past period stays. Test in Task 3.
4. Year view with months that have no data draws gaps, not zero bars. Test in Task 5.
5. At 320 px wide the period bar and chips do not overflow (no `RenderFlex overflowed`). Test in Task 4.

---

### Task 1: `Period` value

**Files:**
- Create: `app/lib/domain/viewer/period.dart`
- Test: `app/test/domain/period_test.dart`

**Interfaces:**
- Consumes: `addDays`, `parseDate`, `formatDate`, `daysBetween` from `core/clock.dart`.
- Produces:
  ```dart
  enum PeriodKind { week, month, year }
  class Period extends Equatable {
    const Period(this.kind, this.start, this.end); // inclusive yyyy-MM-dd
    static Period containing(PeriodKind kind, String date);
    Period shift(int by);                 // ±n periods of the same kind
    List<String> get days;                // every date start..end
    List<String> tracked(String firstDate, String today); // days clipped to [firstDate, today]
    bool hasPrev(String firstDate);       // shift(-1).end >= firstDate
    bool hasNext(String today);           // shift(1).start <= today
    String get label;                     // "7 – 13 Dec", "December 2026", "2026"
  }
  ```

- [ ] **Step 1: Write the failing tests:**
  - `Period.containing(week, '2026-12-07')` → start `2026-12-07`, end `2026-12-13`, label `7 – 13 Dec`.
  - `containing(week, '2026-11-11')` → `2026-11-09`..`2026-11-15`; `tracked('2026-11-11', '2026-12-07').length == 5`.
  - `containing(week, '2026-12-31')` → `2026-12-28`..`2027-01-03`, label `28 Dec – 3 Jan`.
  - `containing(month, '2026-12-07')` → `2026-12-01`..`2026-12-31`, label `December 2026`, `tracked(..., '2026-12-07').length == 7`.
  - `containing(month, '2026-11-20').tracked('2026-11-11', '2026-12-07').first == '2026-11-11'`.
  - `containing(year, '2026-12-07')` → `2026-01-01`..`2026-12-31`, label `2026`, `days.length == 365`.
  - `shift`: Dec week `shift(-4)` = `2026-11-09` week; month `shift(-1)` of Jan 2027 = December 2026.
  - `hasPrev('2026-11-11')` false for the 9 Nov week; `hasNext('2026-12-07')` false for the current week, month and year.
  - A week entirely before tracking: `tracked(...)` is empty.
- [ ] **Step 2: Run** `fvm flutter test test/domain/period_test.dart` → FAIL (file missing).
- [ ] **Step 3: Implement** `period.dart` per Interfaces. Label rules: week same month `d – d Mon`, across months `d Mon – d Mon`.
- [ ] **Step 4: Run** the test → PASS. Run all gates.
- [ ] **Step 5: Commit** (ask first): `feat(viewer): Period value for week, month and year`.

### Task 2: Period metrics, usual range, comparison, pattern days

**Files:**
- Create: `app/lib/domain/viewer/period_metrics.dart`
- Test: `app/test/domain/period_metrics_test.dart`

**Interfaces:**
- Consumes: `Period` (Task 1); `weekMetrics`, `WeekMetrics`, `meanOf` (`metrics.dart`).
- Produces:
  ```dart
  class UsualRange extends Equatable { final double low, high; }   // p25, p75
  UsualRange? usualRange(Iterable<double?> daily);   // null when < 4 logged days
  class PeriodView extends Equatable {
    final Period period;
    final List<String> tracked;          // Period.tracked(firstDate, today)
    final WeekMetrics metrics;           // weekMetrics(events, tracked)
    final WeekMetrics? previous;         // same kind, shift(-1); null if no tracked days
    final List<String> patternDays;      // tracked, or last 30 days if tracked.length < 14
    final bool patternFallback;
  }
  PeriodView periodView(List<Event> events, Period p, {required String firstDate, required String today});
  List<WeekMetrics?> monthsOfYear(List<Event> events, int year, {required String firstDate, required String today}); // 12 entries, null = no tracked day
  double? perDayDelta(double? now, double? before);  // null if either is null
  ```

- [ ] **Step 1: Write the failing tests** (use the `ev(...)` helper style from `viewer_test.dart`):
  - `usualRange([1,2,3,4,5,6,7,8])` → low `2.75`, high `6.25` (linear interpolation); `usualRange([null, 3, null])` → null.
  - Events on 11 and 12 Nov only; `periodView(month Nov)` → `tracked.length == 20` (11–30 Nov, today 7 Dec), `metrics.cigTotal` equals the 2 days' sum, `previous == null` (October has no tracked days).
  - Week of 7 Dec with 1 tracked day → `patternFallback == true`, `patternDays.length == 27` (11 Nov – 7 Dec, clipped to firstDate).
  - Month with ≥ 14 tracked days → `patternFallback == false`, `patternDays == tracked`.
  - `monthsOfYear(2026)` → indexes 0–9 null, 10 (Nov) and 11 (Dec) non-null.
  - `perDayDelta(8.9, 6.2)` → `closeTo(2.7, 1e-9)`; `perDayDelta(null, 3)` → null.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** No new metric maths: everything goes through `weekMetrics`.
- [ ] **Step 4: Run** → PASS; all gates.
- [ ] **Step 5: Commit** (ask): `feat(viewer): per-period metrics, usual range and pattern window`.

### Task 3: Cubit holds the shared period selection

**Files:**
- Modify: `app/lib/features/viewer/viewer_cubit.dart`
- Modify: every `s.week!` reader (`insights_screen.dart:15`, `trends_screen.dart:33`, `money_view_screen.dart:23`, `week_view_screen.dart:26`) — temporary rename to `s.view!.metrics` until Tasks 6–10 replace those screens
- Test: `app/test/features/viewer_cubit_test.dart` (create)

**Interfaces:**
- Consumes: `Period`, `PeriodKind`, `periodView`, `PeriodView`.
- Produces on `ViewerState`: `PeriodKind kind` (default `week`); `Map<PeriodKind, Period?> chosen` (null = current); `Period get period`; `PeriodView? view`; `String? firstDate` (first date with an event). `week` is removed.
- Produces on `ViewerCubit`: `void setKind(PeriodKind k)`, `void step(int by)` (no-op past `hasPrev`/`hasNext`; stepping onto the current period stores null).

- [ ] **Step 1: Write the failing tests** with `InMemoryEventsStore` and `FixedClock.ist(2026, 12, 7, 23)`:
  - Initial state after load: `kind == week`, `period.start == '2026-12-07'`.
  - `setKind(month)` → `period.label == 'December 2026'`, `view.tracked.length == 7`.
  - `step(-1)` on month → November; `step(1)` again → `chosen[month] == null`.
  - `step(1)` on the current period → state unchanged.
  - Midnight: current selection, clock moves to `2026-12-14`, store emits → `period.start == '2026-12-14'`; a chosen past week (9 Nov) stays 9 Nov.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** Recompute `view` on every stream emission and on `setKind`/`step`. Keep the `ViewerState` equality props complete.
- [ ] **Step 4: Run** → PASS; all gates (the renamed screens still render).
- [ ] **Step 5: Commit** (ask): `feat(viewer): shared period selection in ViewerCubit`.

### Task 4: `PeriodBar` widget

**Files:**
- Create: `app/lib/features/viewer/widgets/period_bar.dart`
- Test: `app/test/features/period_bar_test.dart`

**Interfaces:**
- Consumes: `ViewerCubit.setKind/step`, `ViewerState.period/view/firstDate/today`.
- Produces: `class PeriodBar extends StatelessWidget { const PeriodBar({super.key}); }` — Week | Month | Year segments, ‹ label ›, caption below.

- [ ] **Step 1: Write the failing widget tests** (pump inside the test harness):
  - Shows `7 – 13 Dec` and caption `1 of 7 days so far`; month shows `December 2026` and `7 of 31 days so far`.
  - 9 Nov week caption: `5 days, tracking began Wed 11 Nov`.
  - Tap `Month` → label changes; tap ‹ → `November 2026`; › disabled on the current period (its `onPressed` is null).
  - Every tappable is ≥ 44×44 (`tester.getSize(find.byKey(...))`).
  - At `tester.view.physicalSize = Size(320, 640)` no overflow exception.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** Segmented control styled like `trends_screen.dart` `_Segmented` (move it to `widgets/` and reuse; delete the private copy in Task 11).
- [ ] **Step 4: Run** → PASS; all gates.
- [ ] **Step 5: Commit** (ask): `feat(viewer): period bar`.

### Task 5: Period charts

**Files:**
- Create: `app/lib/features/viewer/widgets/period_charts.dart`
- Test: `app/test/features/period_charts_test.dart`

**Interfaces:**
- Consumes: `SeriesColors`, `UsualRange`.
- Produces:
  - `DailyBars({required List<String> days, required List<double?> values, required Color color, double? budget, UsualRange? usual})` — null = gap; budget is a neutral dashed grey line with its label on the left.
  - `CalendarHeatmap({required Period month, required Map<String,double?> values, required Color color, ValueChanged<String>? onDay})` — Mon-first grid, 44 px cells, untracked days dark.
  - `MonthBars({required List<double?> values, required Color color})` — 12 bars, null = gap with "—".
  - `YearSquares({required int year, required Map<String,double?> values, required Color color})` — one square per day, wraps on phone.
  - `UsualBand({required UsualRange range, required double? value, required String unit})` — band plus marker for this period.

- [ ] **Step 1: Write the failing tests:** `MonthBars` with 10 nulls renders 10 `—` labels and 2 bars; `CalendarHeatmap` for Dec 2026 has 31 day cells, first in the Tuesday column, each ≥ 44 px; tapping 6 Dec calls `onDay('2026-12-06')`; `DailyBars` with a null value draws no bar for that day (check via a `Key('bar-<date>')` absent).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement** with `CustomPaint` following `charts.dart` conventions (reuse its axis/label helpers).
- [ ] **Step 4: Run** → PASS; all gates.
- [ ] **Step 5: Commit** (ask): `feat(viewer): calendar, month and year charts`.

### Task 6: Navigation shell

**Files:**
- Modify: `app/lib/app/router.dart` (`shellTabs`, `AppShell`, `_SideRail`, `BottomNav`, `defaultLocation`)
- Create: `app/lib/features/viewer/more/more_screen.dart`
- Modify: `app/lib/app/app.dart` (pick the start location)
- Test: `app/test/features/viewer_widget_test.dart` (navigation group)

**Interfaces:**
- Produces: routes `/day`, `/overview`, `/smoking`, `/sleep`, `/money`, `/body`, `/more`, `/settings`. `String startLocation(double logicalWidth)` → `/overview` if ≥ 720 else `/day`. Rail groups (with a gap between groups): [Day, Overview] [Smoking, Sleep, Money, Body] [Settings at the bottom]. Bottom bar: Day · Overview · Smoking · Money · More. More lists Sleep, Body, Settings (Plans C and D append theirs). Wide content cap 1280 px.

- [ ] **Step 1: Write the failing tests:** at 1280×900 the app opens on Overview and the rail shows all 6 screens; at 390×844 it opens on Day, the bottom bar has exactly 5 items, tapping More then Sleep shows the Sleep screen; `startLocation(719) == '/day'`, `startLocation(720) == '/overview'`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implement.** Keep `START_AT` `--dart-define` overriding the start location. Screens not built yet in this plan route to the Task 7–10 widgets, which exist as empty `ViewerPage`s with a `PeriodBar` until those tasks fill them.
- [ ] **Step 4: Run** → PASS; all gates.
- [ ] **Step 5: Commit** (ask): `feat(viewer): category navigation for desktop and phone`.

### Task 7: Overview screen

**Files:**
- Create: `app/lib/features/viewer/overview/overview_screen.dart`
- Reuse: `_WeekRow` from `week_view_screen.dart` (make public as `DayRow`), `insightCards` / `weekTakeaways` from `insights.dart`
- Test: `app/test/features/overview_test.dart`

**Interfaces:**
- Consumes: `PeriodBar`, `PeriodView`, `usualRange`, `perDayDelta`, `DailyBars`, `CalendarHeatmap`, `MonthBars`, `YearSquares`, `UsualBand`.
- Produces: `class OverviewScreen extends StatelessWidget`.

Layout per spec §7: one-line answer (from `weekTakeaways(view.metrics)` first item), 4 cards (cigarettes/day, sleep, day-to-day spend/day, steps) each with `UsualBand` and the `perDayDelta` line ("▲ 2.7 vs last week", hidden when `previous == null`); main block by kind — week: 7 `DayRow`s (tap opens Day for that date via `ViewerCubit.showDay` + `go('/day')`), month: `CalendarHeatmap` with metric chips (Cigarettes, Sleep, Spend, Steps), year: `MonthBars` + `YearSquares`; "What stood out" = `insightCards` over `patternDays`, with "Using the last 30 days" when `patternFallback`. Desktop: cards in a 4-column row; phone: 2×2.

- [ ] **Step 1: Write the failing tests** (seeded events 11 Nov – 7 Dec as in `viewer_widget_test.dart`): week shows 7 day rows; month shows `December 2026` and 31 calendar cells; tapping the Spend chip changes the heatmap legend to `₹`; no previous period → no `vs last` text; empty future week shows `—` in all 4 cards and no `0`.
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS; gates.
- [ ] **Step 5: Commit** (ask): `feat(viewer): Overview screen for week, month and year`.

### Task 8: Smoking screen

**Files:** Create `app/lib/features/viewer/smoking/smoking_screen.dart`; reuse the smoking segment of `trends_screen.dart` (time-of-day blocks, `_OfficeCard`) and `peakSentence`. Test `app/test/features/smoking_test.dart`.

Per kind — week: `DailyBars` with `budget: settings.cigBudget`; month: week-by-week bars (label each bar with the dates clipped to the month, e.g. `1–6 Dec`) + `CalendarHeatmap`; year: `MonthBars` + `YearSquares`. Below: time-of-day blocks, "What goes with it" (short night < 6 h, late order after 22:00, office day, weekend) each needing ≥ 3 days per side, from `patternDays`.

- [ ] **Step 1: Failing tests:** budget line label text present and left of the line; month week-bar labels for December start with `30 Nov – 6 Dec` clipped to `1–6 Dec`; a pattern with 2 days on one side is not shown.
- [ ] **Steps 2–4:** run (FAIL) → implement → run (PASS) + gates.
- [ ] **Step 5: Commit** (ask): `feat(viewer): Smoking screen`.

### Task 9: Sleep screen

**Files:** Create `app/lib/features/viewer/sleep/sleep_screen.dart`; reuse the sleep segment of `trends_screen.dart`, `nightsIn`, `bedtimeStats`, `outlierNight`. Test `app/test/features/sleep_test.dart`.

Week: bed → wake windows; month: nightly `DailyBars` + bedtime dots on a 20:00–04:00 axis with the usual-bedtime band (`SeriesColors.band`); year: `MonthBars` of average hours. Naps (`EventType.nap`) listed separately, never added to nights. "Data to check" card lists nights > 12 h or overlapping rows.

- [ ] **Step 1: Failing tests:** a `nap` on 6 Dec appears under Naps and not in the nightly bar; a 14.6 h night appears under "Data to check"; month view shows one bedtime dot per night with a bedtime.
- [ ] **Steps 2–4**, **Step 5: Commit** (ask): `feat(viewer): Sleep screen`.

### Task 10: Money and Body screens

**Files:** Modify `app/lib/features/viewer/money/money_view_screen.dart` (period-aware; keep categories, channels, bills/one-offs, pay later per period); create `app/lib/features/viewer/body/body_screen.dart`. Tests `app/test/features/money_test.dart`, `body_test.dart`.

Money — week/month: day-to-day `DailyBars` with `UsualBand`; year: `MonthBars` split day-to-day vs bills. Pay later total computed from the period's rows (spec §10.3). Body — steps (daily MAX) and weight per kind; Water and Breakfast protein cards always present reading `not logged yet` when no data (D5); coverage grid; exercise list.

- [ ] **Step 1: Failing tests:** Money year shows 12 month slots with Jan–Oct as `—`; pay-later total for November differs from December using seeded rows; Body shows `Water` and `not logged yet` with no water events.
- [ ] **Steps 2–4**, **Step 5: Commit** (ask): `feat(viewer): period-aware Money and Body`.

### Task 11: Remove the old tabs and ship

**Files:** Delete `week_view_screen.dart`, `trends_screen.dart`, `insights_screen.dart` once nothing imports them; update `viewer_widget_test.dart`; update `PROGRESS.md`.

- [ ] **Step 1:** `grep -rn "WeekViewScreen\|TrendsScreen\|InsightsScreen" app/lib app/test` → no hits after the move.
- [ ] **Step 2:** All gates PASS. Run `fvm flutter run -d chrome` with `--dart-define=TODAY=2026-12-07` and check Overview at 1280 px and Day at 390 px.
- [ ] **Step 3: Ask the owner** to approve the commit and `fvm flutter build web --release && firebase deploy --only hosting`.
