import { CryptoPrimitives, hex } from './CryptoPrimitives';
import { S3Config, objectUrl, cdnObjectUrl } from './S3Config';
import { signRequest, CanonicalInput, canonicalQuery } from './S3Signing';

export const S3_MAX_BYTES: number = 32 * 1024 * 1024;

export interface S3Response { status: number; body: ArrayBuffer; }
export interface S3Transport {
  send(target: string, method: string, headers: Array<[string, string]>, body: ArrayBuffer | null, limit: number): Promise<S3Response>;
}
export type Clock = () => Date;

function pad2(value: number): string { return value.toString().padStart(2, '0'); }

export function amzDateOf(clock: Clock): string {
  const now = clock();
  return now.getUTCFullYear().toString() + pad2(now.getUTCMonth() + 1) + pad2(now.getUTCDate()) + 'T' +
    pad2(now.getUTCHours()) + pad2(now.getUTCMinutes()) + pad2(now.getUTCSeconds()) + 'Z';
}

function bufferCopy(data: Uint8Array): ArrayBuffer {
  const copy = new ArrayBuffer(data.byteLength);
  new Uint8Array(copy).set(data);
  return copy;
}

const PROBE_ERROR_CODES: string[] = ['AccessDenied', 'InvalidAccessKeyId', 'SignatureDoesNotMatch',
  'RequestTimeTooSkewed', 'RequestExpired', 'InvalidSecurityToken', 'SecurityTokenExpired', 'ExpiredToken',
  'AuthorizationHeaderMalformed', 'InvalidArgument', 'InvalidRequest', 'NoSuchBucket', 'PermanentRedirect',
  'TemporaryRedirect', 'SecondLevelDomainForbidden', 'ServiceUnavailable', 'InternalError', 'SlowDown'];

function probeHttpError(response: S3Response): Error {
  const bytes = new Uint8Array(response.body, 0, Math.min(response.body.byteLength, 4096));
  let opening = '';
  for (const byte of bytes) { opening += String.fromCharCode(byte); }
  const code = /<Error>\s*<Code>([A-Za-z]+)<\/Code>/.exec(opening)?.[1] ?? '';
  const status = 'S3_HTTP_' + response.status.toString();
  return new Error(PROBE_ERROR_CODES.includes(code) ? status + '/' + code : status);
}

/**
 * Direct-to-bucket S3 client with SigV4 authorization headers. Payloads are already-encrypted
 * ciphertext; this layer never sees plaintext or recovery material.
 */
export class S3Client {
  private readonly primitives: CryptoPrimitives;
  private readonly transport: S3Transport;
  private readonly clock: Clock;
  constructor(primitives: CryptoPrimitives, transport: S3Transport, clock: Clock) {
    this.primitives = primitives; this.transport = transport; this.clock = clock;
  }

  private async signedHeaders(config: S3Config, method: string, path: string, host: string,
    query: Array<[string, string]>, payloadSha256: string): Promise<Array<[string, string]>> {
    const amzDate = amzDateOf(this.clock);
    const headers: Array<[string, string]> = [['host', host], ['x-amz-content-sha256', payloadSha256], ['x-amz-date', amzDate]];
    if (config.sessionToken.length > 0) { headers.push(['x-amz-security-token', config.sessionToken]); }
    const input: CanonicalInput = { method: method, path: path, query: query, headers: headers, payloadSha256: payloadSha256 };
    const authorization = await signRequest(this.primitives, input,
      { accessKeyId: config.accessKeyId, secretAccessKey: config.secretAccessKey, sessionToken: config.sessionToken },
      config.region, 's3', amzDate);
    headers.push(['authorization', authorization]);
    return headers;
  }

  private async execute(config: S3Config, method: string, objectKey: string,
    query: Array<[string, string]>, body: ArrayBuffer | null, limit: number): Promise<S3Response> {
    const location = objectUrl(config, objectKey);
    const payloadSha256 = body === null ? hex(await this.primitives.sha256(new Uint8Array(0))) :
      hex(await this.primitives.sha256(new Uint8Array(body)));
    const headers = await this.signedHeaders(config, method, location.path, location.host, query, payloadSha256);
    let response: S3Response;
    try { response = await this.transport.send(location.url, method, headers, body, limit); }
    catch (error) { throw new Error('S3_NETWORK'); }
    if (response.status === 401 || response.status === 403) { throw new Error('S3_AUTH'); }
    if (response.status === 404) { throw new Error('S3_NOT_FOUND'); }
    if (response.status < 200 || response.status >= 300) { throw new Error('S3_HTTP_' + response.status.toString()); }
    return response;
  }

  async putObject(config: S3Config, objectKey: string, ciphertext: Uint8Array): Promise<void> {
    if (ciphertext.byteLength === 0 || ciphertext.byteLength > S3_MAX_BYTES) { throw new Error('S3_SIZE'); }
    await this.execute(config, 'PUT', objectKey, [], bufferCopy(ciphertext), 1024);
  }

  async getObject(config: S3Config, objectKey: string): Promise<Uint8Array> {
    if (config.cdnDomain.length > 0) {
      // Unsigned accelerated read: integrity comes from hash pinning and GCM, never the transport.
      const location = cdnObjectUrl(config, objectKey);
      let response: S3Response;
      try { response = await this.transport.send(location.url, 'GET', [], null, S3_MAX_BYTES); }
      catch (error) { throw new Error('S3_NETWORK'); }
      if (response.status === 404) { throw new Error('S3_NOT_FOUND'); }
      if (response.status < 200 || response.status >= 300) { throw new Error('S3_HTTP_' + response.status.toString()); }
      if (response.body.byteLength === 0) { throw new Error('S3_EMPTY'); }
      return new Uint8Array(response.body);
    }
    const response = await this.execute(config, 'GET', objectKey, [], null, S3_MAX_BYTES);
    if (response.body.byteLength === 0) { throw new Error('S3_EMPTY'); }
    return new Uint8Array(response.body);
  }

  async headObject(config: S3Config, objectKey: string): Promise<void> {
    await this.execute(config, 'HEAD', objectKey, [], null, 1024);
  }

  /** Read-only probe restricted to at most one object under the configured prefix. */
  async testConnection(config: S3Config): Promise<void> {
    const endpoint = objectUrl(config, '0'.repeat(64));
    const bucketPath = config.pathStyle ? '/' + config.bucket + '/' : '/';
    const payloadSha256 = hex(await this.primitives.sha256(new Uint8Array(0)));
    const query: Array<[string, string]> = [['max-keys', '1']];
    if (config.prefix.length > 0) { query.push(['prefix', config.prefix]); }
    const headers = await this.signedHeaders(config, 'GET', bucketPath, endpoint.host, query, payloadSha256);
    const target = 'https://' + endpoint.host + bucketPath + '?' + canonicalQuery(query);
    let response: S3Response;
    try { response = await this.transport.send(target, 'GET', headers, null, 1024 * 1024); }
    catch (error) { throw new Error('S3_NETWORK'); }
    if (response.status < 200 || response.status >= 300) { throw probeHttpError(response); }
  }
}
