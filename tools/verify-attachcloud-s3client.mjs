/**
 * Host verification for the S3 client: addressing styles, signing wiring, payload hashing
 * and error mapping, against a capturing fake transport.
 *
 *   node tools/verify-attachcloud-s3client.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, createHmac } from 'node:crypto';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { S3Client, amzDateOf } = load(ETS_BASE + '/data/attachcloud/S3Client.ets');
const { validateConfig, deriveConfigId, validatePrefix, objectUrl } = load(ETS_BASE + '/data/attachcloud/S3Config.ets');

const nodePrimitives = {
  async sha256(data) { return new Uint8Array(createHash('sha256').update(data).digest()); },
  async hmacSha256(key, data) { return new Uint8Array(createHmac('sha256', key).update(data).digest()); },
  async aesGcmEncrypt() { throw new Error('unused'); },
  async aesGcmDecrypt() { throw new Error('unused'); },
  async randomBytes() { throw new Error('unused'); },
};

const FIXED = new Date(Date.UTC(2025, 0, 2, 3, 4, 5));
const clock = () => FIXED;
const KEY = 'ab'.repeat(32);

function makeConfig(overrides = {}) {
  return validateConfig({
    id: 'x', endpoint: 'https://s3.example.com', region: 'cn-test-1', bucket: 'my-bucket',
    prefix: 'xq/', pathStyle: false, accessKeyId: 'AKIDTESTEXAMPLE',
    secretAccessKey: 'secretsecretsecret', sessionToken: '', ...overrides,
  });
}

function capture(status = 200, body = new ArrayBuffer(0)) {
  const calls = [];
  return {
    calls,
    transport: { async send(target, method, headers, bodyData, limit) {
      calls.push({ target, method, headers: Object.fromEntries(headers), hasBody: bodyData !== null });
      if (status instanceof Error) { throw status; }
      return { status, body };
    } },
  };
}

test('amz date formats in UTC regardless of local timezone', () => {
  assert.equal(amzDateOf(clock), '20250102T030405Z');
});

test('virtual-hosted PUT signs host, content sha256 and date with correct scope', async () => {
  const { calls, transport } = capture();
  const client = new S3Client(nodePrimitives, transport, clock);
  await client.putObject(makeConfig(), KEY, new Uint8Array([1, 2, 3]));
  const call = calls[0];
  assert.equal(call.method, 'PUT');
  assert.equal(call.target, 'https://my-bucket.s3.example.com/xq/' + KEY);
  assert.equal(call.headers['host'], 'my-bucket.s3.example.com');
  const expectedSha = createHash('sha256').update(new Uint8Array([1, 2, 3])).digest('hex');
  assert.equal(call.headers['x-amz-content-sha256'], expectedSha);
  assert.equal(call.headers['x-amz-date'], '20250102T030405Z');
  assert.match(call.headers['authorization'],
    /^AWS4-HMAC-SHA256 Credential=AKIDTESTEXAMPLE\/20250102\/cn-test-1\/s3\/aws4_request, SignedHeaders=host;x-amz-content-sha256;x-amz-date, Signature=[0-9a-f]{64}$/);
  assert.equal(call.hasBody, true);
});

test('path-style addressing places the bucket in the path', async () => {
  const { calls, transport } = capture();
  const client = new S3Client(nodePrimitives, transport, clock);
  await client.putObject(makeConfig({ pathStyle: true }), KEY, new Uint8Array([9]));
  assert.equal(calls[0].target, 'https://s3.example.com/my-bucket/xq/' + KEY);
  assert.equal(calls[0].headers['host'], 's3.example.com');
});

test('non-default port appears in host header and url', () => {
  const config = makeConfig({ endpoint: 'https://minio.local:9000', pathStyle: true });
  const location = objectUrl(config, KEY);
  assert.equal(location.host, 'minio.local:9000');
  assert.equal(location.url, 'https://minio.local:9000/my-bucket/xq/' + KEY);
});

test('session token joins the signed headers when present', async () => {
  const { calls, transport } = capture();
  const client = new S3Client(nodePrimitives, transport, clock);
  await client.headObject(makeConfig({ sessionToken: 'token123' }), KEY);
  assert.equal(calls[0].headers['x-amz-security-token'], 'token123');
  assert.match(calls[0].headers['authorization'], /SignedHeaders=host;x-amz-content-sha256;x-amz-date;x-amz-security-token/);
});

test('error mapping: 403 auth, 404 not found, transport failure network, other http', async () => {
  for (const [status, code] of [[403, 'S3_AUTH'], [401, 'S3_AUTH'], [404, 'S3_NOT_FOUND'], [500, 'S3_HTTP_500']]) {
    const { transport } = capture(status);
    const client = new S3Client(nodePrimitives, transport, clock);
    await assert.rejects(client.getObject(makeConfig(), KEY), new RegExp(code));
  }
  const { transport } = capture(new Error('socket hangup'));
  const client = new S3Client(nodePrimitives, transport, clock);
  await assert.rejects(client.getObject(makeConfig(), KEY), /S3_NETWORK/);
});

test('config validation rejects malformed input and normalizes the endpoint', async () => {
  assert.throws(() => makeConfig({ endpoint: 'http://insecure.com' }), /S3_ENDPOINT/);
  assert.throws(() => makeConfig({ endpoint: 'https://host/path' }), /S3_ENDPOINT/);
  assert.throws(() => makeConfig({ bucket: 'Bad_Bucket' }), /S3_BUCKET/);
  assert.throws(() => makeConfig({ region: 'bad region!' }), /S3_REGION/);
  assert.equal(makeConfig({ region: 'CN-Test-1' }).region, 'cn-test-1', 'region normalizes to lowercase');
  assert.throws(() => makeConfig({ accessKeyId: 'short' }), /S3_ACCESS_KEY/);
  assert.throws(() => makeConfig({ prefix: 'no-trailing-slash' }), /S3_PREFIX/);
  const config = makeConfig({ endpoint: 'https://S3.Example.com/' });
  assert.equal(config.endpoint, 'https://s3.example.com');
});

test('configuration id depends only on the addressing tuple, never credentials', async () => {
  const a = await deriveConfigId(nodePrimitives, 'https://s3.example.com', 'cn-test-1', 'my-bucket', 'xq/');
  const b = await deriveConfigId(nodePrimitives, 'https://s3.example.com', 'cn-test-1', 'my-bucket', 'xq/');
  const c = await deriveConfigId(nodePrimitives, 'https://s3.example.com', 'cn-test-1', 'other-bucket', 'xq/');
  assert.equal(a, b);
  assert.notEqual(a, c);
  assert.match(a, /^[0-9a-f]{16}$/);
});

test('cdn reads are unsigned and hit the acceleration domain with the object path', async () => {
  const { calls, transport } = capture(200, new Uint8Array([1, 2]).buffer);
  const client = new S3Client(nodePrimitives, transport, clock);
  const config = makeConfig({ cdnDomain: 'https://cdn.example.com' });
  const bytes = await client.getObject(config, KEY);
  assert.equal(calls[0].target, 'https://cdn.example.com/xq/' + KEY);
  assert.equal(calls[0].headers['authorization'], undefined, 'cdn reads must not carry signatures');
  assert.equal(bytes.length, 2);
});

test('uploads and probes bypass the cdn and stay signed against the origin', async () => {
  const { calls, transport } = capture();
  const client = new S3Client(nodePrimitives, transport, clock);
  const config = makeConfig({ cdnDomain: 'https://cdn.example.com' });
  await client.putObject(config, KEY, new Uint8Array([1]));
  await client.headObject(config, KEY);
  await client.testConnection(config);
  for (const call of calls) {
    assert.ok(!call.target.includes('cdn.example.com'), 'writes and probes never use the cache domain');
    assert.match(call.headers['authorization'], /^AWS4-HMAC-SHA256 /);
  }
});

test('cdn domain validation follows endpoint rules and normalizes', () => {
  assert.throws(() => makeConfig({ cdnDomain: 'http://cdn.example.com' }), /S3_ENDPOINT/);
  assert.throws(() => makeConfig({ cdnDomain: 'https://cdn.example.com/path' }), /S3_ENDPOINT/);
  assert.equal(makeConfig({ cdnDomain: 'https://CDN.Example.com/' }).cdnDomain, 'https://cdn.example.com');
  assert.equal(makeConfig({}).cdnDomain, '', 'missing cdn domain normalizes to empty');
  assert.equal(makeConfig({ cdnDomain: 'https://cdn.example.com:8443' }).cdnDomain, 'https://cdn.example.com:8443');
});

test('cdn port carries into the object url when non-default', async () => {
  const { calls, transport } = capture(200, new Uint8Array([1]).buffer);
  const client = new S3Client(nodePrimitives, transport, clock);
  await client.getObject(makeConfig({ cdnDomain: 'https://cdn.example.com:8443' }), KEY);
  assert.equal(calls[0].target, 'https://cdn.example.com:8443/xq/' + KEY);
});

test('connection probe is a read-only bounded listing request', async () => {
  const { calls, transport } = capture();
  const client = new S3Client(nodePrimitives, transport, clock);
  await client.testConnection(makeConfig());
  assert.equal(calls[0].method, 'GET');
  assert.equal(calls[0].target, 'https://my-bucket.s3.example.com/?max-keys=1');
  assert.equal(calls[0].hasBody, false);
  const missing = new S3Client(nodePrimitives, capture(404).transport, clock);
  await assert.rejects(missing.testConnection(makeConfig()), /S3_BUCKET/);
});
