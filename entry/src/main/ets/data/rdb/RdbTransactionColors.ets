import { relationalStore } from '@kit.ArkData';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors } from '../../presentation/ledger/TransactionColors';
import { Diag } from '../Diag';

/** Colors are stored with the book and included in database backups. */
export class RdbTransactionColors {
  static async read(db: relationalStore.RdbStore, bookId: string): Promise<string> {
    try {
      const rows = await db.querySql('SELECT transaction_colors_json FROM books WHERE id=? AND deleted_at_ms IS NULL', [bookId]);
      try {
        if (!rows.goToFirstRow()) { throw new Error('LEDGER_BOOK_UNAVAILABLE'); }
        return rows.isColumnNull(0) ? DEFAULT_TRANSACTION_COLORS : JSON.stringify(TransactionColors.parse(rows.getString(0)));
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('RdbTransactionColors.read', error);
      throw error as Error;
    }
  }

  static async save(db: relationalStore.RdbStore, bookId: string, json: string): Promise<string> {
    try {
      const normalized = JSON.stringify(TransactionColors.parse(json));
      const changed = await db.update({ transaction_colors_json: normalized },
        new relationalStore.RdbPredicates('books').equalTo('id', bookId).isNull('deleted_at_ms').isNull('archived_at_ms'));
      if (changed !== 1) { throw new Error('LEDGER_BOOK_UNAVAILABLE'); }
      return normalized;
    } catch (error) {
      Diag.error('RdbTransactionColors.save', error);
      throw error as Error;
    }
  }

  static async validate(db: relationalStore.RdbStore, scoped: boolean): Promise<void> {
    try {
      const rows = await db.querySql(scoped ? 'SELECT transaction_colors_json FROM books WHERE transaction_colors_json IS NOT NULL' :
        "SELECT value FROM db_meta WHERE key='transaction_colors_v1'");
      try {
        while (rows.goToNextRow()) { TransactionColors.parse(rows.getString(0)); }
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('RdbTransactionColors.validate', error);
      throw error as Error;
    }
  }
}
