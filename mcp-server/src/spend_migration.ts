import type { FirestoreEventDoc } from './firestore.ts';
import { normalizeEventInput } from './mcp.ts';
import { effectiveEvents } from './stats.ts';

/**
 * One-time move of old spend rows to the spend system (DECISIONS.md #77, docs/SPEND_SYSTEM.md §4.5).
 * Every old spend row becomes one fix_event call: void the row, write 1+ replacement rows.
 * Label rules here handle renames; splits and anything the label can't decide come from an
 * overrides file keyed by event id. Rows nothing can decide are reported, not migrated.
 */

/** Replacement row in log_events input shape (snake_case). */
export interface NewSpendRow {
  amount_inr: number;
  category: string;
  channel?: string | null;
  merchant?: string | null;
  place?: string | null;
  bucket?: string | null;
  label?: string | null;
  note?: string | null;
}

/** Per-row decision from the overrides file. `rows` replaces the label rules for that id. */
export interface Override {
  rows?: Array<Partial<NewSpendRow> & { amount_inr: number; category: string }>;
  /** Shallow patch on the rule result (single-row only), e.g. { "place": "dewas_home" }. */
  patch?: Partial<NewSpendRow>;
  /** Keep the row exactly as is: no migration call. */
  skip?: boolean;
  why?: string;
}

export interface FixCall {
  request_id: string;
  target_id: string;
  reason: string;
  replacements: Array<Record<string, unknown>>;
}

export interface PlanLine {
  id: string;
  date: string;
  amount: number | null;
  oldCategory: string | null;
  label: string | null;
  rows: NewSpendRow[];
  how: 'rule' | 'override' | 'review';
  why: string;
}

const has = (s: string, re: RegExp) => re.test(s);

/** Merchant names, spelled one way. Only the name is taken from the label, never the category. */
const MERCHANTS: Array<[RegExp, string, string | null]> = [
  [/zepto/i, 'Zepto', 'quick_commerce'],
  [/blinkit|blink commerce/i, 'Blinkit', 'quick_commerce'],
  [/instamart/i, 'Instamart', 'quick_commerce'],
  [/flipkart minutes/i, 'Flipkart Minutes', 'quick_commerce'],
  [/swiggy/i, 'Swiggy', 'food_delivery'],
  [/zomato/i, 'Zomato', 'food_delivery'],
  [/faasos|ctrlx/i, 'Faasos', 'food_delivery'],
  [/domino/i, "Domino's", 'food_delivery'],
  [/rapido/i, 'Rapido', 'ride_app'],
  [/\buber\b/i, 'Uber', 'ride_app'],
  [/cityflo/i, 'Cityflo', 'online'],
  [/chalo/i, 'Chalo', 'online'],
  [/google play/i, 'Google Play', 'online'],
  [/claude/i, 'Anthropic', 'online'],
  [/airtel/i, 'Airtel', 'bill_pay'],
  [/dreamplug/i, 'CRED', 'bill_pay'],
  [/apollo/i, 'Apollo Pharmacy', null],
];

export function merchantOf(text: string): { merchant: string | null; channel: string | null } {
  for (const [re, merchant, channel] of MERCHANTS) {
    if (re.test(text)) return { merchant, channel };
  }
  return { merchant: null, channel: null };
}

const SNACK = /snack|vada pav|pani ?puri|sev puri|bhel|poha|chi[wv]da|samosa|bhaji|maska|bun|frooti|drink|lahori|jeera|zeera/i;

/**
 * Label rules (§4.5). Returns the new rows, or a reason the row needs a human decision.
 * Channel/merchant come from the label only for the apps in MERCHANTS.
 */
export function mapByRule(e: FirestoreEventDoc): { rows: NewSpendRow[] } | { review: string } {
  const amount = e.amountInr;
  if (amount == null) return { review: 'no amount' };
  const text = `${e.label ?? ''} ${e.note ?? ''}`;
  const { merchant, channel } = merchantOf(e.label ?? '');
  const one = (category: string, extra: Partial<NewSpendRow> = {}) => ({
    rows: [{ amount_inr: amount, category, merchant, channel, ...extra }],
  });
  const old = (e.category ?? '').trim().toLowerCase();

  switch (old) {
    case 'tobacco':
    case 'cigarettes':
    case 'smoking':
      return one('tobacco');
    case 'tea':
      return one('food.tea_coffee');
    case 'drinks':
      return one('food.snacks_drinks');
    case 'groceries':
      return one('food.groceries');
    case 'alcohol':
      return one('alcohol');
    case 'personal care':
    case 'personal_care':
      return one('personal_care');
    case 'health':
      return one('health.medicines');
    case 'outing':
      return one('outings');
    case 'subscription':
      return one('subscriptions');
    case 'home_repair':
      return one('home.repairs');
    case 'food':
    case 'food_out': {
      if (merchant === 'Zomato' || merchant === 'Swiggy') return one('food.delivery_meal');
      if (has(text, /coffee|\btea\b/i)) return one('food.tea_coffee');
      if (has(e.label ?? '', SNACK)) return one('food.snacks_drinks');
      return one('food.eating_out');
    }
    case 'delivery':
    case 'food_delivery':
      if (merchant && channel === 'quick_commerce') return { review: 'basket from a quick-commerce app: needs a split' };
      return one('food.delivery_meal', { channel: channel ?? 'food_delivery' });
    case 'quick_commerce':
      return { review: 'basket: split by item prices, or mixed' };
    case 'transport': {
      const label = e.label ?? '';
      const ride = /\bauto\b|rapido|uber|\bride\b|scooty|bike|cab/i;
      if (has(label, /ticket/i) && has(label, /metro|train|bus/i)) return one('transport.public');
      if (has(label, /cityflo|chalo/i)) return one('transport.public');
      if (has(label, /\btrain\b/i) && has(label, ride)) {
        return { review: 'mixes public transport and a ride: split' };
      }
      if (has(label, /metro|local train|\btrain\b/i) && !has(label, ride)) return one('transport.public');
      return one('transport.ride');
    }
    case 'bills':
      if (has(text, /airtel|postpaid|phone|mobile|recharge/i)) return one('bills.phone');
      if (has(text, /electric/i)) {
        if (has(text, /thane/i)) return one('bills.electricity', { place: 'thane_room' });
        if (has(text, /dewas/i)) return one('bills.electricity', { place: 'dewas_home' });
        return { review: 'electricity bill: which home (thane_room or dewas_home)?' };
      }
      return { review: 'bill type unknown' };
    case 'one_off':
      return { review: 'one_off: pick the category by what it was' };
    default:
      return { review: `unknown old category "${old}"` };
  }
}

const r2 = (n: number) => Math.round(n * 100) / 100;

/** Builds the migration plan. Pure: no network, no writes. */
export function buildMigrationPlan(
  allEvents: FirestoreEventDoc[],
  overrides: Record<string, Override>,
  nowIso: string,
): { calls: FixCall[]; lines: PlanLine[]; errors: string[] } {
  const spends = effectiveEvents(allEvents)
    .filter((e) => e.type === 'spend')
    .filter((e) => !e.bucket) // already on the spend system
    .sort((a, b) => `${a.date} ${a.time ?? '99:99'} ${a.id}`.localeCompare(`${b.date} ${b.time ?? '99:99'} ${b.id}`));

  const calls: FixCall[] = [];
  const lines: PlanLine[] = [];
  const errors: string[] = [];
  const requestIds = new Set<string>();

  for (const e of spends) {
    const ov = overrides[e.id];
    const base = {
      id: e.id,
      date: e.date,
      amount: e.amountInr ?? null,
      oldCategory: e.category ?? null,
      label: e.label ?? null,
    };
    if (ov?.skip) {
      lines.push({ ...base, rows: [], how: 'override', why: `skip: ${ov.why ?? ''}` });
      continue;
    }
    let rows: NewSpendRow[];
    let how: PlanLine['how'];
    let why: string;
    if (ov?.rows?.length) {
      rows = ov.rows.map((r) => ({ ...r }));
      how = 'override';
      why = ov.why ?? 'split';
    } else {
      const res = mapByRule(e);
      if ('review' in res) {
        lines.push({ ...base, rows: [], how: 'review', why: res.review });
        continue;
      }
      rows = res.rows.map((r) => ({ ...r, ...(ov?.patch ?? {}) }));
      how = ov?.patch ? 'override' : 'rule';
      why = ov?.why ?? 'label rule';
    }

    const sum = r2(rows.reduce((s, r) => s + r.amount_inr, 0));
    if (e.amountInr != null && Math.abs(sum - e.amountInr) > 0.01) {
      const msg = `new rows add up to ₹${sum}, old row is ₹${e.amountInr}`;
      errors.push(`${e.id}: ${msg}`);
      lines.push({ ...base, rows: [], how: 'review', why: msg });
      continue;
    }

    const split = rows.length > 1;
    const requestId = `mig-${e.id}`.slice(0, 64);
    if (requestIds.has(requestId)) {
      errors.push(`${e.id}: request id ${requestId} clashes with another row`);
      continue;
    }
    requestIds.add(requestId);

    const replacements = rows.map((r, i) => {
      const note = split
        ? [e.note, `Split from ${e.id} (₹${e.amountInr}) by the spend migration.`].filter(Boolean).join(' ')
        : (e.note ?? null);
      const rep: Record<string, unknown> = {
        id: split ? `${e.id}-m${i + 1}` : `${e.id}-m`,
        date: e.date,
        time: e.time ?? null,
        type: 'spend',
        amount_inr: r.amount_inr,
        category: r.category,
        label: r.label ?? e.label ?? null,
        note: r.note ?? (note ? note.slice(0, 1000) : null),
        approx: Boolean(e.approx),
        source: e.source,
        ...(r.channel ? { channel: r.channel } : {}),
        ...(r.merchant ? { merchant: r.merchant } : {}),
        ...(r.place ? { place: r.place } : {}),
        ...(r.bucket ? { bucket: r.bucket } : {}),
        ...(split ? { order_ref: e.id.slice(0, 64), order_total_inr: e.amountInr } : {}),
      };
      return rep;
    });

    // Same checks the live worker runs.
    let bad: string | null = null;
    replacements.forEach((rep, i) => {
      const { error } = normalizeEventInput(
        rep as Parameters<typeof normalizeEventInput>[0],
        requestId,
        i,
        nowIso,
      );
      if (error) {
        errors.push(`${e.id}: ${error}`);
        bad = error;
      }
    });
    if (bad) {
      lines.push({ ...base, rows: [], how: 'review', why: bad });
      continue;
    }

    calls.push({
      request_id: requestId,
      target_id: e.id,
      reason: 'Spend system migration (DECISIONS.md #77)',
      replacements,
    });
    lines.push({ ...base, rows, how, why });
  }

  for (const id of Object.keys(overrides)) {
    if (!spends.some((e) => e.id === id)) errors.push(`override ${id}: no such live spend row`);
  }
  return { calls, lines, errors };
}

/** Markdown table for the owner to review before anything is applied. */
export function planToMarkdown(lines: PlanLine[], errors: string[]): string {
  const cell = (s: unknown) => String(s ?? '').replace(/\|/g, '/').replace(/\n/g, ' ');
  const review = lines.filter((l) => l.how === 'review');
  const splits = lines.filter((l) => l.rows.length > 1);
  const out: string[] = [
    '# Spend migration plan (review before apply)',
    '',
    `Rows: ${lines.length}. To migrate: ${lines.filter((l) => l.rows.length).length} (${splits.length} split). Need a decision: ${review.length}. Errors: ${errors.length}.`,
    '',
  ];
  if (errors.length) out.push('## Errors', '', ...errors.map((e) => `- ${e}`), '');
  if (review.length) {
    out.push('## Need a decision (not migrated until decided)', '', '| id | date | ₹ | old | label | why |', '| --- | --- | --- | --- | --- | --- |');
    for (const l of review) out.push(`| ${l.id} | ${l.date} | ${l.amount} | ${cell(l.oldCategory)} | ${cell(l.label).slice(0, 70)} | ${cell(l.why)} |`);
    out.push('');
  }
  out.push('## All rows', '', '| date | ₹ | old | → new (₹ category · channel · merchant · place) | label | how |', '| --- | --- | --- | --- | --- | --- |');
  for (const l of lines) {
    const to = l.rows.length
      ? l.rows.map((r) => [`₹${r.amount_inr} ${r.category}`, r.channel, r.merchant, r.place].filter(Boolean).join(' · ')).join('<br>')
      : '—';
    out.push(`| ${l.date} | ${l.amount} | ${cell(l.oldCategory)} | ${to} | ${cell(l.label).slice(0, 60)} | ${l.how}${l.how !== 'rule' ? `: ${cell(l.why)}` : ''} |`);
  }
  return out.join('\n') + '\n';
}
