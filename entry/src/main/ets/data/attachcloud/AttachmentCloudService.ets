import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { Diag } from '../Diag';
import { BackupFiles } from '../backup/BackupFiles';
import { CryptoPrimitives, unhex, hex } from './CryptoPrimitives';
import { formatRecoveryKey, parseRecoveryKey, RECOVERY_KEY_BYTES } from './AttachmentCrypto';
import { DeviceCryptoPrimitives } from './DeviceCryptoPrimitives';
import { AttachmentCloudStore, CloudStorePersistence, AttachmentCloudDocument, AttachmentCloudRecord,
  AttachmentCloudCounts, findRecord, counts } from './AttachmentCloudStore';
import { AttachmentCloudCredentials } from './AttachmentCloudCredentials';
import { AttachmentCloudSettings } from './AttachmentCloudSettings';
import { PipelinePorts, ScanEntry, DrainResult, drainQueue, enqueueWithKeys, downloadOne,
  AttachmentFilePort, CloudObjectPort } from './AttachmentCloudPipeline';
import { materializeForPreview, resolveAttachment, ReadLayerPorts, ReadLayerFilePort,
  ResolvedAttachment, MaterializedAttachment, DownloadOnlyFilePort } from './AttachmentReadLayer';
import { S3Client } from './S3Client';
import { NativeS3Transport } from './NativeS3Transport';
import { S3Config, validateConfig } from './S3Config';
import { LedgerResources } from '../backup/LedgerResources';

/**
 * Device composition root for attachment cloud storage. All policy lives in the pure modules;
 * this class only wires platform resources: the ledger RDB scan, plaintext files under
 * LedgerResources, Asset Store secrets, the JSON document file and Network Kit transport.
 *
 * Scope note: the queue resolves plaintext through the ACTIVE ledger. Records whose content
 * is only referenced by another ledger stay pending and revive when a later scan sees them.
 */

const DOCUMENT_FILE: string = 'attachment_cloud.json';

class FilePersistence implements CloudStorePersistence {
  private readonly path: string;
  constructor(context: common.Context) { this.path = context.filesDir + '/' + DOCUMENT_FILE; }
  async read(): Promise<string> {
    try {
      if (!await fs.access(this.path)) { return ''; }
      return await BackupFiles.text(this.path);
    } catch (error) {
      Diag.error('AttachmentCloud FilePersistence.read', error);
      return '';
    }
  }
  async write(content: string): Promise<void> {
    const temporary = this.path + '.tmp';
    await BackupFiles.write(temporary, new util.TextEncoder().encodeInto(content).buffer as ArrayBuffer);
    await fs.rename(temporary, this.path);
  }
}

/** Plaintext files under the active ledger's resource root. */
class DeviceFilePort implements AttachmentFilePort {
  private readonly root: string;
  constructor(resources: LedgerResources) { this.root = resources.root; }
  async readPlaintext(relativePath: string): Promise<Uint8Array> {
    if (!LedgerResources.safe(relativePath)) { throw new Error('CLOUD_PATH'); }
    const path = this.root + '/' + relativePath;
    if (!await fs.access(path)) { throw new Error('CLOUD_FILE_MISSING'); }
    return new Uint8Array(await BackupFiles.read(path));
  }
  async deletePlaintext(relativePath: string): Promise<void> {
    if (!LedgerResources.safe(relativePath)) { throw new Error('CLOUD_PATH'); }
    const path = this.root + '/' + relativePath;
    if (await fs.access(path)) { await fs.unlink(path); }
  }
}

/** Resolves each record's target to its configuration and secrets at call time. */
class DeviceObjectPort implements CloudObjectPort {
  private readonly client: S3Client;
  private readonly credentials: AttachmentCloudCredentials;
  constructor(client: S3Client, credentials: AttachmentCloudCredentials) {
    this.client = client; this.credentials = credentials;
  }
  private async resolve(target: string): Promise<S3Config> {
    if (target === 'hosted') { throw new Error('CLOUD_HOSTED_UNAVAILABLE'); }
    const snapshot = AttachmentCloudSettings.current();
    const publicConfig = snapshot.customConfigs[target];
    if (publicConfig === undefined) { throw new Error('CLOUD_CONFIG_MISSING'); }
    const secret = await this.credentials.loadS3Secret(target);
    if (secret === undefined) { throw new Error('CLOUD_CREDENTIALS'); }
    return validateConfig({ id: publicConfig.id, endpoint: publicConfig.endpoint, region: publicConfig.region,
      bucket: publicConfig.bucket, prefix: publicConfig.prefix, pathStyle: publicConfig.pathStyle,
      accessKeyId: secret.accessKeyId, secretAccessKey: secret.secretAccessKey, sessionToken: secret.sessionToken,
      cdnDomain: typeof publicConfig.cdnDomain === 'string' ? publicConfig.cdnDomain : '' });
  }
  async put(target: string, objectKey: string, ciphertext: Uint8Array): Promise<void> {
    await this.client.putObject(await this.resolve(target), objectKey, ciphertext);
  }
  async get(target: string, objectKey: string): Promise<Uint8Array> {
    return this.client.getObject(await this.resolve(target), objectKey);
  }
}

class DeviceReadFilePort implements ReadLayerFilePort {
  async exists(path: string): Promise<boolean> {
    try { return await fs.access(path); } catch (_) { return false; }
  }
  async read(path: string): Promise<Uint8Array> {
    return new Uint8Array(await BackupFiles.read(path));
  }
  async write(path: string, data: Uint8Array): Promise<void> {
    await BackupFiles.write(path, data.buffer as ArrayBuffer);
  }
}

/** Recovery key access shared by every port bundle; the Asset Store copy is the only source. */
class RecoveryKeySource {
  private readonly credentials: AttachmentCloudCredentials;
  constructor(credentials: AttachmentCloudCredentials) { this.credentials = credentials; }
  async keyBytes(): Promise<Uint8Array> {
    const keyHex = await this.credentials.loadRecoveryKey();
    if (keyHex === undefined) { throw new Error('CLOUD_RECOVERY_KEY'); }
    return unhex(keyHex);
  }
}

class ServicePipelinePorts implements PipelinePorts {
  readonly files: AttachmentFilePort;
  readonly objects: CloudObjectPort;
  private readonly keys: RecoveryKeySource;
  constructor(files: AttachmentFilePort, objects: CloudObjectPort, keys: RecoveryKeySource) {
    this.files = files; this.objects = objects; this.keys = keys;
  }
  recoveryKeyBytes(): Promise<Uint8Array> { return this.keys.keyBytes(); }
  nowMs(): number { return Date.now(); }
}

class ServiceReadLayerPorts implements ReadLayerPorts {
  readonly files: ReadLayerFilePort = new DeviceReadFilePort();
  readonly cacheDir: string;
  readonly objects: CloudObjectPort;
  private readonly keys: RecoveryKeySource;
  constructor(cacheDir: string, objects: CloudObjectPort, keys: RecoveryKeySource) {
    this.cacheDir = cacheDir; this.objects = objects; this.keys = keys;
  }
  recoveryKeyBytes(): Promise<Uint8Array> { return this.keys.keyBytes(); }
}

/** Scans the ledger database for attachments referenced by any transaction. */
export async function scanLedgerAttachments(db: relationalStore.RdbStore): Promise<ScanEntry[]> {
  const rows = await db.querySql('SELECT content_sha256,relative_path,byte_size FROM attachments ' +
    "WHERE state='ready' AND deleted_at_ms IS NULL AND (mime_type LIKE 'image/%' OR mime_type='application/pdf')");
  const entries: ScanEntry[] = [];
  while (rows.goToNextRow()) {
    entries.push({ hash: rows.getString(rows.getColumnIndex('content_sha256')),
      relativePath: rows.getString(rows.getColumnIndex('relative_path')),
      byteSize: rows.getLong(rows.getColumnIndex('byte_size')) });
  }
  rows.close();
  return entries;
}

export class AttachmentCloudService {
  private readonly store: AttachmentCloudStore;
  private readonly primitives: CryptoPrimitives;
  private readonly credentials: AttachmentCloudCredentials;
  private readonly client: S3Client;
  private readonly keys: RecoveryKeySource;
  private loaded: boolean = false;

  constructor(context: common.Context) {
    this.primitives = new DeviceCryptoPrimitives();
    this.credentials = new AttachmentCloudCredentials();
    this.client = new S3Client(this.primitives, new NativeS3Transport(), () => new Date());
    this.keys = new RecoveryKeySource(this.credentials);
    this.store = new AttachmentCloudStore(new FilePersistence(context));
  }

  private async ensureLoaded(): Promise<void> {
    if (!this.loaded) { await this.store.load(); this.loaded = true; }
  }

  private ports(resources: LedgerResources): PipelinePorts {
    return new ServicePipelinePorts(new DeviceFilePort(resources), new DeviceObjectPort(this.client, this.credentials), this.keys);
  }

  private readLayerPorts(context: common.Context): ReadLayerPorts {
    return new ServiceReadLayerPorts(context.cacheDir + '/attachment_cache',
      new DeviceObjectPort(this.client, this.credentials), this.keys);
  }

  async document(): Promise<AttachmentCloudDocument> {
    await this.ensureLoaded();
    return this.store.current();
  }

  async counts(): Promise<AttachmentCloudCounts> {
    await this.ensureLoaded();
    return counts(this.store.current());
  }

  /** Queue every scanned attachment the cloud does not know yet. */
  async scanAndEnqueue(entries: ScanEntry[], resources: LedgerResources): Promise<number> {
    await this.ensureLoaded();
    const snapshot = AttachmentCloudSettings.current();
    const target = snapshot.target === 'custom' ? snapshot.customConfigId : 'hosted';
    if (target.length === 0) { throw new Error('CLOUD_CONFIG_MISSING'); }
    return enqueueWithKeys(this.primitives, this.ports(resources), this.store, entries, target, snapshot.target);
  }

  /** Drain the queue serially; the caller decides when (after commit, on settings retry, on enable). */
  async drain(entries: ScanEntry[], resources: LedgerResources): Promise<DrainResult> {
    await this.ensureLoaded();
    const paths = new Map<string, string>();
    for (const entry of entries) { if (!paths.has(entry.hash)) { paths.set(entry.hash, entry.relativePath); } }
    try {
      return await drainQueue(this.primitives, this.ports(resources), this.store, (hash: string) => paths.get(hash));
    } catch (error) {
      Diag.error('AttachmentCloudService.drain', error);
      throw error as Error;
    }
  }

  /** Read one cloud attachment back: download, decrypt, verify against the pinned hashes. */
  async download(record: AttachmentCloudRecord): Promise<Uint8Array> {
    await this.ensureLoaded();
    try {
      const ports: PipelinePorts = new ServicePipelinePorts(new DownloadOnlyFilePort(),
        new DeviceObjectPort(this.client, this.credentials), this.keys);
      return await downloadOne(this.primitives, ports, record);
    } catch (error) {
      Diag.error('AttachmentCloudService.download', error);
      throw error as Error;
    }
  }

  /**
   * Plaintext materialisation for preview and export: local original wins, otherwise a verified
   * cloud download lands in the content-keyed cache. Callers get typed CLOUD_* errors for UI mapping.
   */
  async materialize(context: common.Context, sha256: string, localPath: string): Promise<MaterializedAttachment> {
    await this.ensureLoaded();
    try {
      const ports = this.readLayerPorts(context);
      await BackupFiles.mkdir(ports.cacheDir);
      return await materializeForPreview(this.primitives, ports, this.store, sha256, localPath);
    } catch (error) {
      Diag.error('AttachmentCloudService.materialize', error);
      throw error as Error;
    }
  }

  /** Raw plaintext resolution for export: bytes only, no cache side effects. */
  async resolveBytes(context: common.Context, sha256: string, localPath: string): Promise<Uint8Array> {
    await this.ensureLoaded();
    try {
      const resolved: ResolvedAttachment = await resolveAttachment(this.primitives, this.readLayerPorts(context), this.store, sha256, localPath);
      return resolved.bytes;
    } catch (error) {
      Diag.error('AttachmentCloudService.resolveBytes', error);
      throw error as Error;
    }
  }

  /** True once a recovery key working copy exists in the Asset Store. */
  async hasRecoveryKey(): Promise<boolean> {
    return await this.credentials.loadRecoveryKey() !== undefined;
  }

  /**
   * First-enable flow: generate a fresh recovery key and return its transcription form.
   * The caller MUST NOT persist anything until the user confirms offline safekeeping;
   * only then confirmRecoveryKey stores the working copy.
   */
  async generateRecoveryKey(): Promise<string> {
    const key = await this.primitives.randomBytes(RECOVERY_KEY_BYTES);
    return formatRecoveryKey(key);
  }

  /** Stores the working copy after user confirmation; the formatted text is validated first. */
  async confirmRecoveryKey(formatted: string): Promise<void> {
    try {
      const key = parseRecoveryKey(formatted);
      await this.credentials.saveRecoveryKey(hex(key));
    } catch (error) {
      Diag.error('AttachmentCloudService.confirmRecoveryKey', error);
      throw error as Error;
    }
  }

  async recordFor(hash: string): Promise<AttachmentCloudRecord | undefined> {
    await this.ensureLoaded();
    return findRecord(this.store.current(), hash);
  }
}
