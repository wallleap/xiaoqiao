import { BusinessError } from '@kit.BasicServicesKit';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { Diag } from '../Diag';

/**
 * Device-local Asset Store custody for attachment cloud secrets: custom S3 credentials keyed
 * by configuration id (a bucket replacement must never erase the secrets still needed by older
 * objects) and the recovery key working copy. Nothing here syncs off the device.
 */

export interface S3Secret {
  accessKeyId: string;
  secretAccessKey: string;
  sessionToken: string;
  cdnAccessKey?: string;
}

function encode(text: string): Uint8Array { return new util.TextEncoder().encodeInto(text); }
function decode(bytes: Uint8Array): string { return util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(bytes); }

async function put(alias: string, secret: string): Promise<void> {
  const attributes: asset.AssetMap = new Map();
  attributes.set(asset.Tag.ALIAS, encode(alias));
  attributes.set(asset.Tag.SECRET, encode(secret));
  attributes.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
  attributes.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
  attributes.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
  try { await asset.add(attributes); } catch (error) {
    Diag.error('AttachmentCloudCredentials.put', error);
    throw error as Error;
  }
}

async function get(alias: string): Promise<string | undefined> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, encode(alias));
  query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
  try {
    const rows = await asset.query(query);
    if (rows.length === 0) { return undefined; }
    return decode(rows[0].get(asset.Tag.SECRET) as Uint8Array);
  } catch (error) {
    if ((error as BusinessError).code === asset.ErrorCode.NOT_FOUND) { return undefined; }
    throw new Error('CLOUD_CREDENTIALS');
  }
}

async function drop(alias: string): Promise<void> {
  const query: asset.AssetMap = new Map();
  query.set(asset.Tag.ALIAS, encode(alias));
  try { await asset.remove(query); } catch (error) {
    Diag.error('AttachmentCloudCredentials.drop', error);
    throw error as Error;
  }
}

const S3_PREFIX: string = 'xiaoqiao.attachcloud.s3.';
const RECOVERY_ALIAS: string = 'xiaoqiao.attachcloud.recovery.v1';

export class AttachmentCloudCredentials {
  async saveS3Secret(configId: string, secret: S3Secret): Promise<void> {
    if (!/^[0-9a-f]{16}$/.test(configId)) { throw new Error('CLOUD_CONFIG_ID'); }
    await put(S3_PREFIX + configId, JSON.stringify(secret));
  }
  async loadS3Secret(configId: string): Promise<S3Secret | undefined> {
    if (!/^[0-9a-f]{16}$/.test(configId)) { throw new Error('CLOUD_CONFIG_ID'); }
    const raw = await get(S3_PREFIX + configId);
    if (raw === undefined) { return undefined; }
    const value = JSON.parse(raw) as S3Secret;
    if (typeof value.accessKeyId !== 'string' || typeof value.secretAccessKey !== 'string' || typeof value.sessionToken !== 'string' ||
      (value.cdnAccessKey !== undefined && typeof value.cdnAccessKey !== 'string')) {
      throw new Error('CLOUD_CREDENTIALS');
    }
    return value;
  }
  /** Only called once nothing in the cloud store references the configuration any longer. */
  async removeS3Secret(configId: string): Promise<void> {
    if (!/^[0-9a-f]{16}$/.test(configId)) { throw new Error('CLOUD_CONFIG_ID'); }
    await drop(S3_PREFIX + configId);
  }
  async saveRecoveryKey(keyHex: string): Promise<void> {
    if (!/^[0-9a-f]{64}$/.test(keyHex)) { throw new Error('CLOUD_RECOVERY_KEY'); }
    await put(RECOVERY_ALIAS, keyHex);
  }
  async loadRecoveryKey(): Promise<string | undefined> {
    const raw = await get(RECOVERY_ALIAS);
    if (raw !== undefined && !/^[0-9a-f]{64}$/.test(raw)) { throw new Error('CLOUD_RECOVERY_KEY'); }
    return raw;
  }
  async removeRecoveryKey(): Promise<void> { await drop(RECOVERY_ALIAS); }
}
