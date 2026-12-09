import assert from 'node:assert/strict';
import test from 'node:test';
import type {
  FirestoreClient,
  FirestoreCommitmentDoc,
  FirestoreEventDoc,
  FirestoreProjectDoc,
} from './firestore.ts';
import { handleMcpRpc, type TrackerBackend } from './mcp.ts';
import { buildBrief } from './stats.ts';
import {
  handleOAuthAuthorizeGet,
  handleOAuthAuthorizePost,
  handleOAuthRegister,
  handleOAuthToken,
  verifyOAuthAccessToken,
} from './oauth.ts';

class MemoryBackend implements TrackerBackend {
  events = new Map<string, FirestoreEventDoc[]>();
  commitments = new Map<string, FirestoreCommitmentDoc[]>();
  projects = new Map<string, FirestoreProjectDoc[]>();

  async listEvents(uid: string): Promise<FirestoreEventDoc[]> {
    return this.events.get(uid) ?? [];
  }

  async createEventsIdempotent(
    uid: string,
    incoming: FirestoreEventDoc[],
  ): Promise<{ added: string[]; skipped: string[] }> {
    const cur = this.events.get(uid) ?? [];
    const seen = new Set(cur.map((e) => e.id));
    const added: string[] = [];
    const skipped: string[] = [];
    for (const ev of incoming) {
      if (seen.has(ev.id)) {
        skipped.push(ev.id);
      } else {
        seen.add(ev.id);
        cur.push(ev);
        added.push(ev.id);
      }
    }
    this.events.set(uid, cur);
    return { added, skipped };
  }

  async listCommitments(uid: string): Promise<FirestoreCommitmentDoc[]> {
    return this.commitments.get(uid) ?? [];
  }

  async saveCommitment(uid: string, c: FirestoreCommitmentDoc): Promise<void> {
    const list = (this.commitments.get(uid) ?? []).filter((x) => x.id !== c.id);
    list.push(c);
    this.commitments.set(uid, list);
  }

  async listProjects(uid: string): Promise<FirestoreProjectDoc[]> {
    return this.projects.get(uid) ?? [];
  }

  async saveProject(uid: string, p: FirestoreProjectDoc): Promise<void> {
    const list = (this.projects.get(uid) ?? []).filter((x) => x.id !== p.id);
    list.push(p);
    this.projects.set(uid, list);
  }
}

const NOW = new Date('2026-11-17T12:00:00.000Z');

test('log_events enforces spend separation and idempotency', async () => {
  const db = new MemoryBackend();

  const bad = await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 1,
      method: 'tools/call',
      params: {
        name: 'log_events',
        arguments: {
          request_id: 'req-1',
          events: [{ date: '2026-11-17', type: 'tea', amount_inr: 15 }],
        },
      },
    },
    'u1',
    db,
    NOW,
  );
  assert.equal((bad?.result as { isError?: boolean }).isError, true);

  const req = {
    jsonrpc: '2.0',
    id: 2,
    method: 'tools/call',
    params: {
      name: 'log_events',
      arguments: {
        request_id: 'req-2',
        events: [
          { date: '2026-11-17', time: '09:00', type: 'tea', qty: 2, label: '2 teas' },
          { date: '2026-11-17', time: '09:00', type: 'spend', amount_inr: 30, category: 'food.tea_coffee', label: '2 teas' },
        ],
      },
    },
  };

  const first = await handleMcpRpc(req, 'u1', db, NOW);
  const firstPayload = JSON.parse(
    ((first?.result as { content: Array<{ text: string }> }).content[0]).text,
  );
  assert.equal(firstPayload.added, 2);
  assert.equal(firstPayload.skipped, 0);

  // Retry with same request_id must skip, never duplicate
  const retry = await handleMcpRpc(req, 'u1', db, NOW);
  const retryPayload = JSON.parse(
    ((retry?.result as { content: Array<{ text: string }> }).content[0]).text,
  );
  assert.equal(retryPayload.added, 0);
  assert.equal(retryPayload.skipped, 2);
  assert.equal((await db.listEvents('u1')).length, 2);
});

test('fix_event voids target and get_brief ignores voided + dev- rows', async () => {
  const db = new MemoryBackend();
  await db.createEventsIdempotent('u1', [
    {
      id: 'dev-99',
      date: '2026-11-17',
      type: 'spend',
      amountInr: 9999,
      approx: false,
      source: 'test',
    },
    {
      id: 'bus_1',
      date: '2026-11-17',
      time: '09:15',
      type: 'spend',
      amountInr: 20,
      category: 'transport',
      label: 'Bus fare',
      approx: false,
      source: 'mcp',
    },
  ]);

  await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 3,
      method: 'tools/call',
      params: {
        name: 'fix_event',
        arguments: {
          request_id: 'fix-1',
          target_id: 'bus_1',
          reason: 'Actually ₹25',
          replacement: {
            date: '2026-11-17',
            time: '09:15',
            type: 'spend',
            amount_inr: 25,
            category: 'transport.public',
            label: 'Bus fare',
          },
        },
      },
    },
    'u1',
    db,
    NOW,
  );

  await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 4,
      method: 'tools/call',
      params: {
        name: 'set_commitment',
        arguments: { text: '3x 30 min study', metric: 'study', target_count: 3 },
      },
    },
    'u1',
    db,
    NOW,
  );

  const briefRes = await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 5,
      method: 'tools/call',
      params: { name: 'get_brief', arguments: { days: 7, end_date: '2026-11-17' } },
    },
    'u1',
    db,
    NOW,
  );
  const brief = JSON.parse(
    ((briefRes?.result as { content: Array<{ text: string }> }).content[0]).text,
  );

  assert.equal(brief.totals.dayToDaySpendInr, 25);
  assert.equal(brief.totals.cigarettes, null);
  assert.equal(brief.daysLogged, 1);
  assert.equal(brief.missingDates.length, 6);
  assert.equal(brief.activeCommitments.length, 1);
  assert.equal(brief.activeCommitments[0].text, '3x 30 min study');
});

test('OAuth 2.1 DCR + PKCE S256 + refresh token flow', async () => {
  const secret = 'test-rsa-private-key-material';
  const cors = { 'Access-Control-Allow-Origin': '*' };
  const env = {
    FIREBASE_PROJECT_ID: 'starting-again-tracker',
    FIREBASE_WEB_API_KEY: 'AIzaTestKey',
    FIREBASE_SERVICE_ACCOUNT_JSON: '{}',
  };

  // 1. Dynamic client registration
  const regRes = await handleOAuthRegister(
    new Request('https://example.workers.dev/oauth/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        client_name: 'Claude',
        redirect_uris: ['https://claude.ai/api/mcp/auth_callback'],
      }),
    }),
    secret,
    cors,
  );
  assert.equal(regRes.status, 201);
  const reg = (await regRes.json()) as { client_id: string };
  assert.ok(reg.client_id.startsWith('dcr_'));

  // 2. PKCE challenge
  const verifier = 'super-secret-verifier-string-1234567890';
  const digest = new Uint8Array(
    await crypto.subtle.digest('SHA-256', new TextEncoder().encode(verifier)),
  );
  let bin = '';
  for (let i = 0; i < digest.length; i++) bin += String.fromCharCode(digest[i]);
  const challenge = btoa(bin)
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/, '');

  // 3. GET /oauth/authorize redirects to Firebase Hosting oauth-login.html with signed req
  const getAuth = await handleOAuthAuthorizeGet(
    new Request(
      `https://example.workers.dev/oauth/authorize?response_type=code&client_id=${encodeURIComponent(reg.client_id)}&redirect_uri=${encodeURIComponent('https://claude.ai/api/mcp/auth_callback')}&code_challenge=${challenge}&code_challenge_method=S256&state=xyz`,
    ),
    env,
    secret,
  );
  assert.equal(getAuth.status, 302);
  const loginLoc = new URL(getAuth.headers.get('Location')!);
  assert.equal(
    `${loginLoc.origin}${loginLoc.pathname}`,
    'https://starting-again-tracker.web.app/oauth-login.html',
  );
  const signedReq = loginLoc.searchParams.get('req')!;
  assert.ok(signedReq.startsWith('sar_'));

  // 4. POST /oauth/authorize issues signed code when saToken + signedReq are provided
  const fakeDb = {
    resolveTokenUid: async (tok: string) =>
      tok === 'sa_valid' ? 'uid_123' : null,
  } as unknown as FirestoreClient;

  const postAuth = await handleOAuthAuthorizePost(
    new Request('https://example.workers.dev/oauth/authorize', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        req: signedReq,
        saToken: 'sa_valid',
      }),
    }),
    env,
    secret,
    fakeDb,
    cors,
  );
  assert.equal(postAuth.status, 200);
  const { redirectTo } = (await postAuth.json()) as { redirectTo: string };
  const code = new URL(redirectTo).searchParams.get('code')!;
  assert.ok(code.startsWith('sac_'));

  // 5. Wrong PKCE verifier is rejected
  const badTok = await handleOAuthToken(
    new Request('https://example.workers.dev/oauth/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'authorization_code',
        code,
        client_id: reg.client_id,
        redirect_uri: 'https://claude.ai/api/mcp/auth_callback',
        code_verifier: 'wrong-verifier',
      }),
    }),
    secret,
    cors,
  );
  assert.equal(badTok.status, 400);

  // 6. Valid PKCE verifier yields access + refresh tokens
  const tokRes = await handleOAuthToken(
    new Request('https://example.workers.dev/oauth/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'authorization_code',
        code,
        client_id: reg.client_id,
        redirect_uri: 'https://claude.ai/api/mcp/auth_callback',
        code_verifier: verifier,
      }),
    }),
    secret,
    cors,
  );
  assert.equal(tokRes.status, 200);
  const tokens = (await tokRes.json()) as {
    access_token: string;
    refresh_token: string;
  };
  const verified = await verifyOAuthAccessToken(secret, tokens.access_token);
  assert.equal(verified?.uid, 'uid_123');

  // 7. Refresh token issues a valid new access token
  const refRes = await handleOAuthToken(
    new Request('https://example.workers.dev/oauth/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'refresh_token',
        refresh_token: tokens.refresh_token,
      }),
    }),
    secret,
    cors,
  );
  assert.equal(refRes.status, 200);
  const refreshed = (await refRes.json()) as { access_token: string };
  assert.equal(
    (await verifyOAuthAccessToken(secret, refreshed.access_token))?.uid,
    'uid_123',
  );
});

test('new types, cig trigger and daily brief rows', async () => {
  const db = new MemoryBackend();
  const call = (id: number, name: string, args: Record<string, unknown>) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id, method: 'tools/call', params: { name, arguments: args } },
      'u2',
      db,
      NOW,
    );
  const payload = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);
  const isErr = (r: unknown) => (r as { result: { isError?: boolean } }).result.isError === true;

  // trigger only on cigarettes, only known values
  assert.ok(isErr(await call(1, 'log_events', {
    request_id: 't1',
    events: [{ date: '2026-11-16', type: 'tea', trigger: 'stress' }],
  })));
  assert.ok(isErr(await call(2, 'log_events', {
    request_id: 't2',
    events: [{ date: '2026-11-16', type: 'cigarette', trigger: 'vibes' }],
  })));

  const ok = await call(3, 'log_events', {
    request_id: 't3',
    events: [
      { id: 'c1', date: '2026-11-16', time: '10:00', type: 'cigarette', qty: 2, trigger: 'Tea' },
      { id: 'c2', date: '2026-11-17', time: '18:00', type: 'cigarette', qty: 6, trigger: 'stress' },
      { id: 'r1', date: '2026-11-17', time: '09:54', type: 'commute', label: 'rapido_car' },
      { id: 's1', date: '2026-11-17', time: '09:54', type: 'spend', amount_inr: 661, category: 'transport.ride', channel: 'ride_app', merchant: 'Rapido' },
      { id: 's2', date: '2026-11-17', type: 'spend', amount_inr: 650, category: 'personal_care', label: 'salon' },
      { id: 's3', date: '2026-11-16', type: 'spend', amount_inr: 215.69, category: 'food.delivery_meal', channel: 'food_delivery' },
      { id: 'd1', date: '2026-11-17', type: 'drink', label: 'Yakult' },
      { id: 'x1', date: '2026-11-17', time: '23:30', type: 'cd', qty: 1 },
      { id: 'st1', date: '2026-11-17', type: 'screen_time', qty: 130, label: 'instagram' },
      { id: 'j1', date: '2026-11-17', type: 'job_action', label: 'applied', note: 'Acme' },
      { id: 'j2', date: '2026-11-17', type: 'job_action', label: 'applied', note: 'Beta' },
      { id: 'w1', date: '2026-11-16', type: 'weight', qty: 88.2 },
      { id: 'w2', date: '2026-11-17', type: 'weight', qty: 87.4 },
    ],
  });
  assert.equal(payload(ok).added, 13);
  const stored = (await db.listEvents('u2')).find((e) => e.id === 'c1');
  assert.equal(stored?.trigger, 'tea');

  const brief = payload(await call(4, 'get_brief', { days: 3, end_date: '2026-11-17' }));
  assert.equal(brief.totals.cigarettes, 8);
  assert.equal(brief.totals.cigDaysWithinBudget, 1);
  assert.equal(brief.totals.dayToDaySpendInr, 876.69);
  assert.equal(brief.totals.oneOffOrBillsInr, 650);
  assert.equal(brief.totals.commuteSpendInr, 661);
  assert.equal(brief.totals.deliverySpendInr, 215.69);
  assert.equal(brief.totals.cdCount, 1);
  assert.equal(brief.totals.screenTimeAvgMin, 130);
  assert.equal(brief.totals.jobActions, 2);
  assert.equal(brief.totals.weightStartKg, 88.2);
  assert.equal(brief.totals.weightEndKg, 87.4);
  assert.deepEqual(brief.cigTriggers, { tea: 2, stress: 6 });
  assert.deepEqual(brief.jobActionsByKind, { applied: 2 });
  assert.equal(brief.daily.length, 3);
  // Missing day stays null, never 0
  assert.equal(brief.daily[0].date, '2026-11-15');
  assert.equal(brief.daily[0].cigarettes, null);
  assert.equal(brief.daily[0].spendInr, null);
  assert.equal(brief.daily[2].spendInr, 661);
  assert.equal(brief.daily[2].oneOffInr, 650);
  assert.equal(brief.daily[2].cd, 1);
});

test('sleep counts on the wake day, like the app (nights.dart)', () => {
  const sleep = (
    id: string,
    date: string,
    time: string,
    endTime: string | null,
    qty: number | null,
  ) => ({ id, date, time, endTime, qty, type: 'sleep', source: 'chat' }) as FirestoreEventDoc;
  const brief = buildBrief(
    [
      // Bed 4 Dec 23:00 -> wakes 5 Dec: inside the window though logged before it.
      sleep('n1', '2026-12-04', '23:00', '07:00', 8),
      // Bed after midnight: wake day = logged date.
      sleep('n2', '2026-12-06', '00:30', '08:00', 7.5),
      // Bed 6 Dec 23:30 -> wakes 7 Dec.
      sleep('n3', '2026-12-06', '23:30', '06:30', 7),
      // No qty: hours from time to end_time (2h), same wake day as n3.
      sleep('n5', '2026-12-07', '03:00', '05:00', null),
      // Bed 7 Dec 23:00 -> wakes 8 Dec: outside the window.
      sleep('n4', '2026-12-07', '23:00', null, 6),
    ],
    [],
    3,
    '2026-12-07',
  );
  assert.deepEqual(
    brief.daily.map((d) => d.sleepH),
    [8, 7.5, 9],
  );
  assert.equal(brief.totals.sleepNights, 3);
  assert.equal(brief.totals.sleepAvgH, 8.2);
});

test('spend system: categories, buckets, transfers, order totals, pay_ref (docs/SPEND_SYSTEM.md)', async () => {
  const db = new MemoryBackend();
  const call = (n: number, name: string, args: Record<string, unknown>) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id: n, method: 'tools/call', params: { name, arguments: args } },
      'u3',
      db,
      NOW,
    );
  const isErr = (r: Record<string, unknown> | null) =>
    (r?.result as { isError?: boolean }).isError === true;
  const errText = (r: Record<string, unknown> | null) =>
    (r?.result as { content: Array<{ text: string }> }).content[0].text;
  const spend = (extra: Record<string, unknown>) => ({
    date: '2026-12-06',
    type: 'spend',
    amount_inr: 10,
    ...extra,
  });

  // Category is required and must be on the list
  assert.ok(isErr(await call(1, 'log_events', { request_id: 'a1', events: [spend({})] })));
  const unknown = await call(2, 'log_events', {
    request_id: 'a2',
    events: [spend({ category: 'cigarettes' })],
  });
  assert.ok(isErr(unknown));
  assert.match(errText(unknown), /unknown spend category "cigarettes"/);
  assert.ok(isErr(await call(3, 'log_events', { request_id: 'a3', events: [spend({ category: 'food.pizza' })] })));
  // other needs a note
  assert.ok(isErr(await call(4, 'log_events', { request_id: 'a4', events: [spend({ category: 'other' })] })));
  // channel, bucket and place are checked
  assert.ok(isErr(await call(5, 'log_events', { request_id: 'a5', events: [spend({ category: 'tobacco', channel: 'zepto' })] })));
  assert.ok(isErr(await call(6, 'log_events', { request_id: 'a6', events: [spend({ category: 'tobacco', bucket: 'monthly' })] })));
  assert.ok(isErr(await call(7, 'log_events', { request_id: 'a7', events: [spend({ category: 'tobacco', place: 'thane_room' })] })));
  // Spend fields are not allowed on other types
  assert.ok(isErr(await call(8, 'log_events', { request_id: 'a8', events: [{ date: '2026-12-06', type: 'tea', channel: 'online' }] })));
  // Transfer needs a transfer category; spend-only fields are refused
  assert.ok(isErr(await call(9, 'log_events', { request_id: 'a9', events: [{ date: '2026-12-06', type: 'transfer', amount_inr: 500, category: 'food' }] })));
  assert.ok(isErr(await call(10, 'log_events', { request_id: 'a10', events: [{ date: '2026-12-06', type: 'transfer', amount_inr: 500, category: 'to_person', channel: 'online' }] })));

  // Zepto basket on 6 Dec: 4 rows must add up to the ₹366 charge
  const basket = (total: number) => [
    spend({ id: 'z1', amount_inr: 240, category: 'tobacco', channel: 'quick_commerce', merchant: 'Zepto', order_ref: 'Z-1206', pay_ref: 'UPI1', order_total_inr: total }),
    spend({ id: 'z2', amount_inr: 90, category: 'food.snacks_drinks', channel: 'quick_commerce', merchant: 'Zepto', order_ref: 'Z-1206', pay_ref: 'UPI1' }),
    spend({ id: 'z3', amount_inr: 23, category: 'health.medicines', channel: 'quick_commerce', merchant: 'Zepto', order_ref: 'Z-1206', pay_ref: 'UPI1' }),
    spend({ id: 'z4', amount_inr: 13, category: 'fees_tips.delivery_handling', channel: 'quick_commerce', merchant: 'Zepto', order_ref: 'Z-1206', pay_ref: 'UPI1' }),
  ];
  const short = await call(11, 'log_events', { request_id: 'b1', events: basket(380) });
  assert.ok(isErr(short));
  assert.match(errText(short), /add up to ₹366/);
  assert.ok(!isErr(await call(12, 'log_events', { request_id: 'b2', events: basket(366) })));
  // Retrying the same call is still idempotent, not a pay_ref clash
  assert.ok(!isErr(await call(13, 'log_events', { request_id: 'b2', events: basket(366) })));
  // A second alert with the same UPI ref is rejected
  const dup = await call(14, 'log_events', {
    request_id: 'b3',
    events: [spend({ amount_inr: 366, category: 'mixed', pay_ref: 'UPI1' })],
  });
  assert.ok(isErr(dup));
  assert.match(errText(dup), /pay_ref UPI1 is already logged/);

  // Rent with place, a transfer, a ride + tip
  assert.ok(!isErr(await call(15, 'log_events', {
    request_id: 'c1',
    events: [
      spend({ id: 'rent', amount_inr: 9000, category: 'housing.rent', place: 'thane_room' }),
      { id: 't1', date: '2026-12-06', type: 'transfer', amount_inr: 2000, category: 'to_person', merchant: 'Sachin', pay_ref: 'UPI9' },
      spend({ id: 'r1', amount_inr: 341, category: 'transport.ride', channel: 'ride_app', merchant: 'Rapido', order_ref: 'R-1', order_total_inr: 350 }),
      spend({ id: 'r2', amount_inr: 9, category: 'fees_tips.tips', channel: 'ride_app', merchant: 'Rapido', order_ref: 'R-1' }),
    ],
  })));
  const stored = new Map((await db.listEvents('u3')).map((e) => [e.id, e]));
  assert.equal(stored.get('z1')?.bucket, 'flex');
  assert.equal(stored.get('z1')?.orderRef, 'Z-1206');
  assert.equal(stored.get('z1')?.payRef, 'UPI1');
  assert.equal(stored.get('rent')?.bucket, 'fixed');
  assert.equal(stored.get('rent')?.place, 'thane_room');
  assert.equal(stored.get('t1')?.category, 'to_person');
  assert.equal(stored.get('t1')?.bucket, undefined);

  // Transfers and fixed rent never count as daily spend
  const brief = buildBrief(await db.listEvents('u3'), [], 1, '2026-12-06');
  assert.equal(brief.totals.dayToDaySpendInr, 366 + 350);
  assert.equal(brief.totals.oneOffOrBillsInr, 9000);
  assert.equal(brief.totals.commuteSpendInr, 341);
  assert.equal(brief.totals.deliverySpendInr, 366);

  // fix_event can split one old basket row into several rows
  await db.createEventsIdempotent('u3', [
    { id: 'old1', date: '2026-12-05', type: 'spend', amountInr: 330, category: 'quick_commerce', approx: false, source: 'sheet' },
  ]);
  const split = await call(16, 'fix_event', {
    request_id: 'mig-old1',
    target_id: 'old1',
    reason: 'Spend system migration',
    replacements: [
      { date: '2026-12-05', type: 'spend', amount_inr: 240, category: 'tobacco', channel: 'quick_commerce', order_ref: 'old1', order_total_inr: 330 },
      { date: '2026-12-05', type: 'spend', amount_inr: 90, category: 'food.snacks_drinks', channel: 'quick_commerce', order_ref: 'old1' },
    ],
  });
  assert.ok(!isErr(split));
  const day5 = buildBrief(await db.listEvents('u3'), [], 1, '2026-12-05');
  assert.equal(day5.totals.dayToDaySpendInr, 330);
  assert.equal((await db.listEvents('u3')).filter((e) => e.requestId === 'mig-old1').length, 3);
});

test('nap type stays separate from overnight sleep in validation and get_brief', async () => {
  const db = new MemoryBackend();
  const call = (n: number, name: string, args: Record<string, unknown>) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id: n, method: 'tools/call', params: { name, arguments: args } },
      'u4',
      db,
      NOW,
    );
  const payload = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);
  const isErr = (r: unknown) => (r as { result: { isError?: boolean } }).result.isError === true;

  // Rejects amount_inr, trigger, and spend fields on nap
  assert.ok(isErr(await call(1, 'log_events', {
    request_id: 'n-bad-1',
    events: [{ date: '2026-12-06', type: 'nap', amount_inr: 50 }],
  })));
  assert.ok(isErr(await call(2, 'log_events', {
    request_id: 'n-bad-2',
    events: [{ date: '2026-12-06', type: 'nap', trigger: 'tired' }],
  })));

  // Accepts overnight sleep + afternoon nap + untimed nap
  const res = await call(3, 'log_events', {
    request_id: 'n-ok',
    events: [
      { id: 's1', date: '2026-12-06', time: '02:00', end_time: '09:00', type: 'sleep', qty: 7, unit: 'h' },
      { id: 'nap1', date: '2026-12-06', time: '17:00', end_time: '18:30', type: 'nap', qty: 1.5, unit: 'h', approx: true, label: 'Afternoon nap' },
      { id: 's2', date: '2026-12-07', time: '00:30', end_time: '08:00', type: 'sleep', qty: 7.5, unit: 'h' },
      { id: 'nap2', date: '2026-12-07', type: 'nap', label: 'Afternoon nap' },
    ],
  });
  assert.equal(payload(res).added, 4);

  const brief = payload(await call(4, 'get_brief', { days: 2, end_date: '2026-12-07' }));
  // Night sleep ignores nap1 (even though 17:00 is >= 12:00) and nap2
  assert.deepEqual(
    brief.daily.map((d: { sleepH: number | null; napMin: number | null }) => [d.sleepH, d.napMin]),
    [
      [7, 90],
      [7.5, null],
    ],
  );
  assert.equal(brief.totals.sleepNights, 2);
  assert.equal(brief.totals.sleepAvgH, 7.3);
  assert.equal(brief.totals.napMinutes, 90);
  const napSummary = brief.recentEvents.find((e: { id: string }) => e.id === 'nap1')?.summary;
  assert.equal(napSummary, 'nap ~1.5h (17:00 → 18:30)');
});

test('log_events accepts purpose on transport spend', async () => {
  const db = new MemoryBackend();
  const res = await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 1,
      method: 'tools/call',
      params: {
        name: 'log_events',
        arguments: {
          request_id: 'p-ok',
          events: [
            {
              id: 'tr-1',
              date: '2026-12-06',
              type: 'spend',
              category: 'transport.ride',
              amount_inr: 120,
              purpose: 'office',
            },
          ],
        },
      },
    },
    'u-p1',
    db,
    NOW,
  );
  assert.equal((res?.result as { isError?: boolean }).isError, undefined);
  const docs = await db.listEvents('u-p1');
  assert.equal(docs[0]?.purpose, 'office');
});

test('log_events rejects purpose outside transport spend', async () => {
  const db = new MemoryBackend();
  const call = (id: number, ev: Record<string, unknown>) =>
    handleMcpRpc(
      {
        jsonrpc: '2.0',
        id,
        method: 'tools/call',
        params: {
          name: 'log_events',
          arguments: { request_id: `p-bad-${id}`, events: [ev] },
        },
      },
      'u-p2',
      db,
      NOW,
    );
  const errOf = (r: unknown) =>
    ((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text;
  const isErr = (r: unknown) => (r as { result: { isError?: boolean } }).result.isError === true;

  const foodRes = await call(1, {
    date: '2026-12-06',
    type: 'spend',
    category: 'food.delivery_meal',
    amount_inr: 250,
    purpose: 'office',
  });
  assert.ok(isErr(foodRes));
  assert.match(errOf(foodRes), /purpose is only allowed on transport spend/);

  const xferRes = await call(2, {
    date: '2026-12-06',
    type: 'transfer',
    category: 'to_person',
    amount_inr: 500,
    purpose: 'office',
  });
  assert.ok(isErr(xferRes));
  assert.match(errOf(xferRes), /only allowed on spend/);

  const activityRes = await call(3, {
    date: '2026-12-06',
    type: 'tea',
    purpose: 'office',
  });
  assert.ok(isErr(activityRes));
  assert.match(errOf(activityRes), /only allowed on spend/);
});

test('log_events rejects unknown purpose', async () => {
  const db = new MemoryBackend();
  const res = await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 1,
      method: 'tools/call',
      params: {
        name: 'log_events',
        arguments: {
          request_id: 'p-unk',
          events: [
            {
              date: '2026-12-06',
              type: 'spend',
              category: 'transport.ride',
              amount_inr: 120,
              purpose: 'gym',
            },
          ],
        },
      },
    },
    'u-p3',
    db,
    NOW,
  );
  assert.equal((res?.result as { isError?: boolean }).isError, true);
  const text = ((res?.result as { content: Array<{ text: string }> }).content[0]).text;
  assert.match(text, /purpose must be one of office, other/);
});

test('fix_event replacement validates purpose', async () => {
  const db = new MemoryBackend();
  await db.createEventsIdempotent('u-p4', [
    { id: 'old-tr', date: '2026-12-06', type: 'spend', amountInr: 120, category: 'transport.ride', approx: false, source: 'mcp' },
  ]);
  const res = await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 1,
      method: 'tools/call',
      params: {
        name: 'fix_event',
        arguments: {
          request_id: 'fix-p',
          target_id: 'old-tr',
          replacement: {
            date: '2026-12-06',
            type: 'spend',
            category: 'transport.ride',
            amount_inr: 120,
            purpose: 'gym',
          },
        },
      },
    },
    'u-p4',
    db,
    NOW,
  );
  assert.equal((res?.result as { isError?: boolean }).isError, true);
  assert.equal((await db.listEvents('u-p4')).length, 1);
});

test('set_commitment twice keeps both in oldest-first order', async () => {
  const db = new MemoryBackend();
  const call = (id: number, name: string, args: Record<string, unknown>, now = NOW) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id, method: 'tools/call', params: { name, arguments: args } },
      'u-c1',
      db,
      now,
    );
  const parse = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);

  const r1 = parse(
    await call(1, 'set_commitment', { text: '3x 30 min study' }, new Date('2026-12-01T10:00:00.000Z')),
  );
  const r2 = parse(
    await call(2, 'set_commitment', { text: 'no cigarette before 10:00' }, new Date('2026-12-02T10:00:00.000Z')),
  );
  assert.notEqual(r1.saved.id, r2.saved.id);
  assert.match(r1.saved.id, /^c_20261201100000_1$/);
  assert.match(r2.saved.id, /^c_20261202100000_2$/);

  const brief = parse(await call(3, 'get_brief', { days: 7, end_date: '2026-12-07' }));
  assert.equal('activeCommitment' in brief, false);
  assert.deepEqual(
    brief.activeCommitments.map((c: FirestoreCommitmentDoc) => c.text),
    ['3x 30 min study', 'no cigarette before 10:00'],
  );
});

test('set_commitment remove keeps the doc with status removed and removedAt', async () => {
  const db = new MemoryBackend();
  const call = (id: number, name: string, args: Record<string, unknown>, now = NOW) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id, method: 'tools/call', params: { name, arguments: args } },
      'u-c2',
      db,
      now,
    );
  const parse = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);

  const r1 = parse(
    await call(1, 'set_commitment', { text: '3x 30 min study' }, new Date('2026-12-01T10:00:00.000Z')),
  );
  await call(2, 'set_commitment', { text: 'no cigarette before 10:00' }, new Date('2026-12-02T10:00:00.000Z'));

  const rmTime = new Date('2026-12-07T15:00:00.000Z');
  await call(3, 'set_commitment', { id: r1.saved.id, remove: true }, rmTime);

  const brief = parse(await call(4, 'get_brief', { days: 7, end_date: '2026-12-07' }));
  assert.deepEqual(
    brief.activeCommitments.map((c: FirestoreCommitmentDoc) => c.text),
    ['no cigarette before 10:00'],
  );
  const all = await db.listCommitments('u-c2');
  const removed = all.find((c) => c.id === r1.saved.id)!;
  assert.equal(removed.status, 'removed');
  assert.equal(removed.removedAt, rmTime.toISOString());
});

test('set_commitment update by id preserves createdAt and updates updatedAt', async () => {
  const db = new MemoryBackend();
  const call = (id: number, name: string, args: Record<string, unknown>, now = NOW) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id, method: 'tools/call', params: { name, arguments: args } },
      'u-c3',
      db,
      now,
    );
  const parse = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);

  const t0 = new Date('2026-12-01T10:00:00.000Z');
  const t1 = new Date('2026-12-07T12:00:00.000Z');
  const created = parse(await call(1, 'set_commitment', { text: '3x 30 min study' }, t0));
  const updated = parse(
    await call(2, 'set_commitment', { id: created.saved.id, text: '4x 30 min study' }, t1),
  );

  assert.equal(updated.saved.id, created.saved.id);
  assert.equal(updated.saved.text, '4x 30 min study');
  assert.equal(updated.saved.createdAt, t0.toISOString());
  assert.equal(updated.saved.updatedAt, t1.toISOString());
});

test('remove unknown commitment id fails without writing a doc', async () => {
  const db = new MemoryBackend();
  const res = await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 1,
      method: 'tools/call',
      params: { name: 'set_commitment', arguments: { id: 'c_nope', remove: true } },
    },
    'u-c4',
    db,
    NOW,
  );
  assert.equal((res?.result as { isError?: boolean }).isError, true);
  const text = ((res?.result as { content: Array<{ text: string }> }).content[0]).text;
  assert.match(text, /No commitment with id c_nope/);
  assert.equal((await db.listCommitments('u-c4')).length, 0);
});

test('old week_ commitment with status active stays in activeCommitments', async () => {
  const db = new MemoryBackend();
  db.commitments.set('u-c5', [
    {
      id: 'week_2026-11-16',
      weekStart: '2026-11-16',
      text: 'Legacy commitment',
      status: 'active',
      createdAt: '2026-11-16T05:00:00.000Z',
    },
  ]);
  const res = await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 1,
      method: 'tools/call',
      params: { name: 'get_brief', arguments: { days: 7, end_date: '2026-12-07' } },
    },
    'u-c5',
    db,
    NOW,
  );
  const brief = JSON.parse(
    ((res?.result as { content: Array<{ text: string }> }).content[0]).text,
  );
  assert.deepEqual(
    brief.activeCommitments.map((c: FirestoreCommitmentDoc) => c.id),
    ['week_2026-11-16'],
  );
});

test('weekly_review prompt names activeCommitments and not activeCommitment', async () => {
  const db = new MemoryBackend();
  const res = await handleMcpRpc(
    { jsonrpc: '2.0', id: 1, method: 'prompts/get', params: { name: 'weekly_review' } },
    'u-c6',
    db,
    NOW,
  );
  const text = (
    (res?.result as { messages: Array<{ content: { text: string } }> }).messages[0]
  ).content.text;
  assert.ok(text.includes('activeCommitments'));
  assert.ok(!/activeCommitment(?!s)/.test(text));
});

test('upsert_project, get_projects, structured work events & get_work_summary', async () => {
  const db = new MemoryBackend();
  const call = (id: number, name: string, args: Record<string, unknown>, now = NOW) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id, method: 'tools/call', params: { name, arguments: args } },
      'u-w1',
      db,
      now,
    );
  const parse = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);

  // Batch upsert 2 projects (one derives slug from name).
  const t0 = new Date('2026-12-01T10:00:00.000Z');
  const up1 = parse(
    await call(
      1,
      'upsert_project',
      {
        projects: [
          {
            id: 'nse_app',
            name: 'NSE Mobile App',
            kind: 'office',
            status: 'active',
            current_work: 'Biometric login',
            next_step: 'Verify iOS FaceID',
          },
          {
            name: 'Starting Again',
            kind: 'personal',
            status: 'paused',
            currentWork: 'Plan C',
          },
        ],
      },
      t0,
    ),
  );
  assert.equal(up1.saved.length, 2);
  assert.equal(up1.saved[1].id, 'starting_again');

  // Update preserves createdAt and omitted fields.
  const t1 = new Date('2026-12-05T10:00:00.000Z');
  const up2 = parse(
    await call(
      2,
      'upsert_project',
      { id: 'starting_again', status: 'active', next_step: 'Build projects' },
      t1,
    ),
  );
  assert.equal(up2.saved.createdAt, t0.toISOString());
  assert.equal(up2.saved.updatedAt, t1.toISOString());
  assert.equal(up2.saved.currentWork, 'Plan C');
  assert.equal(up2.saved.nextStep, 'Build projects');

  // Reject invalid work category.
  const badWork = await call(3, 'log_events', {
    request_id: 'w-bad',
    events: [{ date: '2026-12-09', type: 'work', label: 'nse_app', category: 'bogus_cat' }],
  });
  assert.equal((badWork?.result as { isError?: boolean }).isError, true);

  // Log valid work events (including historical approx + today's work), verify lastWorkedDate bump.
  const t2 = new Date('2026-12-09T04:30:00.000Z');
  await call(
    4,
    'log_events',
    {
      request_id: 'w-ok-1',
      events: [
        {
          date: '2026-09-20',
          type: 'work',
          label: 'nse_app',
          category: 'research',
          approx: true,
          source: 'chatgpt',
          note: 'Root detection architecture',
        },
        {
          date: '2026-12-09',
          time: '10:00',
          type: 'work',
          label: 'nse_app',
          category: 'feature',
          source: 'vscode',
          note: 'Completed push notification routing',
        },
      ],
    },
    t2,
  );

  const projs = parse(await call(5, 'get_projects', { kind: 'office' }));
  assert.equal(projs.projects.length, 1);
  assert.equal(projs.projects[0].lastWorkedDate, '2026-12-09');

  const summary = parse(
    await call(6, 'get_work_summary', { days: 180, end_date: '2026-12-09', project: 'nse_app' }),
  );
  assert.equal(summary.totalWorkEntries, 2);
  assert.equal(summary.byProject[0].projectId, 'nse_app');
  assert.equal(summary.byProject[0].byCategory.feature, 1);
  assert.equal(summary.byProject[0].byCategory.research, 1);
  assert.equal(summary.byProject[0].entries[0].summary, 'Completed push notification routing');
  assert.equal(summary.byProject[0].entries[1].approx, true);

  const brief = parse(await call(7, 'get_brief', { days: 7, end_date: '2026-12-09' }));
  assert.equal(brief.activeProjects.length, 2);
});

test('prompts/list and prompts/get expose log_work and import_known_work', async () => {
  const db = new MemoryBackend();
  const listRes = await handleMcpRpc(
    { jsonrpc: '2.0', id: 1, method: 'prompts/list' },
    'u-p',
    db,
    NOW,
  );
  const names = (listRes?.result as { prompts: Array<{ name: string }> }).prompts.map((p) => p.name);
  assert.ok(names.includes('log_work'));
  assert.ok(names.includes('import_known_work'));

  for (const name of ['log_work', 'import_known_work']) {
    const res = await handleMcpRpc(
      { jsonrpc: '2.0', id: 2, method: 'prompts/get', params: { name } },
      'u-p',
      db,
      NOW,
    );
    const text = (
      (res?.result as { messages: Array<{ content: { text: string } }> }).messages[0]
    ).content.text;
    assert.ok(text.includes('upsert_project'));
  }
});
