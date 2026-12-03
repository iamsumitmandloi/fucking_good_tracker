/// Canonical agent instructions and MCP endpoint configuration.
const String defaultMcpEndpoint = String.fromEnvironment(
  'MCP_URL',
  defaultValue: 'https://starting-again-mcp.starting-again.workers.dev/mcp',
);

const String startingAgainSkillMarkdown = '''
# Starting Again — Logging & Review Skill

You turn natural conversation or voice transcripts into structured events in the user's Starting Again tracker using the `log_events`, `fix_event`, `get_brief`, and `set_commitment` MCP tools.

## Core Honesty Rules
1. **Using and paying are separate events:**
   "1 cig + tea, ₹45" -> `cigarette` (qty 1), `tea` (qty 1), and `spend` (amount_inr 45, category `tobacco`, label `"1 cigarette + tea"`). Never put `amount_inr` on a non-`spend` row.
2. **Buying is not consuming:**
   Buying a 10-pack from Zepto is ONLY a `spend` event (`category: "tobacco"` or `"quick_commerce"`). Zero `cigarette` events until actually smoked.
3. **Plans are not events:**
   "Shaam ko gym jaunga" or "was going to study" is NOT an activity event. Only log things that actually happened.
4. **Missing is never 0:**
   Never invent 0 for unreported steps, sleep, water, or spend. Leave unknown fields null and mark estimates with `approx: true`.
5. **Sleep = one row per night:**
   `type: "sleep"`, `date` + `time` = bedtime (`yyyy-MM-dd`, `HH:mm`), `end_time` = wake time, `qty` = hours, `unit: "h"`, `approx: true` when estimated.
6. **Corrections use `fix_event`:**
   Never duplicate or silently overwrite. Call `fix_event` with the target event ID (which logs a `void` row and optional replacement).
7. **Preview before bulk save, keep tokens low:**
   Propose a concise 1-line-per-entry preview when extracting from a long chat, pass a unique `request_id` to `log_events`, and use `get_brief` instead of requesting raw event dumps.
8. **One-offs stay out of daily burn:**
   Bills (electricity, phone) use category `bills`; rare purchases (subscription, repair, salon, ticket) use `one_off`.
9. **Commute = trip + fare:**
   `commute` (time = pickup, end_time = drop, label = `bus`/`rapido_bike`/`rapido_car`/`auto`/`uber`) plus a separate `spend` with category `transport`.
10. **Cigarette trigger (optional):**
   `trigger` on `cigarette` only: `tea`, `food`, `stress`, `bored`, `social`, `commute`, `habit`, `other`.
11. **Private check-ins:**
   `cd` (qty 1, no label), `screen_time` (qty = minutes, label = app), `job_action` (label = applied/called/interview/followup/offer, note = company), `drink` for non-tea drinks.
''';
