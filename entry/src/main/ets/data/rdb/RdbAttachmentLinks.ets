import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { LedgerAttachmentDraft, MAX_LEDGER_ATTACHMENTS } from '../../domain/model/LedgerAttachment';
import { Diag } from '../Diag';

export interface StoredAttachmentRecord {
  id: string;
  relativePath: string;
  sha256: string;
  bytes: number;
  mimeType: string;
  originalName?: string;
}

export class RdbAttachmentLinks {
  static async replace(db: relationalStore.RdbStore, transactionId: string,
    attachments: LedgerAttachmentDraft[] | undefined): Promise<void> {
    try {
      if (attachments === undefined) { return; }
      await db.delete(new relationalStore.RdbPredicates('transaction_attachments').equalTo('transaction_id', transactionId));
      await RdbAttachmentLinks.insertLinks(db, transactionId, attachments, 0);
    } catch (error) {
      Diag.error('RdbAttachmentLinks.replace', error);
      throw error as Error;
    }
  }

  static async append(db: relationalStore.RdbStore, transactionId: string,
    attachments: LedgerAttachmentDraft[]): Promise<boolean> {
    try {
      let nextOrder = 0;
      const hashes: Set<string> = new Set();
      const rows = await db.querySql('SELECT a.content_sha256,t.sort_order FROM transaction_attachments t ' +
        'JOIN attachments a ON a.id=t.attachment_id WHERE t.transaction_id=?', [transactionId]);
      try {
        while (rows.goToNextRow()) {
          hashes.add(rows.getString(0));
          nextOrder = Math.max(nextOrder, rows.getLong(1) + 1);
        }
      } finally { rows.close(); }
      const additions = attachments.filter((attachment: LedgerAttachmentDraft) => !hashes.has(attachment.sha256));
      if (additions.length === 0) { return false; }
      if (hashes.size + additions.length > MAX_LEDGER_ATTACHMENTS) { throw new Error('ENTRY_IMAGES_CHANGED'); }
      await RdbAttachmentLinks.insertLinks(db, transactionId, additions, nextOrder);
      return true;
    } catch (error) {
      Diag.error('RdbAttachmentLinks.append', error);
      throw error as Error;
    }
  }

  private static async insertLinks(db: relationalStore.RdbStore, transactionId: string,
    attachments: LedgerAttachmentDraft[], firstOrder: number): Promise<void> {
    try {
      let order = firstOrder;
      for (const attachment of attachments) {
        let id = '';
        const existing = await db.querySql("SELECT id,relative_path,mime_type,byte_size,original_name FROM attachments " +
          'WHERE content_sha256=? AND deleted_at_ms IS NULL', [attachment.sha256]);
        let backfillName: boolean = false;
        try {
          if (existing.goToFirstRow()) {
            id = existing.getString(0);
            if (existing.getString(1) !== attachment.relativePath ||
              existing.getString(2) !== attachment.mimeType || existing.getLong(3) !== attachment.bytes) {
              throw new Error('ATTACHMENT_METADATA_MISMATCH');
            }
            backfillName = existing.isColumnNull(4) && attachment.originalName !== undefined &&
              attachment.originalName.length > 0;
          }
        } finally { existing.close(); }
        if (id.length === 0) {
          id = util.generateRandomUUID();
          const row: relationalStore.ValuesBucket = { id: id, content_sha256: attachment.sha256,
            relative_path: attachment.relativePath, mime_type: attachment.mimeType,
            byte_size: attachment.bytes, state: 'ready', created_at_ms: Date.now() };
          if (attachment.originalName !== undefined && attachment.originalName.length > 0) {
            row['original_name'] = attachment.originalName;
          }
          await db.insert('attachments', row);
        } else if (backfillName) {
          const predicates = new relationalStore.RdbPredicates('attachments').equalTo('id', id);
          await db.update({ original_name: attachment.originalName as string }, predicates);
        }
        await db.insert('transaction_attachments', { transaction_id: transactionId, attachment_id: id,
          sort_order: order });
        order++;
      }
    } catch (error) {
      Diag.error('RdbAttachmentLinks.insertLinks', error);
      throw error as Error;
    }
  }

  static async load(db: relationalStore.RdbStore, transactionId: string): Promise<StoredAttachmentRecord[]> {
    try {
      const values: StoredAttachmentRecord[] = [];
      const rows = await db.querySql('SELECT a.id,a.relative_path,a.content_sha256,a.byte_size,a.mime_type,a.original_name ' +
        'FROM transaction_attachments t JOIN attachments a ON a.id=t.attachment_id ' +
        'WHERE t.transaction_id=? AND a.deleted_at_ms IS NULL ORDER BY t.sort_order', [transactionId]);
      try {
        while (rows.goToNextRow()) {
          const record: StoredAttachmentRecord = { id: rows.getString(0), relativePath: rows.getString(1), sha256: rows.getString(2),
            bytes: rows.getLong(3), mimeType: rows.getString(4) };
          if (!rows.isColumnNull(5)) { record.originalName = rows.getString(5); }
          values.push(record);
        }
      } finally { rows.close(); }
      return values;
    } catch (error) {
      Diag.error('RdbAttachmentLinks.load', error);
      throw error as Error;
    }
  }
}
