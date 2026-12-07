import { S3Config, S3PublicConfig, validateConfig } from './S3Config';

/**
 * Hosted attachment storage ("小巧云服务") credential broker: pure logic.
 * The Cloudflare Worker at BROKER_URL verifies a HUAWEI Account Kit ID token and
 * returns temporary OBS credentials narrowed to `attachments/u-<hash>/` — the app
 * then uploads directly with the existing S3Client. Device glue (Account Kit,
 * Network Kit, credential caching) lives in DeviceHostedBroker.
 */

export const BROKER_URL: string = 'https://xqapi.oicode.cn/v1/upload-credentials';
export const HOSTED_TARGET: string = 'hosted';
/** Synthetic record identity for the hosted public configuration. */
export const HOSTED_CONFIG_ID: string = 'ffffffffffffffff';

export interface HostedCredential {
  endpoint: string;
  region: string;
  bucket: string;
  prefix: string;
  publicBase: string;
  accessKeyId: string;
  secretAccessKey: string;
  securityToken: string;
  /** ISO-8601 expiry of the temporary credential. */
  expiresAt: string;
}

const FIELD_RE: RegExp = /^[A-Za-z0-9/_.:=+-]{1,2048}$/;

export function parseBrokerResponse(text: string): HostedCredential {
  let raw: Record<string, Object | undefined>;
  try { raw = JSON.parse(text) as Record<string, Object | undefined>; } catch (_) { throw new Error('BROKER_MALFORMED'); }
  if (typeof raw !== 'object' || raw === null) { throw new Error('BROKER_MALFORMED'); }
  for (const key of ['endpoint', 'region', 'bucket', 'prefix', 'publicBase', 'accessKeyId',
    'secretAccessKey', 'securityToken', 'expiresAt']) {
    const field = raw[key];
    if (typeof field !== 'string' || field.length === 0 || !FIELD_RE.test(field)) { throw new Error('BROKER_MALFORMED'); }
  }
  const prefix = raw['prefix'] as string;
  const expiresAt = raw['expiresAt'] as string;
  if (!/^attachments\/u-[0-9a-f]{1,64}\/$/.test(prefix)) { throw new Error('BROKER_MALFORMED'); }
  if (Number.isNaN(Date.parse(expiresAt))) { throw new Error('BROKER_MALFORMED'); }
  const credential: HostedCredential = { endpoint: raw['endpoint'] as string, region: raw['region'] as string,
    bucket: raw['bucket'] as string, prefix: prefix, publicBase: raw['publicBase'] as string,
    accessKeyId: raw['accessKeyId'] as string, secretAccessKey: raw['secretAccessKey'] as string,
    securityToken: raw['securityToken'] as string, expiresAt: expiresAt };
  return credential;
}

/** Broker HTTP status → typed error for the queue's last-error field. */
export function brokerStatusError(status: number): Error {
  if (status === 401) { return new Error('BROKER_UNAUTHORIZED'); }
  if (status === 429) { return new Error('BROKER_RATE_LIMITED'); }
  return new Error('BROKER_HTTP_' + status.toString());
}

/** True when an S3 error message indicates the temporary credential expired or skewed. */
export function isHostedTokenError(message: string): boolean {
  return /InvalidSecurityToken|SecurityTokenExpired|ExpiredToken|RequestTimeTooSkewed|RequestExpired|InvalidAccessKeyId/.test(message);
}

/** The temporary credential as a validated S3Config; OBS is S3-compatible. */
export function hostedS3Config(credential: HostedCredential): S3Config {
  return validateConfig({ id: HOSTED_CONFIG_ID, endpoint: 'https://obs.' + credential.region + '.myhuaweicloud.com',
    region: credential.region, bucket: credential.bucket, prefix: credential.prefix, pathStyle: false,
    accessKeyId: credential.accessKeyId, secretAccessKey: credential.secretAccessKey,
    sessionToken: credential.securityToken, cdnDomain: credential.publicBase, sharePublicLinks: true });
}

/** Non-secret fields persisted in the settings snapshot so share links survive process restarts. */
export function hostedPublicConfig(credential: HostedCredential): S3PublicConfig {
  const config = hostedS3Config(credential);
  return { id: HOSTED_CONFIG_ID, endpoint: config.endpoint, region: config.region, bucket: config.bucket,
    prefix: config.prefix, pathStyle: config.pathStyle, accessKeyId: '', cdnDomain: config.cdnDomain,
    sharePublicLinks: true };
}
