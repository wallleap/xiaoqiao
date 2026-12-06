/**
 * Persistent upload state for cloud attachments, stored OUTSIDE the ledger database:
 * a ledger restore replaces the database wholesale, while these records key off the
 * content hash that travels unchanged inside backups. The store is a rebuildable cache
 * of queue state — object keys are derived deterministically, so losing this file costs
 * retry progress, never data.
 */

export type UploadState = 'pending' | 'uploading' | 'uploaded' | 'failed';
export type StorageTargetKind = 'hosted' | 'custom';

export interface AttachmentCloudRecord {
  /** Plaintext content SHA-256, hex lowercase: the stable attachment identity. */
  hash: string;
  state: UploadState;
  /** Storage target identifier: 'hosted' or the custom S3 configuration id. */
  target: string;
  targetKind: StorageTargetKind;
  /** Deterministic object key within the bucket prefix, hex HMAC. */
  objectKey: string;
  plainBytes: number;
  cipherBytes: number;
  cipherSha256: string;
  attempts: number;
  lastError: string;
  createdMs: number;
  updatedMs: number;
  /** True once the verified upload allowed recycling of the local original. */
  localRecycled: boolean;
}

export interface AttachmentCloudDocument {
  version: number;
  records: AttachmentCloudRecord[];
}

export interface CloudStorePersistence {
  read(): Promise<string>;
  write(content: string): Promise<void>;
}

export const CLOUD_DOCUMENT_VERSION: number = 1;
const MAX_ERROR_LENGTH: number = 200;
const HEX64: RegExp = /^[0-9a-f]{64}$/;

export interface AttachmentCloudCounts { pending: number; failed: number; uploaded: number; }

function copyRecord(record: AttachmentCloudRecord): AttachmentCloudRecord {
  return { hash: record.hash, state: record.state, target: record.target, targetKind: record.targetKind,
    objectKey: record.objectKey, plainBytes: record.plainBytes, cipherBytes: record.cipherBytes,
    cipherSha256: record.cipherSha256, attempts: record.attempts, lastError: record.lastError,
    createdMs: record.createdMs, updatedMs: record.updatedMs, localRecycled: record.localRecycled };
}

function clone(document: AttachmentCloudDocument): AttachmentCloudDocument {
  return { version: document.version, records: document.records.map((record: AttachmentCloudRecord) => copyRecord(record)) };
}

export function emptyDocument(): AttachmentCloudDocument {
  return { version: CLOUD_DOCUMENT_VERSION, records: [] };
}

export function parseDocument(raw: string): AttachmentCloudDocument {
  if (raw.trim().length === 0) { return emptyDocument(); }
  let value: AttachmentCloudDocument;
  try { value = JSON.parse(raw) as AttachmentCloudDocument; } catch (_) { throw new Error('CLOUD_DOCUMENT'); }
  if (typeof value !== 'object' || value === null || value.version !== CLOUD_DOCUMENT_VERSION || !Array.isArray(value.records)) {
    throw new Error('CLOUD_DOCUMENT');
  }
  for (const record of value.records) {
    if (!HEX64.test(record.hash) || !['pending', 'uploading', 'uploaded', 'failed'].includes(record.state) ||
      typeof record.target !== 'string' || !HEX64.test(record.objectKey) ||
      !Number.isSafeInteger(record.plainBytes) || !Number.isSafeInteger(record.attempts)) { throw new Error('CLOUD_DOCUMENT'); }
  }
  return value;
}

export function findRecord(document: AttachmentCloudDocument, hash: string): AttachmentCloudRecord | undefined {
  return document.records.find((record: AttachmentCloudRecord) => record.hash === hash);
}

/** Register an attachment for upload; re-enqueueing is idempotent per hash and keeps retry identity. */
export function enqueue(document: AttachmentCloudDocument, hash: string, plainBytes: number,
  target: string, targetKind: StorageTargetKind, objectKey: string, nowMs: number): AttachmentCloudDocument {
  if (!HEX64.test(hash)) { throw new Error('CLOUD_HASH'); }
  if (!HEX64.test(objectKey)) { throw new Error('CLOUD_OBJECT_KEY'); }
  if (!Number.isSafeInteger(plainBytes) || plainBytes <= 0) { throw new Error('CLOUD_SIZE'); }
  const next = clone(document);
  const existing = findRecord(next, hash);
  if (existing !== undefined) {
    if (existing.state === 'uploaded') {
      if (existing.objectKey !== objectKey || existing.target !== target) {
        // Same content, different destination: nothing to redo here, the old object stays readable.
        return next;
      }
      return next;
    }
    if (existing.state === 'pending' || existing.state === 'failed' || existing.state === 'uploading') {
      // Crashed mid-upload counts as pending again; identity fields stay stable across retries.
      existing.state = 'pending';
      existing.target = target; existing.targetKind = targetKind; existing.objectKey = objectKey;
      existing.plainBytes = plainBytes; existing.updatedMs = nowMs;
    }
    return next;
  }
  const record: AttachmentCloudRecord = { hash: hash, state: 'pending', target: target, targetKind: targetKind,
    objectKey: objectKey, plainBytes: plainBytes, cipherBytes: 0, cipherSha256: '', attempts: 0, lastError: '',
    createdMs: nowMs, updatedMs: nowMs, localRecycled: false };
  next.records.push(record);
  return next;
}

export function markUploading(document: AttachmentCloudDocument, hash: string, nowMs: number): AttachmentCloudDocument {
  const next = clone(document);
  const record = findRecord(next, hash);
  if (record === undefined) { throw new Error('CLOUD_RECORD'); }
  record.state = 'uploading'; record.attempts += 1; record.updatedMs = nowMs;
  return next;
}

export function markUploaded(document: AttachmentCloudDocument, hash: string, cipherBytes: number, cipherSha256: string, nowMs: number): AttachmentCloudDocument {
  const next = clone(document);
  const record = findRecord(next, hash);
  if (record === undefined) { throw new Error('CLOUD_RECORD'); }
  if (!HEX64.test(cipherSha256)) { throw new Error('CLOUD_CIPHER_HASH'); }
  record.state = 'uploaded'; record.cipherBytes = cipherBytes; record.cipherSha256 = cipherSha256;
  record.lastError = ''; record.updatedMs = nowMs;
  return next;
}

export function markRecycled(document: AttachmentCloudDocument, hash: string, nowMs: number): AttachmentCloudDocument {
  const next = clone(document);
  const record = findRecord(next, hash);
  if (record === undefined) { throw new Error('CLOUD_RECORD'); }
  if (record.state !== 'uploaded') { throw new Error('CLOUD_RECYCLE_ORDER'); }
  record.localRecycled = true; record.updatedMs = nowMs;
  return next;
}

export function markFailed(document: AttachmentCloudDocument, hash: string, error: string, nowMs: number): AttachmentCloudDocument {
  const next = clone(document);
  const record = findRecord(next, hash);
  if (record === undefined) { throw new Error('CLOUD_RECORD'); }
  record.state = 'failed'; record.lastError = error.substring(0, MAX_ERROR_LENGTH); record.updatedMs = nowMs;
  return next;
}

export function markRetried(document: AttachmentCloudDocument, hash: string, nowMs: number): AttachmentCloudDocument {
  const next = clone(document);
  const record = findRecord(next, hash);
  if (record === undefined) { throw new Error('CLOUD_RECORD'); }
  if (record.state !== 'failed') { throw new Error('CLOUD_RETRY_STATE'); }
  record.state = 'pending'; record.lastError = ''; record.updatedMs = nowMs;
  return next;
}

/** Queue entries due for upload; a crash in 'uploading' state becomes pending again on restart. */
export function recoverAfterRestart(document: AttachmentCloudDocument, nowMs: number): AttachmentCloudDocument {
  const next = clone(document);
  for (const record of next.records) {
    if (record.state === 'uploading') { record.state = 'pending'; record.updatedMs = nowMs; }
  }
  return next;
}

export function pendingRecords(document: AttachmentCloudDocument): AttachmentCloudRecord[] {
  return document.records.filter((record: AttachmentCloudRecord) => record.state === 'pending');
}

export function counts(document: AttachmentCloudDocument): AttachmentCloudCounts {
  let pending = 0, failed = 0, uploaded = 0;
  for (const record of document.records) {
    if (record.state === 'pending' || record.state === 'uploading') { pending++; }
    else if (record.state === 'failed') { failed++; }
    else { uploaded++; }
  }
  return { pending: pending, failed: failed, uploaded: uploaded };
}

export function serialize(document: AttachmentCloudDocument): string {
  return JSON.stringify(document);
}

export class AttachmentCloudStore {
  private readonly persistence: CloudStorePersistence;
  private document: AttachmentCloudDocument = emptyDocument();
  constructor(persistence: CloudStorePersistence) { this.persistence = persistence; }
  async load(): Promise<AttachmentCloudDocument> {
    this.document = parseDocument(await this.persistence.read());
    return this.document;
  }
  current(): AttachmentCloudDocument { return this.document; }
  async update(mutate: (document: AttachmentCloudDocument) => AttachmentCloudDocument): Promise<AttachmentCloudDocument> {
    this.document = mutate(this.document);
    await this.persistence.write(serialize(this.document));
    return this.document;
  }
}
