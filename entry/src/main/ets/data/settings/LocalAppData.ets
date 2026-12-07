import { common } from '@kit.AbilityKit';
import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { BackupFiles } from '../backup/BackupFiles';

/** Rebuildable previews only. Other cache directories can contain an active import or backup. */
export async function clearPreviewCache(context: common.Context): Promise<void> {
  const cacheDir = context.cacheDir;
  if (cacheDir.length === 0) { throw new Error('CACHE_DIRECTORY_UNAVAILABLE'); }
  await BackupFiles.remove(cacheDir + '/attachment_cache');
  await BackupFiles.remove(cacheDir + '/xiaoqiao-pdf-preview');
}

/** The application sandbox and the device-local Asset Store are separate. */
export async function clearLocalAppData(context: common.Context): Promise<void> {
  const application = context.getApplicationContext();
  const localAssets: asset.AssetMap = new Map();
  localAssets.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
  try { await asset.remove(localAssets); }
  catch (error) {
    if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) { throw error as Error; }
  }
  await application.clearUpApplicationData();
}
