export const MAX_LEDGER_ATTACHMENTS: number = 9;

export interface LedgerAttachmentDraft {
  relativePath: string;
  sha256: string;
  bytes: number;
  mimeType: string;
}

export interface LedgerAttachment extends LedgerAttachmentDraft {
  id: string;
  filePath: string;
}

/** 附件大小展示：B/KB/MB，保留一位小数仅用于 MB。 */
export function attachmentSizeLabel(bytes: number): string {
  if (!Number.isSafeInteger(bytes) || bytes <= 0) { return ''; }
  if (bytes < 1024) { return `${bytes} B`; }
  if (bytes < 1024 * 1024) { return `${Math.round(bytes / 1024)} KB`; }
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export function validateAttachmentDrafts(attachments?: LedgerAttachmentDraft[]): LedgerAttachmentDraft[] | undefined {
  if (attachments === undefined) { return undefined; }
  if (attachments.length > MAX_LEDGER_ATTACHMENTS) { throw new Error('INVALID_ATTACHMENT_COUNT'); }
  const result: LedgerAttachmentDraft[] = [];
  const hashes: Set<string> = new Set();
  for (const attachment of attachments) {
    const isImage = /^images\/[a-f0-9]{64}\.(png|jpg|webp)$/.test(attachment.relativePath) &&
      ['image/png', 'image/jpeg', 'image/webp'].includes(attachment.mimeType);
    const isPdf = /^documents\/[a-f0-9]{64}\.pdf$/.test(attachment.relativePath) &&
      attachment.mimeType === 'application/pdf';
    if (!(isImage || isPdf) ||
      !/^[a-f0-9]{64}$/.test(attachment.sha256) ||
      attachment.relativePath.split('/')[1].split('.')[0] !== attachment.sha256 ||
      !Number.isSafeInteger(attachment.bytes) || attachment.bytes <= 0 ||
      hashes.has(attachment.sha256)) {
      throw new Error('INVALID_ATTACHMENT');
    }
    hashes.add(attachment.sha256);
    result.push({ relativePath: attachment.relativePath, sha256: attachment.sha256,
      bytes: attachment.bytes, mimeType: attachment.mimeType });
  }
  return result;
}
