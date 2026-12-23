# PROGRESS

**Current branch:** `feat/firebase-web-mcp` (`feat/reflect-v1` merged).
**Current phase:** Door-to-door commute & Day Screen Hybrid Redesign deployed (`2026-12-23`) — trip-based door-to-door commute across Flutter & MCP (`depart`/`reach`, partial `+`, cross-midnight carryover), tightened `firestore.rules`, and live Firebase Hosting + Cloudflare Worker deployment.

## 2026-12-22 — Door-to-door commute
- Flutter (`metrics.dart`, `day_view.dart`), `get_brief` (`commute.ts`, `stats.ts`), and `get_yap_context` (`reflect.ts`) now compute door-to-door trips at read time (120 min gap split, cross-midnight `< 04:00` carryover, partial `+` KPIs/averages, and `depart`/`reach` event types with matching agent skill/MCP instructions).
- Audited and hardened `firestore.rules` via `firestore-rules-author` (`isValidWallTimeHm` `00:00..23:59`, non-blank `label.trim().size() > 0`, strict disallowed-field checks on `depart`/`reach`, and updated schema comments).
- **Verified & Deployed (`2026-12-23`):** `mcp-server/`: `npm run typecheck` clean, `npm test` (`49 passed, 0 failed`); `app/`: `dart format --output=none --set-exit-if-changed lib test` (`92 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`109 passed, 14 skipped` optional backfill fixture tests), `flutter build web --release` (`✓ Built build/web`). Deployed `firestore.rules` + `40` Hosting files to `https://starting-again-tracker.web.app` and Worker `starting-again-mcp` to `https://starting-again-mcp.starting-again.workers.dev` (Version ID `2c8661e5-9f7e-4afa-bfa7-785cb80e37ba`).

## 2026-12-21: Day Screen Hybrid Redesign (Desktop Split + Mobile Hybrid)
- **Domain enrichment ([`day_view.dart`](app/lib/domain/viewer/day_view.dart), [`viewer_test.dart`](app/test/domain/viewer_test.dart)):**
  - Added [`DayVitals`](app/lib/domain/viewer/day_view.dart) (`steps` max, `waterMl`, `workCount`, `studyMinutes`, `screenTimeMinutes` with `"total"` precedence, `weightKg`, `mood`, `energy`, `napMinutes`), [`DayView.untimedAlerts`](app/lib/domain/viewer/day_view.dart) (isolating genuine missing-time items from cumulative daily totals while preserving backward-compatible `untimed`), and `tag` / `detail` / `isWork` metadata on [`DayEntry`](app/lib/domain/viewer/day_view.dart) rows (`merchant`, `channel`, `trigger`, `note`).
- **Day UI, Ribbon & KPI polish ([`day_screen.dart`](app/lib/features/viewer/day/day_screen.dart), [`day_ribbon.dart`](app/lib/features/viewer/widgets/day_ribbon.dart), [`viewer_cards.dart`](app/lib/features/viewer/widgets/viewer_cards.dart), [`viewer_widget_test.dart`](app/test/features/viewer_widget_test.dart), [`reflect_widget_test.dart`](app/test/features/reflect_widget_test.dart)):**
  - Added compact `_TodayFocusStrip` carrying yesterday's (`D-1`) `oneThing`, `Cue → Action` plan, and active standing commitments (`commitments`); added one-tap `"Today"` jump button when `!isToday` and fixed `"LAST NIGHT'S YAP"` mislabeling to `"TONIGHT'S YAP"` / `"THIS DAY'S YAP"`.
  - Upgraded Day KPI tiles with optional top-right `badge` (`MetricKpiCard.badge`: `'of N budget'` + `'+₹X one-off'` + `'Office day'`) and history-wide `UsualBand` baselines from `PeriodView`.
  - Added live Electric Lime `"Now"` playhead (`nowMinute`) on [`DayRibbon`](app/lib/features/viewer/widgets/day_ribbon.dart), promoted `_VitalsAndUntimedCard` cleanly above missing-time warnings, added responsive `>= 900 px` `ResponsiveSplit` (`3:2`), and replaced truncated ledger dead footer text with interactive filter chips (`All / Smoke / Food / Spend / Work`) + tap-to-expand row details.
- **Verified (`2026-12-21`):** `app/`: `dart format --output=none --set-exit-if-changed lib test` (`92 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`99 passed, 14 skipped` optional backfill fixture tests), `flutter build web --release` (`✓ Built build/web`).

## 2026-12-21: Firestore Quota Fix, Digital Sumit Schema Expansion & Seed Dry-Run
- **Firestore quota & error-propagation fix ([`mcp-server/src/firestore.ts`](mcp-server/src/firestore.ts), [`index.ts`](mcp-server/src/index.ts), [`mcp.ts`](mcp-server/src/mcp.ts), [`reflect.ts`](mcp-server/src/reflect.ts)):**
  - Removed silent `throwOnError = false` swallowing in `listCollection` so HTTP `429` / `5xx` errors surface directly as MCP errors instead of returning empty `[]`.
  - Wrapped `/mcp` and `/viewer/reflect` in [`index.ts`](mcp-server/src/index.ts) to return clean `429` / `500` JSON instead of Cloudflare Error `1101` HTML when `resolveTokenUid` or Firestore throws, and bound `FirestoreClient`'s `fetch` wrapper cleanly for Cloudflare Workers isolates.
  - Added `:runQuery` (`structuredQuery`) event queries (`listEventsSince`, `listEventsByTypes`, `listEventsByPayRefs`, single-doc `getEvent`) and wired `get_brief` (window start - 1 day), `get_work_summary` (`work`/`void` types only), `get_yap_context` (14-day window + `study`/`void` types), `checkMoneyBatch` (`payRef` + companion `void` lookup), and `delete_journal` (`getEvent`) off full-collection `listEvents` scans.
- **Digital Sumit schema, `get_yap_context` anchor priority & Viewer ([`reflect.ts`](mcp-server/src/reflect.ts), [`profile_fact.dart`](app/lib/domain/profile_fact.dart), [`reflect_me_tab.dart`](app/lib/features/viewer/reflect/reflect_me_tab.dart), [`firestore.rules`](firestore.rules), [`SKILL.md`](skills/starting-again/SKILL.md), [`agent_skill.dart`](app/lib/core/agent_skill.dart)):**
  - Expanded `FACT_SECTIONS` / `ProfileFactSection` with `preferences`, `career`, `finances`, and `health`; added optional `confidence` (`high|medium|low`) and `note` fields on `ProfileFact` (rendered in [`ReflectMeTab`](app/lib/features/viewer/reflect/reflect_me_tab.dart) Confirmed & Guesses views) and updated `firestore.rules` schema comments via `firestore-rules-author`.
  - Made explicit `id` deduplication in `propose_profile_fact` idempotent (`skipWrite`) and upgraded `get_yap_context` confirmed-fact selection to prioritize core anchor sections (`preferences`, `values`, `goals`, `limits`) up to 60 facts.
- **Curated Digital Sumit seed planner & dry-run ([`digital_sumit_seed.ts`](mcp-server/src/digital_sumit_seed.ts), [`scripts/seed-digital-sumit.ts`](mcp-server/scripts/seed-digital-sumit.ts)):**
  - Kept all personal seed records inside gitignored `backfill/digital_sumit_seed_input.json` and generated dry-run preview (`backfill/digital_sumit_import_plan.json` and `backfill/digital_sumit_import_review.md`): **37 `proposed` profile facts**, **1 commitment**, **10 projects**, **0 errors** (explicitly excluding volatile daily metrics, outdated targets, unconfirmed ownership, and private `cd`).
- **Verified & Deployed (`2026-12-21`):**
  - `mcp-server/`: `npm run typecheck` clean; `npm test` (`39 passed, 0 failed`). Deployed Worker to `https://starting-again-mcp.starting-again.workers.dev` (Version ID `66941a47-cc51-4cd0-b247-fad52dfa28e2`).
  - `app/`: `dart format --output=none --set-exit-if-changed lib test` (`92 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`97 passed, 14 skipped` optional backfill fixture tests), `flutter build web --release` (`✓ Built build/web`).
  - Firebase deploy (`starting-again-tracker`): released `firestore.rules` and deployed 40 Hosting files to `https://starting-again-tracker.web.app`.
  - **Live Digital Sumit seed (`mcp-server/scripts/seed-digital-sumit.ts`):** After Spark's `13:30 IST` quota reset, `apply --yes` succeeded (`33` facts proposed + `4` deduplicated/skipped, `1` commitment saved, `7` new projects upserted + `3` existing skipped). Live MCP smoke check verified HTTP `200` across `get_profile` (`40` confirmed / `55` proposed, `hasSummary: false`), `get_brief` (`7/7` days logged, `1` active commitment), `get_reviews` (`11`), `get_projects` (`12`), and `get_yap_context` (`40` confirmed facts returned).


## 2026-12-21: Reflect Visual & UX Redesign + Office-Day Commute Fix
- **Reflect analytics & visual overhaul ([`reflect_analytics.dart`](app/lib/domain/viewer/reflect_analytics.dart), [`app/lib/features/viewer/reflect/`](app/lib/features/viewer/reflect/), [`day_screen.dart`](app/lib/features/viewer/day/day_screen.dart)):**
  - Added pure read-side [`reflect_analytics.dart`](app/lib/domain/viewer/reflect_analytics.dart) (`analyzeReviewPeriod`, `parseReviewOutcome`, `nextReviewDueNote`, `buildMoodPoints`, `yapNextDayProof`) and wired a read-only `commitments` stream via [`Commitment`](app/lib/domain/commitment.dart) & [`CommitmentsRepository`](app/lib/data/repo/commitments_repository.dart) into `AppDeps`, `ViewerCubit`, and `ViewerPage` pull-to-refresh.
  - Added top `ReflectPulseStrip` (pending guesses, unlogged mentions, next weekly cadence with deep-links) and `ActiveCommitmentsStrip`; upgraded `Reviews` list & [`ReviewDetailBody`](app/lib/features/viewer/reflect/reflect_details.dart) with `ReflectOutcomePill`, `ReviewMiniMetricsRow`, promoted `OneThingBanner`, 2x2 `MetricKpiCard` + `UsualBand` baseline scorecard, toggleable `DailyBars` (Smoking/Sleep/Spend), clickable `lowerReviewIds` & Day drill-down links.
  - Upgraded `Yaps` with `MoodRhythmStrip` (mood 1-9 bars + sleep/smoking markers), topic/pending `MetricChips` filtering, `MoodSegmentsBar`, structured `Cue -> Action` plan cards with `YapNextDayProof` next-day signals, chat-bubble transcripts, and removed disabled `Edit (later)` placeholder in favor of `Open <day> in Day`.
  - Upgraded [`ReflectMeTab` / `ReflectPrinciplesTab`](app/lib/features/viewer/reflect/reflect_me_tab.dart) with domain count pills, `PopupMenuButton` overflow actions (`fact-menu-*`), clickable `evidence` / source provenance pills, `supersededBy` linking in History, and 2-column numbered (`01`, `02`) principle cards; aligned Day's `_DayReviewCard` / `_DayYapCard` with outcome/lens badges.
- **Unified `isOfficeDay` detection & 3-state Commute KPI ([`metrics.dart`](app/lib/domain/viewer/metrics.dart), [`day_view.dart`](app/lib/domain/viewer/day_view.dart), [`period_metrics.dart`](app/lib/domain/viewer/period_metrics.dart), [`insights.dart`](app/lib/domain/viewer/insights.dart)):**
  - Added `isOfficeDay(dayEvents)` (true on >=1 paired bus leg, any `commute` event, or `spend` with `category.startsWith('transport.')` and `purpose == 'office'`), added `WeekMetrics.officeDays`, and routed `DayView`, `smokingPatterns` (`Office vs off day`), and `insightCards` through `officeDays` while averaging `commuteAvg` strictly over office days with timed commute minutes.
  - Updated `DayView`'s `Commute` KPI to 3 states: off day (`"Off day"` / `"no commute logged"`), office day without timed legs (`"—"` / `"office day, times not logged"`), and timed commute duration + office-average delta.
- **Verified (`2026-12-21`):** `mcp-server/`: `npm run typecheck` clean, `npm test` (`33 passed, 0 failed`); `app/`: `dart format --output=none --set-exit-if-changed lib test` (`92 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`97 passed, 14 skipped` optional backfill fixture tests), `flutter build web --release` (`✓ Built build/web`).

## 2026-12-18: Reflect v1 Follow-up (`get_reviews`, prompts, nullable migrated `written_at`, normal-weight body prose)
- **MCP `get_reviews` & review prompts ([`mcp-server/src/reflect.ts`](mcp-server/src/reflect.ts), [`mcp.ts`](mcp-server/src/mcp.ts), [`skills/starting-again/SKILL.md`](skills/starting-again/SKILL.md), [`agent_skill.dart`](app/lib/core/agent_skill.dart)):**
  - Added read-only `get_reviews(level?, from?, to?, limit?)` filtering by cadence level and period overlap, newest first (default `limit: 20`), and updated `weekly_review`, `daily_review`, `get_yap_context`, `save_review`, `SERVER_INSTRUCTIONS`, and SKILL docs so every review level reads lower reviews via `get_reviews` alongside raw events/yaps.
- **Nullable migrated `written_at` & readable body typography ([`review_migration.ts`](mcp-server/src/review_migration.ts), [`firestore.ts`](mcp-server/src/firestore.ts), [`app/lib/features/viewer/reflect/`](app/lib/features/viewer/reflect/)):**
  - Stopped synthesizing fake `17:30 IST` timestamps in `buildReviewMigrationPlan` when a Sheet row only has a date (`written_at: null` unless a real timestamp is present; existing live migrated docs left intact per owner); [`ReviewDetailBody`](app/lib/features/viewer/reflect/reflect_details.dart) / `_ReviewListTile` show `'Migrated from sheet'` instead of falling back to `createdAt` when `writtenAt == null`.
  - Added `reflectProseStyle` (`FontWeight.w400`, `height: 1.45`) so review bodies, sections, yap summaries, quotes, and Me facts render in normal weight while section labels stay bold.
- **Verified (`2026-12-18`):** `mcp-server/`: `npm run typecheck` clean, `npm test` (`33 passed, 0 failed`); `app/`: `dart format` (`89 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`90 passed, 14 skipped`).

## 2026-12-18: Reflect v1 — Phase 6 (Verification, Live Rollout & Spec Audit)
- **Full MCP tool & viewer edge coverage (`mcp-server/src/mcp.test.ts`, `app/test/features/reflect_widget_test.dart`):**
  - Added explicit MCP unit checks for `get_yap_context` post-midnight boundary note (`< 04:00 IST`), `save_review` sections/numbers & reversed-date rejection, `set_profile_fact_status` retire + unknown-id rejection, `get_profile` status filters, and `propose_profile_fact` deduplication (`timesSeen` & `evidence` merge).
  - Added Flutter widget tests for empty `Reviews`/`Yaps` states, phone `Yaps -> YapDetailScreen` push route, desktop `Me` split layout, `Fact.retire` flow, and profile JSON `Export all`.
- **Verified & Deployed (`2026-12-18`):**
  - `mcp-server/`: `npm run typecheck` clean; `npm test` (`32 passed, 0 failed`). Deployed Worker to `https://starting-again-mcp.starting-again.workers.dev` (Version ID `a0410f79-6a19-48d2-9cc0-606c0b1be75d`); live smoke checks verified `?token=` returns `400`, `initialize` includes recap/save-once instructions, and all 15 tools + 6 prompts (`yap`, `daily_review`) are live.
  - `app/`: `dart format --output=none --set-exit-if-changed lib test` (`89 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`90 passed, 14 skipped` optional backfill fixture tests), `flutter build web --release` (`✓ Built build/web`).
  - Firebase deploy (`starting-again-tracker`): released `firestore.rules`, deployed `firestore.indexes.json`, and deployed 40 Hosting files to `https://starting-again-tracker.web.app`.
  - **Live 8-review migration (`mcp-server/scripts/migrate-reviews.ts`):** saved all 8 Sheet reviews (`weekly_2026-11-11_2026-11-15` through `weekly_2026-12-07_2026-12-13`; 5 weekly, 2 biweekly, 1 monthly) into Firestore `reviews`.
  - Remaining manual security steps: make GitHub repo private, rotate the 2 old MCP tokens in `/settings`, and clear any old `?token=` client configs.

## 2026-12-18: Reflect v1 — Phase 5 (Viewer UI + Day Cards + Viewer Actions)
- **Authenticated viewer writes (`mcp-server/src/index.ts`, `reflect.ts`, `oauth.ts`, `firestore.ts`, `app/lib/data/repo/reflect_repository.dart`):**
  - Added `POST /viewer/reflect` verified via Firebase ID token (`verifyFirebaseIdToken`) supporting `delete_journal` (deletes `journal/{id}` and voids companion `cd_<id>` marker), `set_fact_status` (confirm/retire with optional `correction_text` replacement), `edit_fact`, and `delete_fact`, preserving client write-deny rules in `firestore.rules`.
  - Wired `ReflectRepository` (`FirestoreReflectStore` + `InMemoryReflectStore`) into [`ViewerCubit`](app/lib/features/viewer/viewer_cubit.dart) and [`ViewerPage`](app/lib/features/viewer/widgets/viewer_page.dart) pull-to-refresh.
- **Reflect screens & Day integration (`app/lib/features/viewer/reflect/`, `day/day_screen.dart`, `more/more_screen.dart`, `app/lib/app/router.dart`):**
  - Added [`ReflectScreen`](app/lib/features/viewer/reflect/reflect_screen.dart) (`Reviews`, `Yaps`, `Me`, `Principles` tabs; hides empty review levels; desktop split pane at `>= 900 px`, phone push routes `/reflect/review/:id` and `/reflect/yap/:id`), [`ReviewDetailScreen`](app/lib/features/viewer/reflect/reflect_details.dart), [`YapDetailScreen`](app/lib/features/viewer/reflect/reflect_details.dart) (collapsible transcript, JSON export, disabled `Edit (later)`, delete with confirm), and [`ReflectMeTab` / `ReflectPrinciplesTab`](app/lib/features/viewer/reflect/reflect_me_tab.dart) (Digital Sumit disclaimer, `WHO YOU ARE RIGHT NOW`, Confirmed/Guesses/History controls with inline `"No"` correction).
  - Placed `Reflect` in desktop side rail (`10` screens) and first inside phone [`MoreScreen`](app/lib/features/viewer/more/more_screen.dart) per owner choice (keeping 5-item bottom bar); added `REVIEW OF THIS DAY` and `LAST NIGHT'S YAP` cards to [`DayScreen`](app/lib/features/viewer/day/day_screen.dart).
- **Verified (`2026-12-18`):**
  - `mcp-server/`: `npm run typecheck` clean; `npm test` (`31 passed, 0 failed`).
  - `app/`: `dart format --output=none --set-exit-if-changed lib test` (`89 files (0 changed)`), `flutter analyze` (`0` issues), `flutter test` (`89 passed, 14 skipped` optional backfill fixture tests).

## 2026-12-18: Reflect v1 — Phase 4 (Sheet Review Migration Dry-Run)
- **Migration parser & CLI ([`mcp-server/src/review_migration.ts`](mcp-server/src/review_migration.ts), [`mcp-server/scripts/migrate-reviews.ts`](mcp-server/scripts/migrate-reviews.ts)):**
  - Fetched the 8 historical rows from the Google Sheet `Reviews` tab via the read-only Apps Script endpoint into gitignored `backfill/sheet_reviews_raw.json`.
  - Generated dry-run plan (`backfill/review_migration_plan.json` and `backfill/review_migration_review.md`, both gitignored): **8 reviews (5 weekly, 2 biweekly, 1 monthly), 0 errors**, deterministic `${level}_${periodStart}_${periodEnd}` IDs, `migratedFromSheet: true`, verbatim section text preserved.
  - Live `apply` held until owner approves worker deploy and live write.
- **Verified (`2026-12-18`):** `mcp-server/`: `npm run typecheck` clean; `npm test` (`30 passed, 0 failed`).

## 2026-12-18: Reflect v1 — Phases 2 & 3 (Stores + Rules + MCP)
- **Firestore schema & rules ([`firestore.rules`](firestore.rules)):**
  - Added owner read-only rules (`allow read: if isOwner(uid); allow create, update, delete: if false;`) for `users/{uid}/journal/{journalId}`, `reviews/{reviewId}`, `profile_facts/{factId}`, `principles/{principleId}`, and `profile/summary` (`docId == 'summary'`) via `firestore-rules-author`.
- **Worker stores & MCP (`mcp-server/src/firestore.ts`, `reflect.ts`, `mcp.ts`):**
  - Added nested `arrayValue`/`mapValue` encoding & decoding in `firestore.ts` plus REST read/write methods for `journal`, `reviews`, `profile_facts`, `principles`, `profile/summary`, and `users/{uid}` preferences.
  - Added 8 MCP tools (`get_yap_context`, `save_journal`, `save_review`, `get_profile`, `propose_profile_fact`, `set_profile_fact_status`, `get_principles`, `add_principle`), 2 prompts (`yap`, `daily_review`), word-for-word recap/save-once `initialize` instructions, and `"call once, at the end"` save-tool descriptions. Aligned `skills/starting-again/SKILL.md` and `app/lib/core/agent_skill.dart`.
- **Flutter domain & read-only repositories (`app/lib/`):**
  - Added [`JournalEntry`](app/lib/domain/journal.dart), [`Review`](app/lib/domain/review.dart), [`ProfileFact`](app/lib/domain/profile_fact.dart) (+ `Principle`, `ProfileSummary`), and [`ReflectRepository`](app/lib/data/repo/reflect_repository.dart) (`FirestoreReflectStore` + `InMemoryReflectStore`) wired into `AppDeps` & `StartingAgainApp`.
- **Next:** Phase 4 (dry-run & migrate the 8 existing Google Sheet reviews into `reviews`), then Phase 5 (Reflect UI + Day screen cards; needs owner pick for phone placement: inside More vs. own bottom tab).

## 2026-12-18: Reflect v1 — Phase 1 (Privacy §8)
- **Header-only MCP auth (`mcp-server/src/index.ts`, `mcp-server/src/mcp.test.ts`):** Removed the `?token=` URL query parameter fallback on `/mcp` and explicitly reject `?token=` with HTTP `400`; auth now requires `Authorization: Bearer <token>`. Added worker test verifying `?token=` rejection (`400`), missing header (`401`), and `Authorization: Bearer` success (`200`).
- **Scrubbed personal metrics from tracked docs:** Moved historical personal numbers, bank/UPI audit totals, real bill examples, and supplement brand names out of `DECISIONS.md`, `PROGRESS.md`, `docs/REVIEW_SYSTEM.md`, and `docs/SPEND_SYSTEM.md` into gitignored `backfill/archived_personal_notes.md`.
- **Verified (`2026-12-18`):** `mcp-server`: `npm run typecheck` clean, `npm test` (`25 passed, 0 failed`).
- **Pending owner action / deploy OK:** Make GitHub repo private (git history + `handoff*/` still hold older figures), deploy updated worker, and generate 2 newly labelled tokens + revoke the 2 old live tokens in Settings.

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
  - Pre-migration snapshot saved locally (`backfill/pre_migration_daily.json`, gitignored).
  - `--limit 3` test run (`2026-11-11`): `3 calls, 6 rows added`, total matched.
  - Full run: `254 calls, 526 rows added, 6 already there` (`532` total = `254` voids + `278` new spend rows). Idempotent re-run: `254 calls, 0 rows added, 532 already there`.
  - Verification across all `27` days: `0` mismatches in `spendInr + oneOffInr`, with expected bucket shifts from splitting mixed baskets and reclassifying items out of `one_off`/`delivery` into `personal_care`, `fees_tips`, `outings`, `health.medicines`, and `home.household`, and unchanged cigarette total. (Exact totals archived locally out of tracked docs.)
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
- Gate: green ✅ · real-number check against the live legacy read needs **owner** verification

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
- `test/domain/viewer_test.dart` (21 tests): asserts the brief's reference metrics against the local backfill fixture (cigarettes, tea pairing, office vs. off days, sleep windows, commute, day-to-day vs. one-offs, category breakdown, pay later, weight, steps; exact historical totals archived locally out of tracked docs), plus synthetic cases: test/dev ids, voids, missing days, untimed, midnight-crossing sleep, bus pairing, money-only-on-spend, notes, confidence.
- No number differed from the brief; no data problem found.

### 7.3 Screens ✅
- `lib/features/viewer/`: `viewer_cubit.dart` (one drift stream for all tabs), `day/`, `week/`, `trends/`, `money/`, `insights/`, `widgets/` (`DayRibbon` CustomPainter with hit-testing and per-mark semantics, mini ribbons, `BarsWithAverage`, `HourHistogram`, `SleepWindows` with the bedtime band, weight dots, steps bars, `RankedBars`, `ConfidenceDots`, `CoverageGrid`). Data colours: `SeriesColors` ThemeExtension.
- Widget tests: ribbon tap → detail line (smoke, bus, ₹, sleep); ‹ › day switch (› stops at today, ‹ at the first day with data) and Week row → Day; on-screen numbers on every tab = the 7.2 reference table.
- **Side-by-side review** (iPhone 17 simulator, live Events, `--dart-define=TODAY=2026-11-17`, screenshots in the session scratchpad):
  - Day: matches V2Day (KPI deltas, ribbon lanes, untimed chips, entry list including timed notes).
  - Week: matches V2Week (header, 3 tiles, 7 ribbons with `+N no time` badges, legend, takeaways; rows 44 px for touch targets).
  - Trends › Smoking: matches V2Smoking (bars + avg in right gutter to avoid label overlap, histogram, tea pairing, office vs. off-day split, generic delivery-basket wording on cost sentence).
  - Trends › Sleep & body: matches V2Sleep (windows + bedtime band, weight dots, steps bars, missing-day copy).
  - Money: matches V2Money (daily burn, one-offs named from data, ranked categories, delivery share, LazyPay summary).
  - Insights: matches V2Insights (4 cards with confidence dots, coverage grid).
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
None by the agent (all live calls were GETs). One manual test row was logged by tapping a tile in the simulator during Phase 5 verification (details archived locally).

## Owner to verify (live)
1. ~~Phase 0 headers~~ done 17 Nov (DECISIONS "Live API headers"). **Action:** type a header (e.g. "Value") in Start Here!B1 so Current focus / Next action reach the app (DECISIONS 35).
2. Phase 1: Settings → Test connection shows OK. (The live write path is already proven: the simulator cigarette landed in Events.)
3. Phase 2: Bus mode 3 cards in airplane mode → reconnect → 3 study rows. Use a dev build: `flutter run --dart-define-from-file=../secrets.json --dart-define=DEV_IDS=true`.
4. Phase 3: same dev build, airplane mode → Quick log 5 `note` entries (e.g. "dev check 1" … "dev check 5") → reconnect → exactly 5 `dev-` note rows, once. Delete them afterwards.
5. ~~Phase 4 numbers~~ verified 17 Nov with `cd app && dart run tool/live_check.dart` (DECISIONS 34). Re-run it any time; it only reads.
