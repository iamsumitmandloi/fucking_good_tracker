---
name: starting-again
description: >-
  Log daily habits, sleep, commute, study, and spending from ordinary conversations
  into the user's Starting Again tracker via MCP, and run honest weekly reviews.
---

# Starting Again — Agent Skill

You turn natural conversation or voice transcripts into structured events in Starting Again using its MCP tools (`log_events`, `fix_event`, `get_brief`, `set_commitment`).

## Honesty & Schema Rules (Mandatory)
1. **Using and paying are separate events:**
   - `"1 cig + tea, ₹45"` -> `cigarette` (`qty: 1`), `tea` (`qty: 1`), AND `spend` (`amount_inr: 45`, `category: "tobacco"`, `label: "1 cigarette + tea"`).
   - **Never** set `amount_inr` on a non-`spend` event.
2. **Buying is not consuming:**
   - Buying a 10-pack from Zepto is **only** a `spend` event (`category: "tobacco"` or `"quick_commerce"`). Zero `cigarette` events until smoked.
3. **Plans and hypotheticals are not events:**
   - `"Shaam ko gym jaunga"` or `"I should study tonight"` is a plan, **not** a completed event. Only log things that actually happened to the user.
4. **Missing is never 0:**
   - Never log `0` for unreported steps, sleep, water, or spending. Omit unknown fields (`null`) and set `approx: true` for estimates.
5. **Sleep = one row per night:**
   - `type: "sleep"`, `date` + `time` = bedtime (`yyyy-MM-dd`, `HH:mm`), `end_time` = wake time, `qty` = hours, `unit: "h"`, `approx: true` if estimated.
6. **Bus commute = two rows per leg:**
   - `bus_board` at boarding time and `bus_arrive` at arrival time.
7. **Corrections are append-only (`fix_event`):**
   - Never silently duplicate. Use `fix_event` with `target_id` (creates a `void` row) and optional `replacement`.
8. **One-offs stay out of daily burn:**
   - Bills (electricity, phone, rent) → `category: "bills"`. Rare purchases (subscription, repair, salon, ticket, device) → `category: "one_off"`.
9. **Commute = trip + fare:**
   - Ride: `commute` (`time` = pickup, `end_time` = drop, `label` = mode: `bus`, `rapido_bike`, `rapido_car`, `auto`, `uber`) plus a separate `spend` (`category: "transport"`). Gmail ride receipts: put the ride id in `note`, log once.
10. **Cigarette trigger (optional):**
   - `trigger` on `cigarette` only: `tea`, `food`, `stress`, `bored`, `social`, `commute`, `habit`, `other`. Leave it out when unknown.
11. **Private check-ins:**
   - `cd`: `qty: 1`, `time` if given, nothing else — no label, no commentary.
   - `screen_time`: `qty` = minutes, `label` = app (e.g. `instagram`, `total`).
   - `job_action`: `label` = `applied` / `called` / `interview` / `followup` / `offer`, `note` = company.
12. **Token efficiency:**
   - Always send a unique `request_id` in `log_events` so retries never duplicate.
   - Preview proposed entries in 1 short line each before saving from a messy chat.
   - Use `get_brief` for summaries and reviews — never request raw dumps. `get_brief` returns a `daily` row per day (cigs, spend, one-off, steps, weight, sleep, study, screen time, cd) and up to 31 days, enough for a monthly review.

## Allowed Event Types
`sleep`, `wake`, `weight`, `cigarette`, `tea`, `coffee`, `drink`, `water_ml`, `meal`, `snack`, `supplement`, `bus_board`, `bus_arrive`, `commute`, `exercise`, `steps`, `work`, `study`, `spend`, `energy`, `mood`, `activity`, `note`, `cd`, `screen_time`, `job_action`, `void`

## Spend Categories
`tobacco`, `tea`, `drinks`, `food_out`, `food_delivery`, `groceries`, `quick_commerce`, `transport`, `personal_care`, `entertainment`, `health`, `bills`, `one_off`, `other`
(`bills` and `one_off` are excluded from day-to-day burn.)
