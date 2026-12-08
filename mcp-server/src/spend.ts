import type { FirestoreEventDoc } from './firestore.ts';

/** Spend system rules: docs/SPEND_SYSTEM.md, DECISIONS.md #74–81. */

export type Bucket = 'fixed' | 'non_monthly' | 'flex';

export const BUCKETS = new Set<Bucket>(['fixed', 'non_monthly', 'flex']);

/** category → default bucket, and each sub-category → its default bucket. */
const CATEGORIES: Record<string, { bucket: Bucket; subs?: Record<string, Bucket> }> = {
  food: {
    bucket: 'flex',
    subs: {
      groceries: 'flex',
      eating_out: 'flex',
      delivery_meal: 'flex',
      tea_coffee: 'flex',
      snacks_drinks: 'flex',
    },
  },
  tobacco: { bucket: 'flex' },
  alcohol: { bucket: 'flex' },
  transport: { bucket: 'flex', subs: { ride: 'flex', public: 'flex' } },
  travel: { bucket: 'non_monthly', subs: { trains_flights: 'non_monthly', stay: 'non_monthly' } },
  housing: { bucket: 'fixed', subs: { rent: 'fixed', deposit: 'fixed' } },
  bills: {
    bucket: 'fixed',
    subs: { electricity: 'fixed', phone: 'fixed', internet: 'fixed', gas: 'fixed' },
  },
  subscriptions: { bucket: 'fixed' },
  home: {
    bucket: 'non_monthly',
    subs: { household: 'flex', repairs: 'non_monthly', furnishing_appliances: 'non_monthly' },
  },
  health: {
    bucket: 'flex',
    subs: { medicines: 'flex', supplements: 'flex', tests_doctor: 'flex' },
  },
  personal_care: { bucket: 'non_monthly' },
  fitness: { bucket: 'flex', subs: { gym: 'flex', sports: 'flex' } },
  shopping: {
    bucket: 'non_monthly',
    subs: { clothing_footwear: 'non_monthly', electronics_gadgets: 'non_monthly', other: 'non_monthly' },
  },
  learning_career: {
    bucket: 'non_monthly',
    subs: { courses: 'non_monthly', books: 'non_monthly', exam_fees: 'non_monthly' },
  },
  outings: { bucket: 'non_monthly' },
  gifts_giving: { bucket: 'non_monthly', subs: { gifts: 'non_monthly', donations: 'non_monthly' } },
  fees_tips: {
    bucket: 'flex',
    subs: { delivery_handling: 'flex', tips: 'flex', bank_late_fees: 'flex' },
  },
  other: { bucket: 'flex' },
  mixed: { bucket: 'flex' },
};

export const CHANNELS = new Set(['quick_commerce', 'food_delivery', 'ride_app', 'online', 'bill_pay']);

export const PLACES = new Set(['thane_room', 'dewas_home']);

export const PURPOSES = new Set(['office', 'other']);

export const TRANSFER_CATEGORIES = new Set([
  'to_person',
  'own_account',
  'cash_withdrawal',
  'repayment',
  'investment',
  'emi',
  'credit_card_payment',
  'credit_card_cash_withdrawal',
]);

/** Every valid spend category, plain (`tobacco`) and dotted (`food.groceries`). */
export function spendCategoryList(): string[] {
  const out: string[] = [];
  for (const [name, def] of Object.entries(CATEGORIES)) {
    out.push(name);
    for (const sub of Object.keys(def.subs ?? {})) out.push(`${name}.${sub}`);
  }
  return out;
}

/** Default bucket for a valid spend category, or null if the category is not on the list. */
export function defaultBucket(category: string): Bucket | null {
  const [name, sub, extra] = category.split('.');
  const def = CATEGORIES[name];
  if (!def || extra !== undefined) return null;
  if (sub === undefined) return def.bucket;
  return def.subs?.[sub] ?? null;
}

export function topCategory(category: string | null | undefined): string | null {
  return category ? category.split('.')[0] : null;
}

// ---- Reading old (pre-migration) rows -------------------------------------

const LEGACY_NON_BURN = new Set(['bills', 'one_off']);
const LEGACY_DELIVERY = new Set(['delivery', 'food_delivery', 'quick_commerce']);

/** Counts toward daily burn: bucket `flex`, or (old rows) not `bills`/`one_off`. */
export function isFlexSpend(e: FirestoreEventDoc): boolean {
  if (e.bucket) return e.bucket === 'flex';
  return !(e.category != null && LEGACY_NON_BURN.has(e.category));
}

export function isCommuteSpend(e: FirestoreEventDoc): boolean {
  return topCategory(e.category) === 'transport';
}

export function isDeliverySpend(e: FirestoreEventDoc): boolean {
  if (e.channel === 'food_delivery' || e.channel === 'quick_commerce') return true;
  if (e.category === 'food.delivery_meal') return true;
  return e.category != null && !e.bucket && LEGACY_DELIVERY.has(e.category);
}
