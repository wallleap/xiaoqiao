import { CryptoPrimitives, hex } from './CryptoPrimitives';
import { AttachmentCloudStore, AttachmentCloudRecord, pendingRecords, recoverAfterRestart,
  markUploading, markUploaded, markRecycled, markFailed, enqueue, findRecord, UploadState, StorageTargetKind } from './AttachmentCloudStore';

/**
 * Upload pipeline orchestration, pure logic over injected ports so the entire
 * upload-verify-recycle sequence is host-verifiable. Attachments are stored as
 * PLAINTEXT content-addressed objects (the user opted out of encryption; the object
 * key is the content hash itself). The rules that protect user data: the local
 * original is recycled ONLY after the uploaded object round-trips back and its
 * SHA-256 matches the recorded content hash exactly — integrity never depends on
 * trusting the transport or the storage provider.
 */

export interface AttachmentFilePort {
  /** Reads the plaintext original; rejects with 'CLOUD_FILE_MISSING' when absent. */
  readPlaintext(relativePath: string): Promise<Uint8Array>;
  deletePlaintext(relativePath: string): Promise<void>;
}

export interface CloudObjectPort {
  /** Resolved for the record's target. */
  put(target: string, objectKey: string, bytes: Uint8Array, contentType: string): Promise<void>;
  get(target: string, objectKey: string): Promise<Uint8Array>;
}

export interface ScanEntry { hash: string; relativePath: string; byteSize: number; }

export interface PipelinePorts {
  files: AttachmentFilePort;
  objects: CloudObjectPort;
  nowMs(): number;
}

export function scanDedupe(entries: ScanEntry[]): ScanEntry[] {
  const seen = new Set<string>();
  const out: ScanEntry[] = [];
  for (const entry of entries) {
    if (!seen.has(entry.hash)) { seen.add(entry.hash); out.push(entry); }
  }
  return out;
}

async function sha256Hex(primitives: CryptoPrimitives, data: Uint8Array): Promise<string> {
  return hex(await primitives.sha256(data));
}

function attachmentContentType(relativePath: string): string {
  if (relativePath.endsWith('.jpg') || relativePath.endsWith('.jpeg')) { return 'image/jpeg'; }
  if (relativePath.endsWith('.png')) { return 'image/png'; }
  if (relativePath.endsWith('.webp')) { return 'image/webp'; }
  if (relativePath.endsWith('.pdf')) { return 'application/pdf'; }
  return 'application/octet-stream';
}

/** One attachment through upload → round-trip verify → recycle. Never throws past the store update. */
export async function uploadOne(primitives: CryptoPrimitives, ports: PipelinePorts, store: AttachmentCloudStore,
  record: AttachmentCloudRecord, relativePath: string): Promise<UploadState> {
  const now = ports.nowMs();
  await store.update((doc) => markUploading(doc, record.hash, now));
  try {
    const plaintext = await ports.files.readPlaintext(relativePath);
    if (plaintext.byteLength !== record.plainBytes) { throw new Error('CLOUD_SIZE_MISMATCH'); }
    if (await sha256Hex(primitives, plaintext) !== record.hash) { throw new Error('CLOUD_CORRUPT'); }
    // Round-trip verification: only bytes that read back with the exact content hash earn the upload.
    // The stored object IS the plaintext, so its hash equals the content hash recorded at scan time.
    await ports.objects.put(record.target, record.objectKey, plaintext, attachmentContentType(relativePath));
    const fetched = await ports.objects.get(record.target, record.objectKey);
    if (fetched.byteLength !== plaintext.byteLength || await sha256Hex(primitives, fetched) !== record.hash) {
      throw new Error('CLOUD_VERIFY');
    }
    await store.update((doc) => markUploaded(doc, record.hash, plaintext.byteLength, record.hash, ports.nowMs()));
  } catch (error) {
    await store.update((doc) => markFailed(doc, record.hash, (error as Error).message, ports.nowMs()));
    return 'failed';
  }
  try {
    await ports.files.deletePlaintext(relativePath);
    await store.update((doc) => markRecycled(doc, record.hash, ports.nowMs()));
  } catch (error) {
    // Upload already verified; a failed delete only means the copy lingers, never data loss.
    return 'uploaded';
  }
  return 'uploaded';
}

/** Serial queue drain; restarted apps resume through the uploading→pending recovery first. */
export interface DrainResult { uploaded: number; failed: number; }

export async function drainQueue(primitives: CryptoPrimitives, ports: PipelinePorts, store: AttachmentCloudStore,
  pathOf: (hash: string) => string | undefined): Promise<DrainResult> {
  await store.update((doc) => recoverAfterRestart(doc, ports.nowMs()));
  let uploaded = 0, failed = 0;
  for (;;) {
    const next = pendingRecords(store.current())[0];
    if (next === undefined) { break; }
    const path = pathOf(next.hash);
    if (path === undefined) {
      // The ledger no longer references this attachment (deleted or restored away): drop the queue entry.
      await store.update((doc) => markFailed(doc, next.hash, 'CLOUD_UNREFERENCED', ports.nowMs()));
      failed++;
      continue;
    }
    const result = await uploadOne(primitives, ports, store, next, path);
    if (result === 'uploaded') { uploaded++; } else { failed++; }
  }
  return { uploaded: uploaded, failed: failed };
}

export async function enqueueWithKeys(primitives: CryptoPrimitives, ports: PipelinePorts, store: AttachmentCloudStore,
  entries: ScanEntry[], target: string, targetKind: StorageTargetKind): Promise<number> {
  let count = 0;
  for (const entry of scanDedupe(entries)) {
    if (!/^[0-9a-f]{64}$/.test(entry.hash) || !Number.isSafeInteger(entry.byteSize) || entry.byteSize <= 0) { continue; }
    // enqueue() is state-aware: uploaded records are untouched, failed/pending records requeue,
    // so manual retry is just scan + enqueue + drain again.
    const existing = findRecord(store.current(), entry.hash);
    await store.update((doc) => enqueue(doc, entry.hash, entry.byteSize, target, targetKind, entry.hash, ports.nowMs()));
    if (existing === undefined || existing.state === 'failed') { count++; }
  }
  return count;
}

/** Download + hash-verify for reading a cloud attachment back. Hash mismatch is hard failure. */
export async function downloadOne(primitives: CryptoPrimitives, ports: PipelinePorts,
  record: AttachmentCloudRecord): Promise<Uint8Array> {
  const bytes = await ports.objects.get(record.target, record.objectKey);
  if (record.cipherSha256.length === 64 && await sha256Hex(primitives, bytes) !== record.cipherSha256) {
    throw new Error('CLOUD_TAMPERED');
  }
  if (await sha256Hex(primitives, bytes) !== record.hash) { throw new Error('CLOUD_TAMPERED'); }
  return bytes;
}
