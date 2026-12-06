import { relationalStore } from '@kit.ArkData';
import { LEDGER_SCHEMA_SHA256, LEDGER_SCHEMA_VERSION } from './LedgerSchema';
import { Diag } from '../Diag';

/** V28 合并基线校验：只接受由 schema.sql 创建的账本，旧版本库与备份不再升级。 */
export class LedgerSchemaGuard {
  static async require(db: relationalStore.RdbStore): Promise<void> {
    try {
      const meta = await db.querySql("SELECT value FROM db_meta WHERE key='schema_checksum'");
      try { if (!meta.goToFirstRow() || meta.getString(0) !== LEDGER_SCHEMA_SHA256) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); } }
      finally { meta.close(); }
      const rows = await db.querySql('SELECT version,checksum FROM schema_migrations');
      try {
        if (rows.rowCount !== 1 || !rows.goToFirstRow() || rows.getLong(0) !== LEDGER_SCHEMA_VERSION ||
          rows.getString(1) !== LEDGER_SCHEMA_SHA256) {
          throw new Error('UNSUPPORTED_LEDGER_SCHEMA');
        }
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('LedgerSchemaGuard.require', error);
      throw error as Error;
    }
  }
}
