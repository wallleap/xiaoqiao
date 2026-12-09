/**
 * Device-free unit tests for attachment original-name capture and draft validation,
 * run against the production module (domain/model/LedgerAttachment).
 *
 *   node tools/verify-domain-attachment.mjs
 */
import test from 'node:test';
import assert from 'node:assert/strict';
import { createLoader, ETS_BASE } from './host-loader.mjs';

const load = createLoader();
const { sanitizeAttachmentName, pickedAttachmentName, validateAttachmentDrafts, attachmentDisplayName } =
  load(ETS_BASE + '/domain/model/LedgerAttachment.ets');

const validDraft = {
  relativePath: 'documents/' + 'a'.repeat(64) + '.pdf',
  sha256: 'a'.repeat(64),
  bytes: 1024,
  mimeType: 'application/pdf'
};

test('sanitizeAttachmentName strips path separators and control characters', () => {
  assert.equal(sanitizeAttachmentName('滴滴发票_2024.pdf'), '滴滴发票_2024.pdf');
  assert.equal(sanitizeAttachmentName('a/b\\c.pdf'), 'a b c.pdf');
  assert.equal(sanitizeAttachmentName('evil\u0001name.pdf'), 'evil name.pdf');
  assert.equal(sanitizeAttachmentName('  spaced .pdf  '), 'spaced .pdf');
});

test('sanitizeAttachmentName truncates to 120 characters', () => {
  const long = '发票'.repeat(100) + '.pdf';
  assert.equal(Array.from(sanitizeAttachmentName(long)).length, 120);
});

test('sanitizeAttachmentName returns empty for blank or non-string input', () => {
  assert.equal(sanitizeAttachmentName('   '), '');
  assert.equal(sanitizeAttachmentName(''), '');
  assert.equal(sanitizeAttachmentName(undefined), '');
});

test('pickedAttachmentName extracts and cleans the last uri segment', () => {
  assert.equal(pickedAttachmentName('file://docs/storage/Users/currentUser/Download/%E5%8F%91%E7%A5%A8%202024.pdf'),
    '发票 2024.pdf');
  assert.equal(pickedAttachmentName('file://media/Photo/12/IMG_20240101_120000.jpg'), 'IMG_20240101_120000.jpg');
  assert.equal(pickedAttachmentName(''), undefined);
  assert.equal(pickedAttachmentName('file://docs/%E6%9C%AA'), '未');
  // malformed percent-encoding must not throw
  assert.equal(pickedAttachmentName('file://docs/%zz'), undefined);
});

test('attachmentDisplayName strips the pdf extension and cleans up', () => {
  assert.equal(attachmentDisplayName('滴滴发票_20240512.pdf'), '滴滴发票_20240512');
  assert.equal(attachmentDisplayName('INVOICE.PDF'), 'INVOICE');
  assert.equal(attachmentDisplayName('2024.05.12开票.pdf'), '2024.05.12开票');
  assert.equal(attachmentDisplayName(undefined), '');
  assert.equal(attachmentDisplayName('   '), '');
  // 非 .pdf 后缀保留，避免误伤日期式名称
  assert.equal(attachmentDisplayName('报销单.docx'), '报销单.docx');
});

test('validateAttachmentDrafts passes through a valid originalName', () => {
  const result = validateAttachmentDrafts([{ ...validDraft, originalName: '发票.pdf' }]);
  assert.equal(result[0].originalName, '发票.pdf');
});

test('validateAttachmentDrafts accepts drafts without originalName', () => {
  const result = validateAttachmentDrafts([validDraft]);
  assert.equal(result[0].originalName, undefined);
});

test('validateAttachmentDrafts rejects illegal originalName values', () => {
  for (const bad of ['', 'a/b.pdf', 'a\\b.pdf', 'ab\u0001.pdf', 'x'.repeat(256)]) {
    assert.throws(() => validateAttachmentDrafts([{ ...validDraft, originalName: bad }]), /INVALID_ATTACHMENT/);
  }
  // 255 characters remain legal (database constraint boundary)
  const result = validateAttachmentDrafts([{ ...validDraft, originalName: 'x'.repeat(255) }]);
  assert.equal(result[0].originalName.length, 255);
});
