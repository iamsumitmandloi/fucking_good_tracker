export interface ServiceAccount {
  client_email: string;
  private_key: string;
  project_id?: string;
}

export interface FirestoreEventDoc {
  id: string;
  date: string;
  time?: string | null;
  endTime?: string | null;
  type: string;
  qty?: number | null;
  unit?: string | null;
  label?: string | null;
  amountInr?: number | null;
  category?: string | null;
  approx: boolean;
  source: string;
  note?: string | null;
  trigger?: string | null;
  // Spend system (docs/SPEND_SYSTEM.md): on spend rows; merchant + payRef also on transfer rows.
  channel?: string | null;
  merchant?: string | null;
  bucket?: string | null;
  orderRef?: string | null;
  payRef?: string | null;
  place?: string | null;
  purpose?: string | null;
  requestId?: string | null;
  createdAt?: string | null;
}

export interface FirestoreCommitmentDoc {
  id: string;
  weekStart: string;
  text: string;
  metric?: string | null;
  targetCount?: number | null;
  status: 'active' | 'removed';
  createdAt: string;
  updatedAt?: string;
  removedAt?: string | null;
}

export interface FirestoreProjectDoc {
  id: string;
  name: string;
  kind: 'office' | 'personal';
  status: 'active' | 'paused' | 'shipped';
  currentWork?: string | null;
  nextStep?: string | null;
  blockers?: string | null;
  links?: string | null;
  lastWorkedDate?: string | null;
  createdAt: string;
  updatedAt: string;
}

export interface FirestoreUserProfileDoc {
  id?: string;
  cigBudget?: number | null;
  proteinTargetG?: number | null;
  targetDate?: string | null;
}

export type JournalInputKind = 'chat' | 'text' | 'voice';
export type ProposedEventStatus = 'pending' | 'logged' | 'dropped';

export interface JournalTurn {
  role: string;
  text: string;
  time?: string | null;
}

export interface JournalPlan {
  when: string;
  then: string;
}

export interface JournalProposedEvent {
  text: string;
  status: ProposedEventStatus;
  eventId?: string | null;
}

export interface FirestoreJournalDoc {
  id: string;
  date: string;
  startedAt: string;
  endedAt: string;
  input: JournalInputKind;
  app: string;
  transcript: JournalTurn[];
  summary: string;
  quotes: string[];
  plan?: JournalPlan | null;
  mood?: number | null;
  topics: string[];
  proposedEvents: JournalProposedEvent[];
  lens?: string | null;
  note?: string | null;
  cdEventId?: string | null;
  requestId?: string | null;
  createdAt: string;
  editedAt: string;
}

export type ReviewLevel =
  | 'daily'
  | 'weekly'
  | 'biweekly'
  | 'monthly'
  | 'quarterly'
  | 'halfyearly'
  | 'yearly';

export interface ReviewSection {
  label: string;
  text: string;
}

export interface ReviewInputs {
  eventCount: number;
  journalIds: string[];
  lowerReviewIds: string[];
  note?: string | null;
}

export interface FirestoreReviewDoc {
  id: string;
  level: ReviewLevel;
  periodStart: string;
  periodEnd: string;
  writtenAt: string | null;
  writtenBy: string;
  body: string;
  sections?: ReviewSection[] | null;
  numbers?: Record<string, unknown> | null;
  oneThing: string;
  hasJournal: boolean;
  inputs: ReviewInputs;
  migratedFromSheet?: boolean;
  createdAt: string;
  editedAt: string;
}

export type ProfileFactSection =
  | 'goals'
  | 'values'
  | 'preferences'
  | 'career'
  | 'finances'
  | 'health'
  | 'people'
  | 'triggers'
  | 'what_helps'
  | 'strengths'
  | 'limits'
  | 'patterns';

export type ProfileFactKind = 'stated' | 'inferred';
export type ProfileFactStatus = 'proposed' | 'confirmed' | 'retired';
export type ProfileFactConfidence = 'high' | 'medium' | 'low';

export interface FactSource {
  type: 'yap' | 'review' | 'chat' | 'user';
  id?: string | null;
  date: string;
  label?: string | null;
}

export interface FirestoreProfileFactDoc {
  id: string;
  section: ProfileFactSection;
  text: string;
  kind: ProfileFactKind;
  status: ProfileFactStatus;
  confidence?: ProfileFactConfidence | null;
  note?: string | null;
  source: FactSource;
  createdAt: string;
  confirmedAt?: string | null;
  lastSeenAt?: string | null;
  validFrom?: string | null;
  validTo?: string | null;
  supersededBy?: string | null;
  retiredReason?: string | null;
  evidence: string[];
  timesSeen: number;
  editedAt?: string | null;
}

export interface FirestorePrincipleDoc {
  id: string;
  text: string;
  source: FactSource;
  createdAt: string;
  editedAt?: string | null;
}

export interface FirestoreProfileSummaryDoc {
  id: string;
  text: string;
  factCount: number;
  factIds?: string[];
  updatedAt: string;
  updatedBy?: string | null;
}

type FsVal =
  | { stringValue: string }
  | { integerValue: string }
  | { doubleValue: number }
  | { booleanValue: boolean }
  | { nullValue: null }
  | { timestampValue: string }
  | { arrayValue: { values?: FsVal[] } }
  | { mapValue: { fields?: Record<string, FsVal> } };

interface FsDoc {
  name?: string;
  fields?: Record<string, FsVal>;
}

let cachedToken: { token: string; expMs: number } | null = null;
let cachedKey: { pem: string; key: CryptoKey } | null = null;

function b64url(bytes: Uint8Array | string): string {
  const arr =
    typeof bytes === 'string' ? new TextEncoder().encode(bytes) : bytes;
  let bin = '';
  for (let i = 0; i < arr.length; i++) {
    bin += String.fromCharCode(arr[i]);
  }
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function importPrivateKey(pem: string): Promise<CryptoKey> {
  if (cachedKey && cachedKey.pem === pem) return cachedKey.key;
  const cleaned = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '');
  const bin = atob(cleaned);
  const der = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) der[i] = bin.charCodeAt(i);
  const key = await crypto.subtle.importKey(
    'pkcs8',
    der.buffer,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  cachedKey = { pem, key };
  return key;
}

export async function getAccessToken(sa: ServiceAccount): Promise<string> {
  const now = Date.now();
  if (cachedToken && now < cachedToken.expMs - 60_000) {
    return cachedToken.token;
  }
  const iat = Math.floor(now / 1000);
  const exp = iat + 3600;
  const header = b64url(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const payload = b64url(
    JSON.stringify({
      iss: sa.client_email,
      scope: 'https://www.googleapis.com/auth/datastore',
      aud: 'https://oauth2.googleapis.com/token',
      iat,
      exp,
    }),
  );
  const input = `${header}.${payload}`;
  const key = await importPrivateKey(sa.private_key);
  const sig = await crypto.subtle.sign(
    'RSASSA-PKCS1-v1_5',
    key,
    new TextEncoder().encode(input),
  );
  const assertion = `${input}.${b64url(new Uint8Array(sig))}`;
  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  if (!res.ok) {
    throw new Error(`Google OAuth token error ${res.status}: ${await res.text()}`);
  }
  const json = (await res.json()) as { access_token: string; expires_in: number };
  cachedToken = {
    token: json.access_token,
    expMs: now + json.expires_in * 1000,
  };
  return cachedToken.token;
}

export async function sha256Hex(raw: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(raw),
  );
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

function encodeVal(v: unknown): FsVal {
  if (v === null || v === undefined) return { nullValue: null };
  if (typeof v === 'boolean') return { booleanValue: v };
  if (typeof v === 'number') {
    return Number.isInteger(v)
      ? { integerValue: String(v) }
      : { doubleValue: v };
  }
  if (Array.isArray(v)) {
    return { arrayValue: { values: v.map(encodeVal) } };
  }
  if (typeof v === 'object') {
    return {
      mapValue: { fields: encodeFields(v as Record<string, unknown>) },
    };
  }
  return { stringValue: String(v) };
}

export function encodeFields(obj: Record<string, unknown>): Record<string, FsVal> {
  const fields: Record<string, FsVal> = {};
  for (const [k, v] of Object.entries(obj)) {
    if (v !== undefined) fields[k] = encodeVal(v);
  }
  return fields;
}

function decodeVal(v: FsVal | undefined): unknown {
  if (!v) return undefined;
  if ('stringValue' in v) return v.stringValue;
  if ('integerValue' in v) return Number(v.integerValue);
  if ('doubleValue' in v) return v.doubleValue;
  if ('booleanValue' in v) return v.booleanValue;
  if ('timestampValue' in v) return v.timestampValue;
  if ('nullValue' in v) return null;
  if ('arrayValue' in v) {
    return (v.arrayValue.values ?? []).map((item) => decodeVal(item));
  }
  if ('mapValue' in v) {
    const out: Record<string, unknown> = {};
    for (const [k, fv] of Object.entries(v.mapValue.fields ?? {})) {
      out[k] = decodeVal(fv);
    }
    return out;
  }
  return undefined;
}

export function decodeDoc<T>(doc: FsDoc): T {
  const out: Record<string, unknown> = {};
  if (doc.fields) {
    for (const [k, v] of Object.entries(doc.fields)) {
      out[k] = decodeVal(v);
    }
  }
  if (!out.id && doc.name) {
    const parts = doc.name.split('/');
    out.id = parts[parts.length - 1];
  }
  return out as T;
}

export class FirestoreClient {
  private readonly projectId: string;
  private readonly databaseId: string;
  private readonly sa: ServiceAccount;
  private readonly fetcher: typeof fetch;
  private readonly tokenProvider?: () => Promise<string>;

  constructor(
    projectId: string,
    databaseId: string,
    sa: ServiceAccount,
    opts?: { fetcher?: typeof fetch; tokenProvider?: () => Promise<string> },
  ) {
    this.projectId = projectId;
    this.databaseId = databaseId;
    this.sa = sa;
    this.fetcher = opts?.fetcher ?? ((input, init) => fetch(input, init));
    this.tokenProvider = opts?.tokenProvider;
  }

  private get baseUrl(): string {
    return `https://firestore.googleapis.com/v1/projects/${this.projectId}/databases/${this.databaseId}/documents`;
  }

  private async headers(): Promise<Record<string, string>> {
    const token = this.tokenProvider
      ? await this.tokenProvider()
      : await getAccessToken(this.sa);
    return {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    };
  }

  async resolveTokenUid(rawBearer: string): Promise<string | null> {
    const hash = await sha256Hex(rawBearer);
    const res = await this.fetcher(`${this.baseUrl}/mcpTokens/${hash}`, {
      headers: await this.headers(),
    });
    if (res.status === 404) return null;
    if (!res.ok) {
      throw new Error(`Firestore token lookup ${res.status}`);
    }
    const doc = (await res.json()) as FsDoc;
    const data = decodeDoc<{ uid?: string }>(doc);
    return data.uid ?? null;
  }

  private async listCollection<T>(
    uid: string,
    collection: string,
  ): Promise<T[]> {
    const out: T[] = [];
    let pageToken: string | undefined;
    const hdrs = await this.headers();
    do {
      const url = new URL(`${this.baseUrl}/users/${uid}/${collection}`);
      url.searchParams.set('pageSize', '500');
      if (pageToken) url.searchParams.set('pageToken', pageToken);
      const res = await this.fetcher(url.toString(), { headers: hdrs });
      if (!res.ok) {
        throw new Error(
          `Firestore ${collection} list ${res.status}: ${await res.text()}`,
        );
      }
      const json = (await res.json()) as {
        documents?: FsDoc[];
        nextPageToken?: string;
      };
      for (const d of json.documents ?? []) {
        out.push(decodeDoc<T>(d));
      }
      pageToken = json.nextPageToken;
    } while (pageToken);
    return out;
  }

  private async runEventsQuery(
    uid: string,
    where: Record<string, unknown>,
    label: string,
  ): Promise<FirestoreEventDoc[]> {
    const res = await this.fetcher(`${this.baseUrl}/users/${uid}:runQuery`, {
      method: 'POST',
      headers: await this.headers(),
      body: JSON.stringify({
        structuredQuery: {
          from: [{ collectionId: 'events' }],
          where,
        },
      }),
    });
    if (!res.ok) {
      throw new Error(
        `Firestore events ${label} ${res.status}: ${await res.text()}`,
      );
    }
    const rows = (await res.json()) as Array<{ document?: FsDoc }>;
    const out: FirestoreEventDoc[] = [];
    for (const row of rows) {
      if (row.document) {
        out.push(decodeDoc<FirestoreEventDoc>(row.document));
      }
    }
    return out;
  }

  private async getDoc<T>(relativePath: string): Promise<T | null> {
    const res = await this.fetcher(`${this.baseUrl}/${relativePath}`, {
      headers: await this.headers(),
    });
    if (res.status === 404) return null;
    if (!res.ok) {
      throw new Error(
        `Firestore get ${relativePath} ${res.status}: ${await res.text()}`,
      );
    }
    return decodeDoc<T>((await res.json()) as FsDoc);
  }

  private async patchDoc(
    relativePath: string,
    data: Record<string, unknown>,
    label: string,
  ): Promise<void> {
    const res = await this.fetcher(`${this.baseUrl}/${relativePath}`, {
      method: 'PATCH',
      headers: await this.headers(),
      body: JSON.stringify({ fields: encodeFields(data) }),
    });
    if (!res.ok) {
      throw new Error(
        `Firestore ${label} write ${res.status}: ${await res.text()}`,
      );
    }
  }

  private async deleteDoc(relativePath: string, label: string): Promise<void> {
    const res = await this.fetcher(`${this.baseUrl}/${relativePath}`, {
      method: 'DELETE',
      headers: await this.headers(),
    });
    if (res.status === 404) return;
    if (!res.ok) {
      throw new Error(
        `Firestore ${label} delete ${res.status}: ${await res.text()}`,
      );
    }
  }

  async getUserProfile(uid: string): Promise<FirestoreUserProfileDoc | null> {
    return this.getDoc<FirestoreUserProfileDoc>(`users/${uid}`);
  }

  async getEvent(uid: string, id: string): Promise<FirestoreEventDoc | null> {
    return this.getDoc<FirestoreEventDoc>(
      `users/${uid}/events/${encodeURIComponent(id)}`,
    );
  }

  async listEvents(uid: string): Promise<FirestoreEventDoc[]> {
    return this.listCollection<FirestoreEventDoc>(uid, 'events');
  }

  async listEventsSince(
    uid: string,
    sinceDate: string,
  ): Promise<FirestoreEventDoc[]> {
    return this.runEventsQuery(
      uid,
      {
        fieldFilter: {
          field: { fieldPath: 'date' },
          op: 'GREATER_THAN_OR_EQUAL',
          value: { stringValue: sinceDate },
        },
      },
      'query(since)',
    );
  }

  async listEventsByTypes(
    uid: string,
    types: string[],
  ): Promise<FirestoreEventDoc[]> {
    if (types.length === 0) return [];
    const byId = new Map<string, FirestoreEventDoc>();
    for (let i = 0; i < types.length; i += 30) {
      const chunk = types.slice(i, i + 30);
      const rows = await this.runEventsQuery(
        uid,
        {
          fieldFilter: {
            field: { fieldPath: 'type' },
            op: 'IN',
            value: { arrayValue: { values: chunk.map((t) => ({ stringValue: t })) } },
          },
        },
        'query(types)',
      );
      for (const r of rows) byId.set(r.id, r);
    }
    return Array.from(byId.values());
  }

  async listEventsByPayRefs(
    uid: string,
    payRefs: string[],
  ): Promise<FirestoreEventDoc[]> {
    if (payRefs.length === 0) return [];
    const byId = new Map<string, FirestoreEventDoc>();
    for (let i = 0; i < payRefs.length; i += 30) {
      const chunk = payRefs.slice(i, i + 30);
      const rows = await this.runEventsQuery(
        uid,
        {
          fieldFilter: {
            field: { fieldPath: 'payRef' },
            op: 'IN',
            value: { arrayValue: { values: chunk.map((r) => ({ stringValue: r })) } },
          },
        },
        'query(payRef)',
      );
      for (const r of rows) byId.set(r.id, r);
    }
    const matchedIds = Array.from(byId.keys());
    for (let i = 0; i < matchedIds.length; i += 30) {
      const chunk = matchedIds.slice(i, i + 30);
      const voids = await this.runEventsQuery(
        uid,
        {
          fieldFilter: {
            field: { fieldPath: 'label' },
            op: 'IN',
            value: { arrayValue: { values: chunk.map((id) => ({ stringValue: id })) } },
          },
        },
        'query(voids)',
      );
      for (const v of voids) {
        if (v.type === 'void') byId.set(v.id, v);
      }
    }
    return Array.from(byId.values());
  }

  async createEventsIdempotent(
    uid: string,
    events: FirestoreEventDoc[],
  ): Promise<{ added: string[]; skipped: string[] }> {
    const hdrs = await this.headers();
    const added: string[] = [];
    const skipped: string[] = [];

    for (const ev of events) {
      const url = new URL(`${this.baseUrl}/users/${uid}/events`);
      url.searchParams.set('documentId', ev.id);
      const res = await this.fetcher(url.toString(), {
        method: 'POST',
        headers: hdrs,
        body: JSON.stringify({
          fields: encodeFields(ev as unknown as Record<string, unknown>),
        }),
      });
      if (res.status === 409) {
        skipped.push(ev.id);
        continue;
      }
      if (!res.ok) {
        throw new Error(
          `Firestore write error ${res.status}: ${await res.text()}`,
        );
      }
      added.push(ev.id);
    }
    return { added, skipped };
  }

  async listCommitments(uid: string): Promise<FirestoreCommitmentDoc[]> {
    return this.listCollection<FirestoreCommitmentDoc>(uid, 'commitments');
  }

  async saveCommitment(
    uid: string,
    c: FirestoreCommitmentDoc,
  ): Promise<void> {
    await this.patchDoc(
      `users/${uid}/commitments/${encodeURIComponent(c.id)}`,
      c as unknown as Record<string, unknown>,
      'commitment',
    );
  }

  async listProjects(uid: string): Promise<FirestoreProjectDoc[]> {
    return this.listCollection<FirestoreProjectDoc>(uid, 'projects');
  }

  async saveProject(uid: string, p: FirestoreProjectDoc): Promise<void> {
    await this.patchDoc(
      `users/${uid}/projects/${encodeURIComponent(p.id)}`,
      p as unknown as Record<string, unknown>,
      'project',
    );
  }

  async listJournals(uid: string): Promise<FirestoreJournalDoc[]> {
    return this.listCollection<FirestoreJournalDoc>(uid, 'journal');
  }

  async saveJournal(uid: string, j: FirestoreJournalDoc): Promise<void> {
    await this.patchDoc(
      `users/${uid}/journal/${encodeURIComponent(j.id)}`,
      j as unknown as Record<string, unknown>,
      'journal',
    );
  }

  async deleteJournal(uid: string, id: string): Promise<void> {
    await this.deleteDoc(
      `users/${uid}/journal/${encodeURIComponent(id)}`,
      'journal',
    );
  }

  async listReviews(uid: string): Promise<FirestoreReviewDoc[]> {
    return this.listCollection<FirestoreReviewDoc>(uid, 'reviews');
  }

  async saveReview(uid: string, r: FirestoreReviewDoc): Promise<void> {
    await this.patchDoc(
      `users/${uid}/reviews/${encodeURIComponent(r.id)}`,
      r as unknown as Record<string, unknown>,
      'review',
    );
  }

  async listProfileFacts(uid: string): Promise<FirestoreProfileFactDoc[]> {
    return this.listCollection<FirestoreProfileFactDoc>(uid, 'profile_facts');
  }

  async saveProfileFact(
    uid: string,
    f: FirestoreProfileFactDoc,
  ): Promise<void> {
    await this.patchDoc(
      `users/${uid}/profile_facts/${encodeURIComponent(f.id)}`,
      f as unknown as Record<string, unknown>,
      'profile_fact',
    );
  }

  async deleteProfileFact(uid: string, id: string): Promise<void> {
    await this.deleteDoc(
      `users/${uid}/profile_facts/${encodeURIComponent(id)}`,
      'profile_fact',
    );
  }

  async listPrinciples(uid: string): Promise<FirestorePrincipleDoc[]> {
    return this.listCollection<FirestorePrincipleDoc>(uid, 'principles');
  }

  async savePrinciple(uid: string, p: FirestorePrincipleDoc): Promise<void> {
    await this.patchDoc(
      `users/${uid}/principles/${encodeURIComponent(p.id)}`,
      p as unknown as Record<string, unknown>,
      'principle',
    );
  }

  async getProfileSummary(
    uid: string,
  ): Promise<FirestoreProfileSummaryDoc | null> {
    return this.getDoc<FirestoreProfileSummaryDoc>(
      `users/${uid}/profile/summary`,
    );
  }

  async saveProfileSummary(
    uid: string,
    s: FirestoreProfileSummaryDoc,
  ): Promise<void> {
    await this.patchDoc(
      `users/${uid}/profile/summary`,
      s as unknown as Record<string, unknown>,
      'profile_summary',
    );
  }
}
