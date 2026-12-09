# PROGRESS

**Current branch:** `feat/firebase-web-mcp` (branched from `main`; `with_voice_loggin` preserves the voice + in-app logging implementation).
**Current phase:** Firebase Spark + Flutter Web & Mobile pure viewer + Cloudflare Workers MCP server (`2026-12-09`).

## 2026-12-09: Projects + Structured Daily Work Log shipped
- **Firestore schema & rules ([`firestore.rules`](firestore.rules)):**
  - Added owner-isolated `users/{uid}/projects/{projectId}` subcollection (`id` slug matching `^[a-z0-9][a-z0-9_-]{0,63}$`, `name`, `kind`: `'office' | 'personal'`, `status`: `'active' | 'paused' | 'shipped'`, optional `currentWork`, `nextStep`, `blockers`, `links`, `lastWorkedDate`, immutable `id` + `createdAt`, updated `updatedAt`). Compiled via `firebase deploy --only firestore:rules --dry-run`.
- **Cloudflare Workers MCP server (`mcp-server/src/`):**
  - Added `FirestoreProjectDoc` + `listProjects` / `saveProject` REST methods (`firestore.ts`).
  - Added `upsert_project` (single or batch `projects[]`), `get_projects`, and `get_work_summary` tools, structured `work` category validation (`feature|bugfix|refactor|review|deploy|meeting|research|ops|other`), automatic `lastWorkedDate` bumps on logged/fixed `work` events, and `activeProjects` inside `get_brief` (`mcp.ts`, `stats.ts`).
  - Added `log_work` and `import_known_work` MCP prompts so VS Code / Claude / ChatGPT can backfill known project context and log daily work milestones, plus aligned skill docs (`skills/starting-again/SKILL.md`, `app/lib/core/agent_skill.dart`).
- **Flutter viewer (`/work` & Domain/Repo layer):**
  - Added `Project`, `ProjectKind`, `ProjectStatus` (`app/lib/domain/project.dart`), `ProjectsRepository` / `FirestoreProjectsStore` / `InMemoryProjectsStore` (`app/lib/data/repo/projects_repository.dart`), `AppDeps` + `ViewerCubit` wiring (`ProjectsRepository` stream + `ViewerState.projects`), and pull-to-refresh in `ViewerPage`.
  - Extended `WorkLogEntry` / `WorkPeriodBreakdown` (`period_details.dart`) and `DayView` (`day_view.dart`) for project-grouped work counts (`workByProject`) and structured summaries while preserving legacy `work` rows.
  - Upgraded `WorkStudyScreen` (`app/lib/features/viewer/work/work_study_screen.dart`) with interactive `Projects` cards (`Now`, `Next`, `Blocked`, `Last worked`, status/kind badges, tap-to-filter), `Where work went` project bars, and filterable `Work log` rows.
- **Verified (`2026-12-09`):**
  - `mcp-server/`: `npm run typecheck` clean, `npm test` (`24 passed, 0 failed`).
  - `app/`: `dart format --output=none --set-exit-if-changed lib test` (`79 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`82 passed, 14 skipped` optional backfill fixture tests), `flutter build web --release` (`✓ Built build/web`).
  - Still open (next): Reviews & Check-ins store + Plan D (`/reviews`) and live nap/sleep data cleanups.

## 2026-12-09: Viewer Plan C shipped (Food, Work & study, Notes & energy, Money Travel & Orders)
- **Plan C domain derivations (`app/lib/domain/viewer/period_details.dart`, exported via `period_metrics.dart`):**
  - Added `computeFoodBreakdown` (meals/snacks excluding `isProtein` gram entries, tea/coffee cups, late eating `>= 22:00` or `< 04:00`, `food.*` spend categories & cooked-by-others %, supplements), `computeTravelBreakdown` (`transport.ride` vs `transport.public`, `purpose` `'office'`/`'other'` with legacy label fallback), `computeOrders` (grouping `quick_commerce`/`food_delivery`/`online` by `orderRef` or `(date, time, merchant)`, excluding `transport`/`subscriptions`/`bills`/`learning_career`), `computeWorkBreakdown` (`study`, `job_action`, `screen_time` with `total`-row precedence, `work`), `computeNotesBreakdown` (filtering private `cd` events & `cd`-related notes, plus `energy`/`mood`), and `yearDetailsOfYear` cached in `ViewerCubit` (`ViewerState.yearDetails`).
- **Plan C screens & navigation (`app/lib/features/viewer/`, `router.dart`, `more_screen.dart`, `app_icon.dart`):**
  - Added [`FoodScreen`](app/lib/features/viewer/food/food_screen.dart) (`/food`), [`WorkStudyScreen`](app/lib/features/viewer/work/work_study_screen.dart) (`/work`), and [`NotesEnergyScreen`](app/lib/features/viewer/notes/notes_energy_screen.dart) (`/notes`), plus `Travel spend` and `Orders` cards inside [`MoneyViewScreen`](app/lib/features/viewer/money/money_view_screen.dart).
  - Updated desktop rail (`9` screens across 3 groups + pinned `Settings`, responsive `LayoutBuilder` fallback for short windows) and mobile `MoreScreen` (`Sleep`, `Food`, `Body`, `Work & study`, `Notes & energy`, `Settings`); extracted shared `HorizontalBarRow`, `PeriodListRow`, and `DividedColumn` into `viewer_cards.dart` and added `flagColor` on `DailyBars`.
- **Verified (`2026-12-09`):**
  - `app/`: `dart format --output=none --set-exit-if-changed lib test` (`76 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`77 passed, 14 skipped` optional live backfill fixture tests).
  - Still open (next): Projects + Work log MCP design & build, Reviews & Check-ins store + Plan D (`/reviews`), live nap/sleep data cleanups, and deploy (`firebase deploy --only hosting` held for owner).

## 2026-12-08: Worker commitments/purpose + Viewer Period Redesign Foundation shipped
- **Plan 1 (`docs/superpowers/plans/2026-12-07-worker-commitments-trip-purpose.md`) — complete:**
  - `purpose` (`office` | `other`) added to `transport.*` spend in `mcp-server/src/spend.ts`, `mcp.ts`, `firestore.rules`, and `app/lib/domain/event.dart`.
  - Commitments upgraded to standing zero-or-many until removed (`c_<yyyyMMddHHmmss>_<n>`, `status: 'active' | 'removed'`, `removedAt`, paginated `listCommitments`, `activeCommitments` oldest-first in `get_brief` & `weekly_review`).
  - Logging skill updated identically in `skills/starting-again/SKILL.md` and `app/lib/core/agent_skill.dart` (`purpose`, `study` `qty`+`unit:'min'`+`label`, standing commitments).
- **Plan 2 (`docs/superpowers/plans/2026-12-07-viewer-periods-foundation.md`) — complete:**
  - Added calendar `Period` (`week`/`month`/`year`), `periodView` & Phase 3/period domain derivations (`period.dart`, `period_metrics.dart`), shared period state in `ViewerCubit`, `PeriodBar`/`SegmentedBar`, and `DailyBars`/`MonthBars`/`CalendarHeatmap`/`YearSquares`/`UsualBand` charts.
  - Replaced `WeekViewScreen`, `TrendsScreen`, and `InsightsScreen` (deleted) with responsive `AppShell` (`>= 720 px` side rail starting on `/overview`; `< 720 px` 5-tab bottom bar + `/more` starting on `/day`) and period-aware `OverviewScreen`, `SmokingScreen`, `SleepScreen`, `MoneyViewScreen`, `BodyScreen`, and `MoreScreen`.
  - Applied approved spec & decisions (#85–95): real tobacco spend (`cigPrice` removed), Phase 3 Money views + per-period LazyPay (excluding `transfer`), always-shown `Water` & `Breakfast protein` empty states, private `cd` event/note suppression in `DayView`, `>= 3` days per side pattern floor, and Spec §7 `SettingsScreen` cleanup (`'Not set'` for unset fields, email hidden, `Import JSON` / `Delete all data` removed).
- **Review fixes (`2026-12-08`):** scoped Money channel breakdown to `isDayToDay`, fixed `DECISIONS.md` #95 (`usualRange` = 25th–75th percentile, 4+ days), showed actual `patternDays.length` in pattern fallback labels, and cached `allHistoryMetrics` + `ViewerState.yearMonths` in `ViewerCubit` (`monthsOfYear` removed from all screen `build()` methods).
- **Verified & deployed (`2026-12-08`):**
  - `mcp-server/`: `npm run typecheck` clean; `npm test` `22 passed, 0 failed`. Deployed to `https://starting-again-mcp.starting-again.workers.dev` (Version ID: `dc7b9608-9fcf-464f-a271-977092d34e99`).
  - `firestore.rules`: compiled and released to `starting-again-tracker` (`cloud.firestore`).
  - `app/`: `dart format` (`69 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`67 passed, 14 skipped` optional live backfill fixture tests), `flutter build web --release` deployed to Firebase Hosting (`https://starting-again-tracker.web.app`).
  - Still open (next phase): Plan C screens (`/food`, `/work`, `/notes`), Reviews & Check-ins store, and interactive signed-in Chrome visual verification.

## 2026-12-07 (night): viewer redesign designed and approved
- Spec approved: `docs/superpowers/specs/2026-12-07-viewer-periods-redesign-design.md`. Owner decisions `DECISIONS.md` #85–90.
- Mockup v3 (brainstorm companion, real data 11 Nov–7 Dec): 11 screens × Week/Month/Year × desktop/phone, checked with no errors.
- Not done: implementation plan, worker changes for commitments (#87) and trip `purpose` (#90), reviews store (other agent; must follow #86). Nothing committed.

## 2026-12-07 (evening): Task 1 — separate `nap` type (`#63`, `#73`) + `#68`/`#71` decisions
- Decisions logged in `DECISIONS.md` #82–84:
  - `#82` (`#68`): hold both `spend` and `meal` rows on unitemised food orders and ask what was eaten (log unknown only if owner doesn't know).
  - `#83` (`#71`): keep `study` events as-is for now until a dedicated design brainstorm.
  - `#84` (`#63`, `#73`): separate daytime naps using a new `nap` event type (`EventType.nap`), chosen over a flag on `sleep` because it touches fewer files.
- **Changes implemented (not yet deployed/committed):**
  - `firestore.rules`: added `'nap'` to `isValidEventType` (verified with `firebase deploy --only firestore:rules --dry-run`).
  - `mcp-server/src/mcp.ts` & `stats.ts`: added `'nap'` to `ALLOWED_TYPES`, excluded `nap` from overnight `sleepByWakeDate`/`sleepNights`/`sleepAvgH`, exposed `napMin`/`napMinutes` in `get_brief`, and formatted `nap` in `recentEvents`.
  - `app/`: added `EventType.nap`, verified `nights.dart`/`metrics.dart`/`insights.dart` exclude naps from night sleep & outlier nights, and updated `day_view.dart` to show timed naps on that day's ribbon/entries and untimed naps as chips.
  - `skills/starting-again/SKILL.md` & `app/lib/core/agent_skill.dart`: documented `sleep` vs `nap` and the `#68` unitemised order rule.
- **Dry-run nap migration (`mcp-server/src/nap_migration.ts`, `scripts/migrate-naps.ts`):**
  - Scanned `31` effective `sleep` rows (`backfill/events_live_2026-12-07.json`, enriched from `events_import.json`), found `3` candidates (`sleep-20261201-nap`, `sleep-20261204-nap`, `sleep-20261206-nap`) in `backfill/nap_migration_review.md` (`endTime`/`qty` omitted from `events_live_2026-12-07.json` on the Dec 4 & Dec 6 rows).
- Needs owner: approve deploying Worker + Firestore rules + Web Hosting, and confirm/export full fields before running live `migrate-naps.ts apply`.

## 2026-12-07: spend system phases 1–2 live rollout ✅
- Spec `docs/SPEND_SYSTEM.md`; owner decisions `DECISIONS.md` #74–81.
- Worker: new `spend.ts` (category list, default buckets, channels, places, transfer categories). `log_events` rejects unknown categories/channels/buckets/places, adds `transfer` type, checks `order_total_inr` sums and rejects repeat `pay_ref`. `fix_event` takes `replacements[]` (for basket splits). `stats.ts` uses `bucket`, with a fallback for old rows.
- App: `Event` gains `channel`, `merchant`, `bucket`, `orderRef`, `payRef`, `place`; `EventType.transfer`; daily burn = `flex` bucket (old rows: not bills/one_off).
- `firestore.rules`: `transfer` type + new fields (validated with the Firebase rules checker).
- `SKILL.md` + `agent_skill.dart` teach the new fields.
- **Deployed (2026-12-07):**
  - Cloudflare Worker `starting-again-mcp`: version `7ce3f75c-d4a9-4c13-a7b6-9a0644c24cf5` (`https://starting-again-mcp.starting-again.workers.dev`).
  - Firebase `starting-again-tracker`: deployed `firestore.rules`, `firestore.indexes.json`, and Flutter Web release Hosting (`https://starting-again-tracker.web.app`, `last-modified: Mon, 07 Dec 2026 12:31:18 GMT`).
- **Live migration (#77, 2026-12-07):**
  - Snapshot saved to `backfill/pre_migration_daily.json` (`get_brief`, 27 days ending `2026-12-07`).
  - `--limit 3` test run (`2026-11-11`): `3 calls, 6 rows added`, `2026-11-11` total matched (`₹1,654`).
  - Full run: `254 calls, 526 rows added, 6 already there` (`532` total = `254` voids + `278` new spend rows). Idempotent re-run: `254 calls, 0 rows added, 532 already there`.
  - Verification across all `27` days: `0` mismatches in `spendInr + oneOffInr` (`₹24,622.62 + ₹11,067.75 = ₹35,690.37` before → `₹24,783.90 + ₹10,906.47 = ₹35,690.37` after). Expected bucket shifts on `11 Nov` (`-₹80` `personal_care`), `20 Nov` (`+₹59` `fees_tips`), `28 Nov` (`-₹277` `outings`), `3 Dec` (`+₹161.28` `health.medicines`), and `6 Dec` (`+₹298` `home.household`). `deliverySpendInr`: `₹9,327.45 → ₹11,787.28`, `commuteSpendInr`: `₹4,705.34 → ₹4,693.34` (`-₹12` tips → `fees_tips`), `cigarettes`: `197` unchanged.
- Not done: Sheet columns (#80); Money tab views (phase 3).

## 2026-12-07: owner decisions, metric fixes, doc rewrite & live deploys ✅
- Owner answered the 12 open questions: `DECISIONS.md` #62–72.
- Fixed: worker sleep → wake date (`stats.ts`), app steps → `MAX` (`metrics.dart`). See #73.
- Docs updated (#69): rewrote `CLAUDE.md`, `AGENTS.md` (identical), and `README.md` for Firebase + MCP; archived `PLAN.md`, `PLAN_v2.md`, and `VOICE_LOGGING_PLAN.md` in `docs/archive/`.
- Review rules copied into `docs/REVIEW_SYSTEM.md` (bi-weekly counts from 22 Nov; next due Sun 20 Dec).
- **Deployed both live targets:**
  - Cloudflare Worker `starting-again-mcp` (`https://starting-again-mcp.starting-again.workers.dev`, version `1cefe06b-c6c7-4277-8de5-790de8c6084b`).
  - Firebase Hosting (`https://starting-again-tracker.web.app`, rebuilt Flutter Web release) + Firestore rules/indexes.
- Gates: `mcp-server` `tsc --noEmit` clean and `npm test` 5/5; `app` `dart format` clean, `flutter analyze` zero issues, `flutter test` 25 passed (14 optional fixture tests skipped).
- Next: reviews and check-ins storage (#65); naps as their own type (#63); cig cost from real spend rows (#70).

## Firebase + Web + MCP Migration (`feat/firebase-web-mcp`) ✅
- **Stripped voice & in-app logging:** Removed `data/voice/`, `domain/voice/`, `features/today/`, `features/quicklog/`, `features/study/`, `features/busmode/`, `features/week/`, `features/money/`, `features/shared/`, `domain/quicklog/`, `domain/legacy/`, `data/remote/`, `data/sync/`, `data/local/`, `sherpa_onnx`, `record`, `drift`, and `FeatureFlags.logging`. Kept the 5-tab pure viewer (`Day`, `Week`, `Trends`, `Money`, `Insights`) + `Settings`.
- **Firebase Spark (`starting-again-tracker`):**
  - Registered Web, Android (`com.sumitmandloi.starting_again`), and iOS (`com.sumitmandloi.startingAgain`) apps (`app/lib/firebase_options.dart`, `google-services.json`, `GoogleService-Info.plist`).
  - Enabled Email/Password + Google Sign-In (`firebase deploy --only auth`).
  - Created `(default)` Standard edition Firestore in `asia-south1`, deployed `firestore.rules` (authored via `firestore-rules-author`) and `firestore.indexes.json`.
  - Enabled Flutter Web (`app/web/`), responsive `NavigationRail` + `BottomNav`, and deployed to **https://starting-again-tracker.web.app**.
- **Remote MCP server + Skill (`mcp-server/`, `skills/starting-again/SKILL.md`):**
  - Built Cloudflare Workers MCP server (`log_events`, `fix_event`, `get_brief`, `set_commitment`, prompts, SHA-256 `mcpTokens` auth, idempotent `request_id` writes, Firestore REST client). Ready for `wrangler login` + `FIREBASE_SERVICE_ACCOUNT_JSON` secret + `wrangler deploy`.
- **Verification after final edit:** `dart format lib test` clean, `flutter analyze` zero issues, `flutter test` 24 passed (14 optional backfill-fixture tests skipped when `fixtures/events_backfill.json` is absent), `flutter build web --release` succeeded, `mcp-server` `tsc --noEmit` clean and `node --test` 2/2 passed.

---

**Previous phase:** 7 (read-only viewer, `handoff_v2/`) **done, 7.0–7.4**. Phase 6 dropped by the owner (18 Nov). Phases 0–5 done; 2026-11-25 sheet-alignment fixes merged in.
**Last update:** 2026-11-25 IST
**Mode:** real `secrets.json` (owner, 17 Nov). Phase 7 makes no writes to the sheet at all; every live call in it was a GET of `tabs=Events`.
**Plan:** `PLAN_v2.md`. Brief: `handoff_v2/AGENT_PROMPT_v2.md` (copied into the repo from the owner's Downloads).

## Voice logging

- **V0 complete.** Dependencies, platform permissions, mic icon, and frozen shared contracts are in place. Format and analysis passed. 323 tests passed and 14 viewer fixture tests skipped. The known V3 permission-test timeout was excluded from this phase's run.
- **V1 complete.** The standalone Settings card and model store handle download progress, cancellation, repair, and deletion. Format and analysis passed. 329 tests passed and 14 viewer fixture tests skipped, with the V3 suite excluded.
- **V2 complete.** The offline draft skips future plans, retains one spend for a combined payment, and applies the current time precisely for “just now.” Format and analysis passed. 333 tests passed and 14 viewer fixture tests skipped, with the V3 suite excluded.
- **V3 complete.** The mic streams 16 kHz mono PCM to the worker. Stop drains the mic and waits for final decode. The worker frees native resources before exit. Final FVM gate: format unchanged, analysis clean, 339 tests passed, 14 viewer fixture tests skipped. A separate macOS check downloaded all 161,253,144 model bytes and transcribed synthetic PCM into drafts for two cigarettes, one tea, and one ₹50 spend.
- **V4 implemented and automated gate passed.** With `LOGGING=true`, Settings shows the offline model card. Quick Log has a mic and live transcript, and long-pressing the Today FAB starts voice. After Stop drains the last segment, review supports transcript, amount and time edits, inclusion and removal. Confirm returns the selected events to Today's existing Drift/outbox and six-second undo path. The exact FVM format/analyze/test sequence passed with zero analyzer issues, 343 tests passed, and 14 viewer fixture tests skipped. The four V4 widget tests cover live corrections, no writes before confirmation, fake offline-to-reconnect sync exactly once, missing-model navigation, review edits, and dismissal.
- **V4 phone check pending (owner).** Download Whisper over Wi-Fi in Settings on a logging build, turn on Airplane Mode, and dictate three Hindi/English mixed phrases. Check latency, accuracy, and the review card, then reconnect and verify sync. The V4 test run used a fake sheet server.
- **V4 Android APK built.** `app/build/app/outputs/flutter-apk/app-release.apk` (144.2 MB), release mode with `LOGGING=true` and the project's existing debug signing key. Sheet settings are supplied in the app. APK signature, 16 KB alignment, mic permission, installation, and an offline cold launch to Today with Quick Log passed on a Pixel 7 emulator. The physical phone check is pending.
- **V4 private test APK built.** `app/build/app/outputs/flutter-apk/starting-again-v4-private-test.apk` uses `LOGGING=true`, `DEV_IDS=true`, and the local credential seed. Keep this APK private. A read-only `Start Here` request passed authentication. Pixel 7 emulator verification showed the dev badge, Quick Log mic, and seeded URL in Settings. The shareable APK checksum was unchanged. No live rows were written.

## Toolchain
- Flutter 3.50.0 stable (plain `flutter`, no fvm), Dart 3.14.0, DevTools 2.61.0 (was 3.47.9 via fvm; see DECISIONS 10–11)
- 2026-11-17 resume check on the new machine: `secrets.json` copied from example (dummy), `pub get` ok, Material imports migrated to `material_ui`, analyze 0 issues, 56/56 tests green. Phase 3 step 1 (analyze the 4 new files) is therefore done.
- Xcode 27.2, Android SDK 37.0.0 (some Android licences not accepted: run `flutter doctor --android-licenses` before the release APK)

## Phase 0: Recon ✅ (live read deferred)
- Root `.gitignore`, `PLAN.md`, `DECISIONS.md`, `CLAUDE.md`
- Live read + header capture: **deferred to owner** (dummy secrets)

## Phase 1: Foundation ✅
- `app/` created (com.sumitmandloi / starting_again). Packages via `flutter pub add`.
- Theme tokens (`AppColors`, `AppText`, `AppDims` ThemeExtensions), router + 4-tab shell, Settings (URL/token → secure storage, masked, Test connection, sync log, preferences)
- `SheetApi` (302 → GET Location, 20 s timeout, typed failures), drift schema, `EventsRepository` (cache-first, merge), `SyncService` (debounce 10 s, backoff 2^n ≤ 5 min, idempotent)
- Tests: SheetApi (200 / 302 / ok:false / timeout / 5xx / HTML), outbox flush + retry + debounce, undo before/after sync, refresh merge, Event JSON round-trip
- Gate: tests green ✅ · simulator run → checked in Phase 5 · live "Test connection" + dev write → **owner**

## Phase 2: Study + Bus mode ✅
- Study tab (countdown, assessed x/N, tier, sessions, T1 pace, focus from Start Here, 25-min timer, Log it, browse bank)
- Bus mode (Leitner queue, reveal → rate, one `study` event per card, offline, exit keeps progress, summary)
- Tests: Leitner, queue order, Study Bank + Start Here parsing, progress maths (16/day on 17 Nov), gate test (3 cards offline → reconnect → exactly 3 dev- rows), widget tests
- Gate: green (56 tests) ✅ · live airplane-mode run → **owner**

## Phase 3: Today + Quick log ✅
- Domain: `derivations/sleep.dart`, `daily_stats.dart`, `commute.dart`, `quicklog/parser.dart` (analyzed, tested, 6 parser fixes: DECISIONS 12), `quicklog/build_events.dart` (time chips, "later than now → yesterday", Repeat-a-usual, undo-line text)
- Today (`features/today/`): `TodayCubit` + `TodayScreen` + `today_widgets.dart`
  - 6 tiles (cig/tea/water tap = +1, meal → Quick log by time of day, supplements checklist, breakfast protein); dashed when never logged; "—" when nothing today
  - cig number turns warn above the budget; 6 s undo line ("Logged 1 cigarette · 18:02 · ₹25 · Undo"), else "Last: …"
  - bus card Board → Arrived → Board home → Arrived → Done; Up-next (lime) from Start Here with countdown; sleep card (approx "est.", orange after 02:00); spend card (today + week, taps to Money)
  - header "Tue 17 Nov · Day N" + sync dot; offline banner; pull-to-refresh; FAB and long-press → Quick log; refreshes Study tabs when older than 6 h (for Up next)
- Quick log (`features/quicklog/`): live preview of every entry, split-payment footer, When chips (Now · HH:mm / 15 min ago / ~ Approx / Pick time), Repeat-a-usual chips (top 5 labels, 14 days) add to the preview, "Log N entries". The sheet returns events; Today writes them (one undo for the batch).
- `DEV_IDS` build flag (`--dart-define=DEV_IDS=true`): every new id gets `dev-` for live checks (DECISIONS 19)
- Tests (+109 → 165 total): parser 61 cases, derivations 16, build_events/usuals 17, Today cubit 10 incl. the gate, Today widgets 3
- Gate: green ✅ fake-server gate test: 5 mixed entries offline → flush fails, outbox 5 → reconnect → one POST, 5 `dev-` rows, second flush + refresh add nothing · live airplane-mode run → **owner**
- 2026-11-25 sheet-alignment merge: `sleep.dart` (`sleep.endTime` fallback), `daily_stats.dart` (`steps` max, case-insensitive `g` protein, `supplementKey` matching), `commute.dart` (overnight `< 04:00` arrive pairing), `cells.dart` (`"30 November 2026"` date format), `event_type.dart` (`activity`, live `SpendCategory`, `deliveryLike`), `settings_repository.dart` (default 4 supplements), `parser.dart` (`toEvents`, `km` exercise, bus notes), `burn.dart` (`deliveryLike`).

## Phase 4: Week + Money + legacy adapter ✅
- Domain: `derivations/burn.dart` (day-to-day burn excl. bills/one_off, delivery / everything else / one-offs split, pay later = lazypay), `derivations/weight.dart` (last per day, avg of days with a value, axis ≥ 4 kg centred on the rounded avg), `derivations/week.dart` (7 days ending today, cig bars with null gaps, sleep rows on the 21:00→11:00 track, not-logged counts)
- Legacy: `legacy/legacy_cell.dart` (first number, range midpoint, `~`/range → approx, N/A/text → missing, raw kept, never throws), `legacy/legacy_adapter.dart` (header-pattern column matching, Daily Summary / Spending / Timeline → read-only `legacy-` events, Events tab wins per date+metric, 16 Nov data-bug flags)
- Week tab: header "Wed 11 – Tue 17 Nov · N of 7 days logged", cigarette bars (lime ≤ budget, grey above, "—" gaps) + trend sentence, sleep-window rows (orange when bedtime ≥ 02:00) + late-night sentence, weight dots + dashed avg line on the fixed axis, Not-logged card, "Sheet data to check" card for legacy flags
- Money tab: ₹/day burn, week and incl.-one-offs totals, stacked bar + legend, delivery-share sentence, Pay later card, Smoking est. card, today's entries
- Shared `features/shared/merged_events.dart`; pull-to-refresh on Week/Money also force-refreshes the legacy tabs; Today's "Day N" now counts legacy history
- Charts are plain widgets + one CustomPainter (no fl_chart)
- Tests (+23 → 188 total): legacy cell/dates/adapter/merge 9, week/weight/burn 10, Week + Money widgets 3, Today Day N with legacy 1
- Gate: green ✅ · real-number check (48 cigs, ₹10,616.79 for 11–17 Nov) needs the live legacy read → **owner**

## Phase 5: Polish + release ✅ (release APK built in Phase 7.4)
- Widget tests added: Settings (token never shown, Test connection reads only Start Here, Save keeps the token, wrong token), Today Up-next → Bus mode
- "DEV IDS" tag on Today in `DEV_IDS` builds
- Android: INTERNET permission in the main manifest (release builds had none), label "Starting Again", Android Gradle Plugin 9.1.0 → 9.1.1 (Flutter 3.50 minimum). `flutter build apk --release` failed on the old AGP; not re-run (owner: `flutter doctor --android-licenses`, install SDK cmdline-tools, then build)
- iOS: builds and runs on the iPhone 17 simulator via Swift Package Manager (no CocoaPods). Visual fixes from screenshots: grey dot before the first sync, shorter tile captions, undo line only 44 tall while Undo shows. The Simulator window app is missing from this Mac's Xcode (open it via Xcode → Open Developer Tool → Simulator, or install it under Xcode → Settings → Components)
- Live sheet (real secrets.json, 17 Nov): headers recorded (DECISIONS "Live API headers"); legacy adapter re-fit to them (DECISIONS 32–33); numbers verified with `app/tool/live_check.dart` (DECISIONS 34); Start Here B1 issue found (DECISIONS 35)
- README at the repo root
- Tests: 196 green, analyzer clean

Phase 6 (below) was dropped on 18 Nov in favour of Phase 7. Kept for reference:
1. Home-screen widget (`home_widget`, named in the PRD): +1 cig, +1 tea, bus button; writes through the same drift outbox. Android first; iOS needs a WidgetKit extension + App Group (owner signs in Xcode).
2. 21:00 nudge when no study event today: needs a notifications package not named in the PRD (likely `flutter_local_notifications`) → ask the owner before adding (CLAUDE.md rule 6). Android 13+ needs POST_NOTIFICATIONS.
3. Final report.

Known gotcha: widget tests must settle the fake-async zone before closing drift (see `test/support/app_harness.dart` `dispose`), or the run hangs. Keep widget tests in their own files (no shared drift setUp/tearDown with plain tests).

## Phase 7: read-only viewer ✅ (18 Nov)
### 7.0 Recon ✅
- Read the brief, DESIGN_v2, the six design files, LOGGING_AGENT.md. `PLAN_v2.md` written.
- Live GET `tabs=Events`: 229 rows = **226 `bf-`** + `test-1` + 2 owner app notes. `app/tool/export_events.dart` → `app/fixtures/events_backfill.json` (gitignored).
- Every number in the brief's table checked against the raw rows first: all match.

### 7.1 Read-only switch ✅
- `FeatureFlags.logging` (default off; `--dart-define=LOGGING=true`), guards in `EventsRepository.log/undo` and `SyncService.flush`, router without write routes (DECISIONS 38).
- Shell: Day · Week · Trends · Money · Insights (Settings unchanged, reached from the Day sync line). Fetch: Events only.
- Gate ✅ `test/features/viewer_widget_test.dart`: walks all 5 tabs (and Trends › Sleep & body, and a long-press) → no tile, `+1`, FAB, Board/Arrived, Quick log or Undo; `/today`, `/study`, `/bus`, `/session` don't open; `log()`/`undo()` throw; a queued outbox row is not POSTed (0 posts) and refresh asks only for `Events`. v1 write-path tests run with the flag on.

### 7.2 Derivations ✅
- `lib/domain/viewer/`: `viewer_events.dart`, `nights.dart`, `metrics.dart` (`WeekMetrics`), `day_view.dart`, `insights.dart`.
- `test/domain/viewer_test.dart` (21 tests): the brief's table, asserted on the live backfill: cigarettes 13 5 11 6 5 4 6 (50, 7.14, 17 timed) · pairing 8/17 · office 7.8 vs off 5.5 · sleep 6 7.6 6 6 6.1 6 7.5 (6.46, mean bed 00:43, spread 99 min, 2 nights ≥ 7 h) · commute 150 145 140 — — 175 170 (156) · day-to-day 1654 225 1010 1467.14 1583 515 404 (6,858.14, ≈ 980) · one-offs 2,347.51 Thu one_off + 1,537.14 Sun bills · categories exactly as the table · pay later 1,821.14 · weight 88.12 · steps 9,779 (6 days). Plus synthetic cases: test/dev ids, voids, missing days, untimed, midnight-crossing sleep, bus pairing, money-only-on-spend, notes, confidence.
- No number differed from the brief; no data problem found.

### 7.3 Screens ✅
- `lib/features/viewer/`: `viewer_cubit.dart` (one drift stream for all tabs), `day/`, `week/`, `trends/`, `money/`, `insights/`, `widgets/` (`DayRibbon` CustomPainter with hit-testing and per-mark semantics, mini ribbons, `BarsWithAverage`, `HourHistogram`, `SleepWindows` with the bedtime band, weight dots, steps bars, `RankedBars`, `ConfidenceDots`, `CoverageGrid`). Data colours: `SeriesColors` ThemeExtension.
- Widget tests: ribbon tap → detail line (smoke, bus, ₹, sleep); ‹ › day switch (› stops at today, ‹ at the first day with data) and Week row → Day; on-screen numbers on every tab = the 7.2 table.
- **Side-by-side review** (iPhone 17 simulator, live Events, `--dart-define=TODAY=2026-11-17`, screenshots in the session scratchpad):
  - Day: matches V2Day: KPIs read 6 / ▼ 1.1 vs 7-day avg 7.1 · ~7.5 h / ▲ 1.0 h vs avg 6.5 · ₹404 / ₹576 under avg ₹980 · 2h 50m / ▲ 14 min. Ribbon lanes, untimed chips and the entry list as designed. The list also shows timed notes (brief: notes in lists).
  - Week: matches V2Week (header, 3 tiles, 7 ribbons with "+N no time" badges, legend, both takeaways word for word). Rows are 44 px (design 40) for touch targets.
  - Trends › Smoking: matches V2Smoking (bars + avg, histogram, "Peaks at 14:00 and 16:00", 8 of 17 / 47 %, 7.8 vs 5.5, ≈ ₹1,250 / week, ₹5,350 a month). Avg tag moved into a right gutter (it covered Tuesday's label). Cost sentence says "inside delivery orders or isn't logged" instead of naming Zepto/Blinkit.
  - Trends › Sleep & body: matches V2Sleep (windows + band 23:04–03:22, 6.5 h, ±1h 39m, 2 of 7, sentence, weight 88.1 on 86–90, steps 9.8k, "Sat not logged. Sun 2,096, the low.").
  - Money: matches V2Money (₹980/day, ₹6,858 + ₹3,885 one-offs, ◆ on Thu/Sun, ranked categories, "Delivery apps are 60% of it. 6 orders, ₹2,442 of them on Sat–Sun.", LazyPay ₹1,821 · 3 charges). One-offs are named from the data ("Developer registration fee", "Electricity bill"); merchants read "Zepto, Blink, Zomato".
  - Insights: matches V2Insights (4 cards with 3/1/1/1 dots, coverage grid). Sunday card says "₹1,583 spent" (the design's "on delivery apps" includes a ₹10 drink).
  - Today (real clock, 18 Nov) shows "Nothing logged yet today" until the agent logs something.

### 7.4 Polish ✅
- Empty and partial states: empty day card; "not logged" / "—" / dim stubs everywhere a metric is missing (widget test: an empty week shows no `0` and no `₹0`).
- Cache-first: every tab renders from drift; nothing waits on the network, no spinner. Pull-to-refresh on every tab (Events only). Offline banner on every tab; read-only builds no longer promise "will sync".
- `flutter build apk --release --dart-define-from-file=../secrets.json` ✅ `app/build/app/outputs/flutter-apk/app-release.apk` (60.7 MB). Warnings only: Gradle 9.3.1, AGP 9.1.1 and Kotlin 2.4.10 will need upgrading soon.
- Gate ✅ `dart format` clean, `flutter analyze` no issues, **223 tests green** (196 + 21 domain + 6 widget).

### Not verified
- The APK was built, not installed on a phone (no Android device or emulator here).
- iOS: simulator only.

## Dev rows written to the live sheet
None by the agent (all live calls were GETs).
Not a dev row: `2c412a10-…` cigarette ₹25, 17 Nov 22:35, written by the owner tapping the Cig tile in the simulator (normal build). Delete it in the sheet if it was only a test.

## Owner to verify (live)
1. ~~Phase 0 headers~~ done 17 Nov (DECISIONS "Live API headers"). **Action:** type a header (e.g. "Value") in Start Here!B1 so Current focus / Next action reach the app (DECISIONS 35).
2. Phase 1: Settings → Test connection shows OK. (The live write path is already proven: the simulator cigarette landed in Events.)
3. Phase 2: Bus mode 3 cards in airplane mode → reconnect → 3 study rows. Use a dev build: `flutter run --dart-define-from-file=../secrets.json --dart-define=DEV_IDS=true`.
4. Phase 3: same dev build, airplane mode → Quick log 5 `note` entries (e.g. "dev check 1" … "dev check 5") → reconnect → exactly 5 `dev-` note rows, once. Delete them afterwards.
5. ~~Phase 4 numbers~~ verified 17 Nov with `cd app && dart run tool/live_check.dart` (DECISIONS 34). Re-run it any time; it only reads.
