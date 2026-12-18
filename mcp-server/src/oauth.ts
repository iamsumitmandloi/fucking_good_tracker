import { type FirestoreClient, sha256Hex } from './firestore.ts';

export interface OAuthEnv {
  FIREBASE_PROJECT_ID: string;
  FIREBASE_WEB_API_KEY: string;
  FIREBASE_SERVICE_ACCOUNT_JSON: string;
}

interface SignedCode {
  uid: string;
  client_id: string;
  redirect_uri: string;
  code_challenge?: string;
  code_challenge_method?: string;
  scope: string;
  exp: number;
}

interface SignedToken {
  uid: string;
  scope: string;
  typ: 'access' | 'refresh';
  exp: number;
}

interface SignedDcrClient {
  redirect_uris: string[];
  iat: number;
}

interface SignedOAuthReq {
  client_id: string;
  redirect_uri: string;
  code_challenge?: string;
  code_challenge_method?: string;
  state?: string;
  scope: string;
  exp: number;
}

const TRUSTED_REDIRECT_HOSTS = new Set([
  'claude.ai',
  'chatgpt.com',
  'chat.openai.com',
  'platform.openai.com',
  'cursor.com',
  'starting-again-tracker.web.app',
  'localhost',
  '127.0.0.1',
]);

let cachedHmac: { secret: string; key: CryptoKey } | null = null;

function b64urlEncode(bytes: Uint8Array | string): string {
  const arr =
    typeof bytes === 'string' ? new TextEncoder().encode(bytes) : bytes;
  let bin = '';
  for (let i = 0; i < arr.length; i++) bin += String.fromCharCode(arr[i]);
  return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function b64urlDecode(s: string): Uint8Array {
  const pad = s.length % 4 === 0 ? '' : '='.repeat(4 - (s.length % 4));
  const b64 = s.replace(/-/g, '+').replace(/_/g, '/') + pad;
  const bin = atob(b64);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

export async function deriveHmacKey(secret: string): Promise<CryptoKey> {
  if (cachedHmac && cachedHmac.secret === secret) return cachedHmac.key;
  const raw = await crypto.subtle.digest(
    'SHA-256',
    new TextEncoder().encode(`starting-again-oauth:${secret}`),
  );
  const key = await crypto.subtle.importKey(
    'raw',
    raw,
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign', 'verify'],
  );
  cachedHmac = { secret, key };
  return key;
}

async function signPayload(
  key: CryptoKey,
  prefix: string,
  obj: object,
): Promise<string> {
  const payload = b64urlEncode(JSON.stringify(obj));
  const sig = await crypto.subtle.sign(
    'HMAC',
    key,
    new TextEncoder().encode(`${prefix}.${payload}`),
  );
  return `${prefix}_${payload}.${b64urlEncode(new Uint8Array(sig))}`;
}

async function verifyPayload<T>(
  key: CryptoKey,
  prefix: string,
  token: string,
): Promise<T | null> {
  const head = `${prefix}_`;
  if (!token.startsWith(head)) return null;
  const body = token.slice(head.length);
  const dot = body.indexOf('.');
  if (dot <= 0) return null;
  const payload = body.slice(0, dot);
  const sigB64 = body.slice(dot + 1);
  if (!sigB64) return null;
  try {
    const ok = await crypto.subtle.verify(
      'HMAC',
      key,
      b64urlDecode(sigB64),
      new TextEncoder().encode(`${prefix}.${payload}`),
    );
    if (!ok) return null;
    const json = new TextDecoder().decode(b64urlDecode(payload));
    return JSON.parse(json) as T;
  } catch {
    return null;
  }
}

export async function verifyOAuthAccessToken(
  secret: string,
  token: string,
  nowSec = Math.floor(Date.now() / 1000),
): Promise<{ uid: string; scope: string } | null> {
  const key = await deriveHmacKey(secret);
  const parsed = await verifyPayload<SignedToken>(key, 'sat', token);
  if (!parsed || parsed.typ !== 'access' || parsed.exp <= nowSec) {
    return null;
  }
  return { uid: parsed.uid, scope: parsed.scope };
}

function isAllowedRedirectFormat(rawUri: string): boolean {
  try {
    const u = new URL(rawUri);
    if (u.protocol === 'https:') return true;
    if (
      u.protocol === 'http:' &&
      (u.hostname === 'localhost' || u.hostname === '127.0.0.1')
    ) {
      return true;
    }
    return false;
  } catch {
    return false;
  }
}

function isTrustedStaticRedirect(rawUri: string): boolean {
  if (!isAllowedRedirectFormat(rawUri)) return false;
  const host = new URL(rawUri).hostname.toLowerCase();
  if (TRUSTED_REDIRECT_HOSTS.has(host)) return true;
  return (
    host.endsWith('.claude.ai') ||
    host.endsWith('.openai.com') ||
    host.endsWith('.chatgpt.com')
  );
}

async function validateClientRedirect(
  key: CryptoKey,
  clientId: string,
  redirectUri: string,
): Promise<boolean> {
  if (!isAllowedRedirectFormat(redirectUri)) return false;
  if (clientId.startsWith('dcr_')) {
    const dcr = await verifyPayload<SignedDcrClient>(key, 'dcr', clientId);
    return Boolean(dcr && dcr.redirect_uris.includes(redirectUri));
  }
  return isTrustedStaticRedirect(redirectUri);
}

export async function verifyFirebaseIdToken(
  webApiKey: string,
  idToken: string,
): Promise<string | null> {
  const res = await fetch(
    `https://identitytoolkit.googleapis.com/v1/accounts:lookup?key=${encodeURIComponent(webApiKey)}`,
    {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ idToken }),
    },
  );
  if (!res.ok) return null;
  const data = (await res.json()) as {
    users?: Array<{ localId?: string; disabled?: boolean }>;
  };
  const user = data.users?.[0];
  if (!user?.localId || user.disabled) return null;
  return user.localId;
}

export function protectedResourceMetadata(origin: string) {
  return {
    resource: `${origin}/mcp`,
    authorization_servers: [origin],
    bearer_methods_supported: ['header'],
    scopes_supported: ['tracker:read', 'tracker:write'],
  };
}

export function authorizationServerMetadata(origin: string) {
  return {
    issuer: origin,
    authorization_endpoint: `${origin}/oauth/authorize`,
    token_endpoint: `${origin}/oauth/token`,
    registration_endpoint: `${origin}/oauth/register`,
    response_types_supported: ['code'],
    grant_types_supported: ['authorization_code', 'refresh_token'],
    code_challenge_methods_supported: ['S256'],
    token_endpoint_auth_methods_supported: ['none', 'client_secret_post'],
    scopes_supported: ['tracker:read', 'tracker:write'],
  };
}

export async function handleOAuthRegister(
  request: Request,
  secret: string,
  corsHeaders: Record<string, string>,
): Promise<Response> {
  let body: { redirect_uris?: unknown; client_name?: unknown };
  try {
    body = (await request.json()) as typeof body;
  } catch {
    return jsonErr('invalid_client_metadata', 'Invalid JSON body', 400, corsHeaders);
  }
  const uris = Array.isArray(body.redirect_uris)
    ? body.redirect_uris.filter(
        (u): u is string => typeof u === 'string' && isAllowedRedirectFormat(u),
      )
    : [];
  if (uris.length === 0) {
    return jsonErr(
      'invalid_redirect_uri',
      'At least one valid https or localhost redirect_uri is required.',
      400,
      corsHeaders,
    );
  }
  const key = await deriveHmacKey(secret);
  const clientId = await signPayload(key, 'dcr', {
    redirect_uris: uris,
    iat: Math.floor(Date.now() / 1000),
  } satisfies SignedDcrClient);

  return new Response(
    JSON.stringify({
      client_id: clientId,
      client_name:
        typeof body.client_name === 'string'
          ? body.client_name
          : 'MCP Client',
      redirect_uris: uris,
      grant_types: ['authorization_code', 'refresh_token'],
      response_types: ['code'],
      token_endpoint_auth_method: 'none',
    }),
    {
      status: 201,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    },
  );
}

export async function handleOAuthAuthorizeGet(
  request: Request,
  env: OAuthEnv,
  secret: string,
): Promise<Response> {
  const url = new URL(request.url);
  const responseType = url.searchParams.get('response_type') ?? '';
  const clientId = url.searchParams.get('client_id') ?? '';
  const redirectUri = url.searchParams.get('redirect_uri') ?? '';
  const codeChallenge = url.searchParams.get('code_challenge') ?? '';
  const codeChallengeMethod =
    url.searchParams.get('code_challenge_method') ?? 'S256';
  const state = url.searchParams.get('state') ?? '';
  const scope = url.searchParams.get('scope') ?? 'tracker:read tracker:write';

  if (responseType !== 'code' || !redirectUri) {
    return new Response('Missing or invalid response_type / redirect_uri', {
      status: 400,
    });
  }
  const key = await deriveHmacKey(secret);
  if (!(await validateClientRedirect(key, clientId, redirectUri))) {
    return new Response('Untrusted or unregistered redirect_uri', {
      status: 400,
    });
  }
  if (codeChallenge && codeChallengeMethod !== 'S256') {
    return new Response('Only S256 code_challenge_method is supported', {
      status: 400,
    });
  }

  const reqToken = await signPayload(key, 'sar', {
    client_id: clientId,
    redirect_uri: redirectUri,
    code_challenge: codeChallenge || undefined,
    code_challenge_method: codeChallenge ? codeChallengeMethod : undefined,
    state: state || undefined,
    scope,
    exp: Math.floor(Date.now() / 1000) + 600,
  } satisfies SignedOAuthReq);

  const loginUrl = new URL(
    `https://${env.FIREBASE_PROJECT_ID}.web.app/oauth-login.html`,
  );
  loginUrl.searchParams.set('req', reqToken);
  loginUrl.searchParams.set('mcp', url.origin);

  return Response.redirect(loginUrl.toString(), 302);
}

export async function handleOAuthAuthorizePost(
  request: Request,
  env: OAuthEnv,
  secret: string,
  db: FirestoreClient,
  corsHeaders: Record<string, string>,
): Promise<Response> {
  let body: {
    req?: string;
    idToken?: string;
    saToken?: string;
    client_id?: string;
    redirect_uri?: string;
    code_challenge?: string;
    code_challenge_method?: string;
    state?: string;
    scope?: string;
  };
  try {
    body = (await request.json()) as typeof body;
  } catch {
    return jsonErr('invalid_request', 'Invalid JSON body', 400, corsHeaders);
  }

  const key = await deriveHmacKey(secret);
  let clientId = String(body.client_id ?? '');
  let redirectUri = String(body.redirect_uri ?? '');
  let codeChallenge = body.code_challenge;
  let codeChallengeMethod = body.code_challenge_method;
  let state = body.state;
  let scope = body.scope || 'tracker:read tracker:write';

  if (body.req) {
    const signedReq = await verifyPayload<SignedOAuthReq>(key, 'sar', body.req);
    if (!signedReq || signedReq.exp <= Math.floor(Date.now() / 1000)) {
      return jsonErr(
        'invalid_request',
        'OAuth session expired. Please retry connecting from your assistant.',
        400,
        corsHeaders,
      );
    }
    clientId = signedReq.client_id;
    redirectUri = signedReq.redirect_uri;
    codeChallenge = signedReq.code_challenge;
    codeChallengeMethod = signedReq.code_challenge_method;
    state = signedReq.state;
    scope = signedReq.scope;
  } else if (!(await validateClientRedirect(key, clientId, redirectUri))) {
    return jsonErr('invalid_request', 'Invalid redirect_uri', 400, corsHeaders);
  }

  let uid: string | null = null;
  if (body.idToken) {
    uid = await verifyFirebaseIdToken(env.FIREBASE_WEB_API_KEY, body.idToken);
  } else if (body.saToken) {
    uid = await db.resolveTokenUid(body.saToken.trim());
  }

  if (!uid) {
    return jsonErr(
      'access_denied',
      'Authentication failed. Check your credentials or token.',
      401,
      corsHeaders,
    );
  }

  const codePayload: SignedCode = {
    uid,
    client_id: clientId,
    redirect_uri: redirectUri,
    code_challenge: codeChallenge || undefined,
    code_challenge_method: codeChallengeMethod || undefined,
    scope,
    exp: Math.floor(Date.now() / 1000) + 300,
  };
  const code = await signPayload(key, 'sac', codePayload);

  const target = new URL(redirectUri);
  target.searchParams.set('code', code);
  if (state) target.searchParams.set('state', state);

  return new Response(JSON.stringify({ redirectTo: target.toString() }), {
    status: 200,
    headers: { 'Content-Type': 'application/json', ...corsHeaders },
  });
}

export async function handleOAuthToken(
  request: Request,
  secret: string,
  corsHeaders: Record<string, string>,
  nowSec = Math.floor(Date.now() / 1000),
): Promise<Response> {
  const ct = request.headers.get('Content-Type') ?? '';
  let params: Record<string, string> = {};
  if (ct.includes('application/json')) {
    params = (await request.json()) as Record<string, string>;
  } else {
    const raw = await request.text();
    params = Object.fromEntries(new URLSearchParams(raw).entries());
  }

  const grantType = params.grant_type ?? '';
  const key = await deriveHmacKey(secret);

  if (grantType === 'authorization_code') {
    const code = params.code ?? '';
    const parsed = await verifyPayload<SignedCode>(key, 'sac', code);
    if (!parsed || parsed.exp <= nowSec) {
      return jsonErr(
        'invalid_grant',
        'Authorization code is invalid or expired.',
        400,
        corsHeaders,
      );
    }
    if (params.redirect_uri && params.redirect_uri !== parsed.redirect_uri) {
      return jsonErr('invalid_grant', 'redirect_uri mismatch', 400, corsHeaders);
    }
    if (
      params.client_id &&
      parsed.client_id &&
      params.client_id !== parsed.client_id
    ) {
      return jsonErr('invalid_grant', 'client_id mismatch', 400, corsHeaders);
    }
    if (parsed.code_challenge) {
      const verifier = params.code_verifier ?? '';
      if (!verifier) {
        return jsonErr('invalid_grant', 'code_verifier required', 400, corsHeaders);
      }
      const digest = await sha256Hex(verifier);
      // Convert hex sha256 digest to raw bytes -> base64url for S256 comparison
      const bytes = new Uint8Array(digest.length / 2);
      for (let i = 0; i < bytes.length; i++) {
        bytes[i] = parseInt(digest.slice(i * 2, i * 2 + 2), 16);
      }
      if (b64urlEncode(bytes) !== parsed.code_challenge) {
        return jsonErr(
          'invalid_grant',
          'PKCE code_verifier mismatch',
          400,
          corsHeaders,
        );
      }
    }

    return issueTokenPair(key, parsed.uid, parsed.scope, nowSec, corsHeaders);
  }

  if (grantType === 'refresh_token') {
    const rt = params.refresh_token ?? '';
    const parsed = await verifyPayload<SignedToken>(key, 'srt', rt);
    if (!parsed || parsed.typ !== 'refresh' || parsed.exp <= nowSec) {
      return jsonErr(
        'invalid_grant',
        'Refresh token is invalid or expired.',
        400,
        corsHeaders,
      );
    }
    return issueTokenPair(key, parsed.uid, parsed.scope, nowSec, corsHeaders);
  }

  return jsonErr(
    'unsupported_grant_type',
    `Unsupported grant_type: ${grantType}`,
    400,
    corsHeaders,
  );
}

async function issueTokenPair(
  key: CryptoKey,
  uid: string,
  scope: string,
  nowSec: number,
  corsHeaders: Record<string, string>,
): Promise<Response> {
  const accessTtl = 7 * 24 * 3600;
  const refreshTtl = 90 * 24 * 3600;
  const accessToken = await signPayload(key, 'sat', {
    uid,
    scope,
    typ: 'access',
    exp: nowSec + accessTtl,
  } satisfies SignedToken);
  const refreshToken = await signPayload(key, 'srt', {
    uid,
    scope,
    typ: 'refresh',
    exp: nowSec + refreshTtl,
  } satisfies SignedToken);

  return new Response(
    JSON.stringify({
      access_token: accessToken,
      token_type: 'Bearer',
      expires_in: accessTtl,
      refresh_token: refreshToken,
      scope,
    }),
    {
      status: 200,
      headers: {
        'Content-Type': 'application/json',
        'Cache-Control': 'no-store',
        ...corsHeaders,
      },
    },
  );
}

function jsonErr(
  error: string,
  description: string,
  status: number,
  corsHeaders: Record<string, string>,
): Response {
  return new Response(
    JSON.stringify({ error, error_description: description }),
    {
      status,
      headers: { 'Content-Type': 'application/json', ...corsHeaders },
    },
  );
}
