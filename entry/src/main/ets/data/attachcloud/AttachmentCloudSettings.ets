import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { Diag } from '../Diag';
import { CloudSettingsSnapshot, emptySnapshot, parseSnapshot, serializeSnapshot } from './AttachmentCloudSnapshot';

/** Preferences-backed persistence of the attachment cloud settings snapshot; secrets never appear here. */

const STORE_NAME: string = 'xiaoqiao_attachcloud';
const KEY: string = 'snapshot_v1';

export class AttachmentCloudSettings {
  private static store: preferences.Preferences | undefined = undefined;
  private static snapshot: CloudSettingsSnapshot = emptySnapshot();

  static initialize(context: common.Context): void {
    try {
      if (AttachmentCloudSettings.store !== undefined) { return; }
      const store = preferences.getPreferencesSync(context, { name: STORE_NAME });
      AttachmentCloudSettings.store = store;
      const raw = store.getSync(KEY, '') as string;
      AttachmentCloudSettings.snapshot = typeof raw === 'string' && raw.length > 0 ? parseSnapshot(raw) : emptySnapshot();
    } catch (error) {
      Diag.error('AttachmentCloudSettings.initialize', error);
      throw error as Error;
    }
  }

  static current(): CloudSettingsSnapshot { return AttachmentCloudSettings.snapshot; }

  static update(mutate: (snapshot: CloudSettingsSnapshot) => CloudSettingsSnapshot): CloudSettingsSnapshot {
    try {
      const next = mutate(AttachmentCloudSettings.snapshot);
      parseSnapshot(serializeSnapshot(next));
      AttachmentCloudSettings.snapshot = next;
      AttachmentCloudSettings.store?.putSync(KEY, serializeSnapshot(next));
      AttachmentCloudSettings.store?.flushSync();
      return next;
    } catch (error) {
      Diag.error('AttachmentCloudSettings.update', error);
      throw error as Error;
    }
  }
}
