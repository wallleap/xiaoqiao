import { CryptoPrimitives, utf8, hex } from './CryptoPrimitives';

/**
 * Custom S3 configuration model. The immutable addressing tuple (endpoint, region,
 * bucket, prefix) derives the configuration id: editing credentials keeps the same
 * id, while pointing at another bucket creates a new one — so cloud records that
 * reference the old target stay resolvable.
 */

export interface S3Config extends S3PublicConfig {
  secretAccessKey: string;
  sessionToken: string;
  /** Optional Alibaba Cloud Type A key. Stored only in the device credential store. */
  cdnAccessKey?: string;
}

/** Non-secret fields only; this is what preferences may persist. */
export interface S3PublicConfig {
  id: string;
  endpoint: string;
  region: string;
  bucket: string;
  prefix: string;
  pathStyle: boolean;
  accessKeyId: string;
  /** HTTPS download domain, excluded from the origin's configuration identity. */
  cdnDomain: string;
  /** Explicitly enabled after configuring anonymous reads on this origin or CDN. */
  sharePublicLinks?: boolean;
}

const HOST_RE: RegExp = /^[A-Za-z0-9]([A-Za-z0-9.-]*[A-Za-z0-9])?$/;
const REGION_RE: RegExp = /^[a-z0-9][a-z0-9-]{0,62}$/;
const BUCKET_RE: RegExp = /^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$/;
const PREFIX_RE: RegExp = /^([A-Za-z0-9._~-]+\/)*$/;
const KEY_ID_RE: RegExp = /^[A-Za-z0-9+/=_-]{8,128}$/;

export interface EndpointParts { host: string; port: number; }

/** Validate and normalize an endpoint of the strict form https://host[:port] — paths break canonicalization. */
export function parseEndpoint(endpoint: string): EndpointParts {
  const text = endpoint.trim();
  const match = /^https:\/\/([^/:]+)(?::(\d+))?\/?$/.exec(text);
  if (match === null || !HOST_RE.test(match[1])) { throw new Error('S3_ENDPOINT'); }
  const port = match[2] === undefined ? 443 : Number(match[2]);
  if (!Number.isSafeInteger(port) || port < 1 || port > 65535) { throw new Error('S3_ENDPOINT'); }
  return { host: match[1].toLowerCase(), port: port };
}

export function validatePrefix(prefix: string): string {
  const value = prefix.trim().replace(/^\/+/, '');
  if (value.length > 256 || (value.length > 0 && (!value.endsWith('/') || !PREFIX_RE.test(value)))) { throw new Error('S3_PREFIX'); }
  return value;
}

export function validateBucket(bucket: string): string {
  const value = bucket.trim();
  if (!BUCKET_RE.test(value) || /^\d+\.\d+\.\d+\.\d+$/.test(value) || value.includes('..')) { throw new Error('S3_BUCKET'); }
  return value;
}

export function validateRegion(region: string): string {
  const value = region.trim().toLowerCase();
  if (!REGION_RE.test(value)) { throw new Error('S3_REGION'); }
  return value;
}

/** Full validation; returns the normalized copy. Throws typed S3_* errors for the settings UI. */
export function validateConfig(input: S3Config): S3Config {
  const endpoint = parseEndpoint(input.endpoint);
  const region = validateRegion(input.region);
  const bucket = validateBucket(input.bucket);
  const prefix = validatePrefix(input.prefix);
  if (!KEY_ID_RE.test(input.accessKeyId)) { throw new Error('S3_ACCESS_KEY'); }
  if (input.secretAccessKey.length < 8 || input.secretAccessKey.length > 256 || /[\r\n]/.test(input.secretAccessKey)) { throw new Error('S3_SECRET_KEY'); }
  if (input.sessionToken.length > 2048 || /[\r\n]/.test(input.sessionToken)) { throw new Error('S3_SESSION_TOKEN'); }
  let cdn = '';
  const cdnInput = typeof input.cdnDomain === 'string' ? input.cdnDomain.trim() : '';
  if (cdnInput.length > 0) {
    const parts = parseEndpoint(cdnInput);
    cdn = 'https://' + parts.host + (parts.port === 443 ? '' : ':' + parts.port.toString());
  }
  const cdnAccessKey = input.cdnAccessKey ?? '';
  if (cdnAccessKey.length > 0 &&
    (cdn.length === 0 || input.sharePublicLinks === true || !/^[A-Za-z0-9]{16,128}$/.test(cdnAccessKey))) {
    throw new Error('S3_CDN_ACCESS_KEY');
  }
  return { id: input.id, endpoint: 'https://' + endpoint.host + (endpoint.port === 443 ? '' : ':' + endpoint.port.toString()),
    region: region, bucket: bucket, prefix: prefix, pathStyle: input.pathStyle === true,
    accessKeyId: input.accessKeyId, secretAccessKey: input.secretAccessKey, sessionToken: input.sessionToken,
    cdnDomain: cdn, cdnAccessKey: cdnAccessKey, sharePublicLinks: input.sharePublicLinks === true };
}

export async function deriveConfigId(primitives: CryptoPrimitives, endpoint: string, region: string, bucket: string, prefix: string): Promise<string> {
  const digest = await primitives.sha256(utf8(endpoint + '|' + region + '|' + bucket + '|' + prefix));
  return hex(digest).substring(0, 16);
}

export function publicConfig(config: S3Config): S3PublicConfig {
  return { id: config.id, endpoint: config.endpoint, region: config.region, bucket: config.bucket,
    prefix: config.prefix, pathStyle: config.pathStyle, accessKeyId: config.accessKeyId, cdnDomain: config.cdnDomain,
    sharePublicLinks: config.sharePublicLinks === true };
}

export interface S3ObjectLocation { url: string; host: string; path: string; }

/** CDN read location: object keys hang off the domain root, matching the standard bucket-fronting setup. */
export function cdnObjectUrl(config: S3PublicConfig, objectKey: string): S3ObjectLocation {
  if (config.cdnDomain.length === 0) { throw new Error('S3_CDN_UNSET'); }
  if (!/^[0-9a-f]{64}$/.test(objectKey)) { throw new Error('S3_OBJECT_KEY'); }
  const endpoint = parseEndpoint(config.cdnDomain);
  const port = endpoint.port === 443 ? '' : ':' + endpoint.port.toString();
  const path = '/' + config.prefix + objectKey;
  return { url: 'https://' + endpoint.host + port + path, host: endpoint.host + port, path: path };
}

/** Wire location of an object: virtual-hosted or path style, both ending in a strict https URL. */
export function objectUrl(config: S3PublicConfig, objectKey: string): S3ObjectLocation {
  if (!/^[0-9a-f]{64}$/.test(objectKey)) { throw new Error('S3_OBJECT_KEY'); }
  const endpoint = parseEndpoint(config.endpoint);
  const port = endpoint.port === 443 ? '' : ':' + endpoint.port.toString();
  const keyPath = config.prefix + objectKey;
  if (config.pathStyle) {
    const path = '/' + config.bucket + '/' + keyPath;
    return { url: 'https://' + endpoint.host + port + path, host: endpoint.host + port, path: path };
  }
  const host = config.bucket + '.' + endpoint.host;
  const path = '/' + keyPath;
  return { url: 'https://' + host + port + path, host: host + port, path: path };
}

export function publicAttachmentUrl(config: S3PublicConfig, objectKey: string): string {
  if (config.sharePublicLinks !== true || config.prefix.split('/').some((segment: string) =>
    segment === '.' || segment === '..')) { return ''; }
  return config.cdnDomain.length > 0 ? cdnObjectUrl(config, objectKey).url : objectUrl(config, objectKey).url;
}
