import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { abilityDelegatorRegistry, Driver, ON } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { Money } from '../../../main/ets/core/money/Money';
import { DEFAULT_BOOK_ID } from '../../../main/ets/data/rdb/LedgerDatabase';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { PrepaidEventCommand } from '../../../main/ets/domain/model/Prepaid';
import { ExpenseCommand } from '../../../main/ets/domain/model/ExpenseRecord';
import { CsvPreviewRow } from '../../../main/ets/data/exchange/LedgerCsvImport';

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

function currentDate(): string {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`;
}

function monthKey(): string {
  return currentDate().substring(0, 7);
}

function csvExpense(workspace: LedgerWorkspace): ExpenseCommand {
  const now = new Date();
  const money = Money.parse('12', workspace.currency);
  return { id: 'csv-ui-expense', bookId: DEFAULT_BOOK_ID, categoryId: 'expense-food-breakfast',
    gross: money, discount: Money.parse('0', workspace.currency), bookPaid: money,
    includeInAssets: false, includeInBudget: false, note: 'CSV 导出账目',
    occurredAtMs: now.getTime(),
    localDate: currentDate(),
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone, offsetMinutes: -now.getTimezoneOffset() };
}

export default function dataExchangeFlowTest() {
  describe('DataExchangeUI', () => {
    it('opens_csv_export_page_with_current_month_count', 0, async () => {
      const context = await uiContext();
      const driver = Driver.create();
      const databaseName = AppStorage.get<string>('ledgerDatabaseName') || '';
      const workspace = await LedgerWorkspace.open(context, databaseName);
      await workspace.saveExpense(csvExpense(workspace));
      await driver.waitForComponent(ON.id('ledger-tab-4'), 10000);
      await (await driver.findComponent(ON.id('ledger-tab-4'))).click();
      const settingsScroll = await driver.waitForComponent(ON.id('settings-scroll'), 5000);
      await (await settingsScroll.scrollSearch(ON.id('settings-ledger-export'))).click();
      await driver.waitForComponent(ON.id('ledger-export-page'), 5000);
      await driver.waitForComponent(ON.id('data-export-range'), 5000);
      await driver.waitForComponent(ON.id('data-export-kind-all'), 5000);
      await driver.waitForComponent(ON.id('data-export-account'), 5000);
      await driver.waitForComponent(ON.text('共 1 笔账目'), 5000);
      await driver.waitForComponent(ON.id('data-export-csv').enabled(true), 5000);
      await driver.waitForComponent(ON.id('data-export-attachment-zip').enabled(false), 5000);
      await (await driver.findComponent(ON.id('data-export-kind-income'))).click();
      await driver.waitForComponent(ON.text('共 0 笔账目'), 5000);
      await driver.waitForComponent(ON.id('data-export-csv').enabled(false), 5000);
      await (await driver.findComponent(ON.id('data-export-kind-all'))).click();
      await driver.waitForComponent(ON.text('共 1 笔账目'), 5000);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-csv-export.png')).assertTrue();
      await (await driver.findComponent(ON.id('ledger-export-close'))).click();
      await driver.waitForComponent(ON.id('settings-ledger-export'), 5000);
      const importRow = await settingsScroll.scrollSearch(ON.id('settings-ledger-import'));
      const importRowBounds = await importRow.getBounds();
      await driver.click(importRowBounds.left + 2, Math.round((importRowBounds.top + importRowBounds.bottom) / 2));
      const importPage = await driver.waitForComponent(ON.id('ledger-import-page'), 5000);
      expect(importPage !== null).assertTrue();
      const pageScroll = await driver.waitForComponent(ON.id('ledger-import-scroll'), 5000);
      const genericTile = await driver.waitForComponent(ON.id('data-import-platform-generic').enabled(true), 5000);
      const alipayTile = await driver.waitForComponent(ON.id('data-import-platform-alipay').enabled(true), 5000);
      await driver.waitForComponent(ON.id('data-import-platform-wechat').enabled(true), 5000);
      const qianjiTile = await driver.waitForComponent(ON.id('data-import-platform-qianji').enabled(false), 5000);
      const genericBounds = await genericTile.getBounds();
      const alipayBounds = await alipayTile.getBounds();
      expect(genericBounds.left < alipayBounds.left).assertTrue();
      expect(Math.abs(genericBounds.top - alipayBounds.top) <= 1).assertTrue();
      expect(Math.abs(genericBounds.bottom - alipayBounds.bottom) <= 1).assertTrue();
      expect(await driver.findComponent(ON.id('data-import-more-platforms')) === null).assertTrue();
      const miaomiaoTile = await driver.waitForComponent(ON.id('data-import-platform-miaomiao').enabled(true), 5000);
      const miaomiaoBounds = await miaomiaoTile.getBounds();
      const qianjiBounds = await qianjiTile.getBounds();
      expect(Math.abs(miaomiaoBounds.top - qianjiBounds.top) <= 1).assertTrue();
      expect(Math.abs(miaomiaoBounds.bottom - qianjiBounds.bottom) <= 1).assertTrue();
      await genericTile.click();
      await driver.waitForComponent(ON.id('data-import-generic-sheet'), 5000);
      await driver.waitForComponent(ON.id('data-import-download-template'), 5000);
      await (await driver.findComponent(ON.id('data-import-generic-choose-file'))).click();
      await driver.delayMs(600);
      await driver.pressBack();
      await driver.waitForComponent(ON.id('data-import-generic-choose-file').enabled(true), 5000);
      await driver.pressBack();
      await driver.waitForComponent(ON.id('data-import-platform-generic').enabled(true), 5000);
      const history = await pageScroll.scrollSearch(ON.id('data-import-history'));
      expect(history !== null).assertTrue();
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-csv-import-section.png')).assertTrue();
      const current = await workspace.snapshot(monthKey());
      const category = current.categories.find((item) => item.name === '餐饮');
      const importedRow: CsvPreviewRow = { rowNumber: 2, raw: [], date: currentDate(), time: '18:21',
        timeKnown: true, type: 'expense', amount: '9.00', categoryId: category?.id || '',
        categoryName: '餐饮', createCategory: false, accountId: '', accountName: '',
        createAccount: false, sourceId: 'ui-source', duplicate: false, duplicateReason: '',
        selected: true, merchant: '', address: '', sourceStatus: '交易成功',
        note: 'CSV 新导入', valid: true, issues: [] };
      await workspace.importCsvBatch('ui.csv', 'ui-sha', [importedRow], ',');
      await (await driver.findComponent(ON.id('ledger-import-close'))).click();
      await driver.waitForComponent(ON.id('settings-ledger-import'), 5000);
      await (await driver.findComponent(ON.id('ledger-tab-0'))).click();
      await driver.waitForComponent(ON.text('CSV 新导入'), 5000);
    });
  });
  describe('MyPrepaidUI', () => {
    it('opens_current_book_prepaid_forms_from_my_page', 0, async () => {
      const context = await uiContext();
      const workspace = await LedgerWorkspace.open(context, AppStorage.get<string>('ledgerDatabaseName') || '');
      const driver = Driver.create();
      const amount = Money.parse('20', workspace.currency);
      await workspace.createAccount({ id: 'my-prepaid-wallet', name: '预付款验收账户', kind: 'asset',
        styleKey: 'cash', includeInNetAssets: true, opening: amount });
      const date = new Date();
      const id = 'my-prepaid-fixture';
      const payment: PrepaidEventCommand = { id: 'my-prepaid-payment', projectId: id, bookId: workspace.bookId(),
        expectedRevision: 1, kind: 'fund', amount: amount, cash: amount, cashBook: amount, accountId: 'my-prepaid-wallet',
        rateSource: 'manual', rateDate: currentDate(), bookRate: '1', cashRate: '1', categoryId: '',
        incomeCategoryId: '', spendingNatureId: '', includeInBudget: false, occurredAtMs: date.getTime(),
        localDate: currentDate(), offsetMinutes: -date.getTimezoneOffset(), note: '' };
      await workspace.createPrepaid({ id: id, bookId: workspace.bookId(), name: '预付款验收项目', merchant: '',
        currencyId: workspace.currency.id, expiryDate: '', note: '', includeInNetAssets: true }, payment);

      await (await driver.waitForComponent(ON.id('ledger-tab-4'), 10000)).click();
      const mainWindow = await window.getLastWindow(context);
      for (const action of ['consume', 'refund']) {
        const scroll = await driver.waitForComponent(ON.id('settings-scroll'), 5000);
        const shortcut = await scroll.scrollSearch(ON.id('my-prepaid-' + action));
        expect(shortcut !== null).assertTrue();
        await shortcut.click();
        const project = await driver.waitForComponent(ON.id('prepaid-project-' + id), 5000);
        expect(project !== null).assertTrue();
        const caption = await driver.waitForComponent(ON.id('prepaid-list-caption'), 5000);
        const captionBounds = await caption.getBounds();
        const cardBounds = await project.getBounds();
        const inset = mainWindow.getUIContext().vp2px(8);
        expect(Math.abs(captionBounds.left - cardBounds.left - inset) <= 2).assertTrue();
        expect(Math.abs(cardBounds.right - captionBounds.right - inset) <= 2).assertTrue();
        await project.click();
        expect(await driver.waitForComponent(ON.id('prepaid-form-' + action), 5000) !== null).assertTrue();
        if (action === 'refund') {
          const indicator = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect;
          const viewport = mainWindow.getWindowProperties().windowRect;
          const bottom = indicator.height > 0 ? indicator.top : viewport.height;
          const confirm = await driver.waitForComponent(ON.id('prepaid-form-submit'), 5000);
          const bounds = await confirm.getBounds();
          const pixelsPerVp = (bounds.bottom - bounds.top) / 48;
          expect(bottom - bounds.bottom >= Math.round(16 * pixelsPerVp) - 2).assertTrue();
        }
        await driver.pressBack();
        await driver.delayMs(700);
        await (await driver.waitForComponent(ON.id('prepaid-close'), 5000)).click();
        expect(await driver.waitForComponent(ON.id('prepaid-list'), 5000) !== null).assertTrue();
        await (await driver.waitForComponent(ON.id('prepaid-close'), 5000)).click();
        expect(await driver.waitForComponent(ON.id('settings-scroll'), 5000) !== null).assertTrue();
      }
      expect((await workspace.prepaidDetail(id)).project.remainingMinor).assertEqual('2000');
    });
  });
}
