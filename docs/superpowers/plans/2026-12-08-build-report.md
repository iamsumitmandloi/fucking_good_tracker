# Build Report — Worker Commitments / Purpose & Viewer Periods Foundation

**Date:** 2026-12-08
**Branch:** `feat/firebase-web-mcp` (uncommitted working tree; nothing committed or deployed)
**Sources executed:**
1. `docs/superpowers/plans/2026-12-07-worker-commitments-trip-purpose.md`
2. `docs/superpowers/plans/2026-12-07-viewer-periods-foundation.md`
3. Overriding spec where plans conflicted: `docs/superpowers/specs/2026-12-07-viewer-periods-redesign-design.md` (`DECISIONS.md` #85–90, plus build decisions #91–95).

---

## 1. Task Status & Test Results

### Plan 1: Worker — Commitments & Trip Purpose (`2026-12-07-worker-commitments-trip-purpose.md`)

| Task | Status | Verification & Test Result |
|---|---|---|
| **Task 1: `purpose` on transport spend** | **Done** (except commit/deploy — held for owner) | `mcp-server`: 4 new tests in `src/mcp.test.ts` (`log_events accepts purpose on transport spend`, `log_events rejects purpose outside transport spend`, `log_events rejects unknown purpose`, `fix_event replacement validates purpose`) pass; `npm run typecheck` + `npm test` (`22/22` passed). `firestore.rules` updated via `firestore-rules-author` and verified via `firebase-tools deploy --only firestore:rules --dry-run` (compiled). `app/lib/domain/event.dart` verified by `test/domain/event_test.dart` (`8/8` passed). |
| **Task 2: Many commitments, each until removed** | **Done** (except commit/deploy — held for owner) | `mcp-server`: 6 new commitment tests + updated existing test in `src/mcp.test.ts` pass (`22/22` total passed); `npm run typecheck` clean. `firestore.rules` updated via `firestore-rules-author` (`isValidCommitment` allows `removedAt` and `status in ['active', 'removed']`) and compiled cleanly on dry-run. |
| **Task 3: Teach the logging agent** | **Done** (except commit/deploy — held for owner) | Updated `skills/starting-again/SKILL.md` and `app/lib/core/agent_skill.dart` with aligned wording for transport `purpose`, `study` (`qty` min + `label` topic), and standing zero-or-many commitments. App `dart format`, `flutter analyze`, and full `flutter test` pass. |

### Plan 2: Viewer Periods Foundation (`2026-12-07-viewer-periods-foundation.md`)

| Task | Status | Verification & Test Result |
|---|---|---|
| **Task 1: `Period` value** | **Done** | `app/test/domain/period_test.dart`: `7/7` passed (`PeriodKind.week`/`month`/`year`, `containing`, `shift`, `days`, `tracked`, `hasPrev`/`hasNext`). |
| **Task 2: Period metrics, usual range, comparison, pattern days** | **Done** | `app/test/domain/period_metrics_test.dart`: `10/10` passed (`usualRange`, `perDayDelta`, `monthsOfYear`, `periodView`, `computeMoneyBreakdown`, `computeBodyBreakdown`, `smokingTimeBlocks`, `smokingPatterns`, `napsIn`, `detectSleepIssues`, `periodInsightCards`, and private `cd` hiding in `DayView`). |
| **Task 3: Cubit holds the shared period selection** | **Done** | `app/test/features/viewer_cubit_test.dart`: `1/1` passed (period state, `setKind`, `step`, bounds, midnight rollover). |
| **Task 4: `PeriodBar` widget** | **Done** | `app/test/features/period_bar_test.dart`: `2/2` passed (labels, captions, step bounds, `>= 44 px` targets, no overflow at `320 px` width). |
| **Task 5: Period charts** | **Done** | `app/test/features/period_charts_test.dart`: `3/3` passed (`CalendarHeatmap` Tues Dec 2026 alignment + `>= 44 px` cells + `onDay`, `DailyBars` null omission + left budget label, `MonthBars`, `YearSquares`, `UsualBand`). |
| **Task 6: Navigation shell** | **Done** | `app/lib/app/router.dart`, `app.dart`, `app_icon.dart`, `more_screen.dart` implemented and verified in `app/test/features/viewer_widget_test.dart` (`Navigation shell All screens render without overflow on 390x844 phone across periods`, `on 1280x900 desktop across periods`, and `Pure viewer shell: 6 screens and zero in-app write entry points`). |
| **Task 7: Overview screen** | **Done** | `app/test/features/overview_test.dart`: `2/2` passed (Week `DayRow`s, Month heatmap + Spend legend, hidden missing `prev` delta, `'—'` empty state without zeros) + responsive overflow checks in `viewer_widget_test.dart`. |
| **Task 8: Smoking screen** | **Done** | `app/test/features/smoking_test.dart`: `1/1` passed (left budget label, clipped Dec week bars, real `tobacco` spend without fixed `cigPrice`, `< 3`-day pattern suppression) + `SettingsScreen` spec checks in `viewer_widget_test.dart`. |
| **Task 9: Sleep screen** | **Done** | `app/test/features/sleep_test.dart`: `1/1` passed (naps excluded from nightly sleep, `14.6h` overlap flag, Month bedtime dots `_BedtimeDotsChart`) + responsive overflow checks in `viewer_widget_test.dart`. |
| **Task 10: Money and Body screens** | **Done** | `app/test/features/money_test.dart` (`1/1` passed: Phase 3 views, per-period LazyPay, 12 Year slots, transfers excluded) and `app/test/features/body_test.dart` (`1/1` passed: `Water` & `Breakfast protein` always shown as `not logged yet` when absent). Fixed a `4.5 px` mobile overflow on `/money` (`MoneyViewScreen` year legend `Row` replaced with `Wrap`). |
| **Task 11: Remove the old tabs and ship** | **Partly done** (code removal, tests, web release build & docs **Done**; live Chrome visual check, git commit & deploys **Skipped / Blocked** — see §3) | Deleted `WeekViewScreen`, `TrendsScreen`, `InsightsScreen`. `grep -rn "WeekViewScreen\|TrendsScreen\|InsightsScreen" app/lib app/test` returns zero matches. Quality gates pass across all 69 formatted Dart files (`flutter analyze`: 0 issues; `flutter test`: `63 passed, 14 skipped`, `0 failed`) and `flutter build web --release --dart-define=TODAY=2026-12-07` succeeded. |

### Latest Consolidated Suite Counts
- **MCP server (`mcp-server/`):** `npm run typecheck` (`tsc --noEmit`) passed; `npm test` (`mcp.test.ts`, `spend_migration.test.ts`, `nap_migration.test.ts`): `22 passed, 0 failed`.
- **Firestore rules (`firestore.rules`):** `firebase-tools deploy --only firestore:rules --dry-run --non-interactive --project starting-again-tracker` compiled successfully.
- **Flutter app (`app/`):**
  - `dart format --output=none --set-exit-if-changed lib test`: `69 files (0 changed)`
  - `flutter analyze`: `No issues found!`
  - `flutter test`: `63 passed, 14 skipped` (`13` in `test/domain/viewer_test.dart` + `1` in `test/features/viewer_widget_test.dart`, all optional tests waiting on gitignored `app/fixtures/events_backfill.json`), `0 failed`
  - `flutter build web --release --dart-define=TODAY=2026-12-07`: `✓ Built build/web`

---

## 2. Decisions Made That the Plans Didn't Cover

1. **Approved Spec §2 & §7 overrode plan assumptions (documented in `DECISIONS.md` #91–95):**
   - **Private `cd` event hiding (`viewer_events.dart`, `day_view.dart`):** Added `cdTimeKeys` and `isPrivateCdNote` so `DayView` hides `EventType.cd` rows plus any `note` sharing a `date|time` with a `cd` event or mentioning `\bcd\b`.
   - **`>= 3` days per side comparison floor (`period_metrics.dart`, `smoking_screen.dart`):** `smokingPatterns` and `periodInsightCards` suppress comparison metrics when either side has fewer than 3 tracked days (`—` / bar hidden), rather than extrapolating thin splits. When `tracked.length < 14`, `periodView` uses a trailing 30-day window bounded by `[firstDate, today]` and capped at `p.end` (`Using the last 30 days`).
   - **Drop fixed `cigPrice = 25` (`settings_repository.dart`, `smoking_screen.dart`, `settings_screen.dart`):** Removed `AppSettings.cigPrice` completely instead of keeping the legacy estimate; `SmokingScreen` shows real `v.money.tobacco` spend.
   - **Phase 3 Money (`SPEND_SYSTEM.md §6`) & Settings cleanup (`money_view_screen.dart`, `settings_screen.dart`, `settings_repository.dart`):** Implemented all 6 Phase 3 views in `computeMoneyBreakdown` (`UsualBand` daily flex, `Vice cost`, `Convenience cost`, `Ordered vs bought at a shop` by `channel`, `Where it went` without legacy `SpendCat.quickCommerce`, plain-list `Fixed & non-monthly`, `Cost per place`) and per-period LazyPay excluding `transfer`. Updated `SettingsScreen` per Spec §7 / `mockup-v3.html`: hid the account email, removed `Import JSON` and `Delete all data`, made `AppSettings.proteinTargetG` nullable (`int?`), and rendered unset `proteinTargetG` / `targetDate` as `'Not set'`.
2. **History-wide `usualRange` baseline (`period_metrics.dart`):** Computed `usualCigs`, `usualSleep`, `usualBurn`, and `usualSteps` (25th–75th percentile, requiring `>= 4` non-null days) over all tracked days `[firstDate, today]` rather than only the current week/month, so the baseline band remains stable when stepping across periods.
3. **Router width-aware startup & Foundation mobile navigation (`app.dart`, `router.dart`, `more_screen.dart`):** Initialized `_router` lazily in `StartingAgainApp.didChangeDependencies` using `startLocation(MediaQuery.sizeOf(context).width)` (`>= 720` → `/overview`, `< 720` → `/day`) so desktop and phone start on different home routes without rebuilding `GoRouter` on resize. In `AppShell`, mapped wide rail indices `[0, 1, 2, 3, 4, 5]` (`Day`, `Overview`, `Smoking`, `Sleep`, `Money`, `Body`, plus `Settings` pinned at bottom) and phone bottom-bar indices `[0, 1, 2, 4, 6]` (`Day`, `Overview`, `Smoking`, `Money`, `More` → `Sleep`, `Body`, `Settings`) while `/food`, `/work`, and `/notes` wait for Plan C.
4. **Small-screen overflow protections across charts & cards:**
   - Wrapped `CardHead` in `viewer_page.dart` using full-width `Wrap` instead of `Row` to prevent narrow phone overflows (e.g., Sleep header).
   - Replaced `MoneyViewScreen` Year legend `Row` (`Day-to-day` + `Bills & one-offs`) with `Wrap` after `390x844` widget sweep caught a `4.5 px` overflow.
   - Added `FittedBox(fit: BoxFit.scaleDown)` around `MonthBars` top/axis labels, switched `YearSquares` to single-letter month headers below `360 px` grid width, enabled horizontal scrolling on `CalendarHeatmap` below `336 px` while enforcing `>= 44 px` cells, and stacked `PeriodBar` below `560 px`.
5. **Pre-tracking slots & test lifecycle:** `DailyBars` omits touch target `Key('bar-<date>')` bars on null/untracked days; `TestAppHarness` / widget tests construct `ViewerCubit` via `BlocProvider(create: ...)` rather than `BlocProvider.value` so widget unmount cancels combined stream subscriptions before store disposal.

---

## 3. Anything That Failed or Couldn't Be Checked

- **Signed-in live Chrome visual inspection (Plan 2 Task 11 Step 2):** Could not interactively sign into Firebase Auth inside Chrome to inspect live `/overview` (`1280 px`) and `/day` (`390 px`). Mitigated by building the web release bundle (`flutter build web --release --dart-define=TODAY=2026-12-07` succeeded) and running automated Flutter widget overflow & layout sweeps (`viewer_widget_test.dart`) across `/overview`, `/smoking`, `/sleep`, `/money`, `/body`, and `/day` for Week, Month, and Year at both `390x844` and `1280x900` (`0` overflows, `0` framework errors).
- **14 optional live-backfill tests skipped:** `test/domain/viewer_test.dart` (`13` tests) and `test/features/viewer_widget_test.dart` (`1` test) were skipped because gitignored `app/fixtures/events_backfill.json` is not present in the workspace.
- **Deferred / out of scope of these two plans:** Plan C routes (`/food`, `/work`, `/notes`), Reviews & Check-ins Firestore store/MCP tools, and commits/deploys (`git commit`, `wrangler deploy`, `firebase deploy --only firestore:rules,hosting`) held pending owner approval per hard rules.

---

## 4. Files Changed

### Modified (25 files)
- `DECISIONS.md`
- `PROGRESS.md`
- `firestore.rules`
- `mcp-server/src/firestore.ts`
- `mcp-server/src/mcp.ts`
- `mcp-server/src/spend.ts`
- `mcp-server/src/stats.ts`
- `mcp-server/src/mcp.test.ts`
- `skills/starting-again/SKILL.md`
- `app/lib/app/app.dart`
- `app/lib/app/router.dart`
- `app/lib/app/widgets/app_icon.dart`
- `app/lib/core/agent_skill.dart`
- `app/lib/data/repo/settings_repository.dart`
- `app/lib/domain/event.dart`
- `app/lib/domain/viewer/day_view.dart`
- `app/lib/domain/viewer/viewer_events.dart`
- `app/lib/features/settings/settings_screen.dart`
- `app/lib/features/viewer/money/money_view_screen.dart`
- `app/lib/features/viewer/viewer_cubit.dart`
- `app/lib/features/viewer/widgets/charts.dart`
- `app/lib/features/viewer/widgets/viewer_page.dart`
- `app/test/domain/event_test.dart`
- `app/test/features/viewer_widget_test.dart`
- `app/test/support/test_harness.dart`

### Created (22 files)
- `docs/superpowers/plans/2026-12-08-build-report.md`
- `app/lib/domain/viewer/period.dart`
- `app/lib/domain/viewer/period_metrics.dart`
- `app/lib/features/viewer/body/body_screen.dart`
- `app/lib/features/viewer/more/more_screen.dart`
- `app/lib/features/viewer/overview/overview_screen.dart`
- `app/lib/features/viewer/sleep/sleep_screen.dart`
- `app/lib/features/viewer/smoking/smoking_screen.dart`
- `app/lib/features/viewer/widgets/day_row.dart`
- `app/lib/features/viewer/widgets/period_bar.dart`
- `app/lib/features/viewer/widgets/period_charts.dart`
- `app/lib/features/viewer/widgets/viewer_cards.dart`
- `app/test/domain/period_metrics_test.dart`
- `app/test/domain/period_test.dart`
- `app/test/features/body_test.dart`
- `app/test/features/money_test.dart`
- `app/test/features/overview_test.dart`
- `app/test/features/period_bar_test.dart`
- `app/test/features/period_charts_test.dart`
- `app/test/features/sleep_test.dart`
- `app/test/features/smoking_test.dart`
- `app/test/features/viewer_cubit_test.dart`

### Deleted (3 files)
- `app/lib/features/viewer/insights/insights_screen.dart`
- `app/lib/features/viewer/trends/trends_screen.dart`
- `app/lib/features/viewer/week/week_view_screen.dart`

---

## Review fixes (2026-12-08)

1. **Money "Ordered vs bought at a shop" excludes rent, bills & non-daily spend:**
   - Updated `computeMoneyBreakdown` (`app/lib/domain/viewer/period_metrics.dart`) to accumulate `byChannel` only when `e.isDayToDay`, and changed the `Ordered vs bought at a shop` card note in `app/lib/features/viewer/money/money_view_screen.dart` from `'all spending'` to `'day-to-day spending'`.
   - **Tests:** `period_metrics_test.dart` (`byChannel counts only day-to-day spend and ignores rent and bills`, plus updated `byChannel['shop']` expectation in existing Money breakdown test) and `money_test.dart` (`Ordered vs bought at a shop ignores rent and shows day-to-day spending note`).
2. **`DECISIONS.md` #95 corrected:**
   - Updated #95 (and §2.2 above) from `median ± IQR/2 when >= 3 valid days` to `25th–75th percentile when >= 4 valid days` to match `usualRange` in `period_metrics.dart`. Docs only.
3. **Pattern fallback shows actual `patternDays.length`:**
   - Changed `overview_screen.dart` (`Using the last ${v.patternDays.length} days`) and `smoking_screen.dart` (`last ${v.patternDays.length} days · patterns, not causes`) to display `v.patternDays.length` instead of a hardcoded `30`.
   - **Tests:** `overview_test.dart` (`Overview fallback shows exact N days for 9-15 Nov week starting 11 Nov` asserting `'Using the last 5 days'`, plus updated `'Using the last 27 days'` for 11 Nov–7 Dec) and `smoking_test.dart` (asserts `'last 8 days · patterns, not causes'`).
4. **Reduced recalculations on Firestore / period / `build()` updates:**
   - Extracted `allHistoryMetrics` in `period_metrics.dart` with optional `allHistory` reuse in `periodView`.
   - Cached all-history `WeekMetrics` in `ViewerCubit` (`_ensureHistoryMetrics`, exposed count via `@visibleForTesting historyCalcCount`) per `(events, today, firstDate)` so `setKind`, `step`, and settings updates do not recompute all-history metrics.
   - Cached `monthsOfYear` in `ViewerCubit` (`ViewerState.yearMonths`, null unless `kind == PeriodKind.year`) and removed `monthsOfYear` calls from `overview_screen.dart` (including redundant computation on Month view), `smoking_screen.dart`, `sleep_screen.dart`, `money_view_screen.dart`, and `body_screen.dart`.
   - **Test:** `viewer_cubit_test.dart` (`ViewerCubit stores months list on year view and updates it on step(-1)` verifying `yearMonths` for 2026 then 2025 after `step(-1)`, `null` off year view, and `historyCalcCount` staying constant across `setKind`/`step`/settings updates and incrementing only on new events).
- **Couldn't do:** Interactive live Chrome visual verification remains gated on Firebase Auth sign-in in this environment; all 14 optional live-backfill fixture tests still skip because `app/fixtures/events_backfill.json` is absent.
