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
  }
  return value;
}

