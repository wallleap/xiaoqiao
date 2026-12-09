export const MAX_LEDGER_ATTACHMENTS: number = 9;

export interface LedgerAttachmentDraft {
  relativePath: string;
  sha256: string;
  bytes: number;
  mimeType: string;
  originalName?: string;
}

/** 清洗原始文件名：去除路径分隔符与控制字符、trim、按字符截断到 120；清洗后为空返回 ''。 */
export function sanitizeAttachmentName(raw: string): string {
  if (typeof raw !== 'string') { return ''; }
  const cleaned = Array.from(raw.replace(/[\\/:*?"<>|\u0000-\u001f\u007f]/g, ' ').trim()).slice(0, 120).join('').trim();
  return cleaned;
}

/** 磁贴/列表展示用文件名：清洗并去掉扩展名；无可用名字返回 ''。 */
export function attachmentDisplayName(originalName: string | undefined): string {
  if (originalName === undefined) { return ''; }
  const cleaned = sanitizeAttachmentName(originalName);
  if (cleaned.length === 0) { return ''; }
  return cleaned.replace(/\.pdf$/i, '').trim();
}

/** 从 picker 返回的 uri 提取可读文件名并清洗；失败或为空返回 undefined。 */
export function pickedAttachmentName(uri: string): string | undefined {
  try {
    const segment = uri.split('/').pop() || '';
    const cleaned = sanitizeAttachmentName(decodeURIComponent(segment));
    return cleaned.length > 0 ? cleaned : undefined;
  } catch {
    return undefined;
  }
}

function validOriginalName(name: string | undefined): boolean {
  if (name === undefined) { return true; }
  return typeof name === 'string' && name.length >= 1 && Array.from(name).length <= 255 &&
    !/[\\/\u0000-\u001f\u007f]/.test(name);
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
    if (!validOriginalName(attachment.originalName)) { throw new Error('INVALID_ATTACHMENT'); }
    result.push({ relativePath: attachment.relativePath, sha256: attachment.sha256,
      bytes: attachment.bytes, mimeType: attachment.mimeType, originalName: attachment.originalName });
  }
  return result;
}
