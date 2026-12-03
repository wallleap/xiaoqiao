import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { ExpenseLineInput, ExpenseLineView, RecoveryLineAllocationInput, RecoveryLineAllocationView } from '../../domain/model/ExpenseLine';
import { allocateRecoveryBookParts } from '../../domain/model/RecoveryAllocation';
import { SeedNames } from '../../utils/SeedNames';
import { Diag } from '../Diag';

/** 拆分支出某条明细行的可分配状态：原币/本位币剩余额由存活回款分配决定。 */
export interface ExpenseLineStateRow {
  id: string;
  amountMinor: bigint;
  bookMinor: bigint;
  sortOrder: number;
  allocatedAmountMinor: bigint;
  allocatedBookMinor: bigint;
}

/** 分类明细行与回款分配的表内读写；调用方持有 RdbSession 写事务。 */
export class RdbExpenseLines {
  /** 写事务末尾的跨行封口：回款分配须完整且不越行，已拆分支出行合计须等于父交易。 */
  static async seal(db: relationalStore.RdbStore): Promise<void> {
    try {
      await db.executeSql('INSERT INTO expense_line_check(id) VALUES(1)');
    } catch (error) {
      Diag.error('RdbExpenseLines.seal', error);
      throw error as Error;
    }
  }

  /** 按数组顺序整套插入明细行，返回新生成行 ID（与入参同序）；调用前保证父交易存在且未过账或处于 draft。 */
  static async insertLines(db: relationalStore.RdbStore, transactionId: string, bookId: string,
    lines: ExpenseLineInput[], now: number): Promise<string[]> {
    try {
      const ids: string[] = [];
      for (let index = 0; index < lines.length; index++) {
        const id = util.generateRandomUUID();
        ids.push(id);
        await db.insert('expense_category_lines', {
          id: id, transaction_id: transactionId, book_id: bookId,
          category_id: lines[index].categoryId, amount_minor: Number(lines[index].amountMinor),
          book_minor: Number(lines[index].bookMinor), sort_order: index, note: lines[index].note || '',
          created_at_ms: now, updated_at_ms: now
        });
      }
      return ids;
    } catch (error) {
      Diag.error('RdbExpenseLines.insertLines', error);
      throw error as Error;
    }
  }

  /** 整套替换明细行：先删旧行（有存活回款时被触发器拒绝），再按序插入新行，返回新行 ID。 */
  static async replaceLines(db: relationalStore.RdbStore, transactionId: string, bookId: string,
    lines: ExpenseLineInput[], now: number): Promise<string[]> {
    try {
      await db.delete(new relationalStore.RdbPredicates('expense_category_lines').equalTo('transaction_id', transactionId));
      return await RdbExpenseLines.insertLines(db, transactionId, bookId, lines, now);
    } catch (error) {
      Diag.error('RdbExpenseLines.replaceLines', error);
      throw error as Error;
    }
  }

  /** 读取统一费用贡献视图：显式行＋旧账隐式单行（id 为空字符串）。 */
  static async readLines(db: relationalStore.RdbStore, transactionId: string): Promise<ExpenseLineView[]> {
    try {
      const rows = await db.querySql("SELECT COALESCE(fl.line_id,''),fl.category_id,COALESCE(c.name,'')," +
        "CAST(fl.amount_minor AS TEXT),CAST(fl.book_minor AS TEXT),COALESCE(fl.note,''),fl.sort_order," +
        "CAST(COALESCE((SELECT SUM(a.amount_minor) FROM expense_recovery_allocations a JOIN expense_recoveries r" +
        " ON r.id=a.recovery_id AND r.deleted_at_ms IS NULL WHERE a.line_id=fl.line_id),0) AS TEXT) " +
        'FROM v_expense_flow_lines fl LEFT JOIN v_historical_categories c ON c.id=fl.category_id ' +
        'WHERE fl.transaction_id=? ORDER BY fl.sort_order,fl.category_id', [transactionId]);
      const result: ExpenseLineView[] = [];
      try {
        while (rows.goToNextRow()) {
          result.push({ id: rows.getString(0), categoryId: rows.getString(1), categoryName: SeedNames.category(rows.getString(2)),
            amountMinor: rows.getString(3), bookMinor: rows.getString(4), refundedMinor: rows.getString(7),
            note: rows.getString(5), sortOrder: rows.getLong(6) });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbExpenseLines.readLines', error);
      throw error as Error;
    }
  }

  /** 读取显式明细行的可分配状态（不含旧账隐式行）；excludeRecoveryId 用于编辑回款时排除自身旧分配。 */
  static async loadLineStates(db: relationalStore.RdbStore, transactionId: string,
    excludeRecoveryId: string = ''): Promise<ExpenseLineStateRow[]> {
    try {
      const excluded = excludeRecoveryId.length > 0;
      const rows = await db.querySql("SELECT l.id,CAST(l.amount_minor AS TEXT),CAST(l.book_minor AS TEXT),l.sort_order," +
        "CAST(COALESCE((SELECT SUM(a.amount_minor) FROM expense_recovery_allocations a JOIN expense_recoveries r" +
        " ON r.id=a.recovery_id AND r.deleted_at_ms IS NULL" + (excluded ? ' AND r.id<>?' : '') +
        " WHERE a.line_id=l.id),0) AS TEXT)," +
        "CAST(COALESCE((SELECT SUM(a.book_minor) FROM expense_recovery_allocations a JOIN expense_recoveries r" +
        " ON r.id=a.recovery_id AND r.deleted_at_ms IS NULL" + (excluded ? ' AND r.id<>?' : '') +
        " WHERE a.line_id=l.id),0) AS TEXT) " +
        'FROM expense_category_lines l WHERE l.transaction_id=? ORDER BY l.sort_order,l.id',
        excluded ? [excludeRecoveryId, excludeRecoveryId, transactionId] : [transactionId]);
      const result: ExpenseLineStateRow[] = [];
      try {
        while (rows.goToNextRow()) {
          result.push({ id: rows.getString(0), amountMinor: BigInt(rows.getString(1)), bookMinor: BigInt(rows.getString(2)),
            sortOrder: rows.getLong(3), allocatedAmountMinor: BigInt(rows.getString(4)), allocatedBookMinor: BigInt(rows.getString(5)) });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbExpenseLines.loadLineStates', error);
      throw error as Error;
    }
  }

  /** 按剩余可退比例预填回款分配：先按比例取整，余数沿排序补偿，保证两列合计精确等于回款。 */
  static defaultAllocations(states: ExpenseLineStateRow[], amount: bigint, bookAmount: bigint):
    RecoveryLineAllocationInput[] {
    const allocations: RecoveryLineAllocationInput[] = [];
    if (states.length === 0) { throw new Error('INVALID_RECOVERY_ALLOCATION'); }
    const remaining = states.map((state: ExpenseLineStateRow): bigint => state.amountMinor - state.allocatedAmountMinor);
    const bookRemaining = states.map((state: ExpenseLineStateRow): bigint => state.bookMinor - state.allocatedBookMinor);
    const totalRemaining = remaining.reduce((sum: bigint, value: bigint): bigint => sum + value, BigInt(0));
    if (amount <= BigInt(0) || totalRemaining < amount) { throw new Error('ALLOCATION_EXCEEDS_LINE'); }
    let previousTarget = BigInt(0);
    let cumulative = BigInt(0);
    const parts: bigint[] = [];
    for (const capacity of remaining) {
      cumulative += capacity;
      const target = RdbExpenseLines.divideRounded(amount * cumulative, totalRemaining);
      parts.push(target - previousTarget);
      previousTarget = target;
    }
    const books = allocateRecoveryBookParts(parts, remaining, bookRemaining, amount, bookAmount);
    if (books === undefined) { throw new Error('RECOVERY_ALLOCATION_CONFLICT'); }
    for (let i = 0; i < states.length; i++) {
      if (parts[i] > BigInt(0)) {
        allocations.push({ lineId: states[i].id, amountMinor: parts[i].toString(), bookMinor: books[i].toString() });
      }
    }
    return allocations;
  }

  private static divideRounded(numerator: bigint, denominator: bigint): bigint {
    if (denominator === BigInt(0)) { return BigInt(0); }
    return numerator / denominator + (numerator % denominator * BigInt(2) >= denominator ? BigInt(1) : BigInt(0));
  }

  /** 插入回款到明细行的分配；触发器逐行拦截越界，完整性和合计由 seal 封口。 */
  static async insertAllocations(db: relationalStore.RdbStore, recoveryId: string, bookId: string,
    allocations: RecoveryLineAllocationInput[], now: number): Promise<void> {
    try {
      for (const allocation of allocations) {
        await db.insert('expense_recovery_allocations', {
          id: util.generateRandomUUID(), recovery_id: recoveryId, line_id: allocation.lineId,
          book_id: bookId, amount_minor: Number(allocation.amountMinor), book_minor: Number(allocation.bookMinor),
          created_at_ms: now
        });
      }
    } catch (error) {
      Diag.error('RdbExpenseLines.insertAllocations', error);
      throw error as Error;
    }
  }

  static async deleteAllocations(db: relationalStore.RdbStore, recoveryId: string): Promise<void> {
    try {
      await db.delete(new relationalStore.RdbPredicates('expense_recovery_allocations').equalTo('recovery_id', recoveryId));
    } catch (error) {
      Diag.error('RdbExpenseLines.deleteAllocations', error);
      throw error as Error;
    }
  }

  /** 读取一笔交易全部回款的行分配（含分类名），供小票回看。 */
  static async loadAllocationsByTransaction(db: relationalStore.RdbStore, transactionId: string):
    Promise<Map<string, RecoveryLineAllocationView[]>> {
    try {
      const rows = await db.querySql("SELECT a.recovery_id,a.line_id,CAST(a.amount_minor AS TEXT),CAST(a.book_minor AS TEXT)," +
        "l.category_id,COALESCE(c.name,'') FROM expense_recovery_allocations a JOIN expense_recoveries r ON r.id=a.recovery_id " +
        'JOIN expense_category_lines l ON l.id=a.line_id LEFT JOIN v_historical_categories c ON c.id=l.category_id ' +
        'WHERE r.transaction_id=? ORDER BY l.sort_order,l.id', [transactionId]);
      const result: Map<string, RecoveryLineAllocationView[]> = new Map();
      try {
        while (rows.goToNextRow()) {
          const recoveryId = rows.getString(0);
          let list = result.get(recoveryId);
          if (list === undefined) { list = []; result.set(recoveryId, list); }
          list.push({ lineId: rows.getString(1), categoryId: rows.getString(4),
            categoryName: SeedNames.category(rows.getString(5)), amountMinor: rows.getString(2), bookMinor: rows.getString(3) });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbExpenseLines.loadAllocationsByTransaction', error);
      throw error as Error;
    }
  }
}
