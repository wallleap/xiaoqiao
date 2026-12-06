import { CryptoPrimitives, hex, utf8 } from './CryptoPrimitives';

/**
 * AWS Signature Version 4 signing, pure logic over the injected hash primitives.
 * Covers the Authorization-header flow needed for direct S3 PUT/GET/HEAD/DELETE.
 */

export interface S3Credentials {
  accessKeyId: string;
  secretAccessKey: string;
  sessionToken: string;
}

export interface SignedRequestHeaders {
  authorization: string;
  amzDate: string;
  payloadSha256: string;
}

const UNRESERVED: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';

function uriEncode(text: string, keepSlash: boolean): string {
  let out = '';
  for (const byte of utf8(text)) {
    const ch = String.fromCharCode(byte);
    if (UNRESERVED.includes(ch) || (keepSlash && ch === '/')) { out += ch; }
    else { out += '%' + byte.toString(16).padStart(2, '0').toUpperCase(); }
  }
  return out;
}

export function canonicalUri(path: string): string {
  if (path.length === 0) { return '/'; }
  return path.split('/').map((segment: string) => uriEncode(segment, false)).join('/').replace(/^/, path.startsWith('/') ? '/' : '/');
}

function normalizePath(path: string): string {
  const raw = path.length === 0 ? '/' : path;
  const encoded = raw.split('/').map((segment: string) => uriEncode(decodeOnce(segment), false)).join('/');
  return encoded.startsWith('/') ? encoded : '/' + encoded;
}

function decodeOnce(segment: string): string {
  try { return decodeURIComponent(segment); } catch (_) { return segment; }
}

export function canonicalQuery(query: Array<[string, string]>): string {
  const encoded = query.map((pair: [string, string]) => uriEncode(pair[0], false) + '=' + uriEncode(pair[1], false));
  encoded.sort();
  return encoded.join('&');
}

function canonicalHeaderValue(value: string): string {
  return value.trim().replace(/\s+/g, ' ');
}

export interface CanonicalInput {
  method: string;
  path: string;
  query: Array<[string, string]>;
  /** Header name/value pairs; names are lowercased and deduplicated by the caller contract. */
  headers: Array<[string, string]>;
  payloadSha256: string;
}

export interface CanonicalResult { text: string; signedHeaders: string; hash: string; }

export async function canonicalRequest(primitives: CryptoPrimitives, input: CanonicalInput): Promise<CanonicalResult> {
  const sorted: Array<[string, string]> = input.headers
    .map((pair: [string, string]): [string, string] => [pair[0].toLowerCase(), canonicalHeaderValue(pair[1])])
    .sort((a: [string, string], b: [string, string]) => a[0] < b[0] ? -1 : a[0] > b[0] ? 1 : 0);
  const names: string[] = [];
  let headerBlock = '';
  for (const pair of sorted) {
    if (names.length > 0 && names[names.length - 1] === pair[0]) {
      // Repeated header: fold into the previous line with a comma, per SigV4 spec.
      headerBlock = headerBlock.slice(0, -1) + ',' + pair[1] + '\n';
      continue;
    }
    names.push(pair[0]);
    headerBlock += pair[0] + ':' + pair[1] + '\n';
  }
  const signedHeaders = names.join(';');
  const text = input.method.toUpperCase() + '\n' + normalizePath(input.path) + '\n' + canonicalQuery(input.query) + '\n' +
    headerBlock + '\n' + signedHeaders + '\n' + input.payloadSha256;
  const digest = await primitives.sha256(utf8(text));
  return { text: text, signedHeaders: signedHeaders, hash: hex(digest) };
}

function hmacChain(primitives: CryptoPrimitives, secret: string, date: string, region: string, service: string): Promise<Uint8Array> {
  return primitives.hmacSha256(utf8('AWS4' + secret), utf8(date))
    .then((k1: Uint8Array) => primitives.hmacSha256(k1, utf8(region)))
    .then((k2: Uint8Array) => primitives.hmacSha256(k2, utf8(service)))
    .then((k3: Uint8Array) => primitives.hmacSha256(k3, utf8('aws4_request')));
}

export async function signRequest(primitives: CryptoPrimitives, input: CanonicalInput, credentials: S3Credentials,
  region: string, service: string, amzDate: string): Promise<string> {
  const canonical = await canonicalRequest(primitives, input);
  const scope = amzDate.substring(0, 8) + '/' + region + '/' + service + '/aws4_request';
  const stringToSign = 'AWS4-HMAC-SHA256\n' + amzDate + '\n' + scope + '\n' + canonical.hash;
  const key = await hmacChain(primitives, credentials.secretAccessKey, amzDate.substring(0, 8), region, service);
  const signature = hex(await primitives.hmacSha256(key, utf8(stringToSign)));
  return 'AWS4-HMAC-SHA256 Credential=' + credentials.accessKeyId + '/' + scope +
    ', SignedHeaders=' + canonical.signedHeaders + ', Signature=' + signature;
}
