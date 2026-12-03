import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { AccountReconcileStatus } from '../../domain/model/AccountStatement';
import { Diag } from '../Diag';

/** 对账来源类型：交易账户腿、报销/退款、预付款现金事件。 */
export type ReconcileSourceKind = 'transaction' | 'recovery' | 'prepaid';

/** 业务来源 + 资金侧的稳定键；编辑替换资金腿后仍能关联原账户。 */
export interface ReconcileSourceRef {
  sourceKind: ReconcileSourceKind;
  /** transaction_id、expense_recoveries.id 或 prepaid_events.id。 */
  sourceId: string;
  /** expense|income|transfer_out|transfer_in。 */
  side: string;
}

/** 单笔核对 Sheet 的只读上下文：来源存在时携带账本、金额与当前对账快照。 */
export interface ReconcileContext {
  available: boolean;
  bookId: string;
  bookName: string;
  /** 账户币种口径的绝对金额文本。 */
  amountMinor: string;
  currencyId: string;
  localDate: string;
  status: AccountReconcileStatus;
  bankPostedDate: string;
  reconciliationId: string;
  /** 未核对为 0；写入时用于检测流水是否刚被修改。 */
  revision: number;
}

export interface ReconcileMarkCommand {
  accountId: string;
  sourceKind: ReconcileSourceKind;
  sourceId: string;
  side: string;
  /** yyyy-MM-dd；空字符串表示不提供入账日。 */
  bankPostedDate: string;
  /** 打开 Sheet 时读到的 revision；不匹配说明流水已被并发修改。 */
  expectedRevision: number;
}

export interface ReconcileMarkResult {
  status: AccountReconcileStatus;
  revision: number;
}

interface SourceRow {
  bookId: string;
  bookName: string;
  amountMinor: string;
  currencyId: string;
  localDate: string;
  side: string;
}

interface ExistingRow {
  id: string;
  status: AccountReconcileStatus;
  bankPostedDate: string;
  revision: number;
}

const SIDE_PATTERN = /^(expense|income|transfer_out|transfer_in)$/;
const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;

/** 单笔对账的读与写。撤销核对物理删除记录，重新核对时以新核对时间重新插入。 */
export class RdbReconciliationRepository {
  /** 只读上下文：来源不可核对时 available=false，UI 保留浏览能力。 */
  static async context(db: relationalStore.RdbStore, accountId: string,
    ref: ReconcileSourceRef): Promise<ReconcileContext> {
    try {
      const source = await RdbReconciliationRepository.readSource(db, accountId, ref);
      if (source === undefined) {
        return { available: false, bookId: '', bookName: '', amountMinor: '0', currencyId: '',
          localDate: '', status: 'none', bankPostedDate: '', reconciliationId: '', revision: 0 };
      }
      const existing = await RdbReconciliationRepository.readExisting(db, ref);
      return {
        available: true, bookId: source.bookId, bookName: source.bookName,
        amountMinor: source.amountMinor, currencyId: source.currencyId, localDate: source.localDate,
        status: existing === undefined ? 'none' : existing.status,
        bankPostedDate: existing === undefined ? '' : existing.bankPostedDate,
        reconciliationId: existing === undefined ? '' : existing.id,
        revision: existing === undefined ? 0 : existing.revision
      };
    } catch (error) {
      Diag.error('RdbReconciliationRepository.context', error);
      throw error as Error;
    }
  }

  /** 标记已核对：无记录则插入；需重新核对则重插（更新核对时间）；已核对仅更新入账日。 */
  static async mark(db: relationalStore.RdbStore, command: ReconcileMarkCommand): Promise<ReconcileMarkResult> {
    try {
      if (!command.accountId || !command.sourceId || !SIDE_PATTERN.test(command.side) ||
        (command.bankPostedDate !== '' && !DATE_PATTERN.test(command.bankPostedDate))) {
        throw new Error('INVALID_RECONCILE_COMMAND');
      }
      const ref: ReconcileSourceRef = { sourceKind: command.sourceKind, sourceId: command.sourceId, side: command.side };
      const source = await RdbReconciliationRepository.readSource(db, command.accountId, ref);
      if (source === undefined) { throw new Error('RECONCILIATION_SOURCE_NOT_FOUND'); }
      const existing = await RdbReconciliationRepository.readExisting(db, ref);
      const now = Date.now();
      if (existing !== undefined) {
        if (existing.revision !== command.expectedRevision) { throw new Error('RECONCILIATION_CONFLICT'); }
        if (existing.status === 'reconciled') {
          if (existing.bankPostedDate === command.bankPostedDate) {
            return { status: 'reconciled', revision: existing.revision };
          }
          const changed = await db.update({ bank_posted_date: command.bankPostedDate === '' ? null : command.bankPostedDate,
            updated_at_ms: now, revision: existing.revision + 1 },
            new relationalStore.RdbPredicates('account_reconciliations')
              .equalTo('id', existing.id).equalTo('revision', existing.revision));
          if (changed !== 1) { throw new Error('RECONCILIATION_CONFLICT'); }
          return { status: 'reconciled', revision: existing.revision + 1 };
        }
        // 需重新核对的记录锁定了核对时间，重新确认等价于按当前来源重新核对。
        await RdbReconciliationRepository.deleteById(db, existing.id, existing.revision);
      }
      await RdbReconciliationRepository.insertRow(db, command, source, now);
      return { status: 'reconciled', revision: 1 };
    } catch (error) {
      Diag.error('RdbReconciliationRepository.mark', error);
      throw RdbReconciliationRepository.normalize(error);
    }
  }

  /** 撤销核对：记录消失后流水回到未核对，重新核对再插入。 */
  static async unmark(db: relationalStore.RdbStore, reconciliationId: string,
    expectedRevision: number): Promise<void> {
    try {
      if (!reconciliationId || !Number.isSafeInteger(expectedRevision) || expectedRevision < 1) {
        throw new Error('INVALID_RECONCILE_COMMAND');
      }
      await RdbReconciliationRepository.deleteById(db, reconciliationId, expectedRevision);
    } catch (error) {
      Diag.error('RdbReconciliationRepository.unmark', error);
      throw RdbReconciliationRepository.normalize(error);
    }
  }

  private static async deleteById(db: relationalStore.RdbStore, id: string, revision: number): Promise<void> {
    try {
      const rows = await db.querySql('SELECT revision FROM account_reconciliations WHERE id=?', [id]);
      try {
        if (!rows.goToFirstRow()) { throw new Error('RECONCILIATION_NOT_FOUND'); }
        if (rows.getLong(0) !== revision) { throw new Error('RECONCILIATION_CONFLICT'); }
      } finally { rows.close(); }
      const changed = await db.delete(new relationalStore.RdbPredicates('account_reconciliations')
        .equalTo('id', id).equalTo('revision', revision));
      if (changed !== 1) { throw new Error('RECONCILIATION_CONFLICT'); }
    } catch (error) {
      Diag.error('RdbReconciliationRepository.deleteById', error);
      throw error as Error;
    }
  }

  private static async insertRow(db: relationalStore.RdbStore, command: ReconcileMarkCommand,
    source: SourceRow, now: number): Promise<void> {
    try {
      const amount = Number(source.amountMinor);
      if (!Number.isSafeInteger(amount) || amount < 1) { throw new Error('INVALID_RECONCILE_COMMAND'); }
      const bucket: relationalStore.ValuesBucket = {
        'id': util.generateRandomUUID(),
        'account_id': command.accountId,
        'book_id': source.bookId,
        'source_kind': command.sourceKind,
        'transaction_id': command.sourceKind === 'transaction' ? command.sourceId : null,
        'recovery_id': command.sourceKind === 'recovery' ? command.sourceId : null,
        'prepaid_event_id': command.sourceKind === 'prepaid' ? command.sourceId : null,
        'side': command.side,
        'bank_posted_date': command.bankPostedDate === '' ? null : command.bankPostedDate,
        'status': 'reconciled',
        'reconciled_amount_minor': amount,
        'currency_id': source.currencyId,
        'reconciled_at_ms': now,
        'created_at_ms': now,
        'updated_at_ms': now,
        'revision': 1
      };
      await db.insert('account_reconciliations', bucket);
    } catch (error) {
      Diag.error('RdbReconciliationRepository.insertRow', error);
      throw error as Error;
    }
  }

  private static async readExisting(db: relationalStore.RdbStore, ref: ReconcileSourceRef): Promise<ExistingRow | undefined> {
    try {
      const sourceColumn = ref.sourceKind === 'transaction' ? 'transaction_id' :
        ref.sourceKind === 'recovery' ? 'recovery_id' : 'prepaid_event_id';
      const rows = await db.querySql('SELECT id,status,COALESCE(bank_posted_date,\'\'),revision FROM account_reconciliations' +
        ' WHERE source_kind=? AND ' + sourceColumn + '=? AND side=? AND deleted_at_ms IS NULL',
        [ref.sourceKind, ref.sourceId, ref.side]);
      try {
        if (!rows.goToFirstRow()) { return undefined; }
        return { id: rows.getString(0), status: rows.getString(1) as AccountReconcileStatus,
          bankPostedDate: rows.getString(2), revision: rows.getLong(3) };
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('RdbReconciliationRepository.readExisting', error);
      throw error as Error;
    }
  }

  private static async readSource(db: relationalStore.RdbStore, accountId: string,
    ref: ReconcileSourceRef): Promise<SourceRow | undefined> {
    try {
      let sql: string;
      let args = [ref.sourceId, accountId];
      if (ref.sourceKind === 'transaction') {
        sql = 'SELECT b.id,b.name,m.currency_id,CAST(abs(m.delta_minor) AS TEXT),' +
          't.occurred_local_date,m.leg FROM account_movements m JOIN v_posted_transactions t ON t.id=m.transaction_id' +
          ' JOIN books b ON b.id=t.book_id WHERE m.transaction_id=? AND m.leg=? AND m.account_id=?' +
          ' AND t.deleted_at_ms IS NULL LIMIT 1';
        args = [ref.sourceId, ref.side, accountId];
      } else if (ref.sourceKind === 'recovery') {
        sql = 'SELECT b.id,b.name,COALESCE(r.account_currency_id,t.currency_id),' +
          'CAST(COALESCE(r.account_minor,r.amount_minor) AS TEXT),r.local_date FROM v_expense_recoveries r' +
          ' JOIN v_posted_transactions t ON t.id=r.transaction_id JOIN books b ON b.id=r.book_id' +
          " WHERE r.id=? AND r.account_id=? AND r.balance_mode='apply'";
      } else {
        sql = "SELECT b.id,b.name,e.account_currency_id,CAST(abs(e.cash_minor) AS TEXT)," +
          "e.local_date,CASE e.kind WHEN 'refund' THEN 'income' ELSE 'expense' END FROM v_prepaid_events e" +
          ' JOIN prepaid_projects p ON p.id=e.project_id JOIN books b ON b.id=p.book_id' +
          " WHERE e.id=? AND e.account_id=? AND e.kind IN ('fund','refund')";
      }

      const rows = await db.querySql(sql, args);
      try {
        if (!rows.goToFirstRow()) { return undefined; }
        const side = ref.sourceKind === 'recovery' ? 'income' : rows.getString(5);
        if (ref.sourceKind === 'prepaid' && side !== ref.side) { return undefined; }
        return { bookId: rows.getString(0), bookName: rows.getString(1), currencyId: rows.getString(2),
          amountMinor: rows.getString(3), localDate: rows.getString(4), side: side };
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('RdbReconciliationRepository.readSource', error);
      throw error as Error;
    }
  }

  /** 数据库触发器的 ABORT 文案转成稳定错误码，供 UI 区分提示。 */
  private static normalize(error: Object): Error {
    const text = error instanceof Error ? error.message : String(error);
    if (text.includes('RECONCILIATION_SOURCE_MISMATCH')) { return new Error('RECONCILIATION_SOURCE_MISMATCH'); }
    if (text.includes('RECONCILIATION_IDENTITY_LOCKED')) { return new Error('RECONCILIATION_CONFLICT'); }
    return error as Error;
  }
}
