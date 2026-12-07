import { authentication } from '@kit.AccountKit';
import { common } from '@kit.AbilityKit';
import { cloudSync, fileIo as fs, fileUri } from '@kit.CoreFileKit';
import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { BusinessError, deviceInfo } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { preferences } from '@kit.ArkData';
import { BackupFiles, PACKAGE_MAX_BYTES } from '../backup/BackupFiles';
import { LedgerBackupPackage } from '../backup/LedgerBackupPackage';
import { LocalBackupPreview } from '../rdb/LocalLedgerBackup';
import { Diag } from '../Diag';

export interface CloudBackupRecord { name: string; bytes: number; createdAt: number; }

export interface HuaweiAccountProfile { nickName: string; avatarUri: string; }
interface CachedHuaweiAccount { openID: string; nickName: string; avatarUri: string; }

/** A fresh Account Kit ID token plus the nonce it was issued for. */
export interface IssuedIdToken { idToken: string; nonce: string; }
class CloudDirectoryError extends Error {
  code: number;
  constructor(stage: string, code: number) { super(stage); this.code = code; }
}

/** Client-side connection only: never persist authorization codes, tokens or client secrets. */
export class HuaweiAccountConnection {
  private static openID: string = '';
  private static accountProfile: HuaweiAccountProfile = { nickName: '', avatarUri: '' };
  private static store: preferences.Preferences | undefined = undefined;
  private static changeListeners: Set<() => void> = new Set<() => void>();

  /**
   * Pages showing account state subscribe here: any page may complete Account Kit
   * authorization (mine page login, cloud backup, attachment cloud target), and covered
   * pages never re-run their appear hooks, so pushes are the only reliable refresh path.
   */
  static onChange(listener: () => void): void { HuaweiAccountConnection.changeListeners.add(listener); }
  static offChange(listener: () => void): void { HuaweiAccountConnection.changeListeners.delete(listener); }
  private static emitChange(): void {
    for (const listener of HuaweiAccountConnection.changeListeners) {
      try { listener(); } catch (error) { Diag.error('HuaweiAccountConnection.emitChange', error); }
    }
  }
  static initialize(context: common.Context): void {
    try {
      if (HuaweiAccountConnection.store !== undefined) { return; }
      const store = preferences.getPreferencesSync(context, { name: 'huawei_account_connection' });
      HuaweiAccountConnection.store = store;
      const raw = store.getSync('account', '') as string;
      if (!raw) { return; }
      try {
        const cached = JSON.parse(raw) as CachedHuaweiAccount;
        if (typeof cached.openID !== 'string' || !cached.openID || typeof cached.nickName !== 'string' || typeof cached.avatarUri !== 'string') {
          throw new Error('INVALID_ACCOUNT_CACHE');
        }
        HuaweiAccountConnection.openID = cached.openID;
        HuaweiAccountConnection.accountProfile = { nickName: cached.nickName.trim().substring(0, 20),
          avatarUri: /^https:\/\//i.test(cached.avatarUri) ? cached.avatarUri : '' };
      } catch (_) { HuaweiAccountConnection.disconnect(); }
    } catch (error) {
      Diag.error('HuaweiAccountConnection.initialize', error);
      throw error as Error;
    }
  }
  private static persist(): void {
    try {
      const cached: CachedHuaweiAccount = { openID: HuaweiAccountConnection.openID,
        nickName: HuaweiAccountConnection.accountProfile.nickName, avatarUri: HuaweiAccountConnection.accountProfile.avatarUri };
      HuaweiAccountConnection.store?.putSync('account', JSON.stringify(cached));
      HuaweiAccountConnection.store?.flushSync();
    } catch (error) {
      Diag.error('HuaweiAccountConnection.persist', error);
      throw error as Error;
    }
  }
  static connect(openID: string): void {
    if (!openID) { throw new Error('HUAWEI_ACCOUNT_REQUIRED'); }
    if (HuaweiAccountConnection.openID !== openID) { HuaweiAccountConnection.accountProfile = { nickName: '', avatarUri: '' }; }
    HuaweiAccountConnection.openID = openID;
    HuaweiAccountConnection.persist();
    HuaweiAccountConnection.emitChange();
  }
  static disconnect(): void {
    try {
      HuaweiAccountConnection.openID = '';
      HuaweiAccountConnection.accountProfile = { nickName: '', avatarUri: '' };
      HuaweiAccountConnection.store?.deleteSync('account');
      HuaweiAccountConnection.store?.flushSync();
      HuaweiAccountConnection.emitChange();
    } catch (error) {
      Diag.error('HuaweiAccountConnection.disconnect', error);
      throw error as Error;
    }
  }
  static profile(): HuaweiAccountProfile { return HuaweiAccountConnection.accountProfile; }

  static async loadProfile(context: common.Context, forceAuthorization: boolean): Promise<HuaweiAccountProfile> {
    try {
      const id = await HuaweiAccountConnection.current();
      const request = new authentication.HuaweiIDProvider().createAuthorizationWithHuaweiIDRequest();
      request.scopes = ['openid', 'profile']; request.forceAuthorization = forceAuthorization;
      request.state = util.generateRandomUUID();
      const response = await new authentication.AuthenticationController(context).executeRequest(request) as authentication.AuthorizationWithHuaweiIDResponse;
      const credential = response.data;
      if (credential === undefined || response.state !== request.state || credential.openID !== id || await HuaweiAccountConnection.current() !== id) {
        throw new Error('HUAWEI_ACCOUNT_CHANGED');
      }
      const uri = credential.avatarUri || '';
      HuaweiAccountConnection.accountProfile = { nickName: (credential.nickName || '').trim().substring(0, 20),
        avatarUri: /^https:\/\//i.test(uri) ? uri : '' };
      HuaweiAccountConnection.persist();
      HuaweiAccountConnection.emitChange();
      return HuaweiAccountConnection.accountProfile;
    } catch (error) {
      Diag.error('HuaweiAccountConnection.loadProfile', error);
      throw error as Error;
    }
  }
  static async current(): Promise<string> {
    try {
      const id = HuaweiAccountConnection.openID;
      if (!id) { throw new Error('HUAWEI_ACCOUNT_REQUIRED'); }
      const result = await new authentication.HuaweiIDProvider().getHuaweiIDState({ idType: authentication.IdType.OPEN_ID, idValue: id });
      if (result.state !== authentication.State.AUTHORIZED || HuaweiAccountConnection.openID !== id) {
        HuaweiAccountConnection.disconnect(); throw new Error('HUAWEI_ACCOUNT_CHANGED');
      }
      return id;
    } catch (error) {
      Diag.error('HuaweiAccountConnection.current', error);
      throw error as Error;
    }
  }

  /**
   * Fresh Account Kit ID token for the attachment credential broker. Reuses the
   * sign-in request with forceLogin=false so an already-authorized account stays
   * silent; the nonce binds the token to this exchange for replay protection.
   */
  static async issueIdToken(context: common.Context): Promise<IssuedIdToken> {
    try {
      const request = new authentication.HuaweiIDProvider().createLoginWithHuaweiIDRequest();
      request.forceLogin = false;
      request.state = util.generateRandomUUID();
      const nonce = util.generateRandomUUID();
      request.nonce = nonce;
      const response = await new authentication.AuthenticationController(context).executeRequest(request) as authentication.LoginWithHuaweiIDResponse;
      const token = response.data === undefined ? '' : response.data.idToken;
      if (response.state !== request.state || typeof token !== 'string' || token.length === 0) {
        throw new Error('HUAWEI_IDTOKEN');
      }
      const issued: IssuedIdToken = { idToken: token, nonce: nonce };
      return issued;
    } catch (error) {
      const code = (error as BusinessError).code;
      // 1001502001: no HUAWEI ID signed in on this device.
      if (code === 1001502001) { throw new Error('HUAWEI_ACCOUNT_REQUIRED'); }
      Diag.error('HuaweiAccountConnection.issueIdToken', error);
      if (error instanceof Error && /^HUAWEI_/.test(error.message)) { throw error; }
      throw new Error('HUAWEI_IDTOKEN');
    }
  }
}

/** Own immutable backup files only. The live SQLite database stays outside the cloud filesystem. */
export class HuaweiCloudBackup {
  private readonly context: common.Context;
  private readonly root: string;
  private sync: cloudSync.FileSync | undefined = undefined;
  private listener: ((progress: cloudSync.SyncProgress) => void) | undefined = undefined;
  constructor(context: common.Context) {
    this.context = context;
    this.root = context.cloudFileDir.replace(/\/+$/, '');
  }

  static available(): boolean {
    return deviceInfo.sdkApiVersion >= 21 && canIUse('SystemCapability.FileManagement.DistributedFileService.CloudSync.Core');
  }

  private async directory(): Promise<string> {
    try {
      if (!HuaweiCloudBackup.available()) { throw new Error('CLOUD_UNSUPPORTED'); }
      if (!this.root) { throw new Error('CLOUD_NOT_READY'); }
      const id = await HuaweiAccountConnection.current();
      const md = cryptoFramework.createMd('SHA256');
      await md.update({ data: new util.TextEncoder().encodeInto(id) });
      const digest = (await md.digest()).data;
      const scope = Array.from(digest).map((value: number) => value.toString(16).padStart(2, '0')).join('');
      // Keep separate account namespaces even while system account changes are propagating.
      return this.root + '/xiaoqiao-backups/' + scope;
    } catch (error) {
      Diag.error('HuaweiCloudBackup.directory', error);
      throw error as Error;
    }
  }

  async observe(callback: (progress: cloudSync.SyncProgress) => void): Promise<void> {
    try {
      await HuaweiAccountConnection.current();
      if (!HuaweiCloudBackup.available()) { throw new Error('CLOUD_UNSUPPORTED'); }
      this.close(); this.sync = new cloudSync.FileSync(); this.listener = callback;
      this.sync.on('progress', callback);
    } catch (error) {
      Diag.error('HuaweiCloudBackup.observe', error);
      throw error as Error;
    }
  }

  close(): void {
    try { if (this.sync !== undefined && this.listener !== undefined) { this.sync.off('progress', this.listener); } }
    catch (_) { /* The platform may have already torn down the account's sync session. */ }
    finally { this.listener = undefined; this.sync = undefined; }
  }

  async requestSync(): Promise<void> {
    try {
      await HuaweiAccountConnection.current();
      if (this.sync === undefined) { throw new Error('CLOUD_NOT_READY'); }
      // Resolving start means accepted, not that any particular backup has reached the server.
      await this.sync.start();
    } catch (error) {
      Diag.error('HuaweiCloudBackup.requestSync', error);
      throw error as Error;
    }
  }

  async lastSyncTime(): Promise<number> {
    try {
      return this.sync === undefined ? 0 : this.sync.getLastSyncTime();
    } catch (error) {
      Diag.error('HuaweiCloudBackup.lastSyncTime', error);
      throw error as Error;
    }
  }

  async list(): Promise<CloudBackupRecord[]> {
    try {
      const directory = await this.directory();
      // Read directly: an access preflight is neither required nor authoritative on cloud files.
      let names: string[];
      try { names = await fs.listFile(directory); }
      catch (error) {
        const code = (error as BusinessError).code;
        if (code === 13900002) { await HuaweiAccountConnection.current(); return []; }
        if (code === 13900012) {
          // Read-only probe distinguishes an unavailable cloud mount from a denied backup subdirectory.
          try { await fs.listFile(this.root); }
          catch (rootError) { throw new CloudDirectoryError('CLOUD_ROOT_LIST', (rootError as BusinessError).code); }
        }
        throw new CloudDirectoryError('CLOUD_BACKUP_LIST', code);
      }
      const records: CloudBackupRecord[] = [];
      for (const name of names) {
        if (!/^backup-\d{13}-[0-9a-f-]{36}\.xqbackup$/.test(name)) { continue; }
        let stat: fs.Stat;
        try { stat = await fs.lstat(directory + '/' + name); }
        catch (error) { throw new CloudDirectoryError('CLOUD_BACKUP_STAT', (error as BusinessError).code); }
        if (stat.isFile() && !stat.isSymbolicLink() && stat.size > 0 && stat.size <= PACKAGE_MAX_BYTES) {
          records.push({ name: name, bytes: stat.size, createdAt: Number(name.substring(7, 20)) });
        }
      }
      await HuaweiAccountConnection.current();
      return records.sort((left: CloudBackupRecord, right: CloudBackupRecord) => right.createdAt - left.createdAt);
    } catch (error) {
      Diag.error('HuaweiCloudBackup.list', error);
      throw error as Error;
    }
  }

  async create(backup: LedgerBackupPackage): Promise<void> {
    try {
      const account = await HuaweiAccountConnection.current();
      const local = this.context.cacheDir + '/cloud-backup-' + util.generateRandomUUID() + '.xqbackup';
      let partial = '';
      try {
        await backup.exportTo(local);
        const directory = await this.directory();
        if (await HuaweiAccountConnection.current() !== account) { throw new Error('HUAWEI_ACCOUNT_CHANGED'); }
        if (!await fs.access(this.root)) { throw new Error('CLOUD_NOT_READY'); }
        await BackupFiles.mkdir(directory);
        const name = 'backup-' + Date.now().toString() + '-' + util.generateRandomUUID().toLowerCase() + '.xqbackup';
        partial = directory + '/' + name + '.partial';
        await BackupFiles.copy(local, partial);
        if (await HuaweiAccountConnection.current() !== account) { throw new Error('HUAWEI_ACCOUNT_CHANGED'); }
        await fs.rename(partial, directory + '/' + name); partial = '';
      } finally {
        await BackupFiles.remove(local);
        if (partial.length > 0) { await BackupFiles.remove(partial); }
      }
    } catch (error) {
      Diag.error('HuaweiCloudBackup.create', error);
      throw error as Error;
    }
  }

  async remove(record: CloudBackupRecord): Promise<void> {
    try {
      const account = await HuaweiAccountConnection.current();
      if (!/^backup-\d{13}-[0-9a-f-]{36}\.xqbackup$/.test(record.name)) { throw new Error('CLOUD_BACKUP_NAME'); }
      const path = await this.directory() + '/' + record.name;
      const stat = await fs.lstat(path);
      if (!stat.isFile() || stat.isSymbolicLink()) { throw new Error('CLOUD_BACKUP_NAME'); }
      if (await HuaweiAccountConnection.current() !== account) { throw new Error('HUAWEI_ACCOUNT_CHANGED'); }
      await fs.unlink(path);
    } catch (error) {
      Diag.error('HuaweiCloudBackup.remove', error);
      throw error as Error;
    }
  }

  private async cache(path: string): Promise<void> {
    try {
      const cache = new cloudSync.CloudFileCache(); const uri = fileUri.getUriFromPath(path);
      let timer: number = -1;
      let callback: ((progress: cloudSync.DownloadProgress) => void) | undefined = undefined;
      try {
        await new Promise<void>((resolve, reject) => {
          callback = (progress: cloudSync.DownloadProgress): void => {
            if (progress.uri !== uri) { return; }
            if (progress.state === cloudSync.State.COMPLETED) { resolve(); }
            else if (progress.state === cloudSync.State.FAILED || progress.state === cloudSync.State.STOPPED) { reject(new Error('CLOUD_DOWNLOAD_FAILED')); }
          };
          cache.on('progress', callback);
          timer = setTimeout(() => { reject(new Error('CLOUD_DOWNLOAD_TIMEOUT')); }, 120000);
          cache.start(uri).catch(() => { reject(new Error('CLOUD_DOWNLOAD_FAILED')); });
        });
      } finally {
        clearTimeout(timer);
        if (callback !== undefined) { cache.off('progress', callback); }
        try { await cache.stop(uri); } catch (_) { /* Already completed or unavailable. */ }
      }
    } catch (error) {
      Diag.error('HuaweiCloudBackup.cache', error);
      throw error as Error;
    }
  }

  async prepare(backup: LedgerBackupPackage, record: CloudBackupRecord): Promise<LocalBackupPreview> {
    try {
      const account = await HuaweiAccountConnection.current();
      if (!/^backup-\d{13}-[0-9a-f-]{36}\.xqbackup$/.test(record.name)) { throw new Error('CLOUD_BACKUP_NAME'); }
      const directory = await this.directory(); const path = directory + '/' + record.name;
      const local = this.context.cacheDir + '/cloud-restore-' + util.generateRandomUUID() + '.xqbackup';
      try {
        const before = await fs.lstat(path);
        if (!before.isFile() || before.isSymbolicLink() || before.size <= 0 || before.size > PACKAGE_MAX_BYTES) { throw new Error('PACKAGE_SIZE'); }
        await this.cache(path);
        const stat = await fs.lstat(path);
        if (!stat.isFile() || stat.isSymbolicLink() || stat.size <= 0 || stat.size > PACKAGE_MAX_BYTES) { throw new Error('PACKAGE_SIZE'); }
        await BackupFiles.copy(path, local);
        if (await HuaweiAccountConnection.current() !== account) { throw new Error('HUAWEI_ACCOUNT_CHANGED'); }
        return await backup.prepare(local);
      } finally { await BackupFiles.remove(local); }
    } catch (error) {
      Diag.error('HuaweiCloudBackup.prepare', error);
      throw error as Error;
    }
  }
}
