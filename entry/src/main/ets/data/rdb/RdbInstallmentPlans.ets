import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import {
  InstallmentAccountPlanView, InstallmentAllocationView, InstallmentPeriodSlice,
  InstallmentPeriodView, InstallmentPlanInput, InstallmentPlanState, InstallmentPlanView,
  InstallmentRepaymentCandidate, buildInstallmentPeriods, installmentDueDateAt,
  toInstallmentFeeMode, toInstallmentPlanState, toInstallmentPlanStatus, validateInstallmentPlan
} from '../../domain/model/InstallmentPlan';
import { Diag } from '../Diag';

/** 分配写入行（insertAllocations 入参）：把还款本金的一部分绑定到指定期次。 */
export interface InstallmentAllocationEntry {
  periodId: string;
  amountMinor: string;
  note: string;
}

/** 提前结清预览的未还清期次聚合（工作区再并入计划级待还本金）。 */
export interface InstallmentOpenPeriodStats {
  openPeriodCount: number;
  openPlannedFeeMinor: string;
  nextDueLocalDate: string;
}

const MINOR_PATTERN: RegExp = /^\d+$/;
const MAX_MINOR: bigint = BigInt('9007199254740991');

function parsePositiveMinor(text: string): bigint {
  if (!MINOR_PATTERN.test(text)) { throw new Error('INVALID_INSTALLMENT_ALLOCATION'); }
  const value = BigInt(text);
  if (value <= BigInt(0) || value > MAX_MINOR) { throw new Error('INVALID_INSTALLMENT_ALLOCATION'); }
  return value;
}

/** 分期计划、期次与还款分配的表内读写；调用方持有 RdbSession 写事务。 */
export class RdbInstallmentPlans {
  /** 写事务末尾的跨行封口：启用计划的期次须完整重建计划本金与期数。 */
  static async seal(db: relationalStore.RdbStore): Promise<void> {
    try {
      await db.executeSql('INSERT INTO installment_check(id) VALUES(1)');
    } catch (error) {
      Diag.error('RdbInstallmentPlans.seal', error);
      throw error as Error;
    }
  }

  /** 新建计划并物化全部期次；返回计划 ID。来源/账户/本金上限由触发器守卫。 */
  static async insertPlan(db: relationalStore.RdbStore, bookId: string, input: InstallmentPlanInput,
    now: number): Promise<string> {
    try {
      const plan = validateInstallmentPlan(input);
      const slices = buildInstallmentPeriods(plan);
      const id = util.generateRandomUUID();
      await db.insert('installment_plans', {
        id: id, book_id: bookId, source_transaction_id: plan.sourceTransactionId,
        account_id: plan.accountId, currency_id: plan.currencyId,
        principal_minor: Number(plan.principalMinor), total_periods: plan.totalPeriods,
        first_due_local_date: plan.firstDueLocalDate, fee_mode: plan.feeMode,
        fee_minor: plan.feeMode === 'none' || plan.feeMode === 'manual' ? null : Number(plan.feeMinor),
        status: 'active', closed_at_ms: null, adjustment_note: plan.adjustmentNote,
        created_at_ms: now, updated_at_ms: now
      });
      for (const slice of slices) {
        await RdbInstallmentPlans.insertPeriodRow(db, bookId, id, slice, now);
      }
      return id;
    } catch (error) {
      Diag.error('RdbInstallmentPlans.insertPlan', error);
      throw error as Error;
    }
  }

  private static async insertPeriodRow(db: relationalStore.RdbStore, bookId: string, planId: string,
    slice: InstallmentPeriodSlice, now: number): Promise<void> {
    try {
      await db.insert('installment_periods', {
        id: util.generateRandomUUID(), plan_id: planId, book_id: bookId,
        period_index: slice.periodIndex, due_local_date: slice.dueLocalDate,
        principal_minor: Number(slice.principalMinor), planned_fee_minor: Number(slice.plannedFeeMinor),
        created_at_ms: now, updated_at_ms: now
      });
    } catch (error) {
      Diag.error('RdbInstallmentPlans.insertPeriodRow', error);
      throw error as Error;
    }
  }

  /**
   * 银行调整：改写本金/期数/首期日/手续费并记录原因；已分配期次原样保留，
   * 未分配期次删除后按剩余本金与空余期序重建（余数仍按固定顺序落到最前）。
   */
  static async updatePlan(db: relationalStore.RdbStore, planId: string, input: InstallmentPlanInput,
    now: number): Promise<void> {
    try {
      const plan = validateInstallmentPlan(input);
      const state = await db.querySql(
        "SELECT book_id,revision FROM installment_plans WHERE id=? AND deleted_at_ms IS NULL AND status='active'",
        [planId]);
      let bookId: string;
      let revision: number;
      try {
        if (!state.goToFirstRow()) { throw new Error('INSTALLMENT_PLAN_CLOSED'); }
        bookId = state.getString(0);
        revision = state.getLong(1);
      } finally { state.close(); }
      const kept = await db.querySql(
        "SELECT period_index,CAST(principal_minor AS TEXT) FROM installment_periods WHERE plan_id=? " +
        'AND EXISTS(SELECT 1 FROM installment_payment_allocations a WHERE a.period_id=installment_periods.id) ' +
        'ORDER BY period_index', [planId]);
      const keptIndices: number[] = [];
      let keptPrincipal = BigInt(0);
      try {
        while (kept.goToNextRow()) {
          const index = kept.getLong(0);
          keptIndices.push(index);
          keptPrincipal += BigInt(kept.getString(1));
        }
      } finally { kept.close(); }
      const principal = BigInt(plan.principalMinor);
      let maxKeptIndex = 0;
      for (const index of keptIndices) { if (index > maxKeptIndex) { maxKeptIndex = index; } }
      if (keptIndices.length > plan.totalPeriods || maxKeptIndex > plan.totalPeriods ||
        keptPrincipal > principal) { throw new Error('INVALID_INSTALLMENT_ADJUSTMENT'); }
      const remainingPrincipal = principal - keptPrincipal;
      const remainingCount = plan.totalPeriods - keptIndices.length;
      if (remainingCount === 0) {
        if (remainingPrincipal !== BigInt(0)) { throw new Error('INVALID_INSTALLMENT_ADJUSTMENT'); }
      } else if (remainingPrincipal < BigInt(remainingCount)) { throw new Error('INVALID_INSTALLMENT_ADJUSTMENT'); }
      const changed = await db.update({
        principal_minor: Number(plan.principalMinor), total_periods: plan.totalPeriods,
        first_due_local_date: plan.firstDueLocalDate, fee_mode: plan.feeMode,
        fee_minor: plan.feeMode === 'none' || plan.feeMode === 'manual' ? null : Number(plan.feeMinor),
        adjustment_note: plan.adjustmentNote, revision: revision + 1, updated_at_ms: now
      }, new relationalStore.RdbPredicates('installment_plans').equalTo('id', planId)
        .isNull('deleted_at_ms').equalTo('status', 'active').equalTo('revision', revision));
      if (changed !== 1) { throw new Error('INSTALLMENT_PLAN_CLOSED'); }
      await db.executeSql('DELETE FROM installment_periods WHERE plan_id=? ' +
        'AND NOT EXISTS(SELECT 1 FROM installment_payment_allocations a WHERE a.period_id=installment_periods.id)',
        [planId]);
      if (remainingCount > 0) {
        const freeIndices: number[] = [];
        for (let index = 1; index <= plan.totalPeriods; index++) {
          if (!keptIndices.includes(index)) { freeIndices.push(index); }
        }
        const base = remainingPrincipal / BigInt(remainingCount);
        const remainder = Number(remainingPrincipal % BigInt(remainingCount));
        for (let slot = 0; slot < freeIndices.length; slot++) {
          const periodIndex = freeIndices[slot];
          const slicePrincipal = base + (slot < remainder ? BigInt(1) : BigInt(0));
          let plannedFee = BigInt(0);
          if (plan.feeMode === 'per_period') {
            plannedFee = BigInt(plan.feeMinor);
          } else if (plan.feeMode === 'one_time' && periodIndex === 1) {
            plannedFee = BigInt(plan.feeMinor);
          }
          await RdbInstallmentPlans.insertPeriodRow(db, bookId, planId, {
            periodIndex: periodIndex, dueLocalDate: installmentDueDateAt(plan.firstDueLocalDate, periodIndex),
            principalMinor: slicePrincipal.toString(), plannedFeeMinor: plannedFee.toString()
          }, now);
        }
      }
    } catch (error) {
      Diag.error('RdbInstallmentPlans.updatePlan', error);
      throw error as Error;
    }
  }

  /** 软删除计划：仅无分配历史的计划可删（有关联还款时触发器拒绝）。 */
  static async softDeletePlan(db: relationalStore.RdbStore, planId: string, now: number): Promise<void> {
    try {
      const state = await db.querySql(
        'SELECT revision FROM installment_plans WHERE id=? AND deleted_at_ms IS NULL', [planId]);
      let revision: number;
      try {
        if (!state.goToFirstRow()) { throw new Error('INSTALLMENT_PLAN_NOT_FOUND'); }
        revision = state.getLong(0);
      } finally { state.close(); }
      const linked = await db.querySql(
        'SELECT 1 FROM installment_payment_allocations WHERE plan_id=? LIMIT 1', [planId]);
      try {
        if (linked.goToFirstRow()) { throw new Error('INSTALLMENT_PLAN_HAS_PAYMENTS'); }
      } finally { linked.close(); }
      const changed = await db.update({ deleted_at_ms: now, updated_at_ms: now, revision: revision + 1 },
        new relationalStore.RdbPredicates('installment_plans').equalTo('id', planId)
          .isNull('deleted_at_ms').equalTo('revision', revision));
      if (changed !== 1) { throw new Error('INSTALLMENT_PLAN_CHANGED'); }
    } catch (error) {
      Diag.error('RdbInstallmentPlans.softDeletePlan', error);
      throw error as Error;
    }
  }

  /** 手填模式改写单期计划手续费（仅预览；计划启用时可改，0 表示清空）。 */
  static async setPeriodPlannedFee(db: relationalStore.RdbStore, periodId: string,
    feeMinor: string, now: number): Promise<number> {
    try {
      const fee = feeMinor.trim();
      const value = fee.length === 0 ? BigInt(0) : parsePositiveMinor(fee);
      const state = await db.querySql(
        'SELECT revision FROM installment_periods WHERE id=? AND deleted_at_ms IS NULL', [periodId]);
      let revision: number;
      try {
        if (!state.goToFirstRow()) { throw new Error('INSTALLMENT_PERIOD_NOT_FOUND'); }
        revision = state.getLong(0);
      } finally { state.close(); }
      return await db.update({ planned_fee_minor: Number(value), updated_at_ms: now,
        revision: revision + 1 },
        new relationalStore.RdbPredicates('installment_periods').equalTo('id', periodId)
          .isNull('deleted_at_ms').equalTo('revision', revision));
    } catch (error) {
      Diag.error('RdbInstallmentPlans.setPeriodPlannedFee', error);
      throw error as Error;
    }
  }

  /**
   * 绑定还款分配：operationId 稳定识别整批写入（行内为 #序号），重试幂等跳过；
   * 容量（期次/还款两向）由触发器守卫并透传错误码。
   */
  static async insertAllocations(db: relationalStore.RdbStore, bookId: string,
    repaymentTransactionId: string, entries: InstallmentAllocationEntry[],
    operationId: string, now: number): Promise<void> {
    try {
      const opId = operationId.trim();
      if (opId.length === 0 || opId.length > 60 || entries.length === 0 ||
        entries.length > 120) { throw new Error('INVALID_INSTALLMENT_ALLOCATION'); }
      const duplicate = await db.querySql(
        'SELECT 1 FROM installment_payment_allocations WHERE operation_id=? LIMIT 1', [opId + '#0']);
      try {
        if (duplicate.goToFirstRow()) { return; }
      } finally { duplicate.close(); }
      const transactionId = repaymentTransactionId.trim();
      if (transactionId.length === 0 || transactionId.length > 64) {
        throw new Error('INVALID_INSTALLMENT_ALLOCATION');
      }
      for (let index = 0; index < entries.length; index++) {
        const periodId = entries[index].periodId.trim();
        const note = entries[index].note.trim();
        if (periodId.length === 0 || periodId.length > 64 || note.length > 200) {
          throw new Error('INVALID_INSTALLMENT_ALLOCATION');
        }
        const amount = parsePositiveMinor(entries[index].amountMinor);
        const period = await db.querySql(
          'SELECT plan_id,book_id FROM installment_periods WHERE id=? AND deleted_at_ms IS NULL', [periodId]);
        let planId: string;
        try {
          if (!period.goToFirstRow()) { throw new Error('INSTALLMENT_PERIOD_NOT_FOUND'); }
          if (period.getString(1) !== bookId) { throw new Error('LEDGER_BOOK_CHANGED'); }
          planId = period.getString(0);
        } finally { period.close(); }
        await db.insert('installment_payment_allocations', {
          id: util.generateRandomUUID(), plan_id: planId, period_id: periodId, book_id: bookId,
          repayment_transaction_id: transactionId, allocated_principal_minor: Number(amount),
          operation_id: opId + '#' + index, note: note, created_at_ms: now
        });
      }
    } catch (error) {
      Diag.error('RdbInstallmentPlans.insertAllocations', error);
      throw error as Error;
    }
  }

  /** 撤销一条分配：解除计划绑定、保留实际还款；已关闭计划被触发器拒绝。 */
  static async deleteAllocation(db: relationalStore.RdbStore, allocationId: string): Promise<number> {
    try {
      return await db.delete(new relationalStore.RdbPredicates('installment_payment_allocations')
        .equalTo('id', allocationId));
    } catch (error) {
      Diag.error('RdbInstallmentPlans.deleteAllocation', error);
      throw error as Error;
    }
  }

  private static planColumns(): string {
    return "id,book_id,source_transaction_id,account_id,currency_id," +
      "CAST(principal_minor AS TEXT),total_periods,first_due_local_date,fee_mode," +
      "CASE WHEN fee_minor IS NULL THEN '' ELSE CAST(fee_minor AS TEXT) END," +
      "status,CASE WHEN closed_at_ms IS NULL THEN 0 ELSE closed_at_ms END,adjustment_note," +
      "created_at_ms,updated_at_ms,revision," +
      "CAST(allocated_minor AS TEXT),CAST(remaining_minor AS TEXT)," +
      "period_count,paid_period_count," +
      "CASE WHEN next_due_local_date IS NULL THEN '' ELSE next_due_local_date END AS next_due_local_date," +
      "CAST(planned_fee_total_minor AS TEXT),plan_state," +
      "CASE WHEN deleted_at_ms IS NULL THEN 0 ELSE 1 END";
  }

  private static planFromRow(rows: relationalStore.ResultSet): InstallmentPlanView {
    try {
      return {
        id: rows.getString(0), bookId: rows.getString(1), sourceTransactionId: rows.getString(2),
        accountId: rows.getString(3), currencyId: rows.getString(4), principalMinor: rows.getString(5),
        totalPeriods: rows.getLong(6), firstDueLocalDate: rows.getString(7),
        feeMode: toInstallmentFeeMode(rows.getString(8)), feeMinor: rows.getString(9),
        status: toInstallmentPlanStatus(rows.getString(10)), closedAtMs: rows.getLong(11),
        adjustmentNote: rows.getString(12), createdAtMs: rows.getLong(13), updatedAtMs: rows.getLong(14),
        revision: rows.getLong(15), allocatedMinor: rows.getString(16), remainingMinor: rows.getString(17),
        periodCount: rows.getLong(18), paidPeriodCount: rows.getLong(19), nextDueLocalDate: rows.getString(20),
        plannedFeeTotalMinor: rows.getString(21), planState: toInstallmentPlanState(rows.getString(22)),
        deleted: rows.getLong(23) !== 0
      };
    } catch (error) {
      Diag.error('RdbInstallmentPlans.planFromRow', error);
      throw error as Error;
    }
  }

  private static async planViewRows(db: relationalStore.RdbStore, where: string,
    args: string[]): Promise<InstallmentPlanView[]> {
    try {
      const rows = await db.querySql('SELECT ' + RdbInstallmentPlans.planColumns() +
        ' FROM v_installment_plans WHERE ' + where, args);
      const result: InstallmentPlanView[] = [];
      try {
        while (rows.goToNextRow()) { result.push(RdbInstallmentPlans.planFromRow(rows)); }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbInstallmentPlans.planViewRows', error);
      throw error as Error;
    }
  }

  /** 当前账本的分期计划列表（不含已删除；还款中在前，按最近还款日升序）。 */
  static async listPlans(db: relationalStore.RdbStore, bookId: string): Promise<InstallmentPlanView[]> {
    try {
      return await RdbInstallmentPlans.planViewRows(db,
        "book_id=? AND deleted_at_ms IS NULL ORDER BY CASE plan_state WHEN 'active' THEN 0 " +
        "WHEN 'settled' THEN 1 ELSE 2 END,next_due_local_date,id", [bookId]);
    } catch (error) {
      Diag.error('RdbInstallmentPlans.listPlans', error);
      throw error as Error;
    }
  }

  /** 单个计划（含已删除标记；详情页）。 */
  static async planById(db: relationalStore.RdbStore, planId: string): Promise<InstallmentPlanView | null> {
    try {
      const rows = await RdbInstallmentPlans.planViewRows(db, 'id=?', [planId]);
      return rows.length > 0 ? rows[0] : null;
    } catch (error) {
      Diag.error('RdbInstallmentPlans.planById', error);
      throw error as Error;
    }
  }

  /** 按来源消费查计划（账目详情页「查看分期」）。 */
  static async plansBySourceTransaction(db: relationalStore.RdbStore,
    transactionId: string): Promise<InstallmentPlanView[]> {
    try {
      return await RdbInstallmentPlans.planViewRows(db,
        'source_transaction_id=? AND deleted_at_ms IS NULL ORDER BY created_at_ms,id', [transactionId]);
    } catch (error) {
      Diag.error('RdbInstallmentPlans.plansBySourceTransaction', error);
      throw error as Error;
    }
  }

  /** 信用账户的分期计划（跨账本，附账本名与归档标记；「资产 → 信用卡账户」入口）。 */
  static async plansByAccount(db: relationalStore.RdbStore,
    accountId: string): Promise<InstallmentAccountPlanView[]> {
    try {
      const rows = await db.querySql('SELECT t.*,' +
        "b.name,CASE WHEN b.archived_at_ms IS NULL THEN 0 ELSE 1 END FROM (" +
        'SELECT ' + RdbInstallmentPlans.planColumns() +
        ' FROM v_installment_plans WHERE account_id=? AND deleted_at_ms IS NULL) t ' +
        'JOIN books b ON b.id=t.book_id ' +
        'ORDER BY CASE WHEN b.archived_at_ms IS NULL THEN 0 ELSE 1 END,' +
        "CASE t.plan_state WHEN 'active' THEN 0 WHEN 'settled' THEN 1 ELSE 2 END," +
        't.next_due_local_date,t.id', [accountId]);
      const result: InstallmentAccountPlanView[] = [];
      try {
        while (rows.goToNextRow()) {
          const plan = RdbInstallmentPlans.planFromRow(rows);
          result.push(RdbInstallmentPlans.withBookContext(plan, rows.getString(24), rows.getLong(25) !== 0));
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbInstallmentPlans.plansByAccount', error);
      throw error as Error;
    }
  }

  private static withBookContext(plan: InstallmentPlanView, bookName: string,
    bookArchived: boolean): InstallmentAccountPlanView {
    return { id: plan.id, bookId: plan.bookId, sourceTransactionId: plan.sourceTransactionId,
      accountId: plan.accountId, currencyId: plan.currencyId, principalMinor: plan.principalMinor,
      totalPeriods: plan.totalPeriods, firstDueLocalDate: plan.firstDueLocalDate,
      feeMode: plan.feeMode, feeMinor: plan.feeMinor, status: plan.status, closedAtMs: plan.closedAtMs,
      adjustmentNote: plan.adjustmentNote, createdAtMs: plan.createdAtMs, updatedAtMs: plan.updatedAtMs,
      revision: plan.revision, allocatedMinor: plan.allocatedMinor, remainingMinor: plan.remainingMinor,
      periodCount: plan.periodCount, paidPeriodCount: plan.paidPeriodCount,
      nextDueLocalDate: plan.nextDueLocalDate, plannedFeeTotalMinor: plan.plannedFeeTotalMinor,
      planState: plan.planState, deleted: plan.deleted, bookName: bookName, bookArchived: bookArchived };
  }

  /** 计划的期次列表（含每期已分配/待还；按期序）。 */
  static async listPeriods(db: relationalStore.RdbStore, planId: string): Promise<InstallmentPeriodView[]> {
    try {
      const rows = await db.querySql(
        "SELECT period_id,plan_id,period_index,due_local_date," +
        "CAST(period_principal_minor AS TEXT),CAST(planned_fee_minor AS TEXT)," +
        "CAST(allocated_minor AS TEXT),CAST(remaining_minor AS TEXT),period_revision,plan_status " +
        'FROM v_installment_periods WHERE plan_id=? AND period_deleted_at_ms IS NULL ORDER BY period_index',
        [planId]);
      const result: InstallmentPeriodView[] = [];
      try {
        while (rows.goToNextRow()) {
          const status = toInstallmentPlanStatus(rows.getString(9));
          const remaining = BigInt(rows.getString(7));
          const planState: InstallmentPlanState = status === 'closed' ? 'closed'
            : remaining === BigInt(0) ? 'settled' : 'active';
          result.push({ periodId: rows.getString(0), planId: rows.getString(1),
            periodIndex: rows.getLong(2), dueLocalDate: rows.getString(3),
            periodPrincipalMinor: rows.getString(4), plannedFeeMinor: rows.getString(5),
            allocatedMinor: rows.getString(6), remainingMinor: rows.getString(7),
            periodRevision: rows.getLong(8), planStatus: status, planState: planState });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbInstallmentPlans.listPeriods', error);
      throw error as Error;
    }
  }

  /** 计划的还款分配历史（按绑定时间升序）。 */
  static async listPlanAllocations(db: relationalStore.RdbStore,
    planId: string): Promise<InstallmentAllocationView[]> {
    try {
      return await RdbInstallmentPlans.allocationViewRows(db, 'plan_id=? ' +
        'ORDER BY allocation_created_at_ms,allocation_id', [planId]);
    } catch (error) {
      Diag.error('RdbInstallmentPlans.listPlanAllocations', error);
      throw error as Error;
    }
  }

  /** 一笔还款的分配（还款详情显示已分到计划的金额）。 */
  static async allocationsByRepayment(db: relationalStore.RdbStore,
    transactionId: string): Promise<InstallmentAllocationView[]> {
    try {
      return await RdbInstallmentPlans.allocationViewRows(db, 'repayment_transaction_id=? ' +
        'ORDER BY allocation_created_at_ms,allocation_id', [transactionId]);
    } catch (error) {
      Diag.error('RdbInstallmentPlans.allocationsByRepayment', error);
      throw error as Error;
    }
  }

  /**
   * 分期详情「关联还款」候选：当前账本内已过账、转入该信用卡且扣除已分配后
   * 仍有余额的还款（每笔 transfer 恰一条 transfer_in 腿）；按发生时间倒序。
   */
  static async listRepaymentCandidates(db: relationalStore.RdbStore, bookId: string,
    accountId: string): Promise<InstallmentRepaymentCandidate[]> {
    try {
      const allocatedExpr: string = '(SELECT COALESCE(SUM(a.allocated_principal_minor),0) ' +
        'FROM installment_payment_allocations a WHERE a.repayment_transaction_id=m.transaction_id)';
      const rows = await db.querySql(
        'SELECT m.transaction_id,t.occurred_at_ms,' +
        "CASE WHEN t.note IS NULL THEN '' ELSE t.note END," +
        'CAST(m.delta_minor AS TEXT),CAST(m.delta_minor-' + allocatedExpr + ' AS TEXT) ' +
        'FROM account_movements m JOIN transactions t ON t.id=m.transaction_id ' +
        "WHERE m.account_id=? AND m.leg='transfer_in' AND m.delta_minor>" + allocatedExpr + ' ' +
        "AND t.kind='transfer' AND t.posting_state='posted' AND t.deleted_at_ms IS NULL AND t.book_id=? " +
        'ORDER BY t.occurred_at_ms DESC,t.id LIMIT 50', [accountId, bookId]);
      const result: InstallmentRepaymentCandidate[] = [];
      try {
        while (rows.goToNextRow()) {
          result.push({ transactionId: rows.getString(0), occurredAtMs: rows.getLong(1),
            note: rows.getString(2), inMinor: rows.getString(3), remainingMinor: rows.getString(4) });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbInstallmentPlans.listRepaymentCandidates', error);
      throw error as Error;
    }
  }

  private static async allocationViewRows(db: relationalStore.RdbStore, where: string,
    args: string[]): Promise<InstallmentAllocationView[]> {
    try {
      const rows = await db.querySql(
        "SELECT allocation_id,plan_id,period_id,repayment_transaction_id," +
        "CAST(allocated_principal_minor AS TEXT),operation_id,note,allocation_created_at_ms," +
        "period_index,due_local_date,repayment_occurred_at_ms,repayment_note " +
        'FROM v_installment_allocations WHERE ' + where, args);
      const result: InstallmentAllocationView[] = [];
      try {
        while (rows.goToNextRow()) {
          result.push({ allocationId: rows.getString(0), planId: rows.getString(1),
            periodId: rows.getString(2), repaymentTransactionId: rows.getString(3),
            allocatedPrincipalMinor: rows.getString(4), operationId: rows.getString(5),
            note: rows.getString(6), allocationCreatedAtMs: rows.getLong(7),
            periodIndex: rows.getLong(8), dueLocalDate: rows.getString(9),
            repaymentOccurredAtMs: rows.getLong(10), repaymentNote: rows.getString(11) });
        }
      } finally { rows.close(); }
      return result;
    } catch (error) {
      Diag.error('RdbInstallmentPlans.allocationViewRows', error);
      throw error as Error;
    }
  }

  /** 未还清期次聚合（提前结清预览：期次数、未发生计划费用、最近还款日）。 */
  static async openPeriodStats(db: relationalStore.RdbStore,
    planId: string): Promise<InstallmentOpenPeriodStats> {
    try {
      const rows = await db.querySql(
        "SELECT COUNT(*),CAST(COALESCE(SUM(planned_fee_minor),0) AS TEXT)," +
        "CASE WHEN MIN(due_local_date) IS NULL THEN '' ELSE MIN(due_local_date) END " +
        'FROM v_installment_periods WHERE plan_id=? AND period_deleted_at_ms IS NULL AND remaining_minor>0',
        [planId]);
      try {
        if (!rows.goToFirstRow()) {
          return { openPeriodCount: 0, openPlannedFeeMinor: '0', nextDueLocalDate: '' };
        }
        return { openPeriodCount: rows.getLong(0), openPlannedFeeMinor: rows.getString(1),
          nextDueLocalDate: rows.getString(2) };
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('RdbInstallmentPlans.openPeriodStats', error);
      throw error as Error;
    }
  }
}
