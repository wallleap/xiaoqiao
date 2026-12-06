/**
 * SigV4 verification against the canonical AWS documentation example
 * (GET iam.amazonaws.com Action=ListUsers, the reference vector of the signing guide).
 *
 *   node tools/verify-attachcloud-s3signing.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createHash, createHmac } from 'node:crypto';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { canonicalRequest, signRequest } = load(ETS_BASE + '/data/attachcloud/S3Signing.ets');
const { hex } = load(ETS_BASE + '/data/attachcloud/CryptoPrimitives.ets');

const nodePrimitives = {
  async sha256(data) { return new Uint8Array(createHash('sha256').update(data).digest()); },
  async hmacSha256(key, data) { return new Uint8Array(createHmac('sha256', key).update(data).digest()); },
  async aesGcmEncrypt() { throw new Error('unused'); },
  async aesGcmDecrypt() { throw new Error('unused'); },
  async randomBytes() { throw new Error('unused'); },
};

const EMPTY_SHA256 = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
const input = {
  method: 'GET', path: '/', query: [['Action', 'ListUsers'], ['Version', '2010-05-08']],
  headers: [
    ['content-type', 'application/x-www-form-urlencoded; charset=utf-8'],
    ['host', 'iam.amazonaws.com'],
    ['x-amz-date', '20150830T123600Z'],
  ],
  payloadSha256: EMPTY_SHA256,
};

test('canonical request matches the AWS documentation byte for byte', async () => {
  const expected = 'GET\n' +
    '/\n' +
    'Action=ListUsers&Version=2010-05-08\n' +
    'content-type:application/x-www-form-urlencoded; charset=utf-8\n' +
    'host:iam.amazonaws.com\n' +
    'x-amz-date:20150830T123600Z\n' +
    '\n' +
    'content-type;host;x-amz-date\n' +
    EMPTY_SHA256;
  const canonical = await canonicalRequest(nodePrimitives, input);
  assert.equal(canonical.text, expected);
  assert.equal(canonical.signedHeaders, 'content-type;host;x-amz-date');
  assert.equal(canonical.hash, 'f536975d06c0309214f805bb90ccff089219ecd68b2577efef23edd43b7e1a59');
});

test('final signature matches the AWS documentation example', async () => {
  const authorization = await signRequest(nodePrimitives, input,
    { accessKeyId: 'AKIDEXAMPLE', secretAccessKey: 'wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY', sessionToken: '' },
    'us-east-1', 'iam', '20150830T123600Z');
  assert.equal(authorization,
    'AWS4-HMAC-SHA256 Credential=AKIDEXAMPLE/20150830/us-east-1/iam/aws4_request, ' +
    'SignedHeaders=content-type;host;x-amz-date, Signature=5d672d79c15b13162d9279b0855cfba6789a8edb4c82c400e06b5924a6f2b5d7');
});

test('uri encoding handles spaces, unicode and slashes in object keys', async () => {
  const canonical = await canonicalRequest(nodePrimitives, {
    method: 'PUT', path: '/bucket-prefix/ab cd/凭证.png', query: [],
    headers: [['host', 'example.com']], payloadSha256: EMPTY_SHA256,
  });
  assert.ok(canonical.text.includes('PUT\n/bucket-prefix/ab%20cd/%E5%87%AD%E8%AF%81.png\n'),
    'path segments must be RFC3986-encoded with slashes preserved');
});

test('query parameters are sorted and encoded strictly', async () => {
  const canonical = await canonicalRequest(nodePrimitives, {
    method: 'GET', path: '/', query: [['b', 'two words'], ['a', '1+2'], ['a', '0']],
    headers: [['host', 'example.com']], payloadSha256: EMPTY_SHA256,
  });
  assert.ok(canonical.text.includes('\na=0&a=1%2B2&b=two%20words\n'));
});
