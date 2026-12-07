import { S3PublicConfig } from './S3Config';

/**
 * Non-secret attachment cloud settings document: serialization is pure logic so host suites
 * verify corruption handling; the preferences wrapper lives in AttachmentCloudSettings.
 */

export type TargetSelection = 'hosted' | 'custom';

export interface CloudSettingsSnapshot {
  autoUpload: boolean;
  target: TargetSelection;
  /** Active custom configuration id when target is 'custom'; empty when unset. */
  customConfigId: string;
  /** Public fields of every custom configuration still referenced, keyed by id. */
  customConfigs: Record<string, S3PublicConfig>;
  /** Last hosted broker response's non-secret fields; lets share links outlive the credential. */
  hostedConfig?: S3PublicConfig;
}

/** Explicit copy: ArkTS forbids object spread, and callers mutate the copy before persisting. */
export function copySnapshot(source: CloudSettingsSnapshot): CloudSettingsSnapshot {
  const configs: Record<string, S3PublicConfig> = {};
  for (const id of Object.keys(source.customConfigs)) { configs[id] = source.customConfigs[id]; }
  return { autoUpload: source.autoUpload, target: source.target, customConfigId: source.customConfigId,
    customConfigs: configs, hostedConfig: source.hostedConfig === undefined ? undefined : copyPublicConfig(source.hostedConfig) };
}

/** Copy helper for the public config record; secrets never pass through here. */
export function copyPublicConfig(config: S3PublicConfig): S3PublicConfig {
  return { id: config.id, endpoint: config.endpoint, region: config.region, bucket: config.bucket,
    prefix: config.prefix, pathStyle: config.pathStyle, accessKeyId: config.accessKeyId,
    cdnDomain: typeof config.cdnDomain === 'string' ? config.cdnDomain : '',
    sharePublicLinks: config.sharePublicLinks === true };
}

export function emptySnapshot(): CloudSettingsSnapshot {
  return { autoUpload: false, target: 'hosted', customConfigId: '', customConfigs: {} };
}

export function serializeSnapshot(snapshot: CloudSettingsSnapshot): string {
  return JSON.stringify(snapshot);
}

export function parseSnapshot(raw: string): CloudSettingsSnapshot {
  if (raw.trim().length === 0) { return emptySnapshot(); }
  let value: CloudSettingsSnapshot;
  try { value = JSON.parse(raw) as CloudSettingsSnapshot; } catch (_) { throw new Error('CLOUD_SETTINGS'); }
  if (typeof value !== 'object' || value === null || typeof value.autoUpload !== 'boolean' ||
    (value.target !== 'hosted' && value.target !== 'custom') || typeof value.customConfigId !== 'string' ||
    typeof value.customConfigs !== 'object' || value.customConfigs === null) { throw new Error('CLOUD_SETTINGS'); }
  for (const id of Object.keys(value.customConfigs)) {
    const config = value.customConfigs[id];
    if (!/^[0-9a-f]{16}$/.test(id) || config.id !== id || typeof config.endpoint !== 'string' ||
      typeof config.bucket !== 'string' || typeof config.region !== 'string') { throw new Error('CLOUD_SETTINGS'); }
    if (typeof config.cdnDomain !== 'string') { config.cdnDomain = ''; }
  }
  if (value.hostedConfig !== undefined) {
    const hosted = value.hostedConfig;
    if (typeof hosted !== 'object' || hosted === null || typeof hosted.endpoint !== 'string' ||
      typeof hosted.bucket !== 'string' || typeof hosted.region !== 'string' || typeof hosted.prefix !== 'string' ||
      typeof hosted.cdnDomain !== 'string' || typeof hosted.pathStyle !== 'boolean') { throw new Error('CLOUD_SETTINGS'); }
  }
  return value;
}

