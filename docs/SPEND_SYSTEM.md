# Starting Again: Spend System

> Plan written 2026-12-07 with the owner. Owner answers applied: `DECISIONS.md` #74–81.
> Phases: **1. data model** → **2. MCP enforcement** → **3. Money tab views**. Phase 3 depends on 2.

## 1. Problems in the data (254 spend rows, 11 Nov – 7 Dec 2026)

1. **21 category names, many meaning the same thing.** Examples: `tobacco` / `cigarettes` / `smoking`, `personal care` / `personal_care`, `food` / `food_out`, `delivery` / `food_delivery` / `quick_commerce`. Nothing stopped an agent from inventing a new one.
2. **One field holds both "what was bought" and "how it was bought".** `delivery` and `quick_commerce` are channels, not items. A Zepto basket with a ₹240 cigarette pack was filed as `delivery`. Real tobacco spend is at least ₹3,714, not the ₹2,754 shown (35%+ hidden in baskets).
3. **One-off categories overlap:** `one_off`, `bills`, `home_repair`, `subscription`.
4. **Fees and tips are hidden** inside order totals.
5. **No fixed vs variable view.** Subscriptions and bills are ranked next to tea.

PhonePe check (11 Nov – 7 Dec): 250 debits, ₹52,583 in total. Of that, ₹32,960 is transfers and the LazyPay repayment, ₹2,947 is moves between own accounts, and ₹16,676 is real spend, almost all of it already logged. The export shows payee display names only, with no UPI IDs. One payee often sells more than one kind of thing, so **the merchant does not tell the category** (#78).

## 2. Research behind the design

- **Two-level categories:** Plaid PFC v2 has a separate tobacco category (https://plaid.com/documents/pfc-taxonomy-all.csv).
- **Split mixed charges:** Monarch (https://help.monarch.com/hc/en-us/articles/360050178492).
- **Fixed / Non-monthly / Flex buckets, 15–25 categories:** Monarch (https://help.monarch.com/hc/en-us/articles/32125337244052).
- **A live "₹X left" figure can raise spending near the end of the period** (Huang & Ghosh, 2020). This is why the system is tracking only.
- **India:** about 75% of surveyed users say UPI raised their spending (arXiv 2401.09937). 6 in 10 quick-commerce users say fees push the bill up (LocalCircles).

## 3. Decisions

| Question | Decision |
| --- | --- |
| Budgets or tracking | Tracking only (#74) |
| Old basket rows with no item prices | One row, category `mixed` |
| Channel | On ordered purchases only. Blank = bought at a shop |
| Friend pays back part of a bill | Log only your share. Full bill and payback go in `note` |
| Rent | `housing.rent`, fixed |
| Two homes | Optional `place` on `housing` and `bills` |
| Non-spend money | New `transfer` type (#76) |
| Migration | Void + replace every old spend row (#77) |
| Merchant rules | None for now (#78) |
| Duplicate alerts | Rejected on `payRef` (#79) |
| Google Sheet during trial | Uses the new list too (#80) |
| Food health labels, macros | Out of scope (#81) |

## 4. Phase 1: data model

### 4.1 Fields on `spend` rows

| Stored field | MCP input | Holds | Example |
| --- | --- | --- | --- |
| `category` | `category` | From the list in 4.2. Required. | `tobacco` |
| `channel` | `channel` | How it was ordered. Blank = shop. | `quick_commerce` |
| `merchant` | `merchant` | Who was paid, spelled the same way each time | `Zepto` |
| `bucket` | `bucket` | `fixed` \| `non_monthly` \| `flex`. Defaults from the category. | `flex` |
| `orderRef` | `order_ref` | Ties rows split from one charge | `Z-1206` |
| `payRef` | `pay_ref` | UPI ref or UTR. Duplicates are rejected. | `977446568861` |
| `place` | `place` | Only on `housing.*` and `bills.*`: `thane_room` \| `dewas_home` | `thane_room` |
| — | `order_total_inr` | Input only, not stored. When given, the rows with this `order_ref` in the call must add up to it. | `366` |

`channel` values: `quick_commerce`, `food_delivery`, `ride_app`, `online`, `bill_pay`.

Example: the Zepto order on 6 Dec (₹366) is logged as 4 rows in one call, with `order_ref` Z-1206 and `order_total_inr` 366:

| amount | category | channel | merchant | bucket |
| --- | --- | --- | --- | --- |
| 240 | `tobacco` | quick_commerce | Zepto | flex |
| 90 | `food.snacks_drinks` | quick_commerce | Zepto | flex |
| 23 | `health.medicines` | quick_commerce | Zepto | flex |
| 13 | `fees_tips.delivery_handling` | quick_commerce | Zepto | flex |

### 4.2 Categories (fixed list; anything else is rejected)

A category is either the plain name or `name.sub`.

| Category | Sub-categories | Default bucket |
| --- | --- | --- |
| `food` | `groceries`, `eating_out`, `delivery_meal`, `tea_coffee`, `snacks_drinks` | flex |
| `tobacco` | — | flex |
| `alcohol` | — | flex |
| `transport` | `ride`, `public` | flex |
| `travel` | `trains_flights`, `stay` (out-of-city only) | non_monthly |
| `housing` | `rent`, `deposit` | fixed |
| `bills` | `electricity`, `phone`, `internet`, `gas` | fixed |
| `subscriptions` | — | fixed |
| `home` | `household` (flex), `repairs`, `furnishing_appliances` | non_monthly |
| `health` | `medicines`, `supplements`, `tests_doctor` | flex |
| `personal_care` | — | non_monthly |
| `fitness` | `gym`, `sports` | flex |
| `shopping` | `clothing_footwear`, `electronics_gadgets`, `other` | non_monthly |
| `learning_career` | `courses`, `books`, `exam_fees` | non_monthly |
| `outings` | — | non_monthly |
| `gifts_giving` | `gifts`, `donations` | non_monthly |
| `fees_tips` | `delivery_handling`, `tips`, `bank_late_fees` | flex |
| `other` | — (needs a `note`) | flex |
| `mixed` | — (old basket rows with no item prices only) | flex |

Local rides are `transport`. `travel` is out-of-city trips only. Streaming goes under `subscriptions`.

### 4.3 `transfer` rows: money that is not spend

Type `transfer`, with `amount_inr` allowed. `category` is required and is one of: `to_person`, `own_account`, `cash_withdrawal`, `repayment`, `investment`, `emi`, `credit_card_payment`, `credit_card_cash_withdrawal`. `merchant` (the payee) and `pay_ref` are optional. Transfers never count as spend. What cash buys is logged later as normal spend. Refunds and cashback reduce spend; they are not new spend.

### 4.4 Split and edge-case rules

1. **A mixed charge** becomes one row per category, with one shared `order_ref`, logged in **one** `log_events` call. The rows must add up to the charge.
2. **Fees and tips** each get their own `fees_tips` row. Example: Rapido on 7 Dec = ₹341 ride + ₹9 tip.
3. **Discounts and wallet credit:** log what actually left the account.
4. **A friend pays back:** log only your share. Put the full bill and the payback in `note`.
5. **Duplicate alerts** with the same UPI ref: log once. The worker rejects a repeat `pay_ref`.

### 4.5 Old → new category map (for the migration)

| Old | New |
| --- | --- |
| tobacco, cigarettes, smoking | `tobacco` |
| tea | `food.tea_coffee` |
| food, food_out | `food.eating_out` (snacks → `food.snacks_drinks` by label) |
| drinks | `food.snacks_drinks` |
| groceries | `food.groceries` |
| delivery, food_delivery | `food.delivery_meal` + `channel=food_delivery` (Zepto/Instamart baskets get split) |
| quick_commerce | split where item prices exist, else `mixed` + `channel=quick_commerce` |
| transport | `transport.ride` or `transport.public`, by label |
| bills | `bills.electricity` / `bills.phone` by label, plus `place` |
| subscription | `subscriptions` |
| one_off | by label (pharmacy → `health.medicines`, Flipkart cleaning → `home.household`, movie → `outings`, Play developer fee → `learning_career`) |
| home_repair | `home.repairs` |
| personal care, personal_care | `personal_care` |
| health | `health` |
| outing | `outings` |
| alcohol | `alcohol` |

## 5. Phase 2: MCP enforcement

1. `log_events` rejects a `category`, `channel`, `bucket` or `place` that is not on the lists. *(Done.)*
2. ~~Merchant rules table~~: dropped for now (#78).
3. Reject a repeat `pay_ref` (#79). *(Done.)*
4. Rows sharing an `order_ref` must add up to `order_total_inr` when it is given. *(Done.)*
5. **Migration (#77):** `mcp-server/scripts/migrate-spend.ts` (logic in `src/spend_migration.ts`). *(Plan built; live run waits for owner approval.)*
   - `plan <events.json> <overrides.json> <outDir>`: no network. Label rules rename rows; `backfill/spend_overrides.json` holds splits and one-off picks (git-ignored: personal data). Writes `spend_migration_plan.json` and `spend_migration_review.md` to `backfill/`.
   - `apply <plan.json> --yes`: one `fix_event` per old row (void + `replacements`), token from `SA_MCP_TOKEN`, stops at the first error, safe to retry (fixed request ids). Needs the new worker deployed first.
   - 7 Dec dry run: 254 rows → 254 calls, 278 new rows, ₹35,690.37, matching the old rows. Tracked tobacco goes from ₹2,754 to ₹4,454 (7 packs out of baskets). The 15 Nov ₹1,537.14 CRED electricity bill is `dewas_home` (owner, 7 Dec).
6. `SKILL.md` and `agent_skill.dart` teach the new fields and rules. *(Done.)*
7. The Google Sheet's Events tab gets the same values (#80). New columns are needed. *(To do: needs owner OK for the live sheet write.)*

## 6. Phase 3: Money tab views (`/money`)

1. Daily flex spend as a range ("usually ₹800–1,300/day") with today as a dot. No budget, no countdown.
2. True vice cost: `tobacco` + `alcohol`, basket splits included.
3. Convenience cost: `fees_tips` + `food.delivery_meal` + `transport.ride`.
4. Ordered vs bought at a shop, by `channel`.
5. Fixed and non-monthly as a plain list, not ranked against tea.
6. Cost per place: Thane room vs Dewas home, by `place`.

Keep the LazyPay summary. Transfers never count as spend.

## 7. Open items

- The migration script and its live run (5.5).
- New Sheet columns (5.7).
- `AppSettings.cigPrice` is fixed at 25. Real tobacco cost should come from `tobacco` spend rows (#70); phase 3 item 2 covers it.
