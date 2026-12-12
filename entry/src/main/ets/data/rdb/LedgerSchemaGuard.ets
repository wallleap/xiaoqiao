import { relationalStore } from '@kit.ArkData';
import { LEDGER_SCHEMA_CHANGES, LEDGER_SCHEMA_FORMAT, LedgerSchemaChange } from './LedgerSchema';
import { Diag } from '../Diag';

/**
 * Frozen-baseline compatibility guard. A ledger is usable when it carries the fixed format
 * marker and its applied change list is a strict prefix of the changes this build knows.
 * Missing entries are additive by contract and applied inside the caller's write transaction,
 * so a partial failure rolls back every statement of the batch.
 */
export class LedgerSchemaGuard {
  private static async readStrings(db: relationalStore.RdbStore, sql: string): Promise<string[]> {
    const rows = await db.querySql(sql);
    const result: string[] = [];
    try {
      while (rows.goToNextRow()) { result.push(rows.getString(0)); }
    } finally { rows.close(); }
    return result;
  }

  /** Validates format and change-prefix invariants. Returns the change ids still missing. */
  static async inspect(db: relationalStore.RdbStore, changes: LedgerSchemaChange[] = LEDGER_SCHEMA_CHANGES): Promise<string[]> {
    try {
      const format = await LedgerSchemaGuard.readStrings(db, "SELECT value FROM db_meta WHERE key='schema_format'");
      if (format.length !== 1 || format[0] !== LEDGER_SCHEMA_FORMAT) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      const applied = await LedgerSchemaGuard.readStrings(db, 'SELECT id FROM schema_changes ORDER BY id');
      const known = changes.map((change) => change.id);
      let prefix = 0;
      while (prefix < applied.length && prefix < known.length && applied[prefix] === known[prefix]) { prefix++; }
      if (prefix !== applied.length) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
      return known.slice(applied.length);
    } catch (error) {
      Diag.error('LedgerSchemaGuard.inspect', error);
      throw error as Error;
    }
  }

  /** Read-only acceptance check used on already-open ledgers after any upgrade pass. */
  static async require(db: relationalStore.RdbStore, changes: LedgerSchemaChange[] = LEDGER_SCHEMA_CHANGES): Promise<void> {
    const missing = await LedgerSchemaGuard.inspect(db, changes);
    if (missing.length !== 0) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
  }

  /**
   * Applies every missing change in order. Must run inside the caller's write transaction:
   * the structure statements and their schema_changes rows commit or roll back together.
   */
  static async apply(db: relationalStore.RdbStore, now: number = Date.now(), changes: LedgerSchemaChange[] = LEDGER_SCHEMA_CHANGES): Promise<void> {
    try {
      const missing = await LedgerSchemaGuard.inspect(db, changes);
      for (const id of missing) {
        const change = changes.find((entry) => entry.id === id);
        if (change === undefined) { throw new Error('UNSUPPORTED_LEDGER_SCHEMA'); }
        for (const sql of change.statements) { await db.executeSql(sql); }
        await db.insert('schema_changes', { id: change.id, applied_at_ms: now });
      }
    } catch (error) {
      Diag.error('LedgerSchemaGuard.apply', error);
      throw error as Error;
    }
  }
}
