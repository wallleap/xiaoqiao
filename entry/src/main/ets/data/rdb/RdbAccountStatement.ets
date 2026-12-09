import { relationalStore } from '@kit.ArkData';
import { AccountReconcileStatus, AccountStatementCursor, AccountStatementItem, AccountStatementKind,
  AccountStatementPage, AccountStatementQuery, AccountStatementTotals } from '../../domain/model/AccountStatement';
import { Diag } from '../Diag';

// 账户级流水：交易账户腿 + 报销/退款 + 预付款 + 余额调整 + 分摊收款/退回。
// 保留余额的导入记录也会列出并标记为不计余额，但不参与运行余额与区间合计。
// 对账状态按业务来源 + 资金侧关联 account_reconciliations；余额调整与分摊结算恒为未核对。
const RECONCILE_TX_JOIN = " LEFT JOIN account_reconciliations rc ON rc.source_kind='transaction'" +
  " AND rc.transaction_id=m.transaction_id AND rc.side=m.leg AND rc.account_id=m.account_id" +
  ' AND rc.deleted_at_ms IS NULL';
const RECONCILE_COLUMNS = " CASE WHEN rc.id IS NULL THEN 'none' ELSE rc.status END AS reconcile_status," +
  " COALESCE(rc.bank_posted_date,'') AS bank_posted_date,COALESCE(rc.id,'') AS reconciliation_id";

const TRANSACTIONS = `SELECT CAST(m.id AS TEXT) AS id,m.occurred_at_ms AS sort_ms,t.occurred_local_date AS local_date,
 t.occurred_offset_minutes AS offset_minutes,
 CASE m.leg WHEN 'transfer_in' THEN 'transfer_in' WHEN 'income' THEN 'income' WHEN 'transfer_out' THEN 'transfer_out' ELSE 'expense' END AS kind,
 CAST(m.delta_minor AS TEXT) AS delta_minor,COALESCE(t.id,'') AS transaction_id,
 CASE WHEN t.kind='transfer' THEN CASE d.purpose WHEN 'credit_repayment' THEN '信用卡还款' WHEN 'loan_repayment' THEN '借款还款'
   WHEN 'topup' THEN '充值' WHEN 'withdrawal' THEN '提现' WHEN 'borrow' THEN '借入' WHEN 'lend' THEN '借出' WHEN 'external_receipt' THEN '单边收款' ELSE '转账' END ELSE COALESCE(c.name,'') END AS title,
 COALESCE(t.note,'') AS note,
 CASE WHEN m.leg='transfer_in' THEN COALESCE(af.name,'') ELSE COALESCE(at.name,'') END AS counterparty,
  CASE WHEN t.kind='transfer' THEN COALESCE(d.purpose,'transfer') ELSE COALESCE(c.icon_key,'other') END AS icon_key,
  '' AS project_id,0 AS balance_preserved,${RECONCILE_COLUMNS}
  FROM account_movements m JOIN v_posted_transactions t ON t.id=m.transaction_id
 LEFT JOIN v_historical_categories c ON c.id=t.category_id
 LEFT JOIN v_transfer_details d ON d.transaction_id=t.id
 LEFT JOIN accounts af ON af.id=d.from_account_id LEFT JOIN accounts at ON at.id=d.to_account_id` +
 RECONCILE_TX_JOIN + `
 WHERE m.account_id=? AND t.include_in_assets=1 AND t.balance_mode='apply'
 AND m.leg IN ('expense','income','transfer_out','transfer_in')`;

const PRESERVED_IMPORTS = `SELECT CAST(m.id AS TEXT) AS id,m.occurred_at_ms AS sort_ms,t.occurred_local_date AS local_date,
 t.occurred_offset_minutes AS offset_minutes,
 CASE m.leg WHEN 'transfer_in' THEN 'transfer_in' WHEN 'income' THEN 'income' WHEN 'transfer_out' THEN 'transfer_out' ELSE 'expense' END AS kind,
 CAST(m.delta_minor AS TEXT) AS delta_minor,COALESCE(t.id,'') AS transaction_id,
 CASE WHEN t.kind='transfer' THEN CASE d.purpose WHEN 'credit_repayment' THEN '信用卡还款' WHEN 'loan_repayment' THEN '借款还款'
   WHEN 'topup' THEN '充值' WHEN 'withdrawal' THEN '提现' WHEN 'borrow' THEN '借入' WHEN 'lend' THEN '借出' WHEN 'external_receipt' THEN '单边收款' ELSE '转账' END ELSE COALESCE(c.name,'') END AS title,
 COALESCE(t.note,'') AS note,
 CASE WHEN m.leg='transfer_in' THEN COALESCE(af.name,'') ELSE COALESCE(at.name,'') END AS counterparty,
  CASE WHEN t.kind='transfer' THEN COALESCE(d.purpose,'transfer') ELSE COALESCE(c.icon_key,'other') END AS icon_key,
  '' AS project_id,1 AS balance_preserved,${RECONCILE_COLUMNS}
  FROM account_movements m JOIN v_posted_transactions t ON t.id=m.transaction_id
 LEFT JOIN v_historical_categories c ON c.id=t.category_id
 LEFT JOIN v_transfer_details d ON d.transaction_id=t.id
 LEFT JOIN accounts af ON af.id=d.from_account_id LEFT JOIN accounts at ON at.id=d.to_account_id` +
 RECONCILE_TX_JOIN + `
 WHERE m.account_id=? AND t.include_in_assets=1 AND t.balance_mode='preserve' AND t.import_batch_id IS NOT NULL
 AND m.leg IN ('expense','income','transfer_out','transfer_in')`;

const RECOVERIES = `SELECT r.id AS id,r.occurred_at_ms AS sort_ms,r.local_date AS local_date,r.offset_minutes AS offset_minutes,
 CASE r.kind WHEN 'refund' THEN 'recovery_refund' ELSE 'recovery_reimbursement' END AS kind,
 CAST(r.account_minor AS TEXT) AS delta_minor,COALESCE(r.transaction_id,'') AS transaction_id,
  COALESCE(c.name,'') AS title,COALESCE(r.note,'') AS note,'' AS counterparty,COALESCE(c.icon_key,'other') AS icon_key,
  '' AS project_id,0 AS balance_preserved,${RECONCILE_COLUMNS}
  FROM v_expense_recoveries r LEFT JOIN v_historical_categories c ON c.id=r.category_id
 LEFT JOIN account_reconciliations rc ON rc.source_kind='recovery' AND rc.recovery_id=r.id
  AND rc.deleted_at_ms IS NULL
 WHERE r.account_id=? AND r.balance_mode='apply'`;

const PREPAID = `SELECT e.id AS id,e.occurred_at_ms AS sort_ms,e.local_date AS local_date,e.offset_minutes AS offset_minutes,
 CASE e.kind WHEN 'refund' THEN 'prepaid_refund' ELSE 'prepaid_fund' END AS kind,
 CAST(CASE WHEN e.kind='refund' THEN e.cash_minor ELSE -e.cash_minor END AS TEXT) AS delta_minor,'' AS transaction_id,
  COALESCE(p.name,'') AS title,COALESCE(e.note,'') AS note,'' AS counterparty,'receipt' AS icon_key,
  e.project_id AS project_id,0 AS balance_preserved,${RECONCILE_COLUMNS}
  FROM v_prepaid_events e JOIN v_prepaid_balances p ON p.id=e.project_id
 LEFT JOIN account_reconciliations rc ON rc.source_kind='prepaid' AND rc.prepaid_event_id=e.id
  AND rc.deleted_at_ms IS NULL
 WHERE e.account_id=? AND e.kind IN ('fund','refund')`;

const ADJUSTMENTS = `SELECT a.id AS id,a.occurred_at_ms AS sort_ms,date(a.occurred_at_ms/1000,'unixepoch','localtime') AS local_date,0 AS offset_minutes,
  CASE a.kind WHEN 'opening' THEN 'adjustment_opening' ELSE 'adjustment_calibration' END AS kind,
  CAST(a.delta_minor AS TEXT) AS delta_minor,'' AS transaction_id,
   COALESCE(a.reason,'') AS title,'' AS note,'' AS counterparty,'sliders' AS icon_key,
   '' AS project_id,0 AS balance_preserved,'none' AS reconcile_status,'' AS bank_posted_date,'' AS reconciliation_id
   FROM balance_adjustments a WHERE a.account_id=? AND a.posting_state='posted'`;

const SETTLEMENTS = `SELECT s.id AS id,s.occurred_at_ms AS sort_ms,s.local_date AS local_date,0 AS offset_minutes,
  CASE s.direction WHEN 'received' THEN 'share_received' ELSE 'share_returned' END AS kind,
  CAST(CASE WHEN s.direction='received' THEN s.amount_minor ELSE -s.amount_minor END AS TEXT) AS delta_minor,
  COALESCE(s.transaction_id,'') AS transaction_id,
  COALESCE(m.name,'') AS title,COALESCE(s.note,'') AS note,'' AS counterparty,'transfer' AS icon_key,
   '' AS project_id,0 AS balance_preserved,'none' AS reconcile_status,'' AS bank_posted_date,'' AS reconciliation_id
   FROM expense_share_settlements s LEFT JOIN expense_share_members m ON m.id=s.member_id
  WHERE s.account_id=? AND s.deleted_at_ms IS NULL`;

export class RdbAccountStatement {
  static async page(db: relationalStore.RdbStore, query: AccountStatementQuery,
    cursor: AccountStatementCursor | undefined = undefined): Promise<AccountStatementPage> {
    try {
      if (!query.accountId ||
        (query.startDate !== '' && !/^\d{4}-\d{2}-\d{2}$/.test(query.startDate)) ||
        (query.endDateExclusive !== '' && !/^\d{4}-\d{2}-\d{2}$/.test(query.endDateExclusive)) ||
        (query.startDate && query.endDateExclusive && query.startDate >= query.endDateExclusive) ||
        (query.reconcileStatus !== 'all' && query.reconcileStatus !== 'unreconciled' &&
          query.reconcileStatus !== 'reconciled') ||
        (query.dateKind !== 'transaction' && query.dateKind !== 'bank') ||
        (cursor !== undefined && (!Number.isSafeInteger(cursor.occurredAtMs) || !cursor.id))) {
        throw new Error('INVALID_ACCOUNT_STATEMENT_QUERY');
      }
      // 运行余额必须在日期过滤之前累计，才能包含区间之外更早的历史变动；
      // 保留余额的导入记录只展示，不计入累计余额。
      const cte = 'WITH entries AS (' + TRANSACTIONS + ' UNION ALL ' + RECOVERIES + ' UNION ALL ' +
        PREPAID + ' UNION ALL ' + ADJUSTMENTS + ' UNION ALL ' + PRESERVED_IMPORTS + ' UNION ALL ' +
        SETTLEMENTS + '),running AS (SELECT entries.*,' +
        'SUM(CASE WHEN balance_preserved=0 THEN CAST(delta_minor AS INTEGER) ELSE 0 END)' +
        ' OVER (ORDER BY sort_ms ASC,id ASC ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)' +
        ' AS balance_after FROM entries) ';
      const args: relationalStore.ValueType[] = [query.accountId, query.accountId, query.accountId,
        query.accountId, query.accountId, query.accountId];
      let where = ' WHERE 1=1';
      if (query.dateKind === 'bank') {
        // 银行入账日口径：限定任一边界时只显示已提供入账日的记录；完全不限时保持完整时间线。
        if (query.startDate || query.endDateExclusive) {
          where += " AND bank_posted_date<>''";
          if (query.startDate) { where += ' AND bank_posted_date>=?'; args.push(query.startDate); }
          if (query.endDateExclusive) { where += ' AND bank_posted_date<?'; args.push(query.endDateExclusive); }
        }
      } else {
        if (query.startDate) { where += ' AND local_date>=?'; args.push(query.startDate); }
        if (query.endDateExclusive) { where += ' AND local_date<?'; args.push(query.endDateExclusive); }
      }
      if (query.reconcileStatus === 'reconciled') {
        where += " AND reconcile_status='reconciled'";
      } else if (query.reconcileStatus === 'unreconciled') {
        where += " AND (reconcile_status IS NULL OR reconcile_status<>'reconciled')";
      }

      const totals: AccountStatementTotals = { inflowMinor: '0', outflowMinor: '0' };
      if (cursor === undefined) {
        const sumRows = await db.querySql(cte +
          'SELECT CAST(COALESCE(SUM(CASE WHEN balance_preserved=0 AND CAST(delta_minor AS INTEGER)>0 THEN CAST(delta_minor AS INTEGER) ELSE 0 END),0) AS TEXT),' +
          'CAST(COALESCE(SUM(CASE WHEN balance_preserved=0 AND CAST(delta_minor AS INTEGER)<0 THEN -CAST(delta_minor AS INTEGER) ELSE 0 END),0) AS TEXT)' +
          ' FROM entries' + where, args);
        try {
          if (sumRows.goToFirstRow()) {
            totals.inflowMinor = sumRows.getString(0);
            totals.outflowMinor = sumRows.getString(1);
          }
        } finally { sumRows.close(); }
      }

      const pageArgs = args.slice();
      let after = '';
      if (cursor !== undefined) {
        after = ' AND (running.sort_ms<? OR (running.sort_ms=? AND running.id<?))';
        pageArgs.push(cursor.occurredAtMs, cursor.occurredAtMs, cursor.id);
      }
      const items: AccountStatementItem[] = [];
      const rows = await db.querySql(cte + 'SELECT running.id,running.sort_ms,running.local_date,running.offset_minutes,running.kind,running.delta_minor,running.transaction_id,' +
        'running.title,running.note,running.counterparty,running.icon_key,running.project_id,' +
        'CAST(running.balance_after AS TEXT),running.balance_preserved,running.reconcile_status,running.bank_posted_date,running.reconciliation_id,' +
        'COALESCE(txbook.book_id,\'\') FROM running LEFT JOIN (SELECT id,book_id FROM transactions) txbook ON txbook.id=running.transaction_id' +
        where + after + ' ORDER BY running.sort_ms DESC,running.id DESC LIMIT 51', pageArgs);
      try {
        while (rows.goToNextRow()) {
          items.push({
            id: rows.getString(0), occurredAtMs: rows.getLong(1), date: rows.getString(2), offsetMinutes: rows.getLong(3),
            kind: rows.getString(4) as AccountStatementKind, deltaMinor: rows.getString(5), transactionId: rows.getString(6),
            title: rows.getString(7), note: rows.getString(8), counterparty: rows.getString(9), iconKey: rows.getString(10),
            projectId: rows.getString(11), balanceAfterMinor: rows.getString(12), balancePreserved: rows.getLong(13) === 1,
            reconcileStatus: (rows.getString(14) === null ? 'none' : rows.getString(14) as AccountReconcileStatus),
            bankPostedDate: rows.getString(15) === null ? '' : rows.getString(15),
            reconciliationId: rows.getString(16) === null ? '' : rows.getString(16),
            transactionBookId: rows.getString(17) === null ? '' : rows.getString(17)
          });
        }
      } finally { rows.close(); }

      const hasMore = items.length > 50;
      if (hasMore) { items.pop(); }
      const result: AccountStatementPage = { items: items, totals: totals, hasMore: hasMore };
      const last = items[items.length - 1];
      if (hasMore && last !== undefined) { result.nextCursor = { occurredAtMs: last.occurredAtMs, id: last.id }; }
      return result;
    } catch (error) {
      Diag.error('RdbAccountStatement.page', error);
      throw error as Error;
    }
  }

  /** All distinct real transaction IDs in the current account-statement filter, without pagination. */
  static async transactionIds(db: relationalStore.RdbStore, query: AccountStatementQuery, bookId: string): Promise<string[]> {
    try {
      if (!query.accountId || bookId.trim().length === 0 ||
        (query.startDate !== '' && !/^\d{4}-\d{2}-\d{2}$/.test(query.startDate)) ||
        (query.endDateExclusive !== '' && !/^\d{4}-\d{2}-\d{2}$/.test(query.endDateExclusive)) ||
        (query.startDate && query.endDateExclusive && query.startDate >= query.endDateExclusive) ||
        (query.reconcileStatus !== 'all' && query.reconcileStatus !== 'unreconciled' &&
          query.reconcileStatus !== 'reconciled') ||
        (query.dateKind !== 'transaction' && query.dateKind !== 'bank')) {
        throw new Error('INVALID_ACCOUNT_STATEMENT_QUERY');
      }
      const cte = 'WITH entries AS (' + TRANSACTIONS + ' UNION ALL ' + RECOVERIES + ' UNION ALL ' +
        PREPAID + ' UNION ALL ' + ADJUSTMENTS + ' UNION ALL ' + PRESERVED_IMPORTS + ' UNION ALL ' +
        SETTLEMENTS + ') ';
      const args: relationalStore.ValueType[] = [query.accountId, query.accountId, query.accountId,
        query.accountId, query.accountId, query.accountId, bookId];
      let where = " WHERE entries.transaction_id<>'' AND entries.kind IN ('expense','income','transfer_out','transfer_in') AND txbook.book_id=?";
      if (query.dateKind === 'bank') {
        if (query.startDate || query.endDateExclusive) {
          where += " AND entries.bank_posted_date<>''";
          if (query.startDate) { where += ' AND entries.bank_posted_date>=?'; args.push(query.startDate); }
          if (query.endDateExclusive) { where += ' AND entries.bank_posted_date<?'; args.push(query.endDateExclusive); }
        }
      } else {
        if (query.startDate) { where += ' AND entries.local_date>=?'; args.push(query.startDate); }
        if (query.endDateExclusive) { where += ' AND entries.local_date<?'; args.push(query.endDateExclusive); }
      }
      if (query.reconcileStatus === 'reconciled') {
        where += " AND entries.reconcile_status='reconciled'";
      } else if (query.reconcileStatus === 'unreconciled') {
        where += " AND (entries.reconcile_status IS NULL OR entries.reconcile_status<>'reconciled')";
      }
      const rows = await db.querySql(cte + 'SELECT DISTINCT entries.transaction_id FROM entries ' +
        'JOIN (SELECT id,book_id FROM transactions) txbook ON txbook.id=entries.transaction_id' + where, args);
      const result: string[] = [];
      try { while (rows.goToNextRow()) { result.push(rows.getString(0)); } } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbAccountStatement.transactionIds', error);
      throw error as Error;
    }
  }
}
