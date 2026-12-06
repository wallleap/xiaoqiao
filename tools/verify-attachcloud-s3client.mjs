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
const { validateConfig, deriveConfigId, validatePrefix, objectUrl, publicConfig, publicAttachmentUrl } =
  load(ETS_BASE + '/data/attachcloud/S3Config.ets');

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

test('public attachment links require opt-in and never include credentials or signatures', () => {
  assert.equal(publicAttachmentUrl(publicConfig(makeConfig()), KEY), '');
  const cdn = publicConfig(makeConfig({ cdnDomain: 'https://static.example.com/', sharePublicLinks: true }));
  assert.equal(publicAttachmentUrl(cdn, KEY), 'https://static.example.com/xq/' + KEY);
  const origin = publicConfig(makeConfig({ pathStyle: true, sharePublicLinks: true }));
  assert.equal(publicAttachmentUrl(origin, KEY), 'https://s3.example.com/my-bucket/xq/' + KEY);
  assert.equal(publicAttachmentUrl({ ...origin, prefix: '../' }, KEY), '');
  assert.throws(() => makeConfig({ cdnDomain: 'https://static.example.com', sharePublicLinks: true,
    cdnAccessKey: 'abcd1234abcd1234' }), /S3_CDN_ACCESS_KEY/);
});

test('CSV and XLSX emit only known public links when the link column is selected', () => {
  const { exportLedgerCsv } = load(ETS_BASE + '/data/exchange/LedgerCsvExport.ets');
  const loadXlsx = createLoader({ '@kit.CoreFileKit': {}, '@kit.ArkTS': {}, '@kit.CryptoArchitectureKit': {} });
  const { ledgerWorksheetXml } = loadXlsx(ETS_BASE + '/data/exchange/LedgerXlsxExport.ets');
  const second = 'cd'.repeat(32);
  const unpublished = 'ef'.repeat(32);
  const snapshot = { entries: [{ attachments: [{ sha256: KEY }, { sha256: unpublished }, { sha256: second }] }] };
  const firstUrl = 'https://static.example.com/xq/' + KEY;
  const secondUrl = 'https://static.example.com/xq/' + second;
  const links = new Map([[KEY, firstUrl], [second, secondUrl]]);
  const values = firstUrl + '\n' + secondUrl;
  assert.equal(exportLedgerCsv(snapshot, ['attachmentLinks'], links), '\uFEFF"附件链接"\r\n"' + values + '"\r\n');
  assert.ok(ledgerWorksheetXml(snapshot, ['attachmentLinks'], links).includes('<t>' + values + '</t>'));
  assert.ok(!exportLedgerCsv(snapshot, ['attachments'], links).includes(firstUrl));
  assert.ok(!ledgerWorksheetXml(snapshot, ['attachments'], links).includes(firstUrl));
});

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
  await client.putObject(makeConfig(), KEY, new Uint8Array([1, 2, 3]), 'image/jpeg');
  const call = calls[0];
  assert.equal(call.method, 'PUT');
  assert.equal(call.target, 'https://my-bucket.s3.example.com/xq/' + KEY);
  assert.equal(call.headers['host'], 'my-bucket.s3.example.com');
  const expectedSha = createHash('sha256').update(new Uint8Array([1, 2, 3])).digest('hex');
  assert.equal(call.headers['x-amz-content-sha256'], expectedSha);
  assert.equal(call.headers['x-amz-date'], '20250102T030405Z');
  assert.equal(call.headers['content-type'], 'image/jpeg');
  assert.match(call.headers['authorization'],
    /^AWS4-HMAC-SHA256 Credential=AKIDTESTEXAMPLE\/20250102\/cn-test-1\/s3\/aws4_request, SignedHeaders=content-type;host;x-amz-content-sha256;x-amz-date, Signature=[0-9a-f]{64}$/);
  assert.equal(call.hasBody, true);
});

test('path-style addressing places the bucket in the path', async () => {
  const { calls, transport } = capture();
  const client = new S3Client(nodePrimitives, transport, clock);
  await client.putObject(makeConfig({ pathStyle: true }), KEY, new Uint8Array([9]));
  assert.equal(calls[0].target, 'https://s3.example.com/my-bucket/xq/' + KEY);
  assert.equal(calls[0].headers['host'], 's3.example.com');
});

test('OSS S3-compatible uploads explicitly request private ACL in the signed PUT', async () => {
  const { calls, transport } = capture();
  const client = new S3Client(nodePrimitives, transport, clock);
  const config = makeConfig({ endpoint: 'https://s3.oss-cn-hangzhou.aliyuncs.com',
    region: 'cn-hangzhou', bucket: 'wallleap', prefix: 'xiaoqiao/attachments/' });
  await client.putObject(config, KEY, new Uint8Array([1, 2, 3]));
  assert.equal(calls[0].target, 'https://wallleap.s3.oss-cn-hangzhou.aliyuncs.com/xiaoqiao/attachments/' + KEY);
  assert.equal(calls[0].headers['x-amz-acl'], 'private');
  assert.match(calls[0].headers.authorization, /SignedHeaders=content-type;host;x-amz-acl;x-amz-content-sha256;x-amz-date,/);

  await client.headObject(config, KEY);
  assert.equal(calls[1].headers['x-amz-acl'], undefined);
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
  for (const [status, code] of [[403, 'S3_HTTP_403'], [401, 'S3_HTTP_401'], [404, 'S3_NOT_FOUND'], [500, 'S3_HTTP_500']]) {
    const { transport } = capture(status);
    const client = new S3Client(nodePrimitives, transport, clock);
    await assert.rejects(client.getObject(makeConfig(), KEY), new RegExp(code));
  }
  const { transport } = capture(new Error('socket hangup'));
  const client = new S3Client(nodePrimitives, transport, clock);
  await assert.rejects(client.getObject(makeConfig(), KEY), /S3_NETWORK/);
});

test('provider error codes survive for diagnosis', async () => {
  const body = '<Error><Code>SignatureDoesNotMatch</Code><Message>nope</Message></Error>';
  const { transport } = capture(403, new TextEncoder().encode(body).buffer);
  const client = new S3Client(nodePrimitives, transport, clock);
  await assert.rejects(client.getObject(makeConfig(), KEY), /S3_HTTP_403\/SignatureDoesNotMatch/);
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
  const payload = new Uint8Array([1, 2]);
  const hash = createHash('sha256').update(payload).digest('hex');
  const { calls, transport } = capture(200, payload.buffer);
  const client = new S3Client(nodePrimitives, transport, clock);
  const config = makeConfig({ cdnDomain: 'https://cdn.example.com' });
  const bytes = await client.getObject(config, hash, hash);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].target, 'https://cdn.example.com/xq/' + hash);
  assert.equal(calls[0].headers['authorization'], undefined, 'cdn reads must not carry signatures');
  assert.deepEqual(bytes, payload);
});

test('attachment downloads fall back to the signed origin when the CDN cannot return verified bytes', async () => {
  const payload = new Uint8Array([1, 2]);
  const hash = createHash('sha256').update(payload).digest('hex');
  for (const edgeResponse of [
    { status: 403, body: new ArrayBuffer(0) },
    { status: 404, body: new ArrayBuffer(0) },
    { status: 200, body: new ArrayBuffer(0) },
    { status: 200, body: new Uint8Array([9, 9]).buffer },
    new Error('CDN timeout'),
  ]) {
    const calls = [];
    const client = new S3Client(nodePrimitives, { async send(target, method, headers) {
      calls.push({ target, method, headers: Object.fromEntries(headers) });
      if (calls.length !== 1) { return { status: 200, body: payload.buffer }; }
      if (edgeResponse instanceof Error) { throw edgeResponse; }
      return edgeResponse;
    } }, clock);
    const config = makeConfig({ cdnDomain: 'https://cdn.example.com' });
    assert.deepEqual(await client.getObject(config, hash, hash), payload);
    assert.deepEqual(calls.map(call => call.target), [
      'https://cdn.example.com/xq/' + hash, 'https://my-bucket.s3.example.com/xq/' + hash,
    ]);
    assert.equal(calls[0].headers.authorization, undefined);
    assert.match(calls[1].headers.authorization, /^AWS4-HMAC-SHA256 /);
  }
});

test('uploads, upload read-back and probes bypass the cdn and stay signed against the origin', async () => {
  const { calls, transport } = capture(200, new Uint8Array([1]).buffer);
  const client = new S3Client(nodePrimitives, transport, clock);
  const config = makeConfig({ cdnDomain: 'https://cdn.example.com' });
  await client.putObject(config, KEY, new Uint8Array([1]));
  assert.deepEqual(await client.getOriginObject(config, KEY), new Uint8Array([1]));
  assert.equal(calls[1].target, calls[0].target, 'read-back must reach the same object as the PUT');
  assert.equal(calls[1].method, 'GET');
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

test('Alibaba Type A signs only CDN requests and keeps the key out of public configuration', async () => {
  const { calls, transport } = capture(200, new Uint8Array([1]).buffer);
  const client = new S3Client(nodePrimitives, transport, () => new Date(1444435200 * 1000),
    async data => new Uint8Array(createHash('md5').update(data).digest()));
  const key = 'aliyuncdnexp1234';
  const config = makeConfig({ cdnDomain: 'https://cdn.example.com', cdnAccessKey: key, prefix: 'video/standard/' });
  const objectPath = '/video/standard/' + KEY;
  const expected = createHash('md5').update(objectPath + '-1444435200-0-0-' + key).digest('hex');
  await client.getObject(config, KEY);
  await client.getOriginObject(config, KEY);
  assert.equal(calls[0].target, 'https://cdn.example.com' + objectPath + '?auth_key=1444435200-0-0-' + expected);
  assert.equal(calls[0].headers.authorization, undefined);
  assert.ok(!calls[0].target.includes(key));
  assert.ok(!calls[1].target.includes('auth_key='));
  const { publicConfig } = load(ETS_BASE + '/data/attachcloud/S3Config.ets');
  assert.ok(!JSON.stringify(publicConfig(config)).includes(key));
  assert.throws(() => makeConfig({ cdnAccessKey: key }), /S3_CDN_ACCESS_KEY/);
  assert.throws(() => makeConfig({ cdnDomain: 'https://cdn.example.com', cdnAccessKey: 'too-short' }), /S3_CDN_ACCESS_KEY/);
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
  await client.testConnection(makeConfig({ prefix: 'xiaoqiao/attachments/' }));
  assert.equal(calls[0].method, 'GET');
  assert.equal(calls[0].target, 'https://my-bucket.s3.example.com/?max-keys=1&prefix=xiaoqiao%2Fattachments%2F');
  assert.equal(calls[0].hasBody, false);
  const query = new URL(calls[0].target).search.slice(1);
  const emptyHash = createHash('sha256').update('').digest('hex');
  const canonicalRequest = 'GET\n/\n' + query + '\n' +
    'host:my-bucket.s3.example.com\nx-amz-content-sha256:' + emptyHash + '\nx-amz-date:20250102T030405Z\n\n' +
    'host;x-amz-content-sha256;x-amz-date\n' + emptyHash;
  const scope = ['20250102', 'cn-test-1', 's3', 'aws4_request'];
  const signingKey = scope.reduce((key, step) => createHmac('sha256', key).update(step).digest(),
    Buffer.from('AWS4secretsecretsecret'));
  const requestHash = createHash('sha256').update(canonicalRequest).digest('hex');
  const signature = createHmac('sha256', signingKey)
    .update('AWS4-HMAC-SHA256\n20250102T030405Z\n' + scope.join('/') + '\n' + requestHash).digest('hex');
  assert.ok(calls[0].headers.authorization.endsWith('Signature=' + signature));

  await client.testConnection(makeConfig({ prefix: '', pathStyle: true }));
  assert.equal(calls[1].target, 'https://s3.example.com/my-bucket/?max-keys=1');
});

test('connection errors keep the HTTP status and only recognized S3 error codes', async () => {
  for (const [status, xml, expected] of [
    [403, '<Error>\n<Code>SignatureDoesNotMatch</Code><Message>private details</Message></Error>',
      'S3_HTTP_403/SignatureDoesNotMatch'],
    [404, '<?xml version="1.0"?><Error><Code>NoSuchBucket</Code></Error>', 'S3_HTTP_404/NoSuchBucket'],
    [400, '<Error><Code>UnexpectedPrivateData</Code></Error>', 'S3_HTTP_400'],
    [302, '', 'S3_HTTP_302'],
  ]) {
    const client = new S3Client(nodePrimitives, capture(status, new TextEncoder().encode(xml).buffer).transport, clock);
    await assert.rejects(client.testConnection(makeConfig()), { message: expected });
  }
});
