# Viewer redesign: Week · Month · Year everywhere, new screens

- **Date:** 2026-12-07
- **Status:** approved by owner, 7 Dec 2026
- **Mockup:** `.superpowers/brainstorm/99453-1796649662/content/mockup-v3.html` (served by the brainstorm companion; real data from 11 Nov to 7 Dec 2026)
- **Branch:** `feat/firebase-web-mcp`

## 1. Why

The viewer shows one fixed window: the 7 days ending today (`viewer_cubit.dart:91`, `weekMetrics(all, daysEnding(today))`). The owner wants the data to explain things: "Am I trending?", "Where did the money go this month?", "What goes with a heavy smoking day?". The viewer also has to work on desktop, not only on a phone.

## 2. Goals, non-goals, anti-goals

**Goals**
1. A Week / Month / Year switch with ‹ › arrows on every screen where a period makes sense.
2. One layout that restacks from desktop (1280) to phone (390), not two separate apps.
3. New screens: Food, Work & study, Notes & energy. New sections: Travel spend and Orders on Money; levels, numbers and commitments on Reviews.
4. Every number comes from real events. Anything not logged shows "—" or "not logged yet".

**Non-goals**
- In-app logging or editing. The app stays read-only; Claude writes through MCP.
- Food macros or healthy/unhealthy labels (decision 81).
- Spend budgets or "₹X left" (decision 74).

**Anti-goals** (this would be a failure even if it works)
- A missing value shown as 0, or an empty month shown as a flat line.
- Patterns stated as causes, or shown on fewer than 3 days per side.
- Private `cd` entries, or notes that mention them, appearing anywhere.
- Invented or sample numbers that look real. Samples must say "example".

## 3. Owner decisions (7 Dec 2026, from the decisions page and chat)

| # | Topic | Decision |
|---|---|---|
| D1 | Reviews | A saved review **can be edited and saved again**. |
| D2 | Study | Log **minutes (`qty`) and topic (`label`)** with the fields that already exist. A richer design comes later (#71, #83). |
| D3 | Food | A **Food screen** now, kept simple. |
| D4 | Commitments | **Zero, one or several** at once. Each one **stays until removed**: no weekly expiry. Old ones show alongside new ones. The owner removes one once it has become a habit. Check-ins do not ask about them. Show them wherever they help. |
| D5 | Water, breakfast protein | **Always shown**, as "not logged yet" until data exists. Never hidden. |
| D6 | Commute | Shown as **travel spend**: day, week and month totals, plus where the money went. |
| D7 | Job search, screen time | **Shown**, with honest empty states. |
| D8 | Year view | **Kept**, even with only 27 days of data. |
| D9 | Notes, mood, energy | Shown for **week, month and year**, not only on Day. |
| D10 | Periods | **Calendar week (Mon–Sun) and calendar month.** |
| D11 | Other agent's review | Build the points I agreed with: 44px touch targets; Reviews numbers (food delivery, study sessions, days with no data); commute; Sleep bedtime band; budget-label collision; open on the current period. |
| D12 | Phone first screen | **Day.** Owner said either is fine and leaned to Day. Desktop opens on Overview. |
| D13 | Office vs other trips | **Claude tags each trip** when logging it. The logging skill must teach this. |

## 4. Approaches considered

1. **Add a period switch to the existing 5 tabs.** Smallest change, but Insights stays a separate tab of generic cards, and there is no home for Food, Work or Notes. Rejected.
2. **Category screens that each understand the period, in one responsive layout.** *Picked.* Each screen answers one question per period: Week means "did this week go to plan?", Month "am I trending?", Year "the big picture". Insights become per-screen "What stood out" cards.
3. **A separate desktop dashboard and phone app.** Two layouts to keep in sync. Rejected: Flutter can restack one widget tree.

## 5. Navigation

- **Desktop (rail, at ≥ 720 px):**
  - Day, Overview
  - Smoking, Sleep, Food, Money, Body
  - Work & study, Notes & energy
  - Reviews (shows the next due date)
  - Settings
- **Phone (bottom bar):** Day · Overview · Smoking · Money · More. More lists Sleep, Food, Body, Work & study, Notes & energy, Reviews and Settings.
- **Content width:** the 760 px cap in `app/lib/app/router.dart:122` is lifted for wide screens, so desktop gets 2–4 columns.
- **First screen:** Overview on desktop, Day on phone (D12).

## 6. Periods

| Rule | Value |
|---|---|
| Week | Monday to Sunday. Today (Mon 7 Dec) gives "7 – 13 Dec, 1 of 7 days so far". The first week reads "5 days, tracking began Wed 11 Nov". |
| Month | Calendar month. "December 2026, 7 of 31 days so far". November starts at 11 Nov. |
| Year | Calendar year. Months with no data show "—"; days before tracking are dark, not zero. |
| Default | The current week, month or year. |
| Arrows | ‹ › step one period, are disabled at the ends, and are 44 px. |
| Comparisons | Per-day average against the previous period of the same kind ("▲ 2.7 vs last week"). Hidden when there is no previous period. |
| Usual range | The middle half (25th–75th percentile) of all logged days. Drawn as a band, with this period as a marker. |
| Patterns | Recomputed for the period. Each side needs 3 or more days, and confidence dots grow with days. If the period has fewer than 14 days, use the last 30 days and say so. |

## 7. Screens

| Screen | Week | Month | Year | Notes |
|---|---|---|---|---|
| **Overview** | 7 tappable day rows (cigarettes, sleep, spend, steps) | Calendar heatmap with metric chips | 12 month bars + one square per day | Commitments strip, a one-line answer, 4 cards with usual-range bands, "What stood out" |
| **Day** | — | — | — | ‹ › by day. 5-lane 24 h ribbon, entries with baskets on one line, "Also logged" and "Not logged" |
| **Smoking** | Daily bars + budget line | Week-by-week bars (labels cut to the month) + calendar | Monthly bars + year squares | Time-of-day blocks, "What goes with it" (short night, late order, office day, weekend) |
| **Sleep** | Bed → wake windows | Nightly bars + **bedtime dots with usual window** | Monthly average | Naps listed separately; "Data to check" card |
| **Food** *(new)* | Meals + snacks per day; darker = ate after 22:00 | Same, per day | Monthly average | Teas a day, late-eating days, food spend split (delivered, eaten out, groceries, snacks, tea), supplements |
| **Money** | Daily day-to-day bars with usual band | Same + channels, bills list | Bars split day-to-day / bills | **Travel spend** (rides vs bus/metro/train, office vs other, ₹ a trip), **Orders** (baskets on one line), places, pay later |
| **Body** | Steps, weight | Same | Monthly averages | Water and breakfast protein cards always shown; coverage grid; exercise list |
| **Work & study** *(new)* | Lists for the period | Same | Same | Study (minutes and topic), job search, screen time (empty state), work log |
| **Notes & energy** *(new)* | Notes per day + list | Same | Notes per month | Energy list; mood "not logged yet"; private entries never shown |
| **Reviews** | — | — | — | Level chips (weekly … yearly), numbers for each level, "Your words", edit-and-resave, commitments, check-ins |
| **Settings** | — | — | — | No import, no delete, no email shown; targets show "not set" |

Reviews numbers for every level (per `docs/REVIEW_SYSTEM.md`):
- average cigarettes a day and the worst day;
- total spend, with food delivery and tobacco split out;
- average sleep;
- average steps;
- study sessions;
- days with no data.

## 8. Data the screens need

| Need | Source | Change |
|---|---|---|
| Period metrics | `events` | Replace the fixed `daysEnding(today)` week with a `Period` (kind, start, end) and per-period metrics. Usual ranges are computed over all logged days. |
| Reviews and check-ins | New Firestore store (#65) | Per D1, a review is **updatable**. Keep `createdAt` and `editedAt` (an edit-history list is optional). All levels go in one `reviews` collection with a `level` field; check-ins get their own collection. Only the MCP writes; the app reads. **The other agent is building this now: send them D1.** |
| Commitments | `users/{uid}/commitments` | Per D4: many active at once, no end date unless removed. **Worker change needed:** `set_commitment` (`mcp.ts:644`) saves under id `week_{weekStart}`, so there is one per week and a second call overwrites the first. It needs unique ids, a way to remove one (`status: 'removed'` + `removedAt`, never a delete), and `get_brief` returning every active commitment, not one `activeCommitment`. |
| Study | `study` events | `qty` = minutes, `label` = topic (D2). Update the logging skill so the agent asks for both. |
| Food | `meal`, `snack`, `tea`, `coffee`, `supplement` events + `food.*` spend | None. "Late" means a meal or snack at or after 22:00 or before 04:00. |
| Travel spend | `transport.ride`, `transport.public` spend | Totals need no change. For the office-vs-other split (D13): a new optional field `purpose` (`office` \| `other`), allowed only on `transport.*` spend rows. Worker `log_events` validates it, `firestore.rules` allows it, the app `Event` reads it, and `SKILL.md` + `agent_skill.dart` tell the agent to set it on every trip. |
| Orders | Spend rows with `channel` in quick_commerce, food_delivery or online | Group by `orderRef`, else by (date, time, merchant). Leave out transport, subscriptions, bills and learning. |
| Notes | `note` events | Leave out notes on the same date and time as a `cd` row, and notes that mention cd. |
| Naps | `nap` type (#84) | Needed for Sleep to be correct. |

## 9. Rules carried over

- Dark only.
- Lime is never a data colour (the budget line is neutral dashed grey).
- Text never wears a series colour.
- Touch targets are at least 44 px, including chips, period buttons, list rows and calendar days.
- No emoji icons.
- All dates and times are IST.
- Sleep counts on the wake date; steps take the daily MAX.
- Stats ignore `dev-` and `test-` ids, `void` rows and voided targets.

## 10. Known data fixes before the screens are true

1. 25 Nov has two overlapping sleep rows, counted as 14.6 h. Void one with `fix_event`.
2. Naps logged as `sleep` (1 Dec, and the 6 Dec 17:00 nap, which lands on 7 Dec). The `nap` type (#84) plus a migration fixes them.
3. LazyPay totals are not tied to dates in the mockup. Compute them per period from `source`.

## 11. Left open

**Owner:** nothing. D12 and D13 closed the last two questions.

**Builder** (my calls; change them if you disagree):
1. When a review is edited, its numbers are recalculated at that save. Between saves they stay as saved.
2. Mood is a 1–10 evening score when logged.
3. Exact chart sizes, colours for new series (Food uses `SeriesColors.food`, travel uses `bus`), and how the year-squares grid wraps on phone.
4. Trips logged before `purpose` exists: the split shows them as "guessed from label" (office if the label names the office or Cityflo). New trips use the tag. No migration of old rows.
5. Test plan: unit tests for `Period` boundaries (partial first week, month edges, a year with empty months), metrics per period, the 30-day pattern fallback, order grouping, the cd note filter, and the `purpose` rule. Widget tests for each screen's empty state.
