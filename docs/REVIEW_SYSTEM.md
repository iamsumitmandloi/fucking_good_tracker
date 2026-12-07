# Starting Again — Review System

> Copied on 2026-12-07 from the Claude doc [Starting Again — Review System](https://claude.ai/artifact/8SdSh21vkHabxVY5HBRJHn). The doc is the source; update both together.
> These rules were written for the Google Sheet (Events, Check-ins, Reviews tabs). Their Firestore + MCP home is still open: see `DECISIONS.md` #65.

How the tracker turns raw logs into reviews that actually change behaviour. Source of truth stays the **Events** tab; everything here reads from it.

## Core rules

1. **Log only in Events.** Today and Daily Review are calculated automatically. Old tabs (Daily Summary, Timeline, Spending) are historical snapshots.
2. **Blank is not zero.** Skipped check-ins and unreported metrics stay blank. The agent never fills them in or treats them as zero.
3. **Check-ins are optional.** Sumit will skip many of them. Every review must still work from the data alone, and simply be richer when his answers exist.
4. **Patterns are correlations, not causes.** Write "cigs lean higher on low-sleep days" not "low sleep causes smoking". Name exceptions.
5. **One change at a time.** Every review proposes exactly one change for the next period and checks whether the previous one was done and whether it helped.
6. **Each level reads both** the reviews below it **and** the raw Events data for its whole period, then finds its own patterns. It must not just summarise summaries.

## Cadence

| Level | When | Covers | Reads |
| --- | --- | --- | --- |
| Daily check-in | Every evening, optional | Today | Today's Events |
| Daily review | Every evening | Today | Events + check-in answer if any |
| Weekly | Every Sunday | Mon–Sun | Daily reviews + check-ins + raw Events |
| Bi-weekly | Every second Sunday, counted from 22 Nov | Last 14 days | 2 weeklies + raw Events |
| Monthly | 1st of the month | Previous calendar month (partial is fine) | Weeklies + bi-weeklies + raw Events |
| Quarterly | 1 Jan / 1 Apr / 1 Jul / 1 Oct | Previous quarter | Monthlies + bi-weeklies + weeklies + raw Events |
| Half-yearly | 1 Jan / 1 Jul | Previous 6 months | Quarterlies + monthlies + raw Events |
| Yearly | 1 Jan | Previous year | All of the above + raw Events |

Data starts 11 Nov 2026. First weekly: Sun 22 Nov. First bi-weekly: Sun 22 Nov (covers 11–22 Nov), then every second Sunday from there: 6 Dec, 20 Dec, 3 Jan. First monthly: 1 Dec (covers 11–30 Nov).

## New tabs

**Check-ins** — one row per check-in: date, question asked, Sumit's answer (verbatim, short), tomorrow's one thing. Blank row = skipped.

**Reviews** — one row per review, all levels in one tab: level, period start, period end, created at, numbers block, what changed, patterns, one change for next period, last change done? (yes/no/unknown), did it help?, notes.

Numbers block for every level: avg cigs/day and worst day; total spend with Zomato/food delivery and tobacco split out; avg sleep window; avg steps; study sessions done; days with no data.

## Daily check-in (2 minutes)

The agent reads today's Events, picks **the single most off thing**, and asks at most three questions:

1. The why: "5 cigs by 5 pm — what set them off?"
2. One optional follow-up if the answer is vague.
3. "One thing for tomorrow?"

If Sumit says "I don't know" or skips, log it as skipped and move on. No guilt, no lecture, no repeat asking.

## Agent prompt — shared core

Use this block for every review level, then add the level-specific line.

> You are reviewing Sumit's Starting Again tracker for the period [START] to [END]. Read the Events tab for the whole period and the lower-level reviews listed for this level. Rules: blank means unknown, never zero. Treat patterns as correlations and name exceptions. Be blunt and specific, no motivational padding. Output exactly: (1) numbers block, (2) what changed versus the previous period of this level, with numbers, (3) up to three patterns you can actually see in the raw data, each with the evidence, (4) whether the previous period's one change was done and whether it helped, judged from data, (5) exactly one change for the next period, small and checkable. Use check-in answers as reasons only where they exist. Write the result as one new row in the Reviews tab.

## Level-specific lines

- **Daily:** Compare today with the last 7 days. One line on what helped, one on what hurt.
- **Weekly:** Compare with last week. Look for day-of-week effects (weekend vs office days).
- **Bi-weekly:** Ask whether the two weeks moved in the same direction or whether one week was an outlier.
- **Monthly:** Compare week to week inside the month. Is anything trending, not just fluctuating?
- **Quarterly / half-yearly / yearly:** Look for slow trends the monthlies cannot see: weight direction, baseline cig level, spending baseline, study consistency. State whether the one-change loop is actually working.

## Observed so far (11–21 Nov)

- Days with ≤6 h sleep window averaged ~8.5 cigarettes; days with ≥7 h averaged ~6. Exceptions: 14–16 Nov were low-sleep days with 4–6 cigarettes. Correlation only.
- Study Sessions tab is empty: the study habit has no data yet.
