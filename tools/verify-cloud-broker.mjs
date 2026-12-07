/**
 * Device-free tests for the Cloudflare attachment credential broker
 * (cloud/attachment-broker/worker.mjs). Runs the worker module directly in Node
 * with injected fetch/clock so JWT verification, IAM signing and response
 * shaping are covered end to end without deploying.
 *
 *   node tools/verify-cloud-broker.mjs
 */
import test, { beforeEach } from 'node:test';
import assert from 'node:assert/strict';
import { handleRequest, resetJwksCache } from '../cloud/attachment-broker/worker.mjs';

const subtle = crypto.subtle;
const CLIENT_ID = '6917621527543835741';
const DOMAIN_ID = 'a66fe790bf4c4e918c2462670da28cf7';
const B64U = (obj) => Buffer.from(JSON.stringify(obj)).toString('base64url');

const env = {
  IAM_DOMAIN_ID: DOMAIN_ID,
  IAM_AGENCY_NAME: 'xiaoqiao-attachment-writer',
  HUAWEI_CLIENT_ID: CLIENT_ID,
  OBS_BUCKET: 'xiaoqiao-attachments',
  OBS_REGION: 'cn-north-4',
  PUBLIC_BASE_URL: 'https://xqfile.oicode.cn',
  TOKEN_TTL_SECONDS: '3600',
  IAM_ACCESS_KEY: 'TESTAK',
  IAM_SECRET_KEY: 'TESTSK'
};

const SUB = 'unionid-test-user-00000001';
let keys; // { publicJwk, privateKey }
let jwksBody;
let iamCalls;
let nowMs;

async function makeKeys() {
  const pair = await subtle.generateKey({ name: 'RSA-PSS', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' }, true, ['sign', 'verify']);
  const publicJwk = await subtle.exportKey('jwk', pair.publicKey);
  publicJwk.kid = 'test-kid';
  publicJwk.kty = 'RSA';
  return { publicJwk, privateKey: pair.privateKey };
}

async function signJwt(header, claims, alg = 'PS256') {
  const h = { typ: 'JWT', alg, kid: 'test-kid', ...header };
  const data = new TextEncoder().encode(`${B64U(h)}.${B64U(claims)}`);
  const params = alg === 'PS256' ? { name: 'RSA-PSS', saltLength: 32 } : { name: 'RSASSA-PKCS1-v1_5' };
  const sig = await subtle.sign(params, keys.privateKey, data);
  return `${B64U(h)}.${B64U(claims)}.${Buffer.from(sig).toString('base64url')}`;
}

const validClaims = (extra = {}) => ({
  iss: 'https://accounts.huawei.com',
  aud: CLIENT_ID,
  sub: SUB,
  exp: Math.floor(nowMs / 1000) + 600,
  iat: Math.floor(nowMs / 1000) - 60,
  ...extra
});

function deps() {
  return {
    now: () => nowMs,
    subtle,
    fetcher: async (url, init) => {
      if (String(url).includes('oauth2/v3/certs')) {
        return new Response(JSON.stringify(jwksBody), { status: 200 });
      }
      if (String(url).includes('OS-CREDENTIAL/securitytokens')) {
        return iamCalls.shift()(url, init);
      }
      return new Response('unexpected url', { status: 500 });
    }
  };
}

function post(payload, headers = {}) {
  return new Request('https://xqapi.oicode.cn/v1/upload-credentials', {
    method: 'POST',
    headers: { 'content-type': 'application/json', 'cf-connecting-ip': '1.2.3.4', ...headers },
    body: JSON.stringify(payload)
  });
}

const stsResponder = (check) => async (_url, init) => {
  // assert signature headers exist and capture the policy
  const auth = init && init.headers && init.headers.Authorization;
  assert.ok(auth && auth.startsWith('SDK-HMAC-SHA256 Access=TESTAK'), 'IAM request carries broker signature');
  const body = JSON.parse(init.body);
  check && check(body);
  return new Response(JSON.stringify({ credential: {
    access: 'TMPAK', secret: 'TMPSK', securitytoken: 'TMPTOKEN', expires_at: '2030-01-01T00:00:00Z'
  } }), { status: 201 });
};

beforeEach(async () => {
  resetJwksCache();
  nowMs = Date.parse('2026-12-07T12:00:00Z');
  keys = await makeKeys();
  jwksBody = { keys: [keys.publicJwk] };
  iamCalls = [];
});

test('health endpoint responds ok', async () => {
  const res = await handleRequest(new Request('https://xqapi.oicode.cn/health'), env, deps());
  assert.equal(res.status, 200);
});

test('rejects wrong path, wrong method, bad json, short token', async () => {
  let res = await handleRequest(new Request('https://xqapi.oicode.cn/nope', { method: 'POST' }), env, deps());
  assert.equal(res.status, 404);
  res = await handleRequest(new Request('https://xqapi.oicode.cn/v1/upload-credentials'), env, deps());
  assert.equal(res.status, 405);
  res = await handleRequest(new Request('https://xqapi.oicode.cn/v1/upload-credentials', { method: 'POST', body: '{' }), env, deps());
  assert.equal(res.status, 400);
  res = await handleRequest(post({ idToken: 'short' }), env, deps());
  assert.equal((await res.json()).error, 'ID_TOKEN_REQUIRED');
});

test('issues credentials scoped to a hashed per-user prefix', async () => {
  let seenBody;
  iamCalls.push(stsResponder((b) => { seenBody = b; }));
  const res = await handleRequest(post({ idToken: await signJwt({}, validClaims()) }), env, deps());
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.accessKeyId, 'TMPAK');
  assert.equal(body.securityToken, 'TMPTOKEN');
  assert.equal(body.endpoint, 'xiaoqiao-attachments.obs.cn-north-4.myhuaweicloud.com');
  assert.equal(body.publicBase, 'https://xqfile.oicode.cn');
  assert.match(body.prefix, /^attachments\/u-[0-9a-f]{24}\/$/);
  assert.ok(!body.prefix.includes(SUB), 'prefix must not leak the raw subject');
  const policy = seenBody.auth.identity.policy;
  assert.deepEqual(policy.Statement[0].Resource,
    [`obs:*:*:object:xiaoqiao-attachments/${body.prefix}*`]);
  assert.deepEqual(seenBody.auth.identity.assume_role, {
    domain_id: DOMAIN_ID, agency_name: 'xiaoqiao-attachment-writer', duration_seconds: 3600
  });
});

test('same subject always maps to the same prefix', async () => {
  const prefixes = [];
  for (let i = 0; i < 2; i += 1) {
    iamCalls.push(stsResponder());
    const res = await handleRequest(post({ idToken: await signJwt({}, validClaims()) }), env, deps());
    prefixes.push((await res.json()).prefix);
  }
  assert.equal(prefixes[0], prefixes[1]);
});

test('different subjects get different prefixes', async () => {
  const prefixes = [];
  for (const sub of ['user-aaaaaaaaaaaa', 'user-bbbbbbbbbbbb']) {
    iamCalls.push(stsResponder());
    const res = await handleRequest(post({ idToken: await signJwt({}, validClaims({ sub })) }), env, deps());
    prefixes.push((await res.json()).prefix);
  }
  assert.notEqual(prefixes[0], prefixes[1]);
});

test('rejects expired, wrong audience, wrong issuer, wrong alg', async () => {
  const cases = [
    ['expired', validClaims({ exp: Math.floor(nowMs / 1000) - 10 }), {}, 'ID_TOKEN_EXPIRED'],
    ['wrong aud', validClaims({ aud: 'someone-else' }), {}, 'ID_TOKEN_AUDIENCE'],
    ['wrong iss', validClaims({ iss: 'https://evil.example' }), {}, 'ID_TOKEN_ISSUER'],
    ['missing sub', validClaims({ sub: '' }), {}, 'ID_TOKEN_SUBJECT'],
    ['bad alg', validClaims(), { alg: 'HS256', header: true }, 'ID_TOKEN_ALGORITHM']
  ];
  for (const [name, claims, header, expected] of cases) {
    const token = header.header
      ? `${B64U({ alg: 'HS256', kid: 'test-kid' })}.${B64U(claims)}.AAAA`
      : await signJwt(header, claims);
    const res = await handleRequest(post({ idToken: token }), env, deps());
    assert.equal(res.status, 401, name);
    assert.equal((await res.json()).error, expected, name);
  }
});

test('rejects forged signature and future iat', async () => {
  const good = await signJwt({}, validClaims());
  const parts = good.split('.');
  const forged = `${parts[0]}.${parts[1]}.${Buffer.from('deadbeef'.repeat(30)).toString('base64url')}`;
  let res = await handleRequest(post({ idToken: forged }), env, deps());
  assert.equal((await res.json()).error, 'ID_TOKEN_SIGNATURE');
  res = await handleRequest(post({ idToken: await signJwt({}, validClaims({ iat: Math.floor(nowMs / 1000) + 3600 })) }), env, deps());
  assert.equal((await res.json()).error, 'ID_TOKEN_FUTURE');
});

test('nonce claim must match when provided', async () => {
  iamCalls.push(stsResponder());
  const token = await signJwt({}, validClaims({ nonce: 'nonce-1' }));
  let res = await handleRequest(post({ idToken: token, nonce: 'nonce-1' }), env, deps());
  assert.equal(res.status, 200);
  res = await handleRequest(post({ idToken: token, nonce: 'nonce-2' }), env, deps());
  assert.equal((await res.json()).error, 'NONCE_MISMATCH');
});

test('RS256 tokens verify with the same key', async () => {
  const pair = await subtle.generateKey({ name: 'RSASSA-PKCS1-v1_5', modulusLength: 2048, publicExponent: new Uint8Array([1, 0, 1]), hash: 'SHA-256' }, true, ['sign', 'verify']);
  keys.privateKey = pair.privateKey;
  jwksBody = { keys: [Object.assign(await subtle.exportKey('jwk', pair.publicKey), { kid: 'test-kid', kty: 'RSA' })] };
  iamCalls.push(stsResponder());
  const res = await handleRequest(post({ idToken: await signJwt({}, validClaims(), 'RS256') }), env, deps());
  assert.equal(res.status, 200);
});

test('unknown kid triggers one JWKS refresh then 401', async () => {
  let fetches = 0;
  const d = deps();
  const wrapped = { ...d, fetcher: async (u) => { fetches += 1; return d.fetcher(u); } };
  const res = await handleRequest(post({ idToken: await signJwt({ kid: 'rotated-kid' }, validClaims()) }), env, wrapped);
  assert.equal((await res.json()).error, 'ID_TOKEN_KID');
  assert.equal(fetches, 2);
});

test('IAM failure surfaces 502', async () => {
  iamCalls.push(async () => new Response('{"error_msg":"denied"}', { status: 403 }));
  const res = await handleRequest(post({ idToken: await signJwt({}, validClaims()) }), env, deps());
  assert.equal(res.status, 502);
  assert.equal((await res.json()).error, 'IAM_STS_FAILED');
});

test('per-IP rate limit kicks in', async () => {
  for (let i = 0; i < 30; i += 1) {
    iamCalls.push(stsResponder());
    const res = await handleRequest(post({ idToken: await signJwt({}, validClaims()) }), env, deps());
    assert.equal(res.status, 200, `request ${i}`);
  }
  const res = await handleRequest(post({ idToken: await signJwt({}, validClaims()) }), env, deps());
  assert.equal(res.status, 429);
});
