import { common } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { Diag } from '../Diag';
import { HuaweiAccountConnection } from '../cloud/HuaweiCloudBackup';
import { AttachmentCloudSettings } from './AttachmentCloudSettings';
import { copySnapshot } from './AttachmentCloudSnapshot';
import { S3Config } from './S3Config';
import { BROKER_URL, HostedCredential, brokerStatusError, hostedPublicConfig, hostedS3Config,
  parseBrokerResponse } from './HostedBroker';

/**
 * Device side of the hosted credential broker: obtains a fresh Account Kit ID token
 * (silent once the user authorized sign-in), exchanges it at the Worker for scoped
 * OBS credentials, and caches them until shortly before expiry. All parsing and
 * config mapping is the pure HostedBroker module.
 */

const EXPIRY_MARGIN_MS: number = 5 * 60 * 1000;
const MAX_RESPONSE_BYTES: number = 8192;

interface CachedCredential { config: S3Config; expiresMs: number; }

export class DeviceHostedBroker {
  private readonly context: common.Context;
  private cached: CachedCredential | undefined = undefined;

  constructor(context: common.Context) { this.context = context; }

  invalidate(): void { this.cached = undefined; }

  async config(): Promise<S3Config> {
    const cached = this.cached;
    if (cached !== undefined && cached.expiresMs - EXPIRY_MARGIN_MS > Date.now()) { return cached.config; }
    const token = await HuaweiAccountConnection.issueIdToken(this.context);
    const credential = await this.exchange(token.idToken, token.nonce);
    const config = hostedS3Config(credential);
    this.cached = { config: config, expiresMs: Date.parse(credential.expiresAt) };
    try {
      AttachmentCloudSettings.initialize(this.context);
      const publicConfig = hostedPublicConfig(credential);
      AttachmentCloudSettings.update((snapshot) => { const next = copySnapshot(snapshot); next.hostedConfig = publicConfig; return next; });
    } catch (error) { Diag.error('DeviceHostedBroker.persist', error); }
    return config;
  }

  private async exchange(idToken: string, nonce: string): Promise<HostedCredential> {
    const request = http.createHttp();
    try {
      const response = await request.request(BROKER_URL, {
        method: http.RequestMethod.POST,
        header: { 'content-type': 'application/json' },
        extraData: JSON.stringify({ idToken: idToken, nonce: nonce }),
        expectDataType: http.HttpDataType.STRING, usingCache: false,
        connectTimeout: 15000, readTimeout: 30000, maxRedirects: 0, maxLimit: MAX_RESPONSE_BYTES });
      const body = typeof response.result === 'string' ? response.result as string :
        util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(response.result as ArrayBuffer));
      if (response.responseCode !== 200) { throw brokerStatusError(response.responseCode); }
      return parseBrokerResponse(body);
    } catch (error) {
      if (error instanceof Error && /^(BROKER_|HUAWEI_)/.test(error.message)) { throw error; }
      Diag.error('DeviceHostedBroker.exchange', error);
      throw new Error('BROKER_NETWORK_' + String((error as BusinessError).code ?? 'FAIL'));
    } finally { request.destroy(); }
  }
}
