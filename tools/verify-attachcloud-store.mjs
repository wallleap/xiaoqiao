/**
 * Host verification for the attachment cloud state store: enqueue idempotence, state transitions,
 * crash recovery, retry rules and document corruption handling.
 *
 *   node tools/verify-attachcloud-store.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const store = load(ETS_BASE + '/data/attachcloud/AttachmentCloudStore.ets');
const { emptyDocument, parseDocument, serialize, enqueue, markUploading, markUploaded, markRecycled,
  markFailed, markRetried, recoverAfterRestart, pendingRecords, counts, findRecord, AttachmentCloudStore } = store;

const HASH_A = 'aa'.repeat(32);
const HASH_B = 'bb'.repeat(32);
const KEY_A = 'cc'.repeat(32);
const KEY_B = 'dd'.repeat(32);

test('enqueue creates a pending record and is idempotent per hash', () => {
  let doc = emptyDocument();
  doc = enqueue(doc, HASH_A, 1024, 'custom-1', 'custom', KEY_A, 100);
  assert.equal(doc.records.length, 1);
  const record = findRecord(doc, HASH_A);
  assert.equal(record.state, 'pending');
  assert.equal(record.plainBytes, 1024);
  doc = enqueue(doc, HASH_A, 1024, 'custom-1', 'custom', KEY_A, 200);
  assert.equal(doc.records.length, 1, 're-enqueue must not duplicate');
});

test('enqueue of a failed record returns it to pending with stable identity', () => {
  let doc = enqueue(emptyDocument(), HASH_A, 100, 'custom-1', 'custom', KEY_A, 1);
  doc = markUploading(doc, HASH_A, 2);
  doc = markFailed(doc, HASH_A, 'network down', 3);
  doc = enqueue(doc, HASH_A, 100, 'custom-1', 'custom', KEY_A, 4);
  assert.equal(findRecord(doc, HASH_A).state, 'pending');
});

test('uploaded records are never rewritten by re-enqueue', () => {
  let doc = enqueue(emptyDocument(), HASH_A, 100, 'custom-1', 'custom', KEY_A, 1);
  doc = markUploading(doc, HASH_A, 2);
  doc = markUploaded(doc, HASH_A, 200, 'ee'.repeat(32), 3);
  doc = enqueue(doc, HASH_A, 100, 'custom-2', 'custom', KEY_B, 4);
  const record = findRecord(doc, HASH_A);
  assert.equal(record.state, 'uploaded');
  assert.equal(record.objectKey, KEY_A, 'the original object location stays authoritative');
  assert.equal(record.target, 'custom-1');
});

test('state machine: uploading increments attempts, recycle requires uploaded first', () => {
  let doc = enqueue(emptyDocument(), HASH_A, 100, 'custom-1', 'custom', KEY_A, 1);
  assert.throws(() => markRecycled(doc, HASH_A, 2), /CLOUD_RECYCLE_ORDER/);
  doc = markUploading(doc, HASH_A, 2);
  doc = markUploading(doc, HASH_A, 3);
  assert.equal(findRecord(doc, HASH_A).attempts, 2);
  doc = markUploaded(doc, HASH_A, 210, 'ff'.repeat(32), 4);
  doc = markRecycled(doc, HASH_A, 5);
  assert.equal(findRecord(doc, HASH_A).localRecycled, true);
});

test('crash recovery returns interrupted uploads to pending without losing progress identity', () => {
  let doc = enqueue(emptyDocument(), HASH_A, 100, 'custom-1', 'custom', KEY_A, 1);
  doc = markUploading(doc, HASH_A, 2);
  doc = recoverAfterRestart(doc, 10);
  assert.equal(findRecord(doc, HASH_A).state, 'pending');
  assert.equal(findRecord(doc, HASH_A).attempts, 1);
  assert.deepEqual(pendingRecords(doc).map((r) => r.hash), [HASH_A]);
});

test('failed retry requires the failed state', () => {
  let doc = enqueue(emptyDocument(), HASH_A, 100, 'custom-1', 'custom', KEY_A, 1);
  assert.throws(() => markRetried(doc, HASH_A, 2), /CLOUD_RETRY_STATE/);
  doc = markUploading(doc, HASH_A, 2);
  doc = markFailed(doc, HASH_A, 'boom', 3);
  doc = markRetried(doc, HASH_A, 4);
  assert.equal(findRecord(doc, HASH_A).state, 'pending');
  assert.equal(findRecord(doc, HASH_A).lastError, '');
});

test('counts bucket states for the settings page', () => {
  let doc = enqueue(emptyDocument(), HASH_A, 100, 'custom-1', 'custom', KEY_A, 1);
  doc = enqueue(doc, HASH_B, 200, 'custom-1', 'custom', KEY_B, 1);
  doc = markUploading(doc, HASH_A, 2);
  doc = markFailed(doc, HASH_A, 'x', 3);
  doc = markUploading(doc, HASH_B, 4);
  doc = markUploaded(doc, HASH_B, 300, 'ab'.repeat(32), 5);
  assert.deepEqual(counts(doc), { pending: 0, failed: 1, uploaded: 1 });
});

test('documents round-trip through serialization and reject corruption', () => {
  let doc = enqueue(emptyDocument(), HASH_A, 100, 'custom-1', 'custom', KEY_A, 1);
  const restored = parseDocument(serialize(doc));
  assert.deepEqual(restored, doc);
  assert.throws(() => parseDocument('{broken'), /CLOUD_DOCUMENT/);
  assert.throws(() => parseDocument('{"version":99,"records":[]}'), /CLOUD_DOCUMENT/);
  assert.equal(parseDocument('').records.length, 0);
});

test('store persists every mutation through the injected backend', async () => {
  const writes = [];
  const persistence = { async read() { return ''; }, async write(content) { writes.push(content); } };
  const cloudStore = new AttachmentCloudStore(persistence);
  await cloudStore.load();
  await cloudStore.update((doc) => enqueue(doc, HASH_A, 100, 'custom-1', 'custom', KEY_A, 1));
  assert.equal(writes.length, 1);
  assert.equal(parseDocument(writes[0]).records.length, 1);
});

test('malformed identity input is rejected at enqueue', () => {
  assert.throws(() => enqueue(emptyDocument(), 'zz', 100, 'custom-1', 'custom', KEY_A, 1), /CLOUD_HASH/);
  assert.throws(() => enqueue(emptyDocument(), HASH_A, 0, 'custom-1', 'custom', KEY_A, 1), /CLOUD_SIZE/);
});
