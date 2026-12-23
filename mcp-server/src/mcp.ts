import type {
  FirestoreCommitmentDoc,
  FirestoreEventDoc,
  FirestoreJournalDoc,
  FirestorePrincipleDoc,
  FirestoreProfileFactDoc,
  FirestoreProfileSummaryDoc,
  FirestoreProjectDoc,
  FirestoreReviewDoc,
  FirestoreUserProfileDoc,
} from './firestore.ts';
import {
  FACT_CONFIDENCES,
  FACT_KINDS,
  FACT_SECTIONS,
  FACT_STATUSES,
  JOURNAL_INPUTS,
  PROPOSED_EVENT_STATUSES,
  REVIEW_LEVELS,
  SERVER_INSTRUCTIONS,
  YAP_LISTENER_PROMPT,
  buildDailyReviewPrompt,
  buildYapContext,
  normalizeFactStatusUpdate,
  normalizeJournalArgs,
  normalizePrincipleArgs,
  normalizeProposeFactArgs,
  normalizeReviewArgs,
  queryReviews,
} from './reflect.ts';
import {
  BUCKETS,
  CHANNELS,
  PLACES,
  PURPOSES,
  TRANSFER_CATEGORIES,
  defaultBucket,
  spendCategoryList,
  topCategory,
} from './spend.ts';
import {
  buildBrief,
  buildWorkSummary,
  dateRangeEnding,
  effectiveEvents,
  formatEventSummary,
  istToday,
} from './stats.ts';

export const ALLOWED_TYPES = new Set([
  'sleep',
  'nap',
  'wake',
  'weight',
  'cigarette',
  'tea',
  'coffee',
  'water_ml',
  'meal',
  'snack',
  'supplement',
  'bus_board',
  'bus_arrive',
  'exercise',
  'steps',
  'work',
  'study',
  'spend',
  'energy',
  'mood',
  'activity',
  'note',
  'void',
  // Added 2026-12-02 (sheet parity + daily check-in)
  'drink',
  'commute',
  'cd',
  'screen_time',
  'job_action',
  // Added 2026-12-07 (spend system #76): money that is not spend
  'transfer',
  // Added 2026-12-22: door-to-door commute points
  'depart',
  'reach',
]);

/** Types that carry `amount_inr`. */
const MONEY_TYPES = new Set(['spend', 'transfer']);

/** Allowed values for the optional cigarette `trigger` field. */
export const CIG_TRIGGERS = new Set([
  'tea',
  'food',
  'stress',
  'bored',
  'social',
  'commute',
  'habit',
  'other',
]);

export const WORK_CATEGORIES = new Set([
  'feature',
  'bugfix',
  'refactor',
  'review',
  'deploy',
  'meeting',
  'research',
  'ops',
  'other',
]);

export const PROJECT_KINDS = new Set(['office', 'personal']);
export const PROJECT_STATUSES = new Set(['active', 'paused', 'shipped']);

export interface TrackerBackend {
  getUserProfile(uid: string): Promise<FirestoreUserProfileDoc | null>;
  listEvents(uid: string): Promise<FirestoreEventDoc[]>;
  listEventsSince?(uid: string, sinceDate: string): Promise<FirestoreEventDoc[]>;
  listEventsByTypes?(uid: string, types: string[]): Promise<FirestoreEventDoc[]>;
  listEventsByPayRefs?(uid: string, payRefs: string[]): Promise<FirestoreEventDoc[]>;
  createEventsIdempotent(
    uid: string,
    events: FirestoreEventDoc[],
  ): Promise<{ added: string[]; skipped: string[] }>;
  listCommitments(uid: string): Promise<FirestoreCommitmentDoc[]>;
  saveCommitment(uid: string, c: FirestoreCommitmentDoc): Promise<void>;
  listProjects(uid: string): Promise<FirestoreProjectDoc[]>;
  saveProject(uid: string, p: FirestoreProjectDoc): Promise<void>;
  listJournals(uid: string): Promise<FirestoreJournalDoc[]>;
  saveJournal(uid: string, j: FirestoreJournalDoc): Promise<void>;
  listReviews(uid: string): Promise<FirestoreReviewDoc[]>;
  saveReview(uid: string, r: FirestoreReviewDoc): Promise<void>;
  listProfileFacts(uid: string): Promise<FirestoreProfileFactDoc[]>;
  saveProfileFact(uid: string, f: FirestoreProfileFactDoc): Promise<void>;
  listPrinciples(uid: string): Promise<FirestorePrincipleDoc[]>;
  savePrinciple(uid: string, p: FirestorePrincipleDoc): Promise<void>;
  getProfileSummary(uid: string): Promise<FirestoreProfileSummaryDoc | null>;
  saveProfileSummary(uid: string, s: FirestoreProfileSummaryDoc): Promise<void>;
}

interface RawEventInput {
  id?: string;
  date?: string;
  time?: string | null;
  end_time?: string | null;
  endTime?: string | null;
  type?: string;
  qty?: number | null;
  unit?: string | null;
  label?: string | null;
  amount_inr?: number | null;
  amountInr?: number | null;
  category?: string | null;
  approx?: boolean;
  source?: string;
  note?: string | null;
  trigger?: string | null;
  channel?: string | null;
  merchant?: string | null;
  bucket?: string | null;
  order_ref?: string | null;
  orderRef?: string | null;
  pay_ref?: string | null;
  payRef?: string | null;
  place?: string | null;
  purpose?: string | null;
  /** Input only: the full charge the rows sharing `order_ref` must add up to. */
  order_total_inr?: number | null;
}

const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;
const TIME_RE = /^\d{2}:\d{2}$/;

export function normalizeEventInput(
  raw: RawEventInput,
  requestId: string,
  index: number,
  nowIso: string,
): { event?: FirestoreEventDoc; error?: string } {
  const type = String(raw.type ?? '').trim();
  if (!ALLOWED_TYPES.has(type)) {
    return { error: `events[${index}]: unsupported type "${type}"` };
  }
  const date = String(raw.date ?? '').trim();
  if (!DATE_RE.test(date)) {
    return { error: `events[${index}]: date must be yyyy-MM-dd` };
  }
  const time = raw.time ? String(raw.time).trim() : null;
  if (time && !TIME_RE.test(time)) {
    return { error: `events[${index}]: time must be HH:mm` };
  }
  const endTimeRaw = raw.end_time ?? raw.endTime;
  const endTime = endTimeRaw ? String(endTimeRaw).trim() : null;
  if (endTime && !TIME_RE.test(endTime)) {
    return { error: `events[${index}]: end_time must be HH:mm` };
  }
  const amount = raw.amount_inr ?? raw.amountInr ?? null;
  if (amount !== null && !MONEY_TYPES.has(type)) {
    return {
      error: `events[${index}]: amount_inr is only allowed on spend and transfer events (separate consumption and payment into two rows)`,
    };
  }
  if (type === 'depart' || type === 'reach') {
    if (!time || !/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(time) || typeof raw.label !== 'string' || !raw.label.trim()) {
      return { error: `events[${index}]: ${type} requires a time and place label` };
    }
    if (endTimeRaw != null || raw.qty != null) {
      return { error: `events[${index}]: ${type} cannot have end_time or qty` };
    }
  }
  const money = normalizeMoneyFields(raw, type, index);
  if (money.error) return { error: money.error };
  const triggerRaw = raw.trigger ? String(raw.trigger).trim().toLowerCase() : null;
  if (triggerRaw && type !== 'cigarette') {
    return { error: `events[${index}]: trigger is only allowed on cigarette events` };
  }
  if (triggerRaw && !CIG_TRIGGERS.has(triggerRaw)) {
    return {
      error: `events[${index}]: trigger must be one of ${Array.from(CIG_TRIGGERS).join(', ')}`,
    };
  }
  const workCategory = type === 'work' ? cleanKey(raw.category) : null;
  if (type === 'work' && workCategory && !WORK_CATEGORIES.has(workCategory)) {
    return {
      error: `events[${index}]: work category must be one of ${Array.from(WORK_CATEGORIES).join(', ')}`,
    };
  }
  const safeReq = requestId.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 64);
  const id = raw.id?.trim() || `mcp_${safeReq}_${index}`;
  return {
    event: {
      id,
      date,
      time,
      endTime,
      type,
      qty: typeof raw.qty === 'number' ? raw.qty : null,
      unit: raw.unit ?? null,
      label: raw.label ?? null,
      amountInr: typeof amount === 'number' ? amount : null,
      category: MONEY_TYPES.has(type)
        ? money.category
        : type === 'work'
          ? workCategory
          : (raw.category ?? null),
      approx: Boolean(raw.approx),
      source: (raw.source ?? 'mcp').slice(0, 64) || 'mcp',
      note: raw.note ?? null,
      ...(triggerRaw ? { trigger: triggerRaw } : {}),
      ...money.fields,
      requestId,
      createdAt: nowIso,
    },
  };
}

function cleanStr(v: unknown, max = 64): string | null {
  if (v === null || v === undefined) return null;
  const s = String(v).trim();
  return s ? s.slice(0, max) : null;
}

function cleanKey(v: unknown): string | null {
  const s = cleanStr(v);
  return s ? s.toLowerCase() : null;
}

/**
 * Spend-system fields (docs/SPEND_SYSTEM.md §4). Spend rows need a category from the fixed
 * list; transfer rows need a transfer category. Other types may not carry these fields.
 */
function normalizeMoneyFields(
  raw: RawEventInput,
  type: string,
  index: number,
): { error?: string; category: string | null; fields: Partial<FirestoreEventDoc> } {
  const at = `events[${index}]`;
  const fail = (error: string) => ({ error, category: null, fields: {} });
  const category = cleanKey(raw.category);
  const channel = cleanKey(raw.channel);
  const merchant = cleanStr(raw.merchant);
  const bucket = cleanKey(raw.bucket);
  const orderRef = cleanStr(raw.order_ref ?? raw.orderRef);
  const payRef = cleanStr(raw.pay_ref ?? raw.payRef);
  const place = cleanKey(raw.place);
  const purpose = cleanKey(raw.purpose);
  const orderTotal = raw.order_total_inr ?? null;

  if (!MONEY_TYPES.has(type)) {
    const extra = { channel, merchant, bucket, order_ref: orderRef, pay_ref: payRef, place, purpose };
    const used = Object.entries(extra).filter(([, v]) => v !== null).map(([k]) => k);
    if (orderTotal !== null) used.push('order_total_inr');
    if (used.length) return fail(`${at}: ${used.join(', ')} only allowed on spend or transfer events`);
    return { category: null, fields: {} };
  }

  if (type === 'transfer') {
    if (!category || !TRANSFER_CATEGORIES.has(category)) {
      return fail(
        `${at}: transfer category must be one of ${Array.from(TRANSFER_CATEGORIES).join(', ')}`,
      );
    }
    const used = Object.entries({ channel, bucket, order_ref: orderRef, place, purpose })
      .filter(([, v]) => v !== null)
      .map(([k]) => k);
    if (orderTotal !== null) used.push('order_total_inr');
    if (used.length) return fail(`${at}: ${used.join(', ')} only allowed on spend events`);
    return {
      category,
      fields: { ...(merchant ? { merchant } : {}), ...(payRef ? { payRef } : {}) },
    };
  }

  // spend
  if (!category) {
    return fail(`${at}: spend needs a category, e.g. food.tea_coffee, tobacco, transport.ride`);
  }
  const defBucket = defaultBucket(category);
  if (!defBucket) {
    return fail(
      `${at}: unknown spend category "${category}". Allowed: ${spendCategoryList().join(', ')}`,
    );
  }
  if (category === 'other' && !cleanStr(raw.note, 1000)) {
    return fail(`${at}: category "other" needs a note saying what it was`);
  }
  if (channel && !CHANNELS.has(channel)) {
    return fail(
      `${at}: channel must be one of ${Array.from(CHANNELS).join(', ')} (leave blank for a shop)`,
    );
  }
  if (bucket && !BUCKETS.has(bucket as never)) {
    return fail(`${at}: bucket must be one of ${Array.from(BUCKETS).join(', ')}`);
  }
  if (place) {
    const top = topCategory(category);
    if (top !== 'housing' && top !== 'bills') {
      return fail(`${at}: place is only allowed on housing and bills`);
    }
    if (!PLACES.has(place)) {
      return fail(`${at}: place must be one of ${Array.from(PLACES).join(', ')}`);
    }
  }
  if (purpose) {
    if (topCategory(category) !== 'transport') {
      return fail(`${at}: purpose is only allowed on transport spend`);
    }
    if (!PURPOSES.has(purpose)) {
      return fail(`${at}: purpose must be one of ${Array.from(PURPOSES).join(', ')}`);
    }
  }
  if (orderTotal !== null) {
    if (typeof orderTotal !== 'number' || orderTotal < 0) {
      return fail(`${at}: order_total_inr must be a positive number`);
    }
    if (!orderRef) return fail(`${at}: order_total_inr needs an order_ref`);
  }
  return {
    category,
    fields: {
      bucket: bucket ?? defBucket,
      ...(channel ? { channel } : {}),
      ...(merchant ? { merchant } : {}),
      ...(orderRef ? { orderRef } : {}),
      ...(payRef ? { payRef } : {}),
      ...(place ? { place } : {}),
      ...(purpose ? { purpose } : {}),
    },
  };
}

/**
 * Checks across the rows of one call (docs/SPEND_SYSTEM.md §4.4):
 * rows sharing an order_ref add up to order_total_inr, and no pay_ref is logged twice.
 */
async function checkMoneyBatch(
  rows: FirestoreEventDoc[],
  raws: RawEventInput[],
  uid: string,
  backend: TrackerBackend,
  ignoreIds: Set<string>,
): Promise<string | null> {
  const orders = new Map<string, { sum: number; totals: Set<number> }>();
  rows.forEach((e, i) => {
    if (!e.orderRef) return;
    const o = orders.get(e.orderRef) ?? { sum: 0, totals: new Set<number>() };
    o.sum += e.amountInr ?? 0;
    const t = raws[i]?.order_total_inr;
    if (typeof t === 'number') o.totals.add(t);
    orders.set(e.orderRef, o);
  });
  for (const [ref, o] of orders) {
    if (o.totals.size > 1) {
      return `order_ref ${ref}: rows give different order_total_inr values`;
    }
    const [total] = [...o.totals];
    if (total !== undefined && Math.abs(o.sum - total) > 0.01) {
      return `order_ref ${ref}: rows add up to ₹${Math.round(o.sum * 100) / 100}, but order_total_inr is ₹${total}. Add the missing rows (fees, tips) or fix the amounts.`;
    }
  }

  const payRefs = new Set(rows.map((e) => e.payRef).filter((v): v is string => !!v));
  if (payRefs.size === 0) return null;
  const ids = new Set(rows.map((e) => e.id));
  const rawStored = backend.listEventsByPayRefs
    ? await backend.listEventsByPayRefs(uid, Array.from(payRefs))
    : await backend.listEvents(uid);
  const stored = effectiveEvents(rawStored);
  for (const e of stored) {
    if (e.payRef && payRefs.has(e.payRef) && !ids.has(e.id) && !ignoreIds.has(e.id)) {
      return `pay_ref ${e.payRef} is already logged (event ${e.id}, ${e.date}). Duplicate alert? If it is a correction, use fix_event.`;
    }
  }
  return null;
}

function addDaysYmd(date: string, delta: number): string {
  const [y, m, d] = date.split('-').map(Number);
  return new Date(Date.UTC(y, m - 1, d + delta)).toISOString().slice(0, 10);
}

function mergeEventsById(
  a: FirestoreEventDoc[],
  b: FirestoreEventDoc[],
): FirestoreEventDoc[] {
  const byId = new Map<string, FirestoreEventDoc>();
  for (const e of a) byId.set(e.id, e);
  for (const e of b) byId.set(e.id, e);
  return Array.from(byId.values());
}

const TOOLS = [
  {
    name: 'log_events',
    description:
      'Call once, at the end, after reading back a short recap and getting his ok. Log one or more structured events from the user conversation. Separate activity and spend rows (amount_inr only on spend/transfer). Plans are never events. Missing fields stay null; mark guesses approx=true. Types: sleep (overnight night sleep only: time=bedtime, end_time=wake, qty=hours), nap (daytime sleep: date=nap date, time=start, end_time=wake, qty=hours; separate from night sleep), drink (non-tea/coffee drinks), depart/reach (door-to-door commute points: time = left/arrived, label = flat/office), commute (label=mode, e.g. rapido_car/bus/auto; pair with a spend row category=transport.ride or transport.public), cd (private; qty=1, no label), screen_time (qty=minutes, label=app), job_action (label=applied/called/interview/followup/offer, note=company), transfer (money that is not spend: to_person, own_account, cash_withdrawal, repayment, investment, emi, credit_card_payment, credit_card_cash_withdrawal). Spend: category from the fixed list; a charge covering several categories becomes one row per category with one order_ref (fees and tips get their own fees_tips row); only daily-burn rows have bucket flex.',
    inputSchema: {
      type: 'object',
      required: ['request_id', 'events'],
      properties: {
        request_id: {
          type: 'string',
          description: 'Unique idempotency key for this batch so retries never duplicate.',
        },
        events: {
          type: 'array',
          minItems: 1,
          maxItems: 50,
          items: {
            type: 'object',
            required: ['date', 'type'],
            properties: {
              id: { type: 'string' },
              date: { type: 'string', description: 'yyyy-MM-dd (IST)' },
              time: { type: ['string', 'null'], description: 'HH:mm (IST)' },
              end_time: { type: ['string', 'null'], description: 'HH:mm (IST)' },
              type: { type: 'string', enum: Array.from(ALLOWED_TYPES) },
              qty: { type: ['number', 'null'] },
              unit: { type: ['string', 'null'] },
              label: { type: ['string', 'null'] },
              amount_inr: {
                type: ['number', 'null'],
                description: 'Only on type="spend" or "transfer". What actually left the account.',
              },
              category: {
                type: ['string', 'null'],
                description: `spend: one of ${spendCategoryList().join(', ')} (other needs a note). transfer: one of ${Array.from(TRANSFER_CATEGORIES).join(', ')}. work: optional ${Array.from(WORK_CATEGORIES).join(', ')}.`,
              },
              channel: {
                type: ['string', 'null'],
                enum: [...Array.from(CHANNELS), null],
                description: 'spend only: how it was ordered. Leave null when bought at a shop.',
              },
              merchant: {
                type: ['string', 'null'],
                description: 'spend/transfer: who was paid, spelled the same way each time (e.g. Zepto, Rapido, Nagori Tea).',
              },
              bucket: {
                type: ['string', 'null'],
                enum: [...Array.from(BUCKETS), null],
                description: 'spend only: defaults from the category. Override only when the default is wrong.',
              },
              order_ref: {
                type: ['string', 'null'],
                description: 'spend only: shared by all rows split from one charge (items, fees, tips).',
              },
              order_total_inr: {
                type: ['number', 'null'],
                description: 'spend only, not stored: the full charge. Rows with this order_ref in this call must add up to it.',
              },
              pay_ref: {
                type: ['string', 'null'],
                description: 'spend/transfer: UPI ref or UTR. A pay_ref already logged is rejected (duplicate alert). Split rows share it and go in one call.',
              },
              place: {
                type: ['string', 'null'],
                enum: [...Array.from(PLACES), null],
                description: 'Only on housing.* and bills.* spend.',
              },
              purpose: {
                type: ['string', 'null'],
                enum: [...Array.from(PURPOSES), null],
                description: 'transport.* spend only: was this trip for the office?',
              },
              approx: { type: 'boolean' },
              source: { type: 'string' },
              note: { type: ['string', 'null'] },
              trigger: {
                type: ['string', 'null'],
                enum: [...Array.from(CIG_TRIGGERS), null],
                description: 'Only on type="cigarette": what set it off',
              },
            },
          },
        },
      },
    },
  },
  {
    name: 'fix_event',
    description:
      'Void an erroneous event by id and optionally replace it in one append-only step.',
    inputSchema: {
      type: 'object',
      required: ['request_id', 'target_id'],
      properties: {
        request_id: { type: 'string' },
        target_id: { type: 'string', description: 'ID of event to void' },
        reason: { type: 'string' },
        replacement: {
          type: 'object',
          description: 'Optional replacement event object (same schema as log_events item)',
        },
        replacements: {
          type: 'array',
          maxItems: 50,
          items: { type: 'object' },
          description:
            'Optional: several replacement events (e.g. one basket split into item, fee and tip rows). Use instead of replacement.',
        },
      },
    },
  },
  {
    name: 'get_brief',
    description:
      'Get compact pre-aggregated tracker stats, missing dates, quality flags, active commitments, and last 8 events. Always prefer this over reading raw logs.',
    inputSchema: {
      type: 'object',
      properties: {
        days: { type: 'integer', minimum: 1, maximum: 31, default: 7 },
        end_date: { type: 'string', description: 'yyyy-MM-dd (IST), defaults to today' },
      },
    },
  },
  {
    name: 'set_commitment',
    description:
      'Add, update or remove a standing commitment. The user can have zero or several; each stays active until removed. Pass id to update one; id + remove:true to remove it.',
    inputSchema: {
      type: 'object',
      properties: {
        id: {
          type: 'string',
          description: 'Existing commitment id to update or remove',
        },
        text: { type: 'string', description: 'Commitment text (required when creating)' },
        metric: { type: 'string' },
        target_count: { type: 'number' },
        remove: {
          type: 'boolean',
          description: 'Pass true with id to mark this commitment removed',
        },
        week_start: { type: 'string', description: 'yyyy-MM-dd (IST date it was set)' },
      },
    },
  },
  {
    name: 'upsert_project',
    description:
      'Create or update one project (or several via projects[]) in users/{uid}/projects. Stores live state (currentWork, nextStep, blockers, status) separately from completed work events.',
    inputSchema: {
      type: 'object',
      properties: {
        id: { type: 'string', description: 'Slug id, e.g. nse_app or starting_again' },
        name: { type: 'string', description: 'Display name (required when creating)' },
        kind: { type: 'string', enum: ['office', 'personal'] },
        status: { type: 'string', enum: ['active', 'paused', 'shipped'] },
        current_work: { type: ['string', 'null'] },
        currentWork: { type: ['string', 'null'] },
        next_step: { type: ['string', 'null'] },
        nextStep: { type: ['string', 'null'] },
        blockers: { type: ['string', 'null'] },
        links: { type: ['string', 'null'], description: 'Repo/docs links summary' },
        last_worked_date: { type: ['string', 'null'], description: 'yyyy-MM-dd (IST)' },
        lastWorkedDate: { type: ['string', 'null'], description: 'yyyy-MM-dd (IST)' },
        projects: {
          type: 'array',
          maxItems: 20,
          description: 'Optional batch of projects to register/update in one call.',
          items: { type: 'object' },
        },
      },
    },
  },
  {
    name: 'get_projects',
    description:
      'List the user’s registered apps/projects and what feature/step is currently active on each.',
    inputSchema: {
      type: 'object',
      properties: {
        status: { type: 'string', enum: ['active', 'paused', 'shipped'] },
        kind: { type: 'string', enum: ['office', 'personal'] },
      },
    },
  },
  {
    name: 'get_work_summary',
    description:
      'Get compact multi-month work summary (up to 365 days, default 180) grouped by project and month, plus current project states.',
    inputSchema: {
      type: 'object',
      properties: {
        days: { type: 'integer', minimum: 1, maximum: 365, default: 180 },
        end_date: { type: 'string', description: 'yyyy-MM-dd (IST), defaults to today' },
        project: { type: 'string', description: 'Optional project id/label filter' },
      },
    },
  },
  {
    name: 'get_yap_context',
    description:
      'Read once at the start of a yap or daily review. Returns today so far (zeros as 0, missing as null), yesterday’s plan, last 7 daily reviews (use get_reviews for higher review levels or older date ranges), open threads, last 3 yap summaries, confirmed profile facts (up to 60, anchor preferences/values/goals/limits prioritized, excluding proposed/retired), and all principles.',
    inputSchema: {
      type: 'object',
      properties: {
        date: {
          type: 'string',
          description: 'IST yyyy-MM-dd date the yap/review is about (defaults to IST today).',
        },
      },
    },
  },
  {
    name: 'save_journal',
    description:
      'Call once, at the end, after reading back a short summary/recap and getting his ok. Saves a text-only journal entry (no audio) and writes the companion cd marker event holding the journal id.',
    inputSchema: {
      type: 'object',
      required: ['date', 'summary'],
      properties: {
        request_id: { type: 'string', description: 'Unique idempotency key so retries never duplicate.' },
        id: { type: 'string', description: 'Optional existing journal id when editing.' },
        date: { type: 'string', description: 'yyyy-MM-dd IST day this yap is about (after midnight pre-sleep belongs to yesterday).' },
        started_at: { type: 'string', description: 'UTC ISO timestamp' },
        ended_at: { type: 'string', description: 'UTC ISO timestamp' },
        input: { type: 'string', enum: Array.from(JOURNAL_INPUTS) },
        app: { type: 'string', description: 'App name (e.g. claude, chatgpt, codex).' },
        transcript: {
          type: 'array',
          description: 'Text-only turns [{role, text, time?}]. No audio.',
          items: {
            type: 'object',
            required: ['role', 'text'],
            properties: {
              role: { type: 'string' },
              text: { type: 'string' },
              time: { type: ['string', 'null'] },
            },
          },
        },
        summary: { type: 'string', description: '3 to 5 lines, his words where possible.' },
        quotes: { type: 'array', items: { type: 'string' } },
        plan: {
          type: ['object', 'null'],
          properties: {
            when: { type: 'string' },
            then: { type: 'string' },
          },
        },
        mood: { type: ['number', 'null'], minimum: 1, maximum: 9 },
        topics: { type: 'array', items: { type: 'string' } },
        proposed_events: {
          type: 'array',
          description: 'Unlogged things mentioned during the yap.',
          items: {
            type: 'object',
            required: ['text'],
            properties: {
              text: { type: 'string' },
              status: { type: 'string', enum: Array.from(PROPOSED_EVENT_STATUSES) },
              event_id: { type: ['string', 'null'] },
            },
          },
        },
        lens: { type: ['string', 'null'] },
        note: { type: ['string', 'null'] },
      },
    },
  },
  {
    name: 'save_review',
    description:
      'Call once, at the end, after calling get_reviews for lower-level reviews + get_brief/get_yap_context for raw events and journals (and getting his ok). Saves or edits a review at any level (daily through yearly), keeping createdAt and updating editedAt.',
    inputSchema: {
      type: 'object',
      required: ['level', 'body', 'one_thing'],
      properties: {
        id: { type: 'string' },
        level: { type: 'string', enum: Array.from(REVIEW_LEVELS) },
        period: {
          type: 'object',
          properties: {
            start: { type: 'string', description: 'yyyy-MM-dd (IST)' },
            end: { type: 'string', description: 'yyyy-MM-dd (IST)' },
          },
        },
        period_start: { type: 'string', description: 'yyyy-MM-dd (IST)' },
        period_end: { type: 'string', description: 'yyyy-MM-dd (IST)' },
        body: { type: 'string' },
        one_thing: { type: 'string' },
        written_at: { type: ['string', 'null'] },
        written_by: { type: 'string' },
        has_journal: { type: 'boolean' },
        sections: {
          type: 'array',
          items: {
            type: 'object',
            required: ['label', 'text'],
            properties: {
              label: { type: 'string' },
              text: { type: 'string' },
            },
          },
        },
        numbers: { type: ['object', 'null'] },
        inputs: {
          type: 'object',
          properties: {
            event_count: { type: 'number' },
            journal_ids: { type: 'array', items: { type: 'string' } },
            lower_review_ids: { type: 'array', items: { type: 'string' } },
            note: { type: ['string', 'null'] },
          },
        },
        migrated_from_sheet: { type: 'boolean' },
        profile_summary: {
          type: 'string',
          description: 'Optional: during monthly reviews, rewrite profile/summary from confirmed facts only.',
        },
      },
    },
  },
  {
    name: 'get_reviews',
    description:
      'Read stored reviews across any level (daily through yearly), filtered by optional level and period overlap (from/to yyyy-MM-dd IST), newest first. Default limit 20. Read-only. Every review level (weekly, biweekly, monthly, quarterly, halfyearly, yearly) must call this to read lower-level reviews + prior reviews alongside get_brief/get_yap_context.',
    inputSchema: {
      type: 'object',
      properties: {
        level: {
          type: 'string',
          enum: Array.from(REVIEW_LEVELS),
          description: 'Optional review cadence filter.',
        },
        from: {
          type: 'string',
          description: 'Optional yyyy-MM-dd (IST) lower bound; matches reviews whose period_end >= from.',
        },
        to: {
          type: 'string',
          description: 'Optional yyyy-MM-dd (IST) upper bound; matches reviews whose period_start <= to.',
        },
        limit: {
          type: 'integer',
          minimum: 1,
          maximum: 100,
          default: 20,
          description: 'Max reviews returned newest first (default 20).',
        },
      },
    },
  },
  {
    name: 'get_profile',
    description:
      'Read Digital Sumit profile facts and summary. Defaults to confirmed facts only; pass status="proposed", "retired", or "all" when reviewing guesses or history.',
    inputSchema: {
      type: 'object',
      properties: {
        status: { type: 'string', enum: [...Array.from(FACT_STATUSES), 'all'] },
        section: { type: 'string', enum: Array.from(FACT_SECTIONS) },
        include_summary: { type: 'boolean', default: true },
      },
    },
  },
  {
    name: 'propose_profile_fact',
    description:
      'Propose a Digital Sumit profile fact. Agent guesses always start as status="proposed". Only user-stated corrections (kind="stated" with supersedes_id or confirmed_by_user=true) may save as confirmed.',
    inputSchema: {
      type: 'object',
      required: ['section', 'text'],
      properties: {
        id: { type: 'string' },
        section: { type: 'string', enum: Array.from(FACT_SECTIONS) },
        text: { type: 'string', description: 'One concise line.' },
        kind: { type: 'string', enum: Array.from(FACT_KINDS) },
        confidence: {
          type: ['string', 'null'],
          enum: [...Array.from(FACT_CONFIDENCES), null],
          description: 'Optional evidence confidence: high, medium, or low.',
        },
        note: {
          type: ['string', 'null'],
          description: 'Optional caveat or context (e.g. unverified end date, exceptions).',
        },
        source: {
          type: 'object',
          properties: {
            type: { type: 'string', enum: ['yap', 'review', 'chat', 'user'] },
            id: { type: ['string', 'null'] },
            date: { type: 'string', description: 'yyyy-MM-dd (IST)' },
            label: { type: ['string', 'null'] },
          },
        },
        source_type: { type: 'string', enum: ['yap', 'review', 'chat', 'user'] },
        source_id: { type: ['string', 'null'] },
        source_date: { type: 'string' },
        evidence: { type: 'array', items: { type: 'string' } },
        valid_from: { type: 'string' },
        supersedes_id: {
          type: 'string',
          description: 'Optional existing fact id corrected by Sumit; retires the old fact and links both.',
        },
        confirmed_by_user: {
          type: 'boolean',
          description: 'Only valid when kind="stated" and Sumit explicitly confirmed or corrected it.',
        },
      },
    },
  },
  {
    name: 'set_profile_fact_status',
    description:
      'Confirm or retire a Digital Sumit profile fact after Sumit explicitly answers yes/no/update.',
    inputSchema: {
      type: 'object',
      required: ['id', 'status'],
      properties: {
        id: { type: 'string' },
        status: { type: 'string', enum: ['confirmed', 'retired'] },
        retired_reason: { type: ['string', 'null'] },
        superseded_by: { type: ['string', 'null'] },
        text: { type: 'string', description: 'Optional updated wording if Sumit edited it while confirming.' },
      },
    },
  },
  {
    name: 'get_principles',
    description: 'Read Sumit’s principles page in full.',
    inputSchema: { type: 'object', properties: {} },
  },
  {
    name: 'add_principle',
    description:
      'Save a belief to Sumit’s principles page ONLY when he explicitly dictates it, kept word for word.',
    inputSchema: {
      type: 'object',
      required: ['text'],
      properties: {
        id: { type: 'string' },
        text: { type: 'string', description: 'Exact dictated words, never paraphrased.' },
        source: {
          type: 'object',
          properties: {
            type: { type: 'string', enum: ['yap', 'chat', 'user'] },
            id: { type: ['string', 'null'] },
            date: { type: 'string' },
          },
        },
        source_type: { type: 'string', enum: ['yap', 'chat', 'user'] },
        source_id: { type: ['string', 'null'] },
        source_date: { type: 'string' },
      },
    },
  },
];

export interface JsonRpcRequest {
  jsonrpc?: string;
  id?: string | number | null;
  method?: string;
  params?: Record<string, unknown>;
}

export async function handleMcpRpc(
  req: JsonRpcRequest,
  uid: string,
  backend: TrackerBackend,
  now = new Date(),
): Promise<Record<string, unknown> | null> {
  const id = req.id ?? null;
  const method = req.method ?? '';

  if (method === 'notifications/initialized') {
    return null;
  }

  if (method === 'ping') {
    return { jsonrpc: '2.0', id, result: {} };
  }

  if (method === 'initialize') {
    return {
      jsonrpc: '2.0',
      id,
      result: {
        protocolVersion: '2025-03-26',
        capabilities: { tools: { listChanged: false }, prompts: { listChanged: false } },
        serverInfo: { name: 'starting-again-mcp', version: '1.0.0' },
        instructions: SERVER_INSTRUCTIONS,
      },
    };
  }

  if (method === 'tools/list') {
    return { jsonrpc: '2.0', id, result: { tools: TOOLS } };
  }

  if (method === 'prompts/list') {
    return {
      jsonrpc: '2.0',
      id,
      result: {
        prompts: [
          {
            name: 'yap',
            description: 'End-of-day listener: load get_yap_context, follow his lead, recap, and save once via save_journal.',
            arguments: [
              {
                name: 'date',
                description: 'Optional yyyy-MM-dd IST date (defaults to today; pre-sleep post-midnight counts for yesterday).',
                required: false,
              },
            ],
          },
          {
            name: 'daily_review',
            description: 'Write yesterday’s daily review from events, journal, prior plan, and confirmed profile, then call save_review.',
            arguments: [
              {
                name: 'date',
                description: 'Optional yyyy-MM-dd IST date (defaults to yesterday).',
                required: false,
              },
            ],
          },
          {
            name: 'log_this_chat',
            description: 'Extract real events from this chat, preview, then log via log_events.',
          },
          {
            name: 'log_work',
            description: 'Log completed work events (by time + project) and update active project currentWork/nextStep.',
          },
          {
            name: 'import_known_work',
            description: 'Register your known apps/projects and backfill remembered past milestones with approx=true.',
          },
          {
            name: 'weekly_review',
            description:
              'Fetch get_brief, get_reviews (daily lower reviews + prior weekly), and get_yap_context for yaps, then save an honest review via save_review.',
          },
        ],
      },
    };
  }

  if (method === 'prompts/get') {
    const name = String(req.params?.name ?? '');
    const promptArgs = (req.params?.arguments ?? {}) as Record<string, unknown>;
    const argDate =
      typeof promptArgs.date === 'string' && DATE_RE.test(promptArgs.date.trim())
        ? promptArgs.date.trim()
        : undefined;
    const text =
      name === 'yap'
        ? argDate
          ? `${YAP_LISTENER_PROMPT}\n\nTarget date for get_yap_context: ${argDate}.`
          : YAP_LISTENER_PROMPT
        : name === 'daily_review'
          ? buildDailyReviewPrompt(argDate)
          : name === 'weekly_review'
            ? 'Call get_brief(days=7) for raw events + activeCommitments, call get_reviews(level="daily", from=..., to=...) to read every daily review in the week plus get_reviews(level="weekly", limit=2) for prior weekly context (and higher cadences read their lower levels via get_reviews), and call get_yap_context when yaps exist. Highlight patterns as correlations (never causes), call out missing_dates honestly without guilt, review each of activeCommitments, propose one optional change via set_commitment, and save via save_review(level="weekly").'
            : name === 'log_work'
              ? 'Call get_projects first to match existing project IDs. From our session/message, separate (1) COMPLETED work -> log_events (type="work", date yyyy-MM-dd IST, time HH:mm if known, label=projectId, category in feature|bugfix|refactor|review|deploy|meeting|research|ops|other, note=concise summary) and (2) ONGOING work / next step -> upsert_project (current_work, next_step). Preview 1 line each; after confirmation, save with a unique request_id. Never log plans as completed work events.'
              : name === 'import_known_work'
                ? 'Call get_projects and get_work_summary(days=365) first so nothing duplicates. Inspect what you remember from our workspace, git/repo context, or past chats about the user’s ~5 recurring apps/projects and past shipped milestones up to today. Propose a clear preview of upsert_project entries + approximate historical work events (type="work", approx=true when exact date/time is unknown, label=projectId, category, note). Ask for confirmation before writing.'
                : 'Scan our conversation for events that actually happened to the user (skip plans/hypotheticals). Preview 1 line per entry. After confirmation, call log_events with a unique request_id.';
    return {
      jsonrpc: '2.0',
      id,
      result: {
        messages: [{ role: 'user', content: { type: 'text', text } }],
      },
    };
  }

  if (method === 'tools/call') {
    const toolName = String(req.params?.name ?? '');
    const args = (req.params?.arguments ?? {}) as Record<string, unknown>;
    const nowIso = now.toISOString();

    try {
      if (toolName === 'log_events') {
        const requestId = String(args.request_id ?? '').trim();
        const rawList = Array.isArray(args.events) ? args.events : [];
        if (!requestId || rawList.length === 0) {
          return toolError(id, 'request_id and non-empty events[] are required.');
        }
        const normalized: FirestoreEventDoc[] = [];
        for (let i = 0; i < rawList.length; i++) {
          const { event, error } = normalizeEventInput(
            rawList[i] as RawEventInput,
            requestId,
            i,
            nowIso,
          );
          if (error || !event) return toolError(id, error ?? 'Invalid event');
          normalized.push(event);
        }
        const batchError = await checkMoneyBatch(
          normalized,
          rawList as RawEventInput[],
          uid,
          backend,
          new Set(),
        );
        if (batchError) return toolError(id, batchError);
        const res = await backend.createEventsIdempotent(uid, normalized);
        await bumpProjectsLastWorked(uid, backend, normalized, nowIso);
        const receipt = normalized.map((e) => ({
          id: e.id,
          date: e.date,
          time: e.time ?? null,
          type: e.type,
          summary: formatEventSummary(e),
          status: res.added.includes(e.id) ? 'added' : 'duplicate_skipped',
        }));
        return toolOk(id, { added: res.added.length, skipped: res.skipped.length, receipt });
      }

      if (toolName === 'fix_event') {
        const requestId = String(args.request_id ?? '').trim();
        const targetId = String(args.target_id ?? '').trim();
        if (!requestId || !targetId) {
          return toolError(id, 'request_id and target_id are required.');
        }
        const today = istToday(now);
        const voidDoc: FirestoreEventDoc = {
          id: `void_${requestId.replace(/[^a-zA-Z0-9_-]/g, '_').slice(0, 64)}`,
          date: today,
          time: null,
          endTime: null,
          type: 'void',
          qty: null,
          unit: null,
          label: targetId,
          amountInr: null,
          category: null,
          approx: false,
          source: 'mcp',
          note: args.reason ? String(args.reason) : 'Corrected via fix_event',
          requestId,
          createdAt: nowIso,
        };
        const toWrite: FirestoreEventDoc[] = [voidDoc];
        const rawReplacements: RawEventInput[] = Array.isArray(args.replacements)
          ? (args.replacements as RawEventInput[])
          : args.replacement && typeof args.replacement === 'object'
            ? [args.replacement as RawEventInput]
            : [];
        if (rawReplacements.length > 50) {
          return toolError(id, 'At most 50 replacements per fix_event.');
        }
        const replacements: FirestoreEventDoc[] = [];
        for (let i = 0; i < rawReplacements.length; i++) {
          const { event, error } = normalizeEventInput(rawReplacements[i], requestId, i, nowIso);
          if (error || !event) return toolError(id, error ?? 'Invalid replacement');
          replacements.push(event);
        }
        const batchError = await checkMoneyBatch(
          replacements,
          rawReplacements,
          uid,
          backend,
          new Set([targetId]),
        );
        if (batchError) return toolError(id, batchError);
        toWrite.push(...replacements);
        const res = await backend.createEventsIdempotent(uid, toWrite);
        await bumpProjectsLastWorked(uid, backend, replacements, nowIso);
        return toolOk(id, { voided: targetId, added: res.added, skipped: res.skipped });
      }

      if (toolName === 'get_brief') {
        const days = typeof args.days === 'number' ? args.days : 7;
        const endDate =
          typeof args.end_date === 'string' && DATE_RE.test(args.end_date)
            ? args.end_date
            : istToday(now);
        const clampedDays = Math.max(1, Math.min(31, days));
        const windowStart = dateRangeEnding(endDate, clampedDays)[0];
        const sinceDate = addDaysYmd(windowStart, -1);
        const [events, commitments, projects] = await Promise.all([
          backend.listEventsSince
            ? backend.listEventsSince(uid, sinceDate)
            : backend.listEvents(uid),
          backend.listCommitments(uid),
          backend.listProjects(uid),
        ]);
        const brief = buildBrief(events, commitments, days, endDate, 5, projects);
        return toolOk(id, brief);
      }

      if (toolName === 'set_commitment') {
        const existingList = await backend.listCommitments(uid);
        const targetId = typeof args.id === 'string' ? args.id.trim() : '';
        const remove = args.remove === true;

        if (remove) {
          if (!targetId) {
            return toolError(id, 'id is required when remove is true.');
          }
          const existing = existingList.find((c) => c.id === targetId);
          if (!existing) {
            return toolError(id, `No commitment with id ${targetId}`);
          }
          const doc: FirestoreCommitmentDoc = {
            ...existing,
            status: 'removed',
            updatedAt: nowIso,
            removedAt: nowIso,
          };
          await backend.saveCommitment(uid, doc);
          return toolOk(id, { saved: doc });
        }

        if (targetId) {
          const existing = existingList.find((c) => c.id === targetId);
          if (!existing) {
            return toolError(id, `No commitment with id ${targetId}`);
          }
          const nextText =
            args.text !== undefined
              ? String(args.text ?? '').trim()
              : existing.text;
          if (!nextText) {
            return toolError(id, 'text is required.');
          }
          const doc: FirestoreCommitmentDoc = {
            ...existing,
            text: nextText.slice(0, 500),
            metric:
              'metric' in args
                ? args.metric
                  ? String(args.metric).slice(0, 64)
                  : null
                : (existing.metric ?? null),
            targetCount:
              'target_count' in args
                ? typeof args.target_count === 'number'
                  ? args.target_count
                  : null
                : (existing.targetCount ?? null),
            status: 'active',
            updatedAt: nowIso,
            removedAt: null,
          };
          await backend.saveCommitment(uid, doc);
          return toolOk(id, { saved: doc });
        }

        const text = String(args.text ?? '').trim();
        if (!text) return toolError(id, 'text is required.');
        const weekStart =
          typeof args.week_start === 'string' && DATE_RE.test(args.week_start)
            ? args.week_start
            : istToday(now);
        const stamp = nowIso.slice(0, 19).replace(/[-:T]/g, '');
        const doc: FirestoreCommitmentDoc = {
          id: `c_${stamp}_${existingList.length + 1}`,
          weekStart,
          text: text.slice(0, 500),
          metric: args.metric ? String(args.metric).slice(0, 64) : null,
          targetCount:
            typeof args.target_count === 'number' ? args.target_count : null,
          status: 'active',
          createdAt: nowIso,
          updatedAt: nowIso,
        };
        await backend.saveCommitment(uid, doc);
        return toolOk(id, { saved: doc });
      }

      if (toolName === 'upsert_project') {
        const rawItems = Array.isArray(args.projects)
          ? (args.projects as Array<Record<string, unknown>>)
          : [args];
        if (rawItems.length === 0 || rawItems.length > 20) {
          return toolError(id, 'Provide 1 to 20 projects.');
        }
        const existingList = await backend.listProjects(uid);
        const byId = new Map(existingList.map((p) => [p.id, p]));
        const saved: FirestoreProjectDoc[] = [];

        for (let i = 0; i < rawItems.length; i++) {
          const item = rawItems[i];
          const normalized = normalizeProjectInput(item, i, byId, nowIso);
          if (normalized.error || !normalized.project) {
            return toolError(id, normalized.error ?? 'Invalid project');
          }
          await backend.saveProject(uid, normalized.project);
          byId.set(normalized.project.id, normalized.project);
          saved.push(normalized.project);
        }

        return toolOk(
          id,
          Array.isArray(args.projects) ? { saved } : { saved: saved[0] },
        );
      }

      if (toolName === 'get_projects') {
        const statusFilter = cleanKey(args.status);
        const kindFilter = cleanKey(args.kind);
        if (statusFilter && !PROJECT_STATUSES.has(statusFilter)) {
          return toolError(
            id,
            `status must be one of ${Array.from(PROJECT_STATUSES).join(', ')}`,
          );
        }
        if (kindFilter && !PROJECT_KINDS.has(kindFilter)) {
          return toolError(
            id,
            `kind must be one of ${Array.from(PROJECT_KINDS).join(', ')}`,
          );
        }
        const list = (await backend.listProjects(uid))
          .filter(
            (p) =>
              (!statusFilter || p.status === statusFilter) &&
              (!kindFilter || p.kind === kindFilter),
          )
          .sort((a, b) => (b.updatedAt ?? '').localeCompare(a.updatedAt ?? ''));
        return toolOk(id, { projects: list });
      }

      if (toolName === 'get_work_summary') {
        const days = typeof args.days === 'number' ? args.days : 180;
        const endDate =
          typeof args.end_date === 'string' && DATE_RE.test(args.end_date)
            ? args.end_date
            : istToday(now);
        const project = cleanStr(args.project);
        const [events, projects] = await Promise.all([
          backend.listEventsByTypes
            ? backend.listEventsByTypes(uid, ['work', 'void'])
            : backend.listEvents(uid),
          backend.listProjects(uid),
        ]);
        return toolOk(
          id,
          buildWorkSummary(events, projects, days, endDate, project),
        );
      }

      if (toolName === 'get_yap_context') {
        const targetDate =
          typeof args.date === 'string' && DATE_RE.test(args.date.trim())
            ? args.date.trim()
            : istToday(now);
        const sinceDate = addDaysYmd(targetDate, -13);
        const eventsPromise =
          backend.listEventsSince && backend.listEventsByTypes
            ? Promise.all([
                backend.listEventsSince(uid, sinceDate),
                backend.listEventsByTypes(uid, ['study', 'void']),
              ]).then(([recent, studyAndVoids]) =>
                mergeEventsById(recent, studyAndVoids),
              )
            : backend.listEvents(uid);
        const [
          events,
          journals,
          reviews,
          facts,
          principles,
          commitments,
          userProfile,
          profileSummary,
        ] = await Promise.all([
          eventsPromise,
          backend.listJournals(uid),
          backend.listReviews(uid),
          backend.listProfileFacts(uid),
          backend.listPrinciples(uid),
          backend.listCommitments(uid),
          backend.getUserProfile(uid),
          backend.getProfileSummary(uid),
        ]);
        return toolOk(
          id,
          buildYapContext({
            targetDate,
            now,
            events,
            journals,
            reviews,
            facts,
            principles,
            commitments,
            userProfile,
            profileSummary,
          }),
        );
      }

      if (toolName === 'save_journal') {
        const existing = await backend.listJournals(uid);
        const norm = normalizeJournalArgs(args, existing, nowIso);
        if (norm.error || !norm.journal) {
          return toolError(id, norm.error ?? 'Invalid journal entry');
        }
        const j = norm.journal;
        if (!norm.isDuplicate) {
          await backend.saveJournal(uid, j);
        }
        const cdId = j.cdEventId ?? `cd_${j.id}`;
        const cdEvent: FirestoreEventDoc = {
          id: cdId,
          date: j.date,
          time: null,
          endTime: null,
          type: 'cd',
          qty: 1,
          unit: null,
          label: j.id,
          amountInr: null,
          category: null,
          approx: false,
          source: j.app || 'mcp',
          note: null,
          requestId: j.requestId ?? cdId,
          createdAt: j.createdAt,
        };
        const cdRes = await backend.createEventsIdempotent(uid, [cdEvent]);
        return toolOk(id, {
          saved: j,
          cdEventId: cdId,
          cdEventAdded: cdRes.added.includes(cdId),
          deduplicated: Boolean(norm.isDuplicate),
        });
      }

      if (toolName === 'save_review') {
        const [existingReviews, journals] = await Promise.all([
          backend.listReviews(uid),
          backend.listJournals(uid),
        ]);
        const norm = normalizeReviewArgs(args, existingReviews, journals, nowIso);
        if (norm.error || !norm.review) {
          return toolError(id, norm.error ?? 'Invalid review');
        }
        const review = norm.review;
        await backend.saveReview(uid, review);

        let profileSummaryUpdated = false;
        const summaryText = cleanStr(
          args.profile_summary ?? args.profileSummary,
          10000,
        );
        if (summaryText) {
          const confirmed = (await backend.listProfileFacts(uid)).filter(
            (f) => f.status === 'confirmed',
          );
          await backend.saveProfileSummary(uid, {
            id: 'summary',
            text: summaryText,
            factCount: confirmed.length,
            factIds: confirmed.map((f) => f.id),
            updatedAt: nowIso,
            updatedBy: review.writtenBy,
          });
          profileSummaryUpdated = true;
        }
        return toolOk(id, {
          saved: review,
          ...(profileSummaryUpdated ? { profileSummaryUpdated: true } : {}),
        });
      }

      if (toolName === 'get_reviews') {
        const reviews = await backend.listReviews(uid);
        const q = queryReviews(reviews, args);
        if (q.error || !q.result) {
          return toolError(id, q.error ?? 'Invalid review query');
        }
        return toolOk(id, q.result);
      }

      if (toolName === 'get_profile') {
        const statusFilter = cleanKey(args.status) ?? 'confirmed';
        if (
          statusFilter !== 'all' &&
          !FACT_STATUSES.has(statusFilter as never)
        ) {
          return toolError(
            id,
            `status must be one of ${Array.from(FACT_STATUSES).join(', ')}, all`,
          );
        }
        const sectionFilter = cleanKey(args.section);
        if (sectionFilter && !FACT_SECTIONS.has(sectionFilter as never)) {
          return toolError(
            id,
            `section must be one of ${Array.from(FACT_SECTIONS).join(', ')}`,
          );
        }
        const includeSummary = args.include_summary !== false;
        const [allFacts, summary] = await Promise.all([
          backend.listProfileFacts(uid),
          includeSummary ? backend.getProfileSummary(uid) : Promise.resolve(null),
        ]);
        const counts = {
          confirmed: allFacts.filter((f) => f.status === 'confirmed').length,
          proposed: allFacts.filter((f) => f.status === 'proposed').length,
          retired: allFacts.filter((f) => f.status === 'retired').length,
        };
        const filtered = allFacts
          .filter(
            (f) =>
              (statusFilter === 'all' || f.status === statusFilter) &&
              (!sectionFilter || f.section === sectionFilter),
          )
          .sort((a, b) =>
            (b.lastSeenAt ?? b.confirmedAt ?? b.createdAt ?? '').localeCompare(
              a.lastSeenAt ?? a.confirmedAt ?? a.createdAt ?? '',
            ),
          );
        return toolOk(id, {
          ...(includeSummary ? { summary } : {}),
          facts: filtered,
          counts,
        });
      }

      if (toolName === 'propose_profile_fact') {
        const existing = await backend.listProfileFacts(uid);
        const norm = normalizeProposeFactArgs(args, existing, now);
        if (norm.error || !norm.fact) {
          return toolError(id, norm.error ?? 'Invalid profile fact');
        }
        if (!norm.skipWrite) {
          await backend.saveProfileFact(uid, norm.fact);
        }
        if (norm.superseded) {
          await backend.saveProfileFact(uid, norm.superseded);
        }
        return toolOk(id, {
          saved: norm.fact,
          ...(norm.superseded ? { retired: norm.superseded } : {}),
          ...(norm.deduplicated ? { deduplicated: true } : {}),
        });
      }

      if (toolName === 'set_profile_fact_status') {
        const existing = await backend.listProfileFacts(uid);
        const norm = normalizeFactStatusUpdate(args, existing, now);
        if (norm.error || !norm.fact) {
          return toolError(id, norm.error ?? 'Invalid status update');
        }
        await backend.saveProfileFact(uid, norm.fact);
        return toolOk(id, { saved: norm.fact });
      }

      if (toolName === 'get_principles') {
        const principles = (await backend.listPrinciples(uid)).sort((a, b) =>
          (a.createdAt ?? '').localeCompare(b.createdAt ?? ''),
        );
        return toolOk(id, { principles });
      }

      if (toolName === 'add_principle') {
        const existing = await backend.listPrinciples(uid);
        const norm = normalizePrincipleArgs(args, existing, now);
        if (norm.error || !norm.principle) {
          return toolError(id, norm.error ?? 'Invalid principle');
        }
        if (!norm.deduplicated) {
          await backend.savePrinciple(uid, norm.principle);
        }
        return toolOk(id, {
          saved: norm.principle,
          ...(norm.deduplicated ? { deduplicated: true } : {}),
        });
      }

      return toolError(id, `Unknown tool: ${toolName}`);
    } catch (err) {
      return toolError(
        id,
        err instanceof Error ? err.message : 'Unexpected server error',
      );
    }
  }

  return {
    jsonrpc: '2.0',
    id,
    error: { code: -32601, message: `Method not found: ${method}` },
  };
}

function toolOk(id: string | number | null, data: unknown): Record<string, unknown> {
  return {
    jsonrpc: '2.0',
    id,
    result: {
      content: [{ type: 'text', text: JSON.stringify(data) }],
    },
  };
}

function toolError(id: string | number | null, message: string): Record<string, unknown> {
  return {
    jsonrpc: '2.0',
    id,
    result: {
      isError: true,
      content: [{ type: 'text', text: message }],
    },
  };
}

const PROJECT_ID_RE = /^[a-z0-9][a-z0-9_-]{0,63}$/;

function slugifyProjectId(raw: string): string {
  return raw
    .trim()
    .toLowerCase()
    .replace(/[^a-z0-9_-]+/g, '_')
    .replace(/^[_-]+|[_-]+$/g, '')
    .slice(0, 64);
}

function normalizeProjectInput(
  raw: Record<string, unknown>,
  index: number,
  existingById: Map<string, FirestoreProjectDoc>,
  nowIso: string,
): { project?: FirestoreProjectDoc; error?: string } {
  const at = `projects[${index}]`;
  const rawId = cleanStr(raw.id);
  const rawName = cleanStr(raw.name, 120);
  const id = rawId
    ? slugifyProjectId(rawId)
    : rawName
      ? slugifyProjectId(rawName)
      : '';
  if (!id || !PROJECT_ID_RE.test(id)) {
    return {
      error: `${at}: valid slug id or name is required (letters/numbers/_/-, max 64 chars)`,
    };
  }
  const prev = existingById.get(id);
  const name = rawName ?? prev?.name ?? null;
  if (!name) {
    return { error: `${at}: name is required when creating project "${id}"` };
  }
  const kindRaw = raw.kind !== undefined ? cleanKey(raw.kind) : (prev?.kind ?? null);
  if (!kindRaw || !PROJECT_KINDS.has(kindRaw)) {
    return {
      error: `${at}: kind must be one of ${Array.from(PROJECT_KINDS).join(', ')}`,
    };
  }
  const statusRaw =
    raw.status !== undefined ? cleanKey(raw.status) : (prev?.status ?? 'active');
  if (!statusRaw || !PROJECT_STATUSES.has(statusRaw)) {
    return {
      error: `${at}: status must be one of ${Array.from(PROJECT_STATUSES).join(', ')}`,
    };
  }

  const pickOptional = (snake: string, camel: string, prevVal: string | null | undefined, max: number) => {
    if (snake in raw) return cleanStr(raw[snake], max);
    if (camel in raw) return cleanStr(raw[camel], max);
    return prevVal ?? null;
  };

  const lastWorked = pickOptional(
    'last_worked_date',
    'lastWorkedDate',
    prev?.lastWorkedDate,
    10,
  );
  if (lastWorked && !DATE_RE.test(lastWorked)) {
    return { error: `${at}: last_worked_date must be yyyy-MM-dd` };
  }

  return {
    project: {
      id,
      name,
      kind: kindRaw as FirestoreProjectDoc['kind'],
      status: statusRaw as FirestoreProjectDoc['status'],
      currentWork: pickOptional('current_work', 'currentWork', prev?.currentWork, 300),
      nextStep: pickOptional('next_step', 'nextStep', prev?.nextStep, 300),
      blockers: 'blockers' in raw ? cleanStr(raw.blockers, 300) : (prev?.blockers ?? null),
      links: 'links' in raw ? cleanStr(raw.links, 500) : (prev?.links ?? null),
      lastWorkedDate: lastWorked,
      createdAt: prev?.createdAt ?? nowIso,
      updatedAt: nowIso,
    },
  };
}

async function bumpProjectsLastWorked(
  uid: string,
  backend: TrackerBackend,
  events: FirestoreEventDoc[],
  nowIso: string,
): Promise<void> {
  const workDates = new Map<string, string>();
  for (const e of events) {
    if (e.type !== 'work' || !e.label) continue;
    const key = e.label.trim().toLowerCase();
    const cur = workDates.get(key);
    if (!cur || e.date > cur) workDates.set(key, e.date);
  }
  if (workDates.size === 0) return;

  const projects = await backend.listProjects(uid);
  for (const p of projects) {
    const latest = workDates.get(p.id.toLowerCase());
    if (!latest) continue;
    if (!p.lastWorkedDate || latest > p.lastWorkedDate) {
      await backend.saveProject(uid, {
        ...p,
        lastWorkedDate: latest,
        updatedAt: nowIso,
      });
    }
  }
}
