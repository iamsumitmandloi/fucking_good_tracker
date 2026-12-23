import assert from 'node:assert/strict';
import { generateKeyPairSync } from 'node:crypto';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { commuteDay } from './commute.ts';
import {
  FirestoreClient,
  decodeDoc,
  encodeFields,
  type FirestoreCommitmentDoc,
  type FirestoreEventDoc,
  type FirestoreJournalDoc,
  type FirestorePrincipleDoc,
  type FirestoreProfileFactDoc,
  type FirestoreProfileSummaryDoc,
  type FirestoreProjectDoc,
  type FirestoreReviewDoc,
  type FirestoreUserProfileDoc,
} from './firestore.ts';
import { handleMcpRpc, normalizeEventInput, type TrackerBackend } from './mcp.ts';
import { buildBrief, formatEventSummary } from './stats.ts';
import {
  handleOAuthAuthorizeGet,
  handleOAuthAuthorizePost,
  handleOAuthRegister,
  handleOAuthToken,
  verifyOAuthAccessToken,
} from './oauth.ts';
import { handleViewerReflectAction } from './reflect.ts';
import worker from './index.ts';

class MemoryBackend implements TrackerBackend {
  userProfiles = new Map<string, FirestoreUserProfileDoc>();
  events = new Map<string, FirestoreEventDoc[]>();
  commitments = new Map<string, FirestoreCommitmentDoc[]>();
  projects = new Map<string, FirestoreProjectDoc[]>();
  journals = new Map<string, FirestoreJournalDoc[]>();
  reviews = new Map<string, FirestoreReviewDoc[]>();
  profileFacts = new Map<string, FirestoreProfileFactDoc[]>();
  principles = new Map<string, FirestorePrincipleDoc[]>();
  profileSummaries = new Map<string, FirestoreProfileSummaryDoc>();

  async getUserProfile(uid: string): Promise<FirestoreUserProfileDoc | null> {
    return this.userProfiles.get(uid) ?? null;
  }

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

  async listJournals(uid: string): Promise<FirestoreJournalDoc[]> {
    return this.journals.get(uid) ?? [];
  }

  async saveJournal(uid: string, j: FirestoreJournalDoc): Promise<void> {
    const list = (this.journals.get(uid) ?? []).filter((x) => x.id !== j.id);
    list.push(j);
    this.journals.set(uid, list);
  }

  async deleteJournal(uid: string, id: string): Promise<void> {
    this.journals.set(
      uid,
      (this.journals.get(uid) ?? []).filter((x) => x.id !== id),
    );
  }

  async listReviews(uid: string): Promise<FirestoreReviewDoc[]> {
    return this.reviews.get(uid) ?? [];
  }

  async saveReview(uid: string, r: FirestoreReviewDoc): Promise<void> {
    const list = (this.reviews.get(uid) ?? []).filter((x) => x.id !== r.id);
    list.push(r);
    this.reviews.set(uid, list);
  }

  async listProfileFacts(uid: string): Promise<FirestoreProfileFactDoc[]> {
    return this.profileFacts.get(uid) ?? [];
  }

  async saveProfileFact(uid: string, f: FirestoreProfileFactDoc): Promise<void> {
    const list = (this.profileFacts.get(uid) ?? []).filter((x) => x.id !== f.id);
    list.push(f);
    this.profileFacts.set(uid, list);
  }

  async deleteProfileFact(uid: string, id: string): Promise<void> {
    this.profileFacts.set(
      uid,
      (this.profileFacts.get(uid) ?? []).filter((x) => x.id !== id),
    );
  }

  async listPrinciples(uid: string): Promise<FirestorePrincipleDoc[]> {
    return this.principles.get(uid) ?? [];
  }

  async savePrinciple(uid: string, p: FirestorePrincipleDoc): Promise<void> {
    const list = (this.principles.get(uid) ?? []).filter((x) => x.id !== p.id);
    list.push(p);
    this.principles.set(uid, list);
  }

  async getProfileSummary(uid: string): Promise<FirestoreProfileSummaryDoc | null> {
    return this.profileSummaries.get(uid) ?? null;
  }

  async saveProfileSummary(uid: string, s: FirestoreProfileSummaryDoc): Promise<void> {
    this.profileSummaries.set(uid, s);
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

test('POST /mcp rejects ?token= in URL and requires Authorization: Bearer header', async () => {
  const secret = 'test-rsa-private-key-material';
  const env = {
    FIREBASE_PROJECT_ID: 'starting-again-tracker',
    FIREBASE_DATABASE_ID: '(default)',
    FIREBASE_WEB_API_KEY: 'AIzaTestKey',
    FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({
      client_email: 'test@example.com',
      private_key: secret,
    }),
  };

  // Issue a valid OAuth access token via authorize + authorization_code exchange
  const regRes = await handleOAuthRegister(
    new Request('https://example.workers.dev/oauth/register', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        redirect_uris: ['https://claude.ai/api/mcp/auth_callback'],
      }),
    }),
    secret,
    {},
  );
  const { client_id } = (await regRes.json()) as { client_id: string };
  const fakeDb = {
    resolveTokenUid: async () => 'uid_hdr',
  } as unknown as FirestoreClient;
  const postAuth = await handleOAuthAuthorizePost(
    new Request('https://example.workers.dev/oauth/authorize', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        client_id,
        redirect_uri: 'https://claude.ai/api/mcp/auth_callback',
        saToken: 'sa_valid',
      }),
    }),
    env,
    secret,
    fakeDb,
    {},
  );
  const { redirectTo } = (await postAuth.json()) as { redirectTo: string };
  const code = new URL(redirectTo).searchParams.get('code')!;
  const tokRes = await handleOAuthToken(
    new Request('https://example.workers.dev/oauth/token', {
      method: 'POST',
      headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams({
        grant_type: 'authorization_code',
        code,
        client_id,
        redirect_uri: 'https://claude.ai/api/mcp/auth_callback',
      }),
    }),
    secret,
    {},
  );
  const { access_token } = (await tokRes.json()) as { access_token: string };

  // 1. Query ?token= must be rejected (even if Authorization header is also sent)
  const queryTokenRes = await worker.fetch(
    new Request(`https://example.workers.dev/mcp?token=${encodeURIComponent(access_token)}`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${access_token}`,
      },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'initialize' }),
    }),
    env,
  );
  assert.equal(queryTokenRes.status, 400);

  // 2. Query ?token= alone must also be rejected
  const queryOnlyRes = await worker.fetch(
    new Request('https://example.workers.dev/mcp?token=sa_legacy', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 2, method: 'initialize' }),
    }),
    env,
  );
  assert.equal(queryOnlyRes.status, 400);

  // 3. Missing Authorization header returns 401
  const missingAuthRes = await worker.fetch(
    new Request('https://example.workers.dev/mcp', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 3, method: 'initialize' }),
    }),
    env,
  );
  assert.equal(missingAuthRes.status, 401);

  // 4. Authorization: Bearer <token> succeeds
  const okRes = await worker.fetch(
    new Request('https://example.workers.dev/mcp', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${access_token}`,
      },
      body: JSON.stringify({ jsonrpc: '2.0', id: 4, method: 'initialize' }),
    }),
    env,
  );
  assert.equal(okRes.status, 200);
  const body = (await okRes.json()) as { result?: { serverInfo?: { name?: string } } };
  assert.equal(body.result?.serverInfo?.name, 'starting-again-mcp');
});

test('encodeFields and decodeDoc round-trip nested arrays and maps for Reflect docs', () => {
  const doc = {
    id: 'j_2026-12-16_1',
    date: '2026-12-16',
    mood: 5,
    topics: ['breaks', 'job hunt'],
    emptyList: [],
    plan: { when: 'After lunch', then: 'open DSA for 20 min' },
    transcript: [
      { role: 'agent', text: 'how did the day go?', time: '23:40' },
      { role: 'user', text: 'evening slid', time: null },
    ],
  };
  const encoded = encodeFields(doc);
  const decoded = decodeDoc<typeof doc>({ fields: encoded });
  assert.deepEqual(decoded, doc);
});

test('initialize instructions include recap/save-once block and prompts include yap & daily_review', async () => {
  const db = new MemoryBackend();
  const initRes = await handleMcpRpc(
    { jsonrpc: '2.0', id: 1, method: 'initialize' },
    'u-r1',
    db,
    NOW,
  );
  const instructions = (initRes?.result as { instructions: string }).instructions;
  for (const phrase of [
    '**Let him finish first.** Whether he’s logging, yapping or doing a review, by chat or voice, save nothing while he’s talking. Listen and keep a running list.',
    '**Recap, then save.**',
    '**Read once.**',
    '**Keep it light.**',
    '**Old rules still hold:**',
  ]) {
    assert.ok(instructions.includes(phrase), `Missing instruction phrase: ${phrase}`);
  }

  const listRes = await handleMcpRpc(
    { jsonrpc: '2.0', id: 2, method: 'prompts/list' },
    'u-r1',
    db,
    NOW,
  );
  const names = (listRes?.result as { prompts: Array<{ name: string }> }).prompts.map((p) => p.name);
  assert.ok(names.includes('yap'));
  assert.ok(names.includes('daily_review'));

  const yapPrompt = await handleMcpRpc(
    { jsonrpc: '2.0', id: 3, method: 'prompts/get', params: { name: 'yap' } },
    'u-r1',
    db,
    NOW,
  );
  const yapText = ((yapPrompt?.result as { messages: Array<{ content: { text: string } }> }).messages[0]).content.text;
  assert.ok(yapText.includes('get_yap_context'));
  assert.ok(yapText.includes('14416'));

  const dailyPrompt = await handleMcpRpc(
    { jsonrpc: '2.0', id: 4, method: 'prompts/get', params: { name: 'daily_review', arguments: { date: '2026-12-16' } } },
    'u-r1',
    db,
    NOW,
  );
  const dailyText = ((dailyPrompt?.result as { messages: Array<{ content: { text: string } }> }).messages[0]).content.text;
  assert.ok(dailyText.includes('2026-12-16'));
  assert.ok(dailyText.includes('save_review'));
});

test('Reflect workflow: save_journal + cd marker, get_yap_context, save_review edit history, profile facts & principles', async () => {
  const db = new MemoryBackend();
  const t1 = new Date('2026-12-16T18:16:00.000Z');
  const t2 = new Date('2026-12-17T04:10:00.000Z');
  const call = (id: number, name: string, args: Record<string, unknown>, now = t1) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id, method: 'tools/call', params: { name, arguments: args } },
      'u-ref',
      db,
      now,
    );
  const parse = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);
  const isErr = (r: unknown) => (r as { result: { isError?: boolean } }).result.isError === true;

  // Reject audio fields in save_journal
  assert.ok(isErr(await call(1, 'save_journal', {
    date: '2026-12-15',
    summary: 'Audio attempt',
    audio_url: 'https://example.com/a.mp3',
  })));

  // Save Dec 15 yap (with a plan for Dec 16) + companion cd event
  const j15 = parse(await call(2, 'save_journal', {
    request_id: 'yap-2026-12-15',
    date: '2026-12-15',
    input: 'voice',
    app: 'claude',
    transcript: [
      { role: 'agent', text: 'how did today go?' },
      { role: 'user', text: 'evening slipped' },
    ],
    summary: 'Evening slipped after office.',
    quotes: ['evening slipped'],
    plan: { when: 'When I finish lunch', then: 'study 20 min' },
    mood: 5,
    topics: ['study', 'breaks'],
    proposed_events: [{ text: 'Walked 20 min', status: 'pending' }],
  }));
  assert.equal(j15.cdEventAdded, true);
  assert.equal(j15.deduplicated, false);
  const events = await db.listEvents('u-ref');
  assert.equal(events.filter((e) => e.type === 'cd' && e.label === j15.saved.id).length, 1);

  // Retry same request_id must deduplicate without duplicating cd or journal
  const j15Dup = parse(await call(3, 'save_journal', {
    request_id: 'yap-2026-12-15',
    date: '2026-12-15',
    summary: 'Evening slipped after office.',
  }));
  assert.equal(j15Dup.deduplicated, true);
  assert.equal((await db.listJournals('u-ref')).length, 1);

  // Seed Dec 16 events: explicit 0 tea, explicit 0 study, no cigarettes logged (stays null)
  await call(4, 'log_events', {
    request_id: 'ev-16',
    events: [
      { date: '2026-12-15', time: '23:30', end_time: '07:30', type: 'sleep', qty: 8, unit: 'h' },
      { date: '2026-12-16', type: 'tea', qty: 0 },
      { date: '2026-12-16', type: 'study', qty: 0, unit: 'min', label: 'DSA' },
      { date: '2026-12-16', type: 'job_action', label: 'interview', note: 'Acme' },
    ],
  });

  // Principles: add verbatim and deduplicate
  const pr1 = parse(await call(5, 'add_principle', {
    text: 'Do the work fully, let go of the result.',
    source: { type: 'yap', id: j15.saved.id, date: '2026-12-15' },
  }));
  const prDup = parse(await call(6, 'add_principle', {
    text: 'Do the work fully, let go of the result.',
  }));
  assert.equal(prDup.deduplicated, true);
  const prList = parse(await call(7, 'get_principles', {}));
  assert.equal(prList.principles.length, 1);
  assert.equal(prList.principles[0].id, pr1.saved.id);

  // Profile facts: inferred guess cannot confirm automatically; user correction supersedes old guess
  assert.ok(isErr(await call(8, 'propose_profile_fact', {
    section: 'triggers',
    text: 'Tea causes cigs',
    kind: 'inferred',
    confirmed_by_user: true,
  })));
  const guess = parse(await call(9, 'propose_profile_fact', {
    section: 'triggers',
    text: 'Tea causes cigs',
    kind: 'inferred',
    source: { type: 'yap', id: j15.saved.id, date: '2026-12-15' },
  }));
  assert.equal(guess.saved.status, 'proposed');

  const correction = parse(await call(10, 'propose_profile_fact', {
    section: 'triggers',
    text: 'I go for the cig, tea is just there',
    kind: 'stated',
    supersedes_id: guess.saved.id,
    source: { type: 'yap', id: j15.saved.id, date: '2026-12-15' },
  }));
  assert.equal(correction.saved.status, 'confirmed');
  assert.equal(correction.retired.status, 'retired');
  assert.equal(correction.retired.supersededBy, correction.saved.id);

  const pendingGuess = parse(await call(11, 'propose_profile_fact', {
    section: 'what_helps',
    text: '20 min walk after dinner helps',
    kind: 'inferred',
    source: { type: 'review', date: '2026-12-15' },
  }));

  // Save a daily review for Dec 15, then edit it and verify createdAt preserved & editedAt updated
  const rev1 = parse(await call(12, 'save_review', {
    level: 'daily',
    period: { start: '2026-12-15', end: '2026-12-15' },
    body: 'First draft review.',
    one_thing: 'Open DSA for 20 min after lunch.',
    inputs: { event_count: 1, journal_ids: [j15.saved.id], lower_review_ids: [] },
  }, t1));
  assert.equal(rev1.saved.hasJournal, true);

  const rev2 = parse(await call(13, 'save_review', {
    level: 'daily',
    period_start: '2026-12-15',
    period_end: '2026-12-15',
    body: 'Edited morning review.',
    one_thing: 'Open DSA for 20 min after lunch.',
    profile_summary: 'Flutter dev building habits steadily.',
  }, t2));
  assert.equal(rev2.saved.id, rev1.saved.id);
  assert.equal(rev2.saved.createdAt, t1.toISOString());
  assert.equal(rev2.saved.editedAt, t2.toISOString());
  assert.equal(rev2.profileSummaryUpdated, true);

  // Confirm pending guess via set_profile_fact_status
  const confirmed = parse(await call(14, 'set_profile_fact_status', {
    id: pendingGuess.saved.id,
    status: 'confirmed',
  }, t2));
  assert.equal(confirmed.saved.status, 'confirmed');

  // get_profile defaults to confirmed only; status='all' returns all 3
  const profConfirmed = parse(await call(15, 'get_profile', {}));
  assert.equal(profConfirmed.facts.length, 2);
  assert.equal(profConfirmed.counts.confirmed, 2);
  assert.equal(profConfirmed.counts.retired, 1);
  assert.equal(profConfirmed.summary.text, 'Flutter dev building habits steadily.');

  // get_yap_context for Dec 16 verifies zero vs null, yesterday plan, reviews, threads, yaps, confirmed profile, principles
  const ctx = parse(await call(16, 'get_yap_context', { date: '2026-12-16' }, t2));
  assert.equal(ctx.todaySoFar.tea, 0);
  assert.equal(ctx.todaySoFar.studyMin, 0);
  assert.equal(ctx.todaySoFar.cigarettes.count, null);
  assert.equal(ctx.todaySoFar.sleep.hours, 8);
  assert.equal(ctx.yesterdayPlan.fromDate, '2026-12-15');
  assert.equal(ctx.recentDays.length, 1);
  assert.equal(ctx.lastThreeYaps.length, 1);
  assert.equal(ctx.profile.length, 2);
  assert.ok(ctx.profile.every((f: { id: string }) => f.id !== guess.saved.id));
  assert.equal(ctx.principles.length, 1);
  assert.ok(ctx.openThreads.some((s: string) => s.includes('Walked 20 min')));
});

test('viewer reflect actions handle delete_journal + cd void, fact confirm/retire+correction, edit_fact, and delete_fact', async () => {
  const db = new MemoryBackend();
  const t1 = new Date('2026-12-18T10:00:00.000Z');
  await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 1,
      method: 'tools/call',
      params: {
        name: 'save_journal',
        arguments: {
          request_id: 'vj-1',
          date: '2026-12-17',
          summary: 'To delete later',
        },
      },
    },
    'u-v',
    db,
    t1,
  );
  const jId = (await db.listJournals('u-v'))[0].id;
  const delJ = await handleViewerReflectAction(
    { action: 'delete_journal', id: jId },
    'u-v',
    db,
    t1,
  );
  assert.equal(delJ.status, 200);
  assert.equal((await db.listJournals('u-v')).length, 0);
  const voids = (await db.listEvents('u-v')).filter((e) => e.type === 'void');
  assert.equal(voids.length, 1);
  assert.equal(voids[0].label, `cd_${jId}`);

  const propRes = await handleMcpRpc(
    {
      jsonrpc: '2.0',
      id: 2,
      method: 'tools/call',
      params: {
        name: 'propose_profile_fact',
        arguments: {
          section: 'triggers',
          text: 'Tea triggers smoking',
          kind: 'inferred',
          source: { type: 'yap', date: '2026-12-17' },
        },
      },
    },
    'u-v',
    db,
    t1,
  );
  const fId = JSON.parse(
    ((propRes?.result as { content: Array<{ text: string }> }).content[0]).text,
  ).saved.id;

  // Retire with owner's correction text -> creates stated+confirmed replacement
  const retireWithFix = await handleViewerReflectAction(
    {
      action: 'set_fact_status',
      id: fId,
      status: 'retired',
      correction_text: 'I go for the cig, tea is just there',
    },
    'u-v',
    db,
    t1,
  );
  assert.equal(retireWithFix.status, 200);
  const allFacts = await db.listProfileFacts('u-v');
  assert.equal(allFacts.length, 2);
  const newFact = allFacts.find((f) => f.id !== fId)!;
  assert.equal(newFact.kind, 'stated');
  assert.equal(newFact.status, 'confirmed');

  // Edit fact text and then delete it
  const editRes = await handleViewerReflectAction(
    { action: 'edit_fact', id: newFact.id, text: 'Breaks trigger cigs, not tea' },
    'u-v',
    db,
    t1,
  );
  assert.equal(editRes.status, 200);
  assert.equal(
    (await db.listProfileFacts('u-v')).find((f) => f.id === newFact.id)?.text,
    'Breaks trigger cigs, not tea',
  );

  const delF = await handleViewerReflectAction(
    { action: 'delete_fact', id: newFact.id },
    'u-v',
    db,
    t1,
  );
  assert.equal(delF.status, 200);
  assert.equal((await db.listProfileFacts('u-v')).length, 1);
});

test('Reflect MCP edge cases: get_yap_context midnight note, save_review sections/numbers, get_profile filters, set_profile_fact_status retire', async () => {
  const db = new MemoryBackend();
  // 20:00 UTC on Dec 17 = 01:30 IST on Dec 18 (< 04:00 IST triggers dayBoundaryNote)
  const afterMidnightUtc = new Date('2026-12-17T20:00:00.000Z');
  const call = (id: number, name: string, args: Record<string, unknown>) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id, method: 'tools/call', params: { name, arguments: args } },
      'u-edge',
      db,
      afterMidnightUtc,
    );
  const parse = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);
  const isErr = (r: unknown) => (r as { result: { isError?: boolean } }).result.isError === true;

  // get_yap_context with omitted date defaults to IST today & emits midnight boundary note
  const ctxMidnight = parse(await call(1, 'get_yap_context', {}));
  assert.equal(ctxMidnight.date, '2026-12-18');
  assert.ok(String(ctxMidnight.dayBoundaryNote).includes('after midnight IST'));

  // save_review with sections, numbers, lower_review_ids, and validation of reversed dates
  assert.ok(
    isErr(
      await call(2, 'save_review', {
        level: 'weekly',
        period_start: '2026-12-14',
        period_end: '2026-12-07',
        body: 'bad',
        one_thing: 'bad',
      }),
    ),
  );
  const wk = parse(
    await call(3, 'save_review', {
      level: 'weekly',
      period_start: '2026-12-07',
      period_end: '2026-12-13',
      sections: [{ label: 'Numbers', text: 'Steady week' }],
      numbers: { cigsAvg: 3.5, days: 7 },
      body: 'Weekly arc stayed steady.',
      one_thing: 'Protect morning focus.',
      inputs: {
        event_count: 25,
        lower_review_ids: ['daily_2026-12-12_2026-12-12'],
      },
    }),
  );
  assert.equal(wk.saved.id, 'weekly_2026-12-07_2026-12-13');
  assert.equal(wk.saved.sections.length, 1);
  assert.equal(wk.saved.numbers.cigsAvg, 3.5);

  // propose_profile_fact deduplication bumps timesSeen & merges evidence
  const f1 = parse(
    await call(4, 'propose_profile_fact', {
      section: 'patterns',
      text: 'Walk helps reset after work',
      kind: 'inferred',
      source: { type: 'review', id: wk.saved.id, date: '2026-12-13' },
    }),
  );
  const f1Dup = parse(
    await call(5, 'propose_profile_fact', {
      section: 'patterns',
      text: '  Walk helps reset after work ',
      kind: 'inferred',
      source: { type: 'yap', id: 'j-dec14', date: '2026-12-14' },
    }),
  );
  assert.equal(f1Dup.deduplicated, true);
  assert.equal(f1Dup.saved.timesSeen, 2);
  assert.deepEqual(f1Dup.saved.evidence.sort(), [wk.saved.id, 'j-dec14'].sort());

  // set_profile_fact_status retiring a fact + unknown id error
  assert.ok(isErr(await call(6, 'set_profile_fact_status', { id: 'missing', status: 'retired' })));
  const ret = parse(
    await call(7, 'set_profile_fact_status', {
      id: f1.saved.id,
      status: 'retired',
      retired_reason: 'No longer commutes daily',
    }),
  );
  assert.equal(ret.saved.status, 'retired');
  assert.equal(ret.saved.retiredReason, 'No longer commutes daily');

  // get_profile status filters
  const pProposed = parse(await call(8, 'get_profile', { status: 'proposed' }));
  assert.equal(pProposed.facts.length, 0);
  const pRetired = parse(await call(9, 'get_profile', { status: 'retired' }));
  assert.equal(pRetired.facts.length, 1);
  const pAll = parse(await call(10, 'get_profile', { status: 'all' }));
  assert.equal(pAll.counts.retired, 1);
});

test('get_reviews filters by level, period overlap, newest first, and weekly_review references get_reviews', async () => {
  const db = new MemoryBackend();
  const t1 = new Date('2026-12-18T10:00:00.000Z');
  const call = (id: number, name: string, args: Record<string, unknown>) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id, method: 'tools/call', params: { name, arguments: args } },
      'u-rev',
      db,
      t1,
    );
  const parse = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);
  const isErr = (r: unknown) => (r as { result: { isError?: boolean } }).result.isError === true;

  await call(1, 'save_review', {
    level: 'daily',
    period_start: '2026-12-06',
    period_end: '2026-12-06',
    body: 'Daily Dec 6.',
    one_thing: 'Sleep earlier.',
  });
  await call(2, 'save_review', {
    level: 'daily',
    period_start: '2026-12-09',
    period_end: '2026-12-09',
    body: 'Daily Dec 9.',
    one_thing: 'Walk 20 min.',
  });
  await call(3, 'save_review', {
    level: 'weekly',
    period_start: '2026-12-07',
    period_end: '2026-12-13',
    written_at: null,
    migrated_from_sheet: true,
    sections: [{ label: 'NUMBERS', text: '7 days.' }],
    body: 'Weekly Dec 7-13.',
    one_thing: 'Cut afternoon cig.',
  });
  await call(4, 'save_review', {
    level: 'biweekly',
    period_start: '2026-11-23',
    period_end: '2026-12-06',
    body: 'Biweekly ending Dec 6.',
    one_thing: 'Keep bedtime steady.',
  });

  // Unfiltered sorted newest first by period_end desc
  const all = parse(await call(5, 'get_reviews', {}));
  assert.equal(all.reviews.length, 4);
  assert.equal(all.reviews[0].id, 'weekly_2026-12-07_2026-12-13');
  assert.equal(all.reviews[0].written_at, null);
  assert.equal(all.reviews[0].migrated_from_sheet, true);
  assert.deepEqual(all.reviews[0].period, { start: '2026-12-07', end: '2026-12-13' });
  assert.equal(all.reviews[0].one_thing, 'Cut afternoon cig.');
  assert.equal(all.reviews[0].sections.length, 1);

  // Filter by level + period overlap (2026-12-07..2026-12-13 overlaps only Dec 9 daily)
  const weekDaily = parse(
    await call(6, 'get_reviews', {
      level: 'daily',
      from: '2026-12-07',
      to: '2026-12-13',
    }),
  );
  assert.equal(weekDaily.reviews.length, 1);
  assert.equal(weekDaily.reviews[0].id, 'daily_2026-12-09_2026-12-09');

  // Limit + reversed range rejection
  const limited = parse(await call(7, 'get_reviews', { limit: 2 }));
  assert.equal(limited.returned, 2);
  assert.equal(limited.totalMatched, 4);
  assert.ok(isErr(await call(8, 'get_reviews', { from: '2026-12-15', to: '2026-12-01' })));
  assert.ok(isErr(await call(9, 'get_reviews', { level: 'hourly' })));

  // weekly_review prompt tells agent to call get_reviews
  const wkPrompt = await handleMcpRpc(
    { jsonrpc: '2.0', id: 10, method: 'prompts/get', params: { name: 'weekly_review' } },
    'u-rev',
    db,
    t1,
  );
  const wkText = ((wkPrompt?.result as { messages: Array<{ content: { text: string } }> }).messages[0]).content.text;
  assert.ok(wkText.includes('get_reviews'));
});

test('FirestoreClient surfaces 429 quota errors instead of returning [] and executes bounded :runQuery calls', async () => {
  const sa = { client_email: 'sa@test.iam.gserviceaccount.com', private_key: 'unused' };
  const failingClient = new FirestoreClient('proj', '(default)', sa, {
    tokenProvider: async () => 'tok',
    fetcher: async () => new Response('Quota exceeded', { status: 429 }),
  });

  for (const call of [
    () => failingClient.listReviews('u1'),
    () => failingClient.listProfileFacts('u1'),
    () => failingClient.listPrinciples('u1'),
    () => failingClient.listProjects('u1'),
    () => failingClient.listCommitments('u1'),
    () => failingClient.listJournals('u1'),
    () => failingClient.listEventsSince('u1', '2026-12-10'),
    () => failingClient.listEventsByTypes('u1', ['work', 'void']),
    () => failingClient.listEventsByPayRefs('u1', ['UTR1']),
    () => failingClient.getEvent('u1', 'ev1'),
  ]) {
    await assert.rejects(call, /429/);
  }

  const seenQueries: Array<{ url: string; method: string; body?: Record<string, unknown> }> = [];
  const client = new FirestoreClient('proj', '(default)', sa, {
    tokenProvider: async () => 'tok',
    fetcher: async (input, init) => {
      const url = String(input);
      const method = init?.method ?? 'GET';
      const body = init?.body ? (JSON.parse(String(init.body)) as Record<string, unknown>) : undefined;
      seenQueries.push({ url, method, body });

      if (url.endsWith('/events/missing')) {
        return new Response('Not found', { status: 404 });
      }
      if (url.endsWith('/events/cd_j1')) {
        return new Response(
          JSON.stringify({ fields: encodeFields({ id: 'cd_j1', date: '2026-12-20', type: 'cd', approx: false, source: 'mcp' }) }),
          { status: 200 },
        );
      }

      const where = (body?.structuredQuery as { where?: { fieldFilter?: { field?: { fieldPath?: string } } } })?.where;
      const fieldPath = where?.fieldFilter?.field?.fieldPath;
      if (fieldPath === 'payRef') {
        return new Response(
          JSON.stringify([
            { readTime: '2026-12-21T00:00:00Z' },
            {
              document: {
                fields: encodeFields({
                  id: 'sp_1',
                  date: '2026-12-20',
                  type: 'spend',
                  amountInr: 120,
                  category: 'food.eating_out',
                  payRef: 'UTR1',
                  approx: false,
                  source: 'mcp',
                }),
              },
            },
          ]),
          { status: 200 },
        );
      }
      if (fieldPath === 'label') {
        return new Response(
          JSON.stringify([
            {
              document: {
                fields: encodeFields({
                  id: 'void_1',
                  date: '2026-12-21',
                  type: 'void',
                  label: 'sp_1',
                  approx: false,
                  source: 'mcp',
                }),
              },
            },
          ]),
          { status: 200 },
        );
      }
      return new Response(JSON.stringify([{ readTime: '2026-12-21T00:00:00Z' }]), { status: 200 });
    },
  });

  assert.equal(await client.getEvent('u1', 'missing'), null);
  assert.equal((await client.getEvent('u1', 'cd_j1'))?.id, 'cd_j1');

  const sinceEmpty = await client.listEventsSince('u1', '2026-12-10');
  assert.deepEqual(sinceEmpty, []);
  const payRes = await client.listEventsByPayRefs('u1', ['UTR1']);
  assert.deepEqual(payRes.map((e) => e.id).sort(), ['sp_1', 'void_1']);
  assert.equal(seenQueries.filter((q) => q.url.includes(':runQuery')).length, 3);
});

test('bounded event query paths skip full-collection listEvents and Digital Sumit sections/anchors work', async () => {
  class QueryTrackingBackend extends MemoryBackend {
    calls: string[] = [];

    override async listEvents(uid: string): Promise<FirestoreEventDoc[]> {
      this.calls.push('listEvents');
      return super.listEvents(uid);
    }

    async listEventsSince(uid: string, sinceDate: string): Promise<FirestoreEventDoc[]> {
      this.calls.push(`listEventsSince:${sinceDate}`);
      return (await super.listEvents(uid)).filter((e) => e.date >= sinceDate);
    }

    async listEventsByTypes(uid: string, types: string[]): Promise<FirestoreEventDoc[]> {
      this.calls.push(`listEventsByTypes:${types.join(',')}`);
      return (await super.listEvents(uid)).filter((e) => types.includes(e.type));
    }

    async listEventsByPayRefs(uid: string, payRefs: string[]): Promise<FirestoreEventDoc[]> {
      this.calls.push(`listEventsByPayRefs:${payRefs.join(',')}`);
      const matched = (await super.listEvents(uid)).filter(
        (e) => e.payRef && payRefs.includes(e.payRef),
      );
      const ids = new Set(matched.map((m) => m.id));
      const voids = (await super.listEvents(uid)).filter(
        (e) => e.type === 'void' && e.label && ids.has(e.label),
      );
      return [...matched, ...voids];
    }

    async getEvent(uid: string, id: string): Promise<FirestoreEventDoc | null> {
      this.calls.push(`getEvent:${id}`);
      return (await super.listEvents(uid)).find((e) => e.id === id) ?? null;
    }
  }

  const db = new QueryTrackingBackend();
  const t = new Date('2026-12-21T06:00:00.000Z');
  const call = (id: number, name: string, args: Record<string, unknown>) =>
    handleMcpRpc(
      { jsonrpc: '2.0', id, method: 'tools/call', params: { name, arguments: args } },
      'u-opt',
      db,
      t,
    );
  const parse = (r: unknown) =>
    JSON.parse(((r as { result: { content: Array<{ text: string }> } }).result.content[0]).text);
  const isErr = (r: unknown) => (r as { result: { isError?: boolean } }).result.isError === true;

  await db.createEventsIdempotent('u-opt', [
    {
      id: 'old_study',
      date: '2026-11-15',
      type: 'study',
      qty: 30,
      unit: 'min',
      label: 'DSA',
      approx: false,
      source: 'mcp',
    },
    {
      id: 'recent_cig',
      date: '2026-12-20',
      type: 'cigarette',
      qty: 2,
      approx: false,
      source: 'mcp',
    },
    {
      id: 'work_1',
      date: '2026-12-19',
      type: 'work',
      label: 'starting_again',
      category: 'feature',
      note: 'Quota fix',
      approx: false,
      source: 'mcp',
    },
    {
      id: 'sp_existing',
      date: '2026-12-20',
      type: 'spend',
      amountInr: 40,
      category: 'food.tea_coffee',
      payRef: 'UTR_DUP',
      approx: false,
      source: 'mcp',
    },
    {
      id: 'void_dup',
      date: '2026-12-21',
      type: 'void',
      label: 'sp_existing',
      approx: false,
      source: 'mcp',
    },
  ]);

  // 1. New sections, confidence, note, invalid confidence rejection, and idempotent explicit id.
  assert.ok(
    isErr(
      await call(1, 'propose_profile_fact', {
        section: 'preferences',
        text: 'Blunt feedback',
        confidence: 'extreme',
      }),
    ),
  );
  const pref = parse(
    await call(2, 'propose_profile_fact', {
      id: 'seed_cm14',
      section: 'preferences',
      text: 'Blunt, casual, action first',
      kind: 'stated',
      confidence: 'high',
      note: 'From memory preferences',
      confirmed_by_user: true,
      source: { type: 'chat', date: '2026-12-16', label: 'memory: preferences' },
    }),
  );
  assert.equal(pref.saved.id, 'seed_cm14');
  assert.equal(pref.saved.status, 'confirmed');
  assert.equal(pref.saved.confidence, 'high');
  assert.equal(pref.saved.note, 'From memory preferences');

  // Re-running same explicit id must not overwrite or throw.
  const prefReplay = parse(
    await call(3, 'propose_profile_fact', {
      id: 'seed_cm14',
      section: 'preferences',
      text: 'Different wording ignored on idempotent seed replay',
      kind: 'stated',
      source: { type: 'chat', date: '2026-12-16' },
    }),
  );
  assert.equal(prefReplay.deduplicated, true);
  assert.equal(prefReplay.saved.text, 'Blunt, casual, action first');

  // Seed 65 confirmed pattern facts to ensure anchor preference fact isn't evicted by the 60-fact cap.
  for (let i = 0; i < 65; i++) {
    await db.saveProfileFact('u-opt', {
      id: `pat_${i}`,
      section: 'patterns',
      text: `Pattern ${i}`,
      kind: 'inferred',
      status: 'confirmed',
      source: { type: 'review', date: '2026-12-20' },
      createdAt: '2026-12-20T10:00:00.000Z',
      confirmedAt: '2026-12-20T10:00:00.000Z',
      lastSeenAt: '2026-12-21T05:00:00.000Z',
      evidence: [],
      timesSeen: 1,
    });
  }

  // 2. Bounded queries on get_brief, get_work_summary, get_yap_context, log_events(pay_ref), delete_journal.
  await call(4, 'get_brief', { days: 7 });
  await call(5, 'get_work_summary', { days: 90 });
  const yapCtx = parse(await call(6, 'get_yap_context', { date: '2026-12-21' }));
  assert.equal(yapCtx.profile.length, 60);
  assert.ok(
    (yapCtx.profile as Array<{ id: string }>).some((f) => f.id === 'seed_cm14'),
    'Anchor preferences fact must stay in get_yap_context even with 65 newer pattern facts',
  );
  assert.ok(
    (yapCtx.openThreads as string[]).some((s) => s.includes('2026-11-15')),
    'get_yap_context still knows last study date across history via study query',
  );

  // Voided UTR_DUP is allowed again via listEventsByPayRefs.
  const logRes = parse(
    await call(7, 'log_events', {
      request_id: 'req-pay-ok',
      events: [
        {
          date: '2026-12-21',
          type: 'spend',
          amount_inr: 40,
          category: 'food.tea_coffee',
          pay_ref: 'UTR_DUP',
        },
      ],
    }),
  );
  assert.equal(logRes.added, 1);

  const savedJ = parse(
    await call(8, 'save_journal', {
      request_id: 'j-opt-1',
      date: '2026-12-21',
      summary: 'Test journal',
    }),
  );
  await handleViewerReflectAction(
    { action: 'delete_journal', id: savedJ.saved.id },
    'u-opt',
    db,
    t,
  );

  assert.ok(!db.calls.includes('listEvents'), `Expected bounded queries only, got: ${db.calls.join(', ')}`);
  assert.ok(db.calls.includes('listEventsSince:2026-12-14'));
  assert.ok(db.calls.includes('listEventsSince:2026-12-08'));
  assert.ok(db.calls.includes('listEventsByTypes:work,void'));
  assert.ok(db.calls.includes('listEventsByTypes:study,void'));
  assert.ok(db.calls.includes('listEventsByPayRefs:UTR_DUP'));
  assert.ok(db.calls.includes(`getEvent:${savedJ.cdEventId}`));
});

test('worker /mcp returns clean 429 JSON when Firestore token lookup hits quota', async () => {
  const { privateKey } = generateKeyPairSync('rsa', {
    modulusLength: 2048,
    privateKeyEncoding: { type: 'pkcs8', format: 'pem' },
    publicKeyEncoding: { type: 'spki', format: 'pem' },
  });
  const origFetch = globalThis.fetch;
  globalThis.fetch = (async (input: RequestInfo | URL) => {
    const url = String(input);
    if (url === 'https://oauth2.googleapis.com/token') {
      return new Response(
        JSON.stringify({ access_token: 'mock-sa-token', expires_in: 3600 }),
        { status: 200 },
      );
    }
    return new Response('Quota exceeded', { status: 429 });
  }) as typeof fetch;

  try {
    const res = await worker.fetch(
      new Request('https://example.workers.dev/mcp', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Authorization: 'Bearer sa_test_token',
        },
        body: JSON.stringify({ jsonrpc: '2.0', id: 1, method: 'initialize' }),
      }),
      {
        FIREBASE_PROJECT_ID: 'proj',
        FIREBASE_DATABASE_ID: '(default)',
        FIREBASE_WEB_API_KEY: 'key',
        FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({
          client_email: 'sa@test.iam.gserviceaccount.com',
          private_key: privateKey,
        }),
      },
    );
    assert.equal(res.status, 429);
    const body = (await res.json()) as { error?: string };
    assert.match(body.error ?? '', /429/);
  } finally {
    globalThis.fetch = origFetch;
  }
});

const commuteCases = JSON.parse(
  readFileSync(new URL('../../test_data/commute.json', import.meta.url), 'utf8'),
) as Array<{
  date: string; minutes: number; partial: boolean; durations: number[]; wait: number[];
  rows: Array<Partial<FirestoreEventDoc> & { type: string }>;
}>;
const commuteEvents = commuteCases.flatMap(({ date, rows }) =>
  rows.map((row, i) => ({ id: date + '-' + i, date, source: 'chat', approx: false, ...row })),
);

for (const fixture of commuteCases) {
  test('door-to-door commute ' + fixture.date, () => {
    const today = commuteEvents.filter(e => e.date === fixture.date);
    const next = commuteEvents.filter(e => fixture.rows.some(r => r.date === e.date && r.date !== fixture.date));
    const day = commuteDay(today, next);
    assert.equal(day.minutes, fixture.minutes);
    assert.equal(day.partial, fixture.partial);
    assert.deepEqual(day.trips.map(t => t.minutes), fixture.durations);
    assert.deepEqual(day.trips.map(t => t.waitMin), fixture.wait);
    assert.equal(day.trips.at(-1)?.open, fixture.partial);
    if (today[0].type === 'depart') assert.equal(day.trips[0].direction, 'office');
    if (next.length) {
      assert.equal(day.trips[0].end, '00:40');
      assert.equal(day.trips[0].legs[0].end, '00:40');
      const brief = buildBrief([...today, ...next], [], 1, next[0].date);
      assert.equal(brief.daily[0].commuteMin, null);
      assert.equal(brief.daily[0].commutePartial, false);
    }
  });
}

test('get_brief and get_yap_context share commute totals and retain raw rows', async () => {
  const db = new MemoryBackend();
  db.events.set('u', commuteEvents);
  const call = async (name: string, args: Record<string, unknown>) => {
    const response = await handleMcpRpc(
      { jsonrpc: '2.0', id: 1, method: 'tools/call', params: { name, arguments: args } },
      'u', db, new Date('2026-12-22T07:00:00Z'),
    );
    return JSON.parse((response as { result: { content: { text: string }[] } }).result.content[0].text);
  };
  const brief = await call('get_brief', { days: 7, end_date: '2026-12-22' });
  assert.equal(brief.totals.commuteAvgMin, 217.5);
  assert.equal(brief.totals.commutePartialDays, 3);
  assert.equal(brief.daily[3].commuteMin, null);
  assert.equal(brief.daily[6].commuteMin, 96);
  assert.equal(brief.daily[6].commutePartial, false);
  for (const row of brief.daily) {
    const ctx = await call('get_yap_context', { date: row.date });
    const { commute, commuteTotal } = ctx.todaySoFar;
    assert.equal(commuteTotal.minutes, row.commuteMin);
    assert.equal(commuteTotal.partial, row.commutePartial);
    if (row.date === '2026-12-22') {
      assert.equal(commute.length, 3);
      assert.equal(commuteTotal.trips[0].waitMin, 16);
      assert.equal(commuteTotal.trips[0].legs[0].open, true);
    }
  }
});

test('commute points require time and place and reject ride and money fields', () => {
  for (const type of ['depart', 'reach']) {
    const row = { type, date: '2026-12-22', time: '08:00', label: type === 'depart' ? 'flat' : 'office' };
    const normalize = (fields: Record<string, unknown>) =>
      normalizeEventInput({ ...row, ...fields }, 'check', 0, '2026-12-22T07:00:00Z');
    assert.equal(formatEventSummary(normalize({}).event!), type === 'depart' ? 'Left flat' : 'Reached office');
    for (const invalid of [{ end_time: '08:01' }, { qty: 0 }, { amount_inr: 1 }, { label: '' }, { time: null }]) {
      assert.ok(normalize(invalid).error);
    }
  }
});

test('an unknown duration is null and an early new departure stays on its own date', () => {
  const board = { id: 'b', date: '2026-12-21', type: 'bus_board', time: '23:00', approx: false, source: 'chat' };
  const walk = [
    { ...board, id: 'd', date: '2026-12-22', type: 'depart', time: '02:00', label: 'flat' },
    { ...board, id: 'a', date: '2026-12-22', type: 'reach', time: '02:10', label: 'park' },
  ];
  const brief = buildBrief([board, ...walk], [], 2, '2026-12-22');
  assert.deepEqual(brief.daily.map(d => d.commuteMin), [null, 10]);
  assert.deepEqual(brief.daily.map(d => d.commutePartial), [true, false]);
  assert.equal(brief.totals.commuteAvgMin, null);
});
