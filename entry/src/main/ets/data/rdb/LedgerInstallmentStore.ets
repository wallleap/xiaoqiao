import { InstallmentAccountPlanView, InstallmentAllocationView, InstallmentPeriodView, InstallmentPlanInput,
  InstallmentPlanView, InstallmentRepaymentCandidate, InstallmentSettlementPreview } from '../../domain/model/InstallmentPlan';
import { InstallmentAllocationEntry, RdbInstallmentPlans } from './RdbInstallmentPlans';
import { relationalStore } from '@kit.ArkData';
import { Diag } from '../Diag';
import { LedgerScope } from './LedgerScope';

/** 信用卡分期计划、期次与还款分配；由 LedgerWorkspace 转发调用。 */
export class LedgerInstallmentStore {
  private readonly scope: LedgerScope;

  constructor(scope: LedgerScope) { this.scope = scope; }

  private async requireInstallmentPlanBook(db: relationalStore.RdbStore, planId: string,
    bookId: string): Promise<void> {
    try {
      const rows = await db.querySql('SELECT book_id FROM installment_plans WHERE id=?', [planId]);
      try {
        if (!rows.goToFirstRow()) { throw new Error('INSTALLMENT_PLAN_NOT_FOUND'); }
        if (rows.getString(0) !== bookId) { throw new Error('LEDGER_BOOK_CHANGED'); }
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('LedgerInstallmentStore.requireInstallmentPlanBook', error);
      throw error as Error;
    }
  }

  private async requireInstallmentRepaymentBook(db: relationalStore.RdbStore, transactionId: string,
    bookId: string): Promise<void> {
    try {
      const rows = await db.querySql(
        "SELECT book_id FROM transactions WHERE id=? AND kind='transfer' AND posting_state='posted' AND deleted_at_ms IS NULL",
        [transactionId]);
      try {
        if (!rows.goToFirstRow()) { throw new Error('INSTALLMENT_REPAYMENT_INVALID'); }
        if (rows.getString(0) !== bookId) { throw new Error('LEDGER_BOOK_CHANGED'); }
      } finally { rows.close(); }
    } catch (error) {
      Diag.error('LedgerInstallmentStore.requireInstallmentRepaymentBook', error);
      throw error as Error;
    }
  }

  /** 新建信用卡分期计划：只产生计划数据；来源消费须为已过账、计入余额的信用卡支出（触发器守卫）。 */
  async createInstallmentPlan(input: InstallmentPlanInput): Promise<string> {
    return await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<string> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      const planId = await RdbInstallmentPlans.insertPlan(db, bookId, input, Date.now());
      await RdbInstallmentPlans.seal(db);
      return planId;
    });
  }

  /** 银行调整：改本金/期数/首期日/手续费并记录原因；已分配期次保留，未分配期次按剩余本金重建。 */
  async adjustInstallmentPlan(planId: string, input: InstallmentPlanInput): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireInstallmentPlanBook(db, planId, bookId);
      await RdbInstallmentPlans.updatePlan(db, planId, input, Date.now());
      await RdbInstallmentPlans.seal(db);
    });
  }

  /** 把一笔实际还款分配到全部未还本金；计划由有效分配自动变为已还清。 */
  async settleInstallmentPlan(planId: string, repaymentTransactionId: string, expectedMinor: string,
    operationId: string): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireInstallmentPlanBook(db, planId, bookId);
      await this.requireInstallmentRepaymentBook(db, repaymentTransactionId, bookId);
      const plan = await RdbInstallmentPlans.planById(db, planId);
      if (plan === null || plan.deleted || plan.planState !== 'active' || plan.remainingMinor !== expectedMinor) {
        throw new Error('INSTALLMENT_PLAN_CHANGED');
      }
      const periods = await RdbInstallmentPlans.listPeriods(db, planId);
      const entries: InstallmentAllocationEntry[] = [];
      let total = BigInt(0);
      for (const period of periods) {
        const remaining = BigInt(period.remainingMinor);
        if (remaining <= BigInt(0)) { continue; }
        entries.push({ periodId: period.periodId, amountMinor: period.remainingMinor, note: '' });
        total += remaining;
      }
      if (total <= BigInt(0) || total.toString() !== plan.remainingMinor) {
        throw new Error('INSTALLMENT_PLAN_CHANGED');
      }
      await RdbInstallmentPlans.insertAllocations(db, bookId, repaymentTransactionId, entries, operationId, Date.now());
      await RdbInstallmentPlans.seal(db);
    });
  }

  /** 删除无还款关联的计划（有关联还款时被守卫拒绝，保留历史）。 */
  async deleteInstallmentPlan(planId: string): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireInstallmentPlanBook(db, planId, bookId);
      await RdbInstallmentPlans.softDeletePlan(db, planId, Date.now());
    });
  }

  /** 把一笔已过账信用卡还款的一部分分配到期次；operationId 稳定识别整批写入，重试幂等。 */
  async allocateInstallmentRepayment(repaymentTransactionId: string, entries: InstallmentAllocationEntry[],
    operationId: string): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireInstallmentRepaymentBook(db, repaymentTransactionId, bookId);
      await RdbInstallmentPlans.insertAllocations(db, bookId, repaymentTransactionId, entries,
        operationId, Date.now());
      await RdbInstallmentPlans.seal(db);
    });
  }

  /** 撤销一条还款关联：解除计划分配，保留实际还款；计划待还金额即时恢复。 */
  async unbindInstallmentAllocation(allocationId: string): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      const rows = await db.querySql(
        'SELECT book_id FROM installment_payment_allocations WHERE id=?', [allocationId]);
      try {
        if (!rows.goToFirstRow()) { throw new Error('INSTALLMENT_ALLOCATION_NOT_FOUND'); }
        if (rows.getString(0) !== bookId) { throw new Error('LEDGER_BOOK_CHANGED'); }
      } finally { rows.close(); }
      const changed = await RdbInstallmentPlans.deleteAllocation(db, allocationId);
      if (changed !== 1) { throw new Error('INSTALLMENT_ALLOCATION_NOT_FOUND'); }
    });
  }

  /** 手填模式改写单期计划手续费（仅预览；空串清零）。 */
  async setInstallmentPeriodFee(periodId: string, feeMinor: string): Promise<void> {
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      const rows = await db.querySql('SELECT book_id FROM installment_periods WHERE id=?', [periodId]);
      try {
        if (!rows.goToFirstRow()) { throw new Error('INSTALLMENT_PERIOD_NOT_FOUND'); }
        if (rows.getString(0) !== bookId) { throw new Error('LEDGER_BOOK_CHANGED'); }
      } finally { rows.close(); }
      await RdbInstallmentPlans.setPeriodPlannedFee(db, periodId, feeMinor, Date.now());
    });
  }

  /** 「我的 → 分期计划」列表（当前账本，不含已删除）。 */
  async installmentPlans(): Promise<InstallmentPlanView[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<InstallmentPlanView[]> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      return RdbInstallmentPlans.listPlans(db, bookId);
    });
  }

  /** 分期详情：单个计划。 */
  async installmentPlanById(planId: string): Promise<InstallmentPlanView | null> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<InstallmentPlanView | null> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireInstallmentPlanBook(db, planId, bookId);
      return RdbInstallmentPlans.planById(db, planId);
    });
  }

  /** 分期详情：期次列表（每期已分配/待还，按期序）。 */
  async installmentPeriods(planId: string): Promise<InstallmentPeriodView[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<InstallmentPeriodView[]> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireInstallmentPlanBook(db, planId, bookId);
      return RdbInstallmentPlans.listPeriods(db, planId);
    });
  }

  /** 分期详情：还款分配历史。 */
  async installmentPlanAllocations(planId: string): Promise<InstallmentAllocationView[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<InstallmentAllocationView[]> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireInstallmentPlanBook(db, planId, bookId);
      return RdbInstallmentPlans.listPlanAllocations(db, planId);
    });
  }

  /** 还款详情：一笔还款已分到计划的金额。 */
  async installmentAllocationsForRepayment(transactionId: string): Promise<InstallmentAllocationView[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<InstallmentAllocationView[]> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireInstallmentRepaymentBook(db, transactionId, bookId);
      return RdbInstallmentPlans.allocationsByRepayment(db, transactionId);
    });
  }

  /** 账目详情页：按来源消费查分期计划。 */
  async installmentPlansForTransaction(transactionId: string): Promise<InstallmentPlanView[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<InstallmentPlanView[]> =>
      RdbInstallmentPlans.plansBySourceTransaction(db, transactionId));
  }

  /** 「资产 → 信用卡账户」入口：该账户各账本的分期计划（跨账本，附账本标识）。 */
  async installmentPlansForAccount(accountId: string): Promise<InstallmentAccountPlanView[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<InstallmentAccountPlanView[]> =>
      RdbInstallmentPlans.plansByAccount(db, accountId));
  }

  /** 提前结清预览：待还本金、未还清期次数、未发生计划费用与最近还款日。 */
  async installmentSettlementPreview(planId: string): Promise<InstallmentSettlementPreview> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<InstallmentSettlementPreview> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      await this.requireInstallmentPlanBook(db, planId, bookId);
      const plan = await RdbInstallmentPlans.planById(db, planId);
      if (plan === null) { throw new Error('INSTALLMENT_PLAN_NOT_FOUND'); }
      const stats = await RdbInstallmentPlans.openPeriodStats(db, planId);
      return { remainingMinor: plan.remainingMinor, openPeriodCount: stats.openPeriodCount,
        openPlannedFeeMinor: stats.openPlannedFeeMinor,
        nextDueLocalDate: stats.nextDueLocalDate.length > 0 ? stats.nextDueLocalDate : plan.nextDueLocalDate };
    });
  }

  /** 分期详情「关联还款」候选：当前账本内已过账、转入该信用卡且尚有可分配金额的还款。 */
  async installmentRepaymentCandidates(accountId: string): Promise<InstallmentRepaymentCandidate[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<InstallmentRepaymentCandidate[]> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      return RdbInstallmentPlans.listRepaymentCandidates(db, bookId, accountId);
    });
  }
}
