import { common } from '@kit.AbilityKit';
import { abilityDelegatorRegistry, Driver, ON } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { DEFAULT_BOOK_ID } from '../../../main/ets/data/rdb/LedgerDatabase';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { Money } from '../../../main/ets/core/money/Money';
import { RecurringOccurrenceView, RecurringRuleView } from '../../../main/ets/domain/model/RecurringEntry';

async function context(): Promise<common.UIAbilityContext> {
  const delegator = abilityDelegatorRegistry.getAbilityDelegator();
  try { return (await delegator.getCurrentTopAbility()).context; }
  catch (_) { /* Class-only execution can start before EntryAbility is on top. */ }
  const monitor: abilityDelegatorRegistry.AbilityMonitor = { abilityName: 'EntryAbility', moduleName: 'entry' };
  await delegator.addAbilityMonitor(monitor);
  try {
    await delegator.startAbility({ bundleName: 'cn.oicode.xiaoqiao', abilityName: 'EntryAbility' });
    return (await delegator.waitAbilityMonitor(monitor, 10000)).context;
  } finally { await delegator.removeAbilityMonitor(monitor); }
}

async function rent(workspace: LedgerWorkspace): Promise<string> {
  const amount = Money.parse('1500', workspace.currency);
  const zero = Money.parse('0', workspace.currency);
  const account = 'recurring-amount-wallet';
  await workspace.createAccount({ id: account, name: 'Recurring amount fixture', kind: 'asset',
    styleKey: 'cash', includeInNetAssets: true, opening: zero });
  await workspace.saveExpense({ id: 'rent-seed', bookId: DEFAULT_BOOK_ID, categoryId: 'expense-food-breakfast',
    gross: amount, discount: zero, bookPaid: amount, includeInBudget: true, includeInAssets: false,
    note: 'Rent fixture', occurredAtMs: Date.parse('2026-01-01T12:00:00+08:00'), localDate: '2026-01-01',
    timezone: 'Asia/Shanghai', offsetMinutes: 480 });
  const id = await workspace.createRecurringRule({
    name: 'Rent fixture', kind: 'expense', categoryId: 'expense-food-breakfast', currencyId: workspace.currency.id,
    paidMinor: '150000', bookCurrencyId: workspace.currency.id, bookMinor: '150000', accountId: '',
    counterAccountId: '', spendingNatureId: '', includeInBudget: true, includeInAssets: false, balanceMode: 'apply',
    note: '', freq: 'monthly', anchorLocalDate: '2026-01-01', timezoneId: 'Asia/Shanghai',
    autoPost: false, endKind: 'count', endLocalDate: '', endCount: 5, tagIds: []
  }, 'rent-seed', true);
  await workspace.syncRecurringOccurrences();
  const occurrences = await chronological(workspace, id);
  await workspace.skipRecurringOccurrence(occurrences[1].occurrenceId);
  await workspace.adjustRecurringOccurrence(occurrences[3].occurrenceId, '170000', '2026-04-08', account,
    occurrences[3].occurrenceRevision);
  return id;
}

async function rule(workspace: LedgerWorkspace, id: string): Promise<RecurringRuleView> {
  const value = (await workspace.recurringOverview()).find((item: RecurringRuleView): boolean => item.id === id);
  if (value === undefined) { throw new Error('TEST_RULE_UNAVAILABLE'); }
  return value;
}

async function chronological(workspace: LedgerWorkspace, id: string): Promise<RecurringOccurrenceView[]> {
  const rows = await workspace.recurringRuleOccurrences(id);
  return rows.sort((a: RecurringOccurrenceView, b: RecurringOccurrenceView): number =>
    a.scheduledLocalDate.localeCompare(b.scheduledLocalDate));
}

export default function recurringAmountSegmentsTest(): void {
  describe('RecurringAmountSegments', () => {

    it('previews_and_saves_rent_from_march_in_rule_editor', 0, async () => {
      const host = await context();
      const name = AppStorage.get<string>('ledgerDatabaseName') || '';
      if (!name.startsWith('xiaoqiao_app_test_ui_')) { throw new Error('MISSING_TEST_LEDGER'); }
      const workspace = await LedgerWorkspace.open(host, name);
      const id = await rent(workspace);
      expect((await rule(workspace, id)).earliestOpenDate).assertEqual('2026-03-01');
      const driver = Driver.create();
      let step = 'open rule management';
      try {
        await (await driver.waitForComponent(ON.id('ledger-tab-4'), 10000)).click();
        const settings = await driver.waitForComponent(ON.id('settings-scroll'), 5000);
        await (await settings.scrollSearch(ON.id('my-recurring-manage'))).click();
        const management = await driver.waitForComponent(ON.id('recurring-manage-scroll'), 5000);
        step = 'open rule editor';
        const target = ON.id('recurring-rule-' + id);
        const ruleRow = await driver.findComponent(target) ?? await management.scrollSearch(target);
        if (ruleRow === null) { throw new Error('TEST_RULE_ROW_MISSING'); }
        const bounds = await ruleRow.getBounds();
        await driver.click(bounds.left + 40, Math.round((bounds.top + bounds.bottom) / 2));
        const amountAction = await driver.waitForComponent(ON.id('recurring-amount-change').enabled(true), 8000);
        if (amountAction === null) { throw new Error('TEST_AMOUNT_ACTION_MISSING'); }
        step = 'open amount editor';
        await amountAction.click();
        await (await driver.waitForComponent(ON.id('recurring-amount-new'), 5000)).click();
        step = 'enter amount and verify preview';
        for (const key of ['1', '8', '0', '0']) {
          await (await driver.waitForComponent(ON.id('recurring-amount-new-key-' + key), 5000)).click();
        }
        await (await driver.waitForComponent(ON.id('recurring-amount-new-hide-keyboard'), 5000)).click();
        expect(await driver.findComponent(ON.id('recurring-amount-preview-2026-03-01')) !== null).assertTrue();
        step = 'save segment';
        await (await driver.waitForComponent(ON.id('recurring-save-button').enabled(true), 5000)).click();
        await driver.waitForComponent(ON.id('recurring-amount-segments-title'), 5000);
        const saved = await rule(workspace, id);
        expect(saved.amountSegments[0].effectiveLocalDate).assertEqual('2026-03-01');
        expect(saved.amountSegments[0].amountMinor).assertEqual('180000');
        const after = await chronological(workspace, id);
        expect(after[1].status).assertEqual('skipped');
        expect(after[2].paidMinor).assertEqual('180000');
        expect(after[3].amountMinor).assertEqual('170000');
      } catch (error) {
        await driver.screenCap(host.filesDir + '/xiaoqiao-v27-recurring-ui.png');
        throw new Error(step + ': ' + (error as Error).message);
      }
    });
  });
}
