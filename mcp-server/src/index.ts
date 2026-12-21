import {
  FirestoreClient,
  type ServiceAccount,
} from './firestore.ts';
import { handleMcpRpc, type JsonRpcRequest } from './mcp.ts';
import {
  authorizationServerMetadata,
  handleOAuthAuthorizeGet,
  handleOAuthAuthorizePost,
  handleOAuthRegister,
  handleOAuthToken,
  protectedResourceMetadata,
  verifyFirebaseIdToken,
  verifyOAuthAccessToken,
} from './oauth.ts';
import { handleViewerReflectAction } from './reflect.ts';

export interface Env {
  FIREBASE_PROJECT_ID: string;
  FIREBASE_DATABASE_ID: string;
  FIREBASE_WEB_API_KEY: string;
  FIREBASE_SERVICE_ACCOUNT_JSON?: string;
}

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization, Mcp-Session-Id',
};

function jsonResponse(
  body: unknown,
  status = 200,
  extraHeaders: Record<string, string> = {},
): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', ...CORS_HEADERS, ...extraHeaders },
  });
}

function unauthorizedResponse(origin: string, message: string): Response {
  return jsonResponse(
    { error: message },
    401,
    {
      'WWW-Authenticate': `Bearer resource_metadata="${origin}/.well-known/oauth-protected-resource"`,
    },
  );
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const url = new URL(request.url);
    const origin = url.origin;

    if (url.pathname === '/health') {
      return jsonResponse({ ok: true, service: 'starting-again-mcp' });
    }

    if (
      url.pathname === '/.well-known/oauth-protected-resource' ||
      url.pathname === '/.well-known/oauth-protected-resource/mcp'
    ) {
      return jsonResponse(protectedResourceMetadata(origin));
    }

    if (
      url.pathname === '/.well-known/oauth-authorization-server' ||
      url.pathname === '/.well-known/openid-configuration'
    ) {
      return jsonResponse(authorizationServerMetadata(origin));
    }

    if (!env.FIREBASE_SERVICE_ACCOUNT_JSON) {
      return jsonResponse(
        { error: 'Server missing FIREBASE_SERVICE_ACCOUNT_JSON secret' },
        500,
      );
    }

    const sa = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT_JSON) as ServiceAccount;
    const oauthSecret = sa.private_key;
    const oauthEnv = {
      FIREBASE_PROJECT_ID: env.FIREBASE_PROJECT_ID,
      FIREBASE_WEB_API_KEY: env.FIREBASE_WEB_API_KEY,
      FIREBASE_SERVICE_ACCOUNT_JSON: env.FIREBASE_SERVICE_ACCOUNT_JSON,
    };

    if (url.pathname === '/oauth/register' && request.method === 'POST') {
      return handleOAuthRegister(request, oauthSecret, CORS_HEADERS);
    }

    if (url.pathname === '/oauth/authorize' && request.method === 'GET') {
      return handleOAuthAuthorizeGet(request, oauthEnv, oauthSecret);
    }

    if (url.pathname === '/oauth/authorize' && request.method === 'POST') {
      const db = new FirestoreClient(
        env.FIREBASE_PROJECT_ID,
        env.FIREBASE_DATABASE_ID || '(default)',
        sa,
      );
      return handleOAuthAuthorizePost(
        request,
        oauthEnv,
        oauthSecret,
        db,
        CORS_HEADERS,
      );
    }

    if (url.pathname === '/oauth/token' && request.method === 'POST') {
      return handleOAuthToken(request, oauthSecret, CORS_HEADERS);
    }

    if (url.pathname === '/viewer/reflect' && request.method === 'POST') {
      try {
        const authHeader = request.headers.get('Authorization') ?? '';
        const bearerMatch = authHeader.match(/^Bearer\s+(.+)$/i);
        const idToken = bearerMatch ? bearerMatch[1].trim() : '';
        if (!idToken) {
          return unauthorizedResponse(origin, 'Missing Firebase ID token');
        }
        const uid = await verifyFirebaseIdToken(env.FIREBASE_WEB_API_KEY, idToken);
        if (!uid) {
          return unauthorizedResponse(origin, 'Invalid Firebase ID token');
        }
        const body = (await request.json()) as Record<string, unknown>;
        const db = new FirestoreClient(
          env.FIREBASE_PROJECT_ID,
          env.FIREBASE_DATABASE_ID || '(default)',
          sa,
        );
        const res = await handleViewerReflectAction(body, uid, db);
        return jsonResponse(res.data, res.status);
      } catch (err) {
        const msg = err instanceof Error ? err.message : 'Unexpected server error';
        const status = /\b429\b/.test(msg) ? 429 : 500;
        return jsonResponse({ error: msg }, status);
      }
    }

    if (url.pathname !== '/mcp') {
      return jsonResponse({ error: 'Not found' }, 404);
    }

    if (url.searchParams.has('token')) {
      return jsonResponse(
        {
          error:
            'Query parameter ?token= is not allowed. Pass Authorization: Bearer <token>.',
        },
        400,
      );
    }

    if (request.method === 'GET') {
      return jsonResponse(
        { error: 'Use POST /mcp with JSON-RPC 2.0 and Authorization: Bearer <token>' },
        405,
      );
    }

    if (request.method !== 'POST') {
      return jsonResponse({ error: 'Method not allowed' }, 405);
    }

    const authHeader = request.headers.get('Authorization') ?? '';
    const bearerMatch = authHeader.match(/^Bearer\s+(.+)$/i);
    const bearer = bearerMatch ? bearerMatch[1].trim() : '';

    if (!bearer) {
      return unauthorizedResponse(origin, 'Missing Bearer token');
    }

    const db = new FirestoreClient(
      env.FIREBASE_PROJECT_ID,
      env.FIREBASE_DATABASE_ID || '(default)',
      sa,
    );

    try {
      let uid: string | null = null;
      if (bearer.startsWith('sat_')) {
        const verified = await verifyOAuthAccessToken(oauthSecret, bearer);
        uid = verified?.uid ?? null;
      } else {
        uid = await db.resolveTokenUid(bearer);
      }

      if (!uid) {
        return unauthorizedResponse(origin, 'Invalid or expired token');
      }

      const payload = (await request.json()) as JsonRpcRequest | JsonRpcRequest[];
      if (Array.isArray(payload)) {
        const replies = [];
        for (const item of payload) {
          const r = await handleMcpRpc(item, uid, db);
          if (r) replies.push(r);
        }
        return jsonResponse(replies);
      }

      const reply = await handleMcpRpc(payload, uid, db);
      if (!reply) {
        return new Response(null, { status: 202, headers: CORS_HEADERS });
      }
      return jsonResponse(reply);
    } catch (err) {
      const msg = err instanceof Error ? err.message : 'Unexpected server error';
      const status = /\b429\b/.test(msg) ? 429 : 500;
      return jsonResponse({ error: msg }, status);
    }
  },
};
