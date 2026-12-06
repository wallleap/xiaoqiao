import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { Money } from '../../../main/ets/core/money/Money';
import { DEFAULT_BOOK_ID } from '../../../main/ets/data/rdb/LedgerDatabase';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { ExpenseCommand } from '../../../main/ets/domain/model/ExpenseRecord';
import { BudgetNatureLine, SpendingNatureProfile } from '../../../main/ets/domain/model/SpendingNature';

let cachedContext: common.UIAbilityContext | undefined = undefined;

async function testContext(): Promise<common.UIAbilityContext> {
  if (cachedContext !== undefined) { return cachedContext; }
  const delegator = abilityDelegatorRegistry.getAbilityDelegator();
  try {
    cachedContext = (await delegator.getCurrentTopAbility()).context;
    return cachedContext;
  } catch (_) { /* Class-only execution can start before EntryAbility is on top. */ }
  const monitor: abilityDelegatorRegistry.AbilityMonitor = { abilityName: 'EntryAbility', moduleName: 'entry' };
  await delegator.addAbilityMonitor(monitor);
  try {
    await delegator.startAbility({ bundleName: 'cn.oicode.xiaoqiao', abilityName: 'EntryAbility' });
    cachedContext = (await delegator.waitAbilityMonitor(monitor, 10000)).context;
    return cachedContext;
  } finally { await delegator.removeAbilityMonitor(monitor); }
}

function expense(workspace: LedgerWorkspace, id: string, amountText: string, nature?: string): ExpenseCommand {
  const date = new Date(2027, 2, 8, 12, 0);
  const amount = Money.parse(amountText, workspace.currency);
  return { id: id, bookId: DEFAULT_BOOK_ID, categoryId: 'expense-food', gross: amount,
    discount: Money.parse('0.00', workspace.currency), bookPaid: amount, includeInAssets: false, includeInBudget: true,
    spendingNatureId: nature, note: '分类预算测试', occurredAtMs: date.getTime(),
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone, localDate: '2027-03-08', offsetMinutes: -date.getTimezoneOffset() };
}

export default function budgetNatureTest() {
  describe('BudgetNature', () => {

    it('allocates_monthly_budget_by_nature_and_tracks_usage', 0, async () => {
      const host = await testContext();
      const name = 'xiaoqiao_app_test_budget_nature_' + util.generateRandomUUID() + '.db';
      try {
        const workspace = await LedgerWorkspace.open(host, name);
        await workspace.setMonthlyBudget('2027-03', '3000');
        await workspace.setBudgetNatureAmount('2027-03', 'nature-survival', '1000');
        await workspace.setBudgetNatureAmount('2027-03', 'nature-growth', '1200');
        await workspace.saveExpense(expense(workspace, 'survival-expense', '300', 'nature-survival'));
        await workspace.saveExpense(expense(workspace, 'growth-expense', '200', 'nature-growth'));
        await workspace.saveExpense(expense(workspace, 'unassigned-expense', '100'));
        let snapshot = await workspace.snapshot('2027-03');
        expect(snapshot.budgetTotalMinor).assertEqual('300000');
        expect(snapshot.budgetUsedMinor).assertEqual('60000');
        let survival = snapshot.budgetNatureLines.find((line: BudgetNatureLine) => line.natureId === 'nature-survival');
        let growth = snapshot.budgetNatureLines.find((line: BudgetNatureLine) => line.natureId === 'nature-growth');
        expect(survival === undefined ? '' : survival.amountMinor).assertEqual('100000');
        expect(survival === undefined ? '' : survival.usedMinor).assertEqual('30000');
        expect(growth === undefined ? '' : growth.amountMinor).assertEqual('120000');
        expect(growth === undefined ? '' : growth.usedMinor).assertEqual('20000');
        let exceeded = false;
        try { await workspace.setBudgetNatureAmount('2027-03', 'nature-experience', '1000'); } catch (_) { exceeded = true; }
        expect(exceeded).assertTrue();
        let totalTooLow = false;
        try { await workspace.setMonthlyBudget('2027-03', '2000'); } catch (_) { totalTooLow = true; }
        expect(totalTooLow).assertTrue();
        await workspace.setBudgetNatureAmount('2027-03', 'nature-survival', '700');
        await workspace.setMonthlyBudget('2027-03', '2000');
        await workspace.setBudgetNatureAmount('2027-03', 'nature-growth', '0');
        snapshot = await workspace.snapshot('2027-03');
        survival = snapshot.budgetNatureLines.find((line: BudgetNatureLine) => line.natureId === 'nature-survival');
        growth = snapshot.budgetNatureLines.find((line: BudgetNatureLine) => line.natureId === 'nature-growth');
        expect(snapshot.budgetTotalMinor).assertEqual('200000');
        expect(survival === undefined ? '' : survival.amountMinor).assertEqual('70000');
        expect(growth === undefined ? '' : growth.amountMinor).assertEqual('0');
      } finally {
        await LedgerWorkspace.close(name);
        await relationalStore.deleteRdbStore(host, name);
      }
    });

    it('archives_all_natures_and_keeps_total_budget_and_historical_allocations_usable', 0, async () => {
      const host = await testContext();
      const name = 'xiaoqiao_app_test_all_natures_archived_' + util.generateRandomUUID() + '.db';
      try {
        const workspace = await LedgerWorkspace.open(host, name);
        await workspace.setMonthlyBudget('2027-03', '1000');
        await workspace.setBudgetNatureAmount('2027-03', 'nature-survival', '300');
        await workspace.saveExpense(expense(workspace, 'archived-nature-expense', '75', 'nature-survival'));
        for (const nature of await workspace.spendingNatures()) {
          await workspace.archiveSpendingNature(nature.id, nature.revision, true);
        }
        expect((await workspace.snapshot('2027-03')).spendingNatures.length).assertEqual(0);

        await workspace.saveExpense(expense(workspace, 'no-active-nature-expense', '25'));
        const snapshot = await workspace.snapshot('2027-03');
        expect(snapshot.budgetTotalMinor).assertEqual('100000');
        expect(snapshot.budgetUsedMinor).assertEqual('10000');
        expect((await workspace.entryDetail('archived-nature-expense')).spendingNatureId).assertEqual('nature-survival');
        const line = snapshot.budgetNatureLines.find((value: BudgetNatureLine) => value.natureId === 'nature-survival');
        expect(line?.archived).assertTrue();
        expect(line?.amountMinor).assertEqual('30000');
        expect(line?.usedMinor).assertEqual('7500');

        await workspace.setBudgetNatureAmount('2027-03', 'nature-survival', '200');
        const updated = (await workspace.snapshot('2027-03')).budgetNatureLines
          .find((value: BudgetNatureLine) => value.natureId === 'nature-survival');
        expect(updated?.amountMinor).assertEqual('20000');
        const archived = (await workspace.spendingNatures())
          .find((nature: SpendingNatureProfile) => nature.id === 'nature-survival');
        if (archived !== undefined) {
          await workspace.archiveSpendingNature(archived.id, archived.revision, false);
        }
        expect((await workspace.snapshot('2027-03')).spendingNatures.length).assertEqual(1);
      } finally {
        await LedgerWorkspace.close(name);
        await relationalStore.deleteRdbStore(host, name);
      }
    });
  });
}
