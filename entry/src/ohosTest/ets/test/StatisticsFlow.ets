import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { clickWhenReady, findWhenReady } from './DriverHelpers';
import { abilityDelegatorRegistry, Component, Driver, ON } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { Money } from '../../../main/ets/core/money/Money';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { DEFAULT_BOOK_ID } from '../../../main/ets/data/rdb/LedgerDatabase';
import { ExpenseCommand } from '../../../main/ets/domain/model/ExpenseRecord';
import { ExpenseShareMemberInput } from '../../../main/ets/domain/model/ExpenseShare';
import { IncomeCommand } from '../../../main/ets/domain/model/IncomeRecord';

async function uiContext(): Promise<common.UIAbilityContext> {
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

function today(): Date {
  const now = new Date();
  return new Date(now.getFullYear(), now.getMonth(), now.getDate(), 12, 0, 0, 0);
}

function expense(workspace: LedgerWorkspace, id: string, categoryId: string, amount: string,
  budget: boolean, tagIds: string[] = [], shareMembers?: ExpenseShareMemberInput[]): ExpenseCommand {
  const date = today();
  const money = Money.parse(amount, workspace.currency);
  return { id: id, bookId: DEFAULT_BOOK_ID, categoryId: categoryId, gross: money,
    discount: Money.parse('0', workspace.currency), bookPaid: money,
    includeInAssets: false, includeInBudget: budget,
    spendingNatureId: budget ? 'nature-survival' : undefined,
    tagIds: tagIds, shareMembers: shareMembers,
    note: id, occurredAtMs: date.getTime(),
    localDate: `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`,
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone, offsetMinutes: -date.getTimezoneOffset() };
}

function income(workspace: LedgerWorkspace, categoryId: string): IncomeCommand {
  const date = today();
  const money = Money.parse('10', workspace.currency);
  return { id: 'statistics-ui-income', bookId: DEFAULT_BOOK_ID, categoryId: categoryId,
    amount: money, bookAmount: money, includeInAssets: false, note: '统计收入',
    occurredAtMs: date.getTime(),
    localDate: `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`,
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone, offsetMinutes: -date.getTimezoneOffset() };
}

async function findInStatistics(driver: Driver, page: Component, id: string): Promise<Component> {
  const bounds = await page.getBounds();
  const x = Math.round(bounds.right - (bounds.right - bounds.left) * 0.1);
  const height = bounds.bottom - bounds.top;
  for (let attempt = 0; attempt <= 8; attempt++) {
    const component = await driver.findComponent(ON.id(id));
    if (component !== null) { return component; }
    if (attempt < 8) {
      await driver.swipe(x, bounds.top + Math.round(height * 0.78), x, bounds.top + Math.round(height * 0.34), 1200);
      await driver.delayMs(300);
    }
  }
  throw new Error('Statistics component unavailable: ' + id);
}

export default function statisticsFlowTest() {
  describe('StatisticsUI', () => {
    it('shows_populated_trends_rankings_custom_range_and_entry_drilldown', 0, async () => {
      const context = await uiContext();
      const driver = Driver.create();
      const databaseName = AppStorage.get<string>('ledgerDatabaseName') || 'xiaoqiao_app_test_statistics_ui.db';
      const workspace = await LedgerWorkspace.open(context, databaseName);
      let fixtureStep = 'create tag';
      try {
        await workspace.createTag({ id: 'statistics-tag-travel', name: '旅行', colorKey: 'brand' });
        fixtureStep = 'save shared food expense';
        await workspace.saveExpense(expense(workspace, 'statistics-ui-food', 'expense-food-breakfast', '30', true,
          ['statistics-tag-travel'], [
            { name: '本人', isSelf: true, shareMinor: '1200', bookShareMinor: '1200' },
            { name: '朋友', isSelf: false, shareMinor: '1800', bookShareMinor: '1800' }
          ]));
        fixtureStep = 'save transport expense';
        await workspace.saveExpense(expense(workspace, 'statistics-ui-transport', 'expense-transport', '8', false));
        fixtureStep = 'resolve salary category';
        const salary = (await workspace.snapshot('2027-01')).incomeCategories.find((item) => item.id.endsWith('income-salary'));
        if (salary === undefined) { throw new Error('Salary category unavailable in the isolated ledger'); }
        fixtureStep = 'save income with ' + salary.id;
        await workspace.saveIncome(income(workspace, salary.id));
      } catch (error) {
        throw new Error('Statistics UI fixture: ' + fixtureStep + ': ' + (error as Error).message);
      }

      await findWhenReady(driver, ON.id('ledger-tab-1'), 10000);
      await clickWhenReady(driver, ON.id('ledger-tab-1'), 10000);
      await findWhenReady(driver, ON.id('statistics-page'), 5000);
      const balance = await findWhenReady(driver, ON.id('statistics-balance').text('结余  -¥10.00'), 5000);
      expect(balance !== null).assertTrue();
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-statistics-populated.png')).assertTrue();

      const pageScroll = await findWhenReady(driver, ON.id('statistics-scroll'), 5000);
      await (await findInStatistics(driver, pageScroll, 'statistics-category-expense-food')).click();
      await findWhenReady(driver, ON.id('statistics-entries-sheet'), 5000);
      const subtitle = await (await driver.findComponent(ON.id('statistics-entries-subtitle'))).getText();
      expect(subtitle.endsWith(' · 支出')).assertTrue();
      await findWhenReady(driver, ON.id('statistics-entry-statistics-ui-food'), 5000);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-statistics-entry-sheet.png')).assertTrue();
      await driver.pressBack();
      for (let attempt = 0; attempt < 20; attempt++) {
        if (await driver.findComponent(ON.id('statistics-entries-sheet')) === null) { break; }
        await driver.delayMs(100);
      }
      await driver.delayMs(600);
      await findWhenReady(driver, ON.id('statistics-page'), 5000);

      await findInStatistics(driver, pageScroll, 'statistics-category-expense-transport');
      await (await findInStatistics(driver, pageScroll, 'statistics-tag-statistics-tag-travel')).click();
      await findWhenReady(driver, ON.id('statistics-entries-sheet'), 5000);
      await findWhenReady(driver, ON.id('statistics-entry-statistics-ui-food'), 5000);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-statistics-tag-sheet.png')).assertTrue();
      await driver.pressBack();
      await driver.delayMs(700);
      await findInStatistics(driver, pageScroll, 'statistics-budget-nature-survival');

      await pageScroll.scrollToTop(1200);
      await clickWhenReady(driver, ON.text('自定义'), 10000);
      await findWhenReady(driver, ON.id('statistics-custom-start'), 5000);
      await driver.delayMs(900);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-statistics-custom-range.png')).assertTrue();
      await driver.pressBack();
      await driver.delayMs(600);
      context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      await driver.delayMs(500);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-statistics-dark.png')).assertTrue();
      context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      await driver.delayMs(300);

      await clickWhenReady(driver, ON.id('ledger-tab-0'), 10000);
      await findWhenReady(driver, ON.text('日常账本'), 5000);
    });
  });
}
