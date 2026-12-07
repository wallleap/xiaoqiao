/**
 * Host verification for the hosted attachment target: broker response parsing and error
 * mapping, the hosted S3 config shape (virtual-hosted OBS endpoint + CDN reads), snapshot
 * hostedConfig round-trips and the token-expired retry classification.
 *
 *   node tools/verify-attachcloud-hosted.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { parseBrokerResponse, brokerStatusError, isHostedTokenError, hostedS3Config,
  hostedPublicConfig, HOSTED_CONFIG_ID } = load(ETS_BASE + '/data/attachcloud/HostedBroker.ets');
const { serializeSnapshot, parseSnapshot } = load(ETS_BASE + '/data/attachcloud/AttachmentCloudSnapshot.ets');
const { objectUrl, cdnObjectUrl, publicAttachmentUrl } = load(ETS_BASE + '/data/attachcloud/S3Config.ets');

const UID = '0123456789abcdef';
const RESP = {
  endpoint: 'xiaoqiao-attachments.obs.cn-north-4.myhuaweicloud.com',
  region: 'cn-north-4',
  bucket: 'xiaoqiao-attachments',
  prefix: `attachments/u-${UID}/`,
  publicBase: 'https://xqfile.oicode.cn',
  accessKeyId: 'HUAWEIACCESSKEY01',
  secretAccessKey: 'huaweiSecretKey0123456789',
  securityToken: 'STS_TOKEN',
  expiresAt: '2100-01-01T00:00:00.000Z',
};
const KEY = 'a'.repeat(64);

test('parseBrokerResponse accepts a well-formed response', () => {
  const creds = parseBrokerResponse(JSON.stringify(RESP));
  assert.equal(creds.accessKeyId, 'HUAWEIACCESSKEY01');
  assert.equal(creds.secretAccessKey, 'huaweiSecretKey0123456789');
  assert.equal(creds.securityToken, 'STS_TOKEN');
  assert.equal(creds.prefix, `attachments/u-${UID}/`);
  assert.equal(creds.publicBase, 'https://xqfile.oicode.cn');
  assert.equal(creds.expiresAt, '2100-01-01T00:00:00.000Z');
});

test('parseBrokerResponse rejects malformed payloads', () => {
  for (const body of [
    'not json',
    JSON.stringify({}),
    JSON.stringify({ ...RESP, accessKeyId: '' }),
    JSON.stringify({ ...RESP, expiresAt: 'soon' }),
    JSON.stringify({ ...RESP, endpoint: 'w x' }),
    JSON.stringify({ ...RESP, prefix: 'attachments/' }),
    JSON.stringify({ ...RESP, prefix: `attachments/${UID}/` }),
    JSON.stringify({ ...RESP, publicBase: 'xqfile.oicode.cn/evil path' }),
  ]) {
    assert.throws(() => parseBrokerResponse(body), /BROKER_MALFORMED/);
  }
});

test('brokerStatusError maps auth and throttle statuses', () => {
  assert.equal(brokerStatusError(401).message, 'BROKER_UNAUTHORIZED');
  assert.equal(brokerStatusError(429).message, 'BROKER_RATE_LIMITED');
  assert.equal(brokerStatusError(500).message, 'BROKER_HTTP_500');
});

test('isHostedTokenError only retries credential-expiry faults', () => {
  assert.equal(isHostedTokenError('S3_HTTP_403/InvalidSecurityToken'), true);
  assert.equal(isHostedTokenError('S3_HTTP_400/ExpiredToken'), true);
  assert.equal(isHostedTokenError('S3_HTTP_403/RequestTimeTooSkewed'), true);
  assert.equal(isHostedTokenError('S3_HTTP_403/AccessDenied'), false);
  assert.equal(isHostedTokenError('BROKER_HTTP_500'), false);
});

test('hostedS3Config uploads virtual-hosted and reads through the CDN domain', () => {
  const config = hostedS3Config(parseBrokerResponse(JSON.stringify(RESP)));
  assert.equal(config.id, HOSTED_CONFIG_ID);
  assert.equal(config.accessKeyId, 'HUAWEIACCESSKEY01');
  assert.equal(config.sessionToken, 'STS_TOKEN');
  assert.equal(objectUrl(config, KEY).url,
    `https://xiaoqiao-attachments.obs.cn-north-4.myhuaweicloud.com/attachments/u-${UID}/${KEY}`);
  assert.equal(cdnObjectUrl(config, KEY).url, `https://xqfile.oicode.cn/attachments/u-${UID}/${KEY}`);
  assert.equal(publicAttachmentUrl(config, KEY), `https://xqfile.oicode.cn/attachments/u-${UID}/${KEY}`);
});

test('hostedPublicConfig strips secrets for the snapshot', () => {
  const pub = hostedPublicConfig(parseBrokerResponse(JSON.stringify(RESP)));
  assert.equal(pub.accessKeyId, '');
  assert.equal(pub.cdnDomain, 'https://xqfile.oicode.cn');
  assert.equal(pub.prefix, `attachments/u-${UID}/`);
});

test('settings snapshot round-trips hostedConfig and rejects corrupted data', () => {
  const snapshot = { autoUpload: true, target: 'hosted', customConfigId: '', customConfigs: {},
    hostedConfig: hostedPublicConfig(parseBrokerResponse(JSON.stringify(RESP))) };
  const restored = parseSnapshot(serializeSnapshot(snapshot));
  assert.equal(restored.hostedConfig?.prefix, `attachments/u-${UID}/`);
  assert.equal(restored.hostedConfig?.cdnDomain, 'https://xqfile.oicode.cn');

  const corrupted = JSON.parse(serializeSnapshot(snapshot));
  corrupted.hostedConfig = { endpoint: 'obs.cn-north-4.myhuaweicloud.com' };
  assert.throws(() => parseSnapshot(JSON.stringify(corrupted)), /CLOUD_SETTINGS/);

  const noHosted = { autoUpload: true, target: 'hosted', customConfigId: '', customConfigs: {} };
  assert.equal(parseSnapshot(serializeSnapshot(noHosted)).hostedConfig, undefined);
});
