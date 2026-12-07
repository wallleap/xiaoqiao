/**
 * Attachment credential broker (Cloudflare Worker).
 *
 * Verifies a HUAWEI Account Kit ID token, then calls Huawei IAM
 * POST /v3.0/OS-CREDENTIAL/securitytokens (assume_role) with an inline policy
 * that narrows the temporary AK/SK to `attachments/u-<hash>/` in the OBS bucket.
 * The app uploads directly to OBS with the returned credentials; this worker
 * never sees attachment bytes.
 *
 * Route: POST /v1/upload-credentials  { idToken, nonce? }
 *   -> { endpoint, region, bucket, prefix, publicBase,
 *        accessKeyId, secretAccessKey, securityToken, expiresAt }
 * GET  /health -> 200 "ok"
 *
 * Required env (secrets): IAM_ACCESS_KEY, IAM_SECRET_KEY
 * Required env (vars): IAM_DOMAIN_ID, IAM_AGENCY_NAME, HUAWEI_CLIENT_ID,
 *   OBS_BUCKET, OBS_REGION, PUBLIC_BASE_URL
 * Optional: TOKEN_TTL_SECONDS (default 3600, IAM range 900-86400)
 */

const JWKS_URL = 'https://oauth-login.cloud.huawei.com/oauth2/v3/certs';
const IAM_HOST = 'iam.myhuaweicloud.com';
const IAM_PATH = '/v3.0/OS-CREDENTIAL/securitytokens';
const ID_TOKEN_ISSUER = 'https://accounts.huawei.com';
const CLOCK_LEEWAY_SECONDS = 300;
const MAX_PER_IP_PER_MINUTE = 30;
const MAX_BODY_BYTES = 4096;
const SUB_HASH_LENGTH = 24;

// Isolate-scoped caches; best-effort only (an isolate restart resets both).
let jwksCache = { keys: null, fetchedAt: 0 };
const ipBuckets = new Map();

export default {
  fetch(request, env) {
    return handleRequest(request, env);
  }
};

export async function handleRequest(request, env, injected = {}) {
  const deps = {
    fetcher: (resource, init) => fetch(resource, init),
    now: () => Date.now(),
    subtle: crypto.subtle,
    ...injected
  };
  const url = new URL(request.url);
  if (request.method === 'GET' && url.pathname === '/health') {
    return json({ ok: true });
  }
  if (url.pathname !== '/v1/upload-credentials') {
    return json({ error: 'NOT_FOUND' }, 404);
  }
  if (request.method !== 'POST') {
    return json({ error: 'METHOD_NOT_ALLOWED' }, 405);
  }
  const ip = request.headers.get('cf-connecting-ip') || request.headers.get('x-forwarded-for') || 'unknown';
  if (!consumeToken(ip)) {
    return json({ error: 'RATE_LIMITED' }, 429);
  }
  let body;
  try {
    const text = await request.text();
    if (text.length > MAX_BODY_BYTES) {
      return json({ error: 'BODY_TOO_LARGE' }, 413);
    }
    body = JSON.parse(text);
  } catch {
    return json({ error: 'BAD_JSON' }, 400);
  }
  if (typeof body.idToken !== 'string' || body.idToken.length < 100 || body.idToken.length > 3000) {
    return json({ error: 'ID_TOKEN_REQUIRED' }, 400);
  }
  try {
    const claims = await verifyIdToken(body.idToken, env, deps);
    if (typeof body.nonce === 'string' && body.nonce && claims.nonce !== undefined && claims.nonce !== body.nonce) {
      return json({ error: 'NONCE_MISMATCH' }, 401);
    }
    const prefix = `attachments/u-${await userHash(claims.sub, deps)}/`;
    const credential = await issueScopedCredential(prefix, env, deps);
    return json({
      endpoint: `${env.OBS_BUCKET}.obs.${env.OBS_REGION}.myhuaweicloud.com`,
      region: env.OBS_REGION,
      bucket: env.OBS_BUCKET,
      prefix,
      publicBase: env.PUBLIC_BASE_URL,
      accessKeyId: credential.access,
      secretAccessKey: credential.secret,
      securityToken: credential.securitytoken,
      expiresAt: credential.expires_at
    });
  } catch (error) {
    const code = error && error.code ? error.code : 'INTERNAL';
    const status = error && error.status ? error.status : 500;
    return json({ error: code }, status);
  }
}

function json(payload, status = 200) {
  return new Response(JSON.stringify(payload), {
    status,
    headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' }
  });
}

function fail(code, status) {
  const e = new Error(code);
  e.code = code;
  e.status = status;
  return e;
}

function consumeToken(key) {
  const now = Date.now();
  let bucket = ipBuckets.get(key);
  if (!bucket || now - bucket.windowStart > 60000) {
    bucket = { windowStart: now, count: 0 };
    ipBuckets.set(key, bucket);
  }
  if (ipBuckets.size > 10000) {
    ipBuckets.clear();
  }
  bucket.count += 1;
  return bucket.count <= MAX_PER_IP_PER_MINUTE;
}

async function userHash(sub, deps) {
  const digest = await deps.subtle.digest('SHA-256', new TextEncoder().encode(`xq-attach:${sub}`));
  return hex(digest).slice(0, SUB_HASH_LENGTH);
}

/** Verifies the Account Kit ID token locally (RS256 / PS256 over JWKS). */
export async function verifyIdToken(idToken, env, deps) {
  const parts = idToken.split('.');
  if (parts.length !== 3) {
    throw fail('ID_TOKEN_MALFORMED', 401);
  }
  let header, claims;
  try {
    header = JSON.parse(decodeBase64Url(parts[0]));
    claims = JSON.parse(decodeBase64Url(parts[1]));
  } catch {
    throw fail('ID_TOKEN_MALFORMED', 401);
  }
  if (claims.iss !== ID_TOKEN_ISSUER) {
    throw fail('ID_TOKEN_ISSUER', 401);
  }
  const aud = Array.isArray(claims.aud) ? claims.aud[0] : claims.aud;
  if (aud !== env.HUAWEI_CLIENT_ID) {
    throw fail('ID_TOKEN_AUDIENCE', 401);
  }
  const nowSeconds = Math.floor(deps.now() / 1000);
  if (typeof claims.exp !== 'number' || claims.exp <= nowSeconds) {
    throw fail('ID_TOKEN_EXPIRED', 401);
  }
  if (typeof claims.iat === 'number' && claims.iat > nowSeconds + CLOCK_LEEWAY_SECONDS) {
    throw fail('ID_TOKEN_FUTURE', 401);
  }
  if (typeof claims.sub !== 'string' || claims.sub.length < 8 || claims.sub.length > 256) {
    throw fail('ID_TOKEN_SUBJECT', 401);
  }
  const alg = header.alg;
  const importParams = alg === 'PS256'
    ? { name: 'RSA-PSS', hash: 'SHA-256' }
    : alg === 'RS256'
      ? { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }
      : null;
  if (!importParams) {
    throw fail('ID_TOKEN_ALGORITHM', 401);
  }
  const key = await jwkForKid(header.kid, deps);
  const cryptoKey = await deps.subtle.importKey('jwk', key, importParams, false, ['verify']);
  const verifyParams = alg === 'PS256' ? { name: 'RSA-PSS', saltLength: 32 } : { name: 'RSASSA-PKCS1-v1_5' };
  const ok = await deps.subtle.verify(verifyParams, cryptoKey,
    base64UrlToBytes(parts[2]), new TextEncoder().encode(`${parts[0]}.${parts[1]}`));
  if (!ok) {
    throw fail('ID_TOKEN_SIGNATURE', 401);
  }
  return claims;
}

async function jwkForKid(kid, deps) {
  if (!kid || typeof kid !== 'string') {
    throw fail('ID_TOKEN_KID', 401);
  }
  if (!jwksCache.keys || deps.now() - jwksCache.fetchedAt > 3600000) {
    const res = await deps.fetcher(JWKS_URL);
    if (!res.ok) {
      throw fail('JWKS_FETCH_FAILED', 502);
    }
    const body = await res.json();
    if (!body || !Array.isArray(body.keys)) {
      throw fail('JWKS_MALFORMED', 502);
    }
    jwksCache = { keys: body.keys, fetchedAt: deps.now() };
  }
  let key = jwksCache.keys.find((k) => k.kid === kid && k.kty === 'RSA');
  if (!key) {
    // Key rotated daily; one forced refresh covers tokens signed just after rotation.
    const res = await deps.fetcher(JWKS_URL);
    if (res.ok) {
      const body = await res.json();
      if (body && Array.isArray(body.keys)) {
        jwksCache = { keys: body.keys, fetchedAt: deps.now() };
        key = body.keys.find((k) => k.kid === kid && k.kty === 'RSA');
      }
    }
  }
  if (!key) {
    throw fail('ID_TOKEN_KID', 401);
  }
  return key;
}

export function resetJwksCache() {
  jwksCache = { keys: null, fetchedAt: 0 };
  ipBuckets.clear();
}

/** Calls IAM securitytokens (assume_role) signed with the broker AK/SK. */
async function issueScopedCredential(prefix, env, deps) {
  const ttl = Math.min(Math.max(Number(env.TOKEN_TTL_SECONDS) || 3600, 900), 86400);
  const payload = JSON.stringify({
    auth: {
      identity: {
        methods: ['assume_role'],
        assume_role: {
          domain_id: env.IAM_DOMAIN_ID,
          agency_name: env.IAM_AGENCY_NAME,
          duration_seconds: ttl
        },
        policy: {
          Version: '1.1',
          Statement: [{
            Effect: 'Allow',
            Action: ['obs:object:PutObject', 'obs:object:GetObject'],
            Resource: [`obs:*:*:object:${env.OBS_BUCKET}/${prefix}*`]
          }]
        }
      }
    }
  });
  const date = sdkDate(deps.now());
  const canonicalHeaders = `host:${IAM_HOST}\nx-sdk-date:${date}\n`;
  const signedHeaders = 'host;x-sdk-date';
  const canonicalRequest = ['POST', `${IAM_PATH}/`, '', canonicalHeaders, signedHeaders, await sha256Hex(payload, deps)].join('\n');
  const stringToSign = ['SDK-HMAC-SHA256', date, await sha256Hex(canonicalRequest, deps)].join('\n');
  const signature = await hmacSha256Hex(env.IAM_SECRET_KEY, stringToSign, deps);
  const res = await deps.fetcher(`https://${IAM_HOST}${IAM_PATH}`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json;charset=utf8',
      'X-Sdk-Date': date,
      Authorization: `SDK-HMAC-SHA256 Access=${env.IAM_ACCESS_KEY}, SignedHeaders=${signedHeaders}, Signature=${signature}`
    },
    body: payload
  });
  const text = await res.text();
  if (!res.ok) {
    throw fail('IAM_STS_FAILED', 502);
  }
  let body;
  try {
    body = JSON.parse(text);
  } catch {
    throw fail('IAM_STS_MALFORMED', 502);
  }
  const credential = body && body.credential;
  if (!credential || typeof credential.access !== 'string' || typeof credential.secret !== 'string'
    || typeof credential.securitytoken !== 'string') {
    throw fail('IAM_STS_MALFORMED', 502);
  }
  return credential;
}

function sdkDate(ms) {
  return new Date(ms).toISOString().replace(/[-:]/g, '').replace(/\..+/, '') + 'Z';
}

async function sha256Hex(text, deps) {
  return hex(await deps.subtle.digest('SHA-256', new TextEncoder().encode(text)));
}

async function hmacSha256Hex(key, text, deps) {
  const cryptoKey = await deps.subtle.importKey('raw', new TextEncoder().encode(key),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return hex(await deps.subtle.sign('HMAC', cryptoKey, new TextEncoder().encode(text)));
}

function hex(buffer) {
  return [...new Uint8Array(buffer)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

function decodeBase64Url(text) {
  return new TextDecoder().decode(base64UrlToBytes(text));
}

function base64UrlToBytes(text) {
  const b64 = text.replace(/-/g, '+').replace(/_/g, '/');
  const bin = atob(b64 + '='.repeat((4 - (b64.length % 4)) % 4));
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i += 1) {
    bytes[i] = bin.charCodeAt(i);
  }
  return bytes;
}
