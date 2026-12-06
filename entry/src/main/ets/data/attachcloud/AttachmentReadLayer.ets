import { CryptoPrimitives, hex } from './CryptoPrimitives';
import { AttachmentCloudStore, AttachmentCloudRecord, findRecord } from './AttachmentCloudStore';
import { downloadOne, PipelinePorts, CloudObjectPort, AttachmentFilePort } from './AttachmentCloudPipeline';

/**
 * Unified attachment read layer. Every consumer of attachment plaintext — detail preview,
 * ZIP export, full backup — resolves bytes through the same rules: local original wins,
 * otherwise a verified cloud download decrypted and pinned against the content hash.
 * Ciphertext never reaches consumers; tampered or corrupt downloads are hard failures.
 */

export interface ReadLayerFilePort {
  exists(path: string): Promise<boolean>;
  read(path: string): Promise<Uint8Array>;
  write(path: string, data: Uint8Array): Promise<void>;
}

export interface ReadLayerPorts {
  files: ReadLayerFilePort;
  /** Cache directory for cloud-fetched plaintext, e.g. context.cacheDir + '/attachment_cache'. */
  cacheDir: string;
  objects: CloudObjectPort;
  recoveryKeyBytes(): Promise<Uint8Array>;
}

async function sha256Hex(primitives: CryptoPrimitives, data: Uint8Array): Promise<string> {
  return hex(await primitives.sha256(data));
}

function cachePath(cacheDir: string, sha256: string): string {
  if (!/^[0-9a-f]{64}$/.test(sha256)) { throw new Error('CLOUD_HASH'); }
  if (cacheDir.includes('..') || cacheDir.length === 0) { throw new Error('CLOUD_CACHE_DIR'); }
  return cacheDir + '/' + sha256;
}

/**
 * Resolve plaintext for one attachment. Returns the bytes and whether they came from the cloud.
 * `localPath` is the ledger resource location; when missing, the store record must exist and be uploaded.
 */
export interface ResolvedAttachment { bytes: Uint8Array; fromCloud: boolean; }
export interface MaterializedAttachment { path: string; fromCloud: boolean; }

/** Download-only file port: downloads never read or recycle plaintext through this surface. */
class DownloadPipelinePorts implements PipelinePorts {
  readonly files: AttachmentFilePort;
  readonly objects: CloudObjectPort;
  private readonly layerPorts: ReadLayerPorts;
  constructor(layerPorts: ReadLayerPorts) {
    this.files = new DownloadOnlyFilePort();
    this.objects = layerPorts.objects;
    this.layerPorts = layerPorts;
  }
  recoveryKeyBytes(): Promise<Uint8Array> { return this.layerPorts.recoveryKeyBytes(); }
  nowMs(): number { return Date.now(); }
}

export class DownloadOnlyFilePort implements AttachmentFilePort {
  async readPlaintext(relativePath: string): Promise<Uint8Array> { return Promise.reject(new Error('CLOUD_FILE_MISSING')); }
  async deletePlaintext(relativePath: string): Promise<void> { return Promise.resolve(); }
}

export async function resolveAttachment(primitives: CryptoPrimitives, ports: ReadLayerPorts,
  store: AttachmentCloudStore, sha256: string, localPath: string): Promise<ResolvedAttachment> {
  if (!/^[0-9a-f]{64}$/.test(sha256)) { throw new Error('CLOUD_HASH'); }
  if (await ports.files.exists(localPath)) {
    const bytes = await ports.files.read(localPath);
    if (await sha256Hex(primitives, bytes) !== sha256) { throw new Error('CLOUD_CORRUPT'); }
    return { bytes: bytes, fromCloud: false };
  }
  const record = findRecord(store.current(), sha256);
  if (record === undefined || record.state !== 'uploaded') { throw new Error('CLOUD_UNAVAILABLE'); }
  const bytes = await downloadOne(primitives, new DownloadPipelinePorts(ports), record);
  if (bytes.byteLength !== record.plainBytes) { throw new Error('CLOUD_TAMPERED'); }
  return { bytes: bytes, fromCloud: true };
}

/**
 * Detail-preview helper: plaintext materialised as a file the existing preview can open.
 * The original path wins; cloud bytes land in the cache directory keyed by content hash so
 * concurrent readers of the same attachment share one copy.
 */
export async function materializeForPreview(primitives: CryptoPrimitives, ports: ReadLayerPorts,
  store: AttachmentCloudStore, sha256: string, localPath: string): Promise<MaterializedAttachment> {
  if (await ports.files.exists(localPath)) { return { path: localPath, fromCloud: false }; }
  const target = cachePath(ports.cacheDir, sha256);
  if (await ports.files.exists(target)) {
    const cached = await ports.files.read(target);
    if (await sha256Hex(primitives, cached) === sha256) { return { path: target, fromCloud: true }; }
  }
  const resolved = await resolveAttachment(primitives, ports, store, sha256, localPath);
  await ports.files.write(target, resolved.bytes);
  return { path: target, fromCloud: true };
}
