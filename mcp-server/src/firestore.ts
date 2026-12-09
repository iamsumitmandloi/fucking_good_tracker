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

type FsVal =
  | { stringValue: string }
  | { integerValue: string }
  | { doubleValue: number }
  | { booleanValue: boolean }
  | { nullValue: null }
  | { timestampValue: string };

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
  return { stringValue: String(v) };
}

function encodeFields(obj: Record<string, unknown>): Record<string, FsVal> {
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
  return undefined;
}

function decodeDoc<T>(doc: FsDoc): T {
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

  constructor(projectId: string, databaseId: string, sa: ServiceAccount) {
    this.projectId = projectId;
    this.databaseId = databaseId;
    this.sa = sa;
  }

  private get baseUrl(): string {
    return `https://firestore.googleapis.com/v1/projects/${this.projectId}/databases/${this.databaseId}/documents`;
  }

  private async headers(): Promise<Record<string, string>> {
    const token = await getAccessToken(this.sa);
    return {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    };
  }

  async resolveTokenUid(rawBearer: string): Promise<string | null> {
    const hash = await sha256Hex(rawBearer);
    const res = await fetch(`${this.baseUrl}/mcpTokens/${hash}`, {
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

  async listEvents(uid: string): Promise<FirestoreEventDoc[]> {
    const out: FirestoreEventDoc[] = [];
    let pageToken: string | undefined;
    const hdrs = await this.headers();
    do {
      const url = new URL(`${this.baseUrl}/users/${uid}/events`);
      url.searchParams.set('pageSize', '500');
      if (pageToken) url.searchParams.set('pageToken', pageToken);
      const res = await fetch(url.toString(), { headers: hdrs });
      if (!res.ok) {
        throw new Error(`Firestore listEvents ${res.status}: ${await res.text()}`);
      }
      const json = (await res.json()) as {
        documents?: FsDoc[];
        nextPageToken?: string;
      };
      for (const doc of json.documents ?? []) {
        out.push(decodeDoc<FirestoreEventDoc>(doc));
      }
      pageToken = json.nextPageToken;
    } while (pageToken);
    return out;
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
      const res = await fetch(url.toString(), {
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
    const out: FirestoreCommitmentDoc[] = [];
    let pageToken: string | undefined;
    const hdrs = await this.headers();
    do {
      const url = new URL(`${this.baseUrl}/users/${uid}/commitments`);
      url.searchParams.set('pageSize', '500');
      if (pageToken) url.searchParams.set('pageToken', pageToken);
      const res = await fetch(url.toString(), { headers: hdrs });
      if (!res.ok) return out;
      const json = (await res.json()) as {
        documents?: FsDoc[];
        nextPageToken?: string;
      };
      for (const d of json.documents ?? []) {
        out.push(decodeDoc<FirestoreCommitmentDoc>(d));
      }
      pageToken = json.nextPageToken;
    } while (pageToken);
    return out;
  }

  async saveCommitment(
    uid: string,
    c: FirestoreCommitmentDoc,
  ): Promise<void> {
    const res = await fetch(
      `${this.baseUrl}/users/${uid}/commitments/${encodeURIComponent(c.id)}`,
      {
        method: 'PATCH',
        headers: await this.headers(),
        body: JSON.stringify({
          fields: encodeFields(c as unknown as Record<string, unknown>),
        }),
      },
    );
    if (!res.ok) {
      throw new Error(
        `Firestore commitment write ${res.status}: ${await res.text()}`,
      );
    }
  }

  async listProjects(uid: string): Promise<FirestoreProjectDoc[]> {
    const out: FirestoreProjectDoc[] = [];
    let pageToken: string | undefined;
    const hdrs = await this.headers();
    do {
      const url = new URL(`${this.baseUrl}/users/${uid}/projects`);
      url.searchParams.set('pageSize', '500');
      if (pageToken) url.searchParams.set('pageToken', pageToken);
      const res = await fetch(url.toString(), { headers: hdrs });
      if (!res.ok) return out;
      const json = (await res.json()) as {
        documents?: FsDoc[];
        nextPageToken?: string;
      };
      for (const d of json.documents ?? []) {
        out.push(decodeDoc<FirestoreProjectDoc>(d));
      }
      pageToken = json.nextPageToken;
    } while (pageToken);
    return out;
  }

  async saveProject(uid: string, p: FirestoreProjectDoc): Promise<void> {
    const res = await fetch(
      `${this.baseUrl}/users/${uid}/projects/${encodeURIComponent(p.id)}`,
      {
        method: 'PATCH',
        headers: await this.headers(),
        body: JSON.stringify({
          fields: encodeFields(p as unknown as Record<string, unknown>),
        }),
      },
    );
    if (!res.ok) {
      throw new Error(
        `Firestore project write ${res.status}: ${await res.text()}`,
      );
    }
  }
}
