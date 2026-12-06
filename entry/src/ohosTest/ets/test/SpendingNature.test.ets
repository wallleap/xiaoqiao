import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { Money } from '../../../main/ets/core/money/Money';
import { DEFAULT_BOOK_ID } from '../../../main/ets/data/rdb/LedgerDatabase';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { ExpenseCommand } from '../../../main/ets/domain/model/ExpenseRecord';
import { SpendingNatureProfile } from '../../../main/ets/domain/model/SpendingNature';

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

function expense(workspace: LedgerWorkspace, nature: string, id: string): ExpenseCommand {
  const date = new Date(2027, 1, 12, 10, 20);
  const amount = Money.parse('25.00', workspace.currency);
  return { id: id, bookId: DEFAULT_BOOK_ID, categoryId: 'expense-food', gross: amount,
    discount: Money.parse('0.00', workspace.currency), bookPaid: amount, includeInAssets: false, includeInBudget: true,
    spendingNatureId: nature, note: '支出性质测试', occurredAtMs: date.getTime(),
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone, localDate: '2027-02-12', offsetMinutes: -date.getTimezoneOffset() };
}

export default function spendingNatureTest() {
  describe('SpendingNature', () => {

    it('seeds_builtins_manages_custom_values_and_round_trips_transaction_nature', 0, async () => {
      const host = await testContext();
      const name = 'xiaoqiao_app_test_nature_' + util.generateRandomUUID() + '.db';
      try {
        const workspace = await LedgerWorkspace.open(host, name);
        let values = await workspace.spendingNatures();
        expect(values.length).assertEqual(4);
        expect(values.filter((item: SpendingNatureProfile) => item.builtIn).length).assertEqual(4);
        await workspace.createSpendingNature({ id: 'nature-health', name: '健康投入', colorKey: 'calm' });
        let custom = (await workspace.spendingNatures()).find((item: SpendingNatureProfile) => item.id === 'nature-health');
        expect(custom === undefined ? '' : custom.name).assertEqual('健康投入');
        expect(custom === undefined ? 0 : custom.revision).assertEqual(1);
        await workspace.updateSpendingNature({ id: 'nature-health', name: '健康与运动', colorKey: 'social' }, 1);
        custom = (await workspace.spendingNatures()).find((item: SpendingNatureProfile) => item.id === 'nature-health');
        expect(custom === undefined ? '' : custom.name).assertEqual('健康与运动');
        expect(custom === undefined ? 0 : custom.revision).assertEqual(2);

        await workspace.saveExpense(expense(workspace, 'nature-health', 'nature-expense'));
        let detail = await workspace.entryDetail('nature-expense');
        expect(detail.spendingNatureId).assertEqual('nature-health');
        expect(detail.spendingNatureName).assertEqual('健康与运动');
        expect(detail.spendingNatureColor).assertEqual('social');
        await workspace.updateExpense(expense(workspace, 'nature-growth', 'nature-expense'), 1);
        detail = await workspace.entryDetail('nature-expense');
        expect(detail.spendingNatureId).assertEqual('nature-growth');
        expect(detail.spendingNatureName).assertEqual('成长提升');

        await workspace.archiveSpendingNature('nature-health', 2, true);
        values = await workspace.spendingNatures();
        custom = values.find((item: SpendingNatureProfile) => item.id === 'nature-health');
        expect(custom === undefined ? false : custom.archived).assertTrue();
        expect((await workspace.snapshot('2027-02')).spendingNatures.some((item) => item.id === 'nature-health')).assertFalse();
        await workspace.archiveSpendingNature('nature-health', 3, false);
        expect((await workspace.snapshot('2027-02')).spendingNatures.some((item) => item.id === 'nature-health')).assertTrue();

        let duplicate = false;
        try { await workspace.createSpendingNature({ id: 'nature-duplicate', name: '成长提升', colorKey: 'growth' }); }
        catch (_) { duplicate = true; }
        expect(duplicate).assertTrue();
        let invalid = false;
        try { await workspace.saveExpense(expense(workspace, 'missing-nature', 'invalid-nature')); } catch (_) { invalid = true; }
        expect(invalid).assertTrue();
      } finally {
        await LedgerWorkspace.close(name);
        await relationalStore.deleteRdbStore(host, name);
      }
    });
  });
}
