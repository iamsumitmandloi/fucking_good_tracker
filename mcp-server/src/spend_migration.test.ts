import assert from 'node:assert/strict';
import test from 'node:test';
import type { FirestoreEventDoc } from './firestore.ts';
import { handleMcpRpc, type TrackerBackend } from './mcp.ts';
import { buildMigrationPlan, mapByRule } from './spend_migration.ts';
import { buildBrief } from './stats.ts';

const NOW = '2026-12-07T12:00:00.000Z';

const old = (id: string, category: string, amountInr: number, label: string, extra: Partial<FirestoreEventDoc> = {}): FirestoreEventDoc => ({
  id,
  date: '2026-12-03',
  type: 'spend',
  amountInr,
  category,
  label,
  approx: false,
  source: 'chat',
  ...extra,
});

const ruleCats = (e: FirestoreEventDoc) => {
  const r = mapByRule(e);
  return 'rows' in r ? r.rows.map((x) => [x.category, x.channel ?? null, x.merchant ?? null, x.place ?? null]) : r.review;
};

test('label rules map old categories (docs/SPEND_SYSTEM.md §4.5)', () => {
  assert.deepEqual(ruleCats(old('a', 'tea', 20, 'Tea')), [['food.tea_coffee', null, null, null]]);
  assert.deepEqual(ruleCats(old('b', 'food_out', 30, 'Coffee')), [['food.tea_coffee', null, null, null]]);
  assert.deepEqual(ruleCats(old('c', 'food_out', 20, 'SANKALP: Dinner snacks')), [['food.snacks_drinks', null, null, null]]);
  assert.deepEqual(ruleCats(old('d', 'food_out', 130, 'Lunch')), [['food.eating_out', null, null, null]]);
  assert.deepEqual(ruleCats(old('e', 'food_out', 273, 'Zomato order')), [['food.delivery_meal', 'food_delivery', 'Zomato', null]]);
  assert.deepEqual(ruleCats(old('f', 'transport', 50, 'Metro ticket Aarey JVLR to BKC')), [['transport.public', null, null, null]]);
  assert.deepEqual(ruleCats(old('g', 'transport', 61, 'Rapido scooty Powai to Aarey JVLR metro')), [['transport.ride', 'ride_app', 'Rapido', null]]);
  assert.deepEqual(ruleCats(old('h', 'transport', 90, 'Rapido ride to office bus stand')), [['transport.ride', 'ride_app', 'Rapido', null]]);
  assert.deepEqual(ruleCats(old('i', 'transport', 230, 'Chalo bus to office')), [['transport.public', 'online', 'Chalo', null]]);
  assert.equal(ruleCats(old('j', 'transport', 65, 'Return from turf: train ₹5 + auto ₹60')), 'mixes public transport and a ride: split');
  assert.deepEqual(ruleCats(old('k', 'bills', 1090, 'Electricity bill — Thane room')), [['bills.electricity', null, null, 'thane_room']]);
  assert.match(String(ruleCats(old('l', 'bills', 1537, 'Dreamplug: Electricity bill'))), /which home/);
  assert.deepEqual(ruleCats(old('m', 'bills', 824.82, 'Airtel postpaid bill')), [['bills.phone', 'bill_pay', 'Airtel', null]]);
  assert.deepEqual(ruleCats(old('n', 'delivery', 127, 'Faasos: Wrap')), [['food.delivery_meal', 'food_delivery', 'Faasos', null]]);
  assert.match(String(ruleCats(old('o', 'delivery', 358, 'Zepto: cig pack ₹240 + Yakult ₹90'))), /split/);
  assert.match(String(ruleCats(old('p', 'quick_commerce', 630, 'Zepto basket'))), /split/);
  assert.match(String(ruleCats(old('q', 'one_off', 650, 'Haircut'))), /one_off/);
  // CRED as the payer is not the merchant of a pizza
  assert.deepEqual(ruleCats(old('r', 'food_out', 180, 'CREDPAYE: Late-night pizza')), [['food.eating_out', null, null, null]]);
});

test('plan: skips voided and already-migrated rows, reports undecided, refuses wrong sums', () => {
  const events: FirestoreEventDoc[] = [
    old('s1', 'tea', 20, 'Tea'),
    old('s2', 'one_off', 650, 'Haircut'),
    old('s3', 'tobacco', 25, 'Cig'),
    { id: 'v1', date: '2026-12-03', type: 'void', label: 's3', approx: false, source: 'mcp' },
    old('s4', 'tobacco', 25, 'Cig', { bucket: 'flex', category: 'tobacco' }),
    old('s5', 'delivery', 366, 'Zepto basket'),
    old('s6', 'quick_commerce', 100, 'Zepto basket 2'),
  ];
  const { calls, lines, errors } = buildMigrationPlan(
    events,
    {
      s5: {
        rows: [
          { amount_inr: 240, category: 'tobacco', channel: 'quick_commerce', merchant: 'Zepto' },
          { amount_inr: 113, category: 'food.snacks_drinks', channel: 'quick_commerce', merchant: 'Zepto' },
          { amount_inr: 13, category: 'fees_tips.delivery_handling', channel: 'quick_commerce', merchant: 'Zepto' },
        ],
      },
      s6: { rows: [{ amount_inr: 90, category: 'mixed' }] },
    },
    NOW,
  );
  assert.deepEqual(lines.map((l) => l.id).sort(), ['s1', 's2', 's5', 's6']);
  assert.deepEqual(calls.map((c) => c.target_id), ['s1', 's5']);
  assert.equal(lines.find((l) => l.id === 's2')?.how, 'review');
  assert.match(errors.join('\n'), /s6: new rows add up to ₹90, old row is ₹100/);
  const split = calls.find((c) => c.target_id === 's5')!;
  assert.equal(split.request_id, 'mig-s5');
  assert.deepEqual(split.replacements.map((r) => r.id), ['s5-m1', 's5-m2', 's5-m3']);
  assert.deepEqual(new Set(split.replacements.map((r) => r.order_ref)), new Set(['s5']));
  assert.equal(split.replacements[0].order_total_inr, 366);
  assert.equal(calls[0].replacements[0].id, 's1-m');
});

test('applying the plan keeps every day total and is safe to retry', async () => {
  const store: FirestoreEventDoc[] = [
    old('t1', 'tea', 20, 'Tea', { date: '2026-12-01' }),
    old('t2', 'food_out', 130, 'Lunch', { date: '2026-12-01' }),
    old('t3', 'one_off', 650, 'Haircut', { date: '2026-12-01', source: 'voice' }),
    old('t4', 'delivery', 366, 'Zepto basket', { date: '2026-12-02', source: 'lazypay' }),
    old('t5', 'transport', 350, 'Rapido Thane to BKC (₹341 fare + ₹9 tip)', { date: '2026-12-02' }),
  ];
  const backend: TrackerBackend = {
    listEvents: async () => store,
    createEventsIdempotent: async (_uid, incoming) => {
      const added: string[] = [];
      const skipped: string[] = [];
      for (const e of incoming) {
        if (store.some((s) => s.id === e.id)) skipped.push(e.id);
        else {
          store.push(e);
          added.push(e.id);
        }
      }
      return { added, skipped };
    },
    listCommitments: async () => [],
    saveCommitment: async () => {},
    listProjects: async () => [],
    saveProject: async () => {},
    getUserProfile: async () => null,
    listJournals: async () => [],
    saveJournal: async () => {},
    listReviews: async () => [],
    saveReview: async () => {},
    listProfileFacts: async () => [],
    saveProfileFact: async () => {},
    listPrinciples: async () => [],
    savePrinciple: async () => {},
    getProfileSummary: async () => null,
    saveProfileSummary: async () => {},
  };
  const before = buildBrief([...store], [], 2, '2026-12-02').daily;
  const { calls, errors } = buildMigrationPlan(
    store,
    {
      t3: { rows: [{ amount_inr: 650, category: 'personal_care' }] },
      t4: {
        rows: [
          { amount_inr: 240, category: 'tobacco', channel: 'quick_commerce' },
          { amount_inr: 126, category: 'food.snacks_drinks', channel: 'quick_commerce' },
        ],
      },
      t5: {
        rows: [
          { amount_inr: 341, category: 'transport.ride', channel: 'ride_app', merchant: 'Rapido' },
          { amount_inr: 9, category: 'fees_tips.tips', channel: 'ride_app', merchant: 'Rapido' },
        ],
      },
    },
    NOW,
  );
  assert.deepEqual(errors, []);
  assert.equal(calls.length, 5);

  const run = async () => {
    for (const call of calls) {
      const res = await handleMcpRpc(
        { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name: 'fix_event', arguments: call as unknown as Record<string, unknown> } },
        'u1',
        backend,
        new Date(NOW),
      );
      assert.notEqual((res?.result as { isError?: boolean }).isError, true, JSON.stringify(res));
    }
  };
  await run();
  const rowsAfterFirst = store.length;
  await run(); // retry: nothing new
  assert.equal(store.length, rowsAfterFirst);

  const after = buildBrief([...store], [], 2, '2026-12-02').daily;
  assert.deepEqual(
    after.map((d) => [d.date, d.spendInr, d.oneOffInr]),
    before.map((d) => [d.date, d.spendInr, d.oneOffInr]),
  );
  // LazyPay source survives (the Money tab finds LazyPay by source)
  assert.ok(store.filter((e) => e.id.startsWith('t4-m')).every((e) => e.source === 'lazypay'));
  // Nothing left without a bucket
  const { lines } = buildMigrationPlan(store, {}, NOW);
  assert.equal(lines.length, 0);
});
