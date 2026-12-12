import { common } from '@kit.AbilityKit';
import { clickWhenReady, findWhenReady, findOptional } from './DriverHelpers';
import { abilityDelegatorRegistry, Driver, ON } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { Money } from '../../../main/ets/core/money/Money';
import { DEFAULT_BOOK_ID } from '../../../main/ets/data/rdb/LedgerDatabase';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { ExpenseCommand } from '../../../main/ets/domain/model/ExpenseRecord';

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

function monthKey(): string {
  const now = new Date();
  return `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`;
}

function taggedExpense(workspace: LedgerWorkspace, id: string, note: string, tagIds: string[]): ExpenseCommand {
  const now = new Date();
  const money = Money.parse('12', workspace.currency);
  return { id: id, bookId: DEFAULT_BOOK_ID, categoryId: 'expense-food-breakfast',
    gross: money, discount: Money.parse('0', workspace.currency), bookPaid: money,
    includeInAssets: false, includeInBudget: false, tagIds: tagIds, note: note,
    occurredAtMs: now.getTime(),
    localDate: `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-${String(now.getDate()).padStart(2, '0')}`,
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone, offsetMinutes: -now.getTimezoneOffset() };
}

export default function tagFlowTest() {
  describe('TagUI', () => {
    it('adds_recommendations_creates_a_group_and_selects_across_groups', 0, async () => {
      const context = await uiContext();
      const driver = Driver.create();
      await findWhenReady(driver, ON.id('ledger-tab-4'), 10000);
      await clickWhenReady(driver, ON.id('ledger-tab-4'), 10000);
      await clickWhenReady(driver, ON.id('settings-tags'), 10000);
      await findWhenReady(driver, ON.id('tag-page'), 5000);
      const databaseName = AppStorage.get<string>('ledgerDatabaseName') || '';
      const workspace = await LedgerWorkspace.open(context, databaseName);
      expect((await workspace.tags()).length).assertEqual(0);
      await clickWhenReady(driver, ON.id('tag-recommend-open'), 10000);
      const add = await findWhenReady(driver, ON.id('tag-recommend-add'), 5000);
      expect(await add.isEnabled()).assertFalse();
      await clickWhenReady(driver, ON.id('tag-preset-food_delivery'), 10000);
      await clickWhenReady(driver, ON.id('tag-preset-gift'), 10000);
      await add.click();
      await findWhenReady(driver, ON.id('tag-feedback'), 5000);
      const presets = await workspace.tags();
      const delivery = presets.find((item) => item.name === '外卖');
      const gift = presets.find((item) => item.name === '送礼');
      if (delivery === undefined || gift === undefined) { throw new Error('RECOMMENDED_TAGS_NOT_PERSISTED'); }
      expect(delivery.groupName).assertEqual('场景');
      expect(gift.groupName).assertEqual('用途');
      await clickWhenReady(driver, ON.id('tag-recommend-open'), 10000);
      expect(await (await findWhenReady(driver, ON.id('tag-preset-food_delivery'), 5000)).isEnabled()).assertFalse();
      await driver.pressBack();
      expect((await workspace.tags()).length).assertEqual(2);
      await clickWhenReady(driver, ON.id('tag-create'), 10000);
      const nameInput = await findWhenReady(driver, ON.id('tag-name'), 5000);
      await driver.delayMs(700);
      await nameInput.inputText('旅行');
      await driver.delayMs(600);
      await driver.pressBack();
      await driver.delayMs(600);
      await clickWhenReady(driver, ON.id('tag-group-field'), 10000);
      const groupInput = await findWhenReady(driver, ON.id('tag-group-name'), 5000);
      await groupInput.click();
      await groupInput.inputText('旅程项目');
      await driver.delayMs(600);
      await driver.pressBack();
      await clickWhenReady(driver, ON.id('tag-group-use'), 10000);
      await clickWhenReady(driver, ON.id('tag-save'), 10000);
      const created = await findOptional(driver, ON.text('#旅行'), 5000);
      expect(created !== null).assertTrue();
      if (created === null) { throw new Error('TAG_NOT_CREATED'); }
      for (let attempt = 0; attempt < 20; attempt++) {
        if (await driver.findComponent(ON.id('tag-name')) === null) { break; }
        await driver.delayMs(100);
      }
      await driver.delayMs(1500);
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-tags-management.png')).assertTrue();
      await clickWhenReady(driver, ON.id('tag-close'), 10000);
      await findWhenReady(driver, ON.id('settings-tags'), 5000);
      const createdTag = (await workspace.tags()).find((item) => item.name === '旅行');
      expect(createdTag !== undefined).assertTrue();
      if (createdTag === undefined) { throw new Error('TAG_NOT_PERSISTED'); }
      expect(createdTag.groupName).assertEqual('旅程项目');
      await workspace.saveExpense(taggedExpense(workspace, 'tag-ui-expense', 'UI旅行账目', [createdTag.id]));
      await workspace.saveExpense(taggedExpense(workspace, 'tag-ui-untagged', 'UI普通账目', []));
      await clickWhenReady(driver, ON.id('settings-tags'), 10000);
      await findWhenReady(driver, ON.id('tag-page'), 5000);
      await clickWhenReady(driver, ON.id('tag-close'), 10000);
      await findWhenReady(driver, ON.id('settings-tags'), 5000);
      await driver.delayMs(1200);
      expect((await workspace.snapshot(monthKey())).tags.some((item) => item.name === '旅行')).assertTrue();

      await clickWhenReady(driver, ON.id('ledger-tab-0'), 10000);
      await clickWhenReady(driver, ON.id('ledger-filter-action'), 10000);
      await clickWhenReady(driver, ON.id('ledger-tag-filter-' + createdTag.id), 10000);
      await clickWhenReady(driver, ON.text('完成'), 10000);
      for (let attempt = 0; attempt < 20; attempt++) {
        if (await driver.findComponent(ON.id('ledger-filter-sheet')) === null) { break; }
        await driver.delayMs(100);
      }
      await driver.delayMs(1500);
      await findWhenReady(driver, ON.id('tag-ui-expense'), 5000);
      expect(await driver.findComponent(ON.id('tag-ui-untagged'))).assertNull();
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-tag-filter.png')).assertTrue();

      await clickWhenReady(driver, ON.id('ledger-add-expense'), 10000);
      await clickWhenReady(driver, ON.id('expense-key-1'), 10000);
      await findWhenReady(driver, ON.id('expense-tags'), 5000);
      const form = await findOptional(driver, ON.id('expense-form-scroll'), 5000);
      expect(form !== null).assertTrue();
      if (form === null) { throw new Error('EXPENSE_FORM_NOT_FOUND'); }
      const tag = await form.scrollSearch(ON.id('expense-tag-' + createdTag.id));
      expect(tag !== null).assertTrue();
      if (tag === null) { throw new Error('EDITOR_TAG_NOT_FOUND'); }
      await tag.click();
      const addTags = await form.scrollSearch(ON.id('expense-add-tags'));
      if (addTags === null) { throw new Error('TAG_PICKER_ENTRY_NOT_FOUND'); }
      await addTags.click();
      const search = await findWhenReady(driver, ON.id('expense-tag-search'), 5000);
      await search.inputText('外卖');
      await clickWhenReady(driver, ON.id('expense-tag-choice-' + delivery.id), 10000);
      await search.inputText('用途');
      await clickWhenReady(driver, ON.id('expense-tag-choice-' + gift.id), 10000);
      await clickWhenReady(driver, ON.id('expense-tag-done'), 10000);
      expect(await form.scrollSearch(ON.id('expense-tag-' + delivery.id)) !== null).assertTrue();
      expect(await form.scrollSearch(ON.id('expense-tag-' + gift.id)) !== null).assertTrue();
      expect(await driver.screenCap(context.filesDir + '/xiaoqiao-expense-tag-selected.png')).assertTrue();
      await clickWhenReady(driver, ON.id('expense-save-without-keyboard'), 10000);
      await findWhenReady(driver, ON.id('ledger-add-expense'), 10000);
      await driver.delayMs(1200);
      const saved = (await workspace.snapshot(monthKey())).entries.find(entry =>
        entry.tagIds?.includes(delivery.id) && entry.tagIds?.includes(gift.id));
      if (saved === undefined) { throw new Error('CROSS_GROUP_TAGS_NOT_SAVED'); }
      expect(saved.tagIds?.length).assertEqual(2);

      const taggedId = 'tag-ui-expense';
      const detail = await workspace.entryDetail(taggedId);
      expect(detail.tags?.some((tagValue) => tagValue.name === '旅行')).assertTrue();

      await clickWhenReady(driver, ON.id('ledger-tab-4'), 10000);
      await clickWhenReady(driver, ON.id('settings-tags'), 10000);
      await clickWhenReady(driver, ON.id('tag-recommend-open'), 10000);
      expect(await (await findWhenReady(driver, ON.id('tag-recommend-add'), 5000)).isEnabled()).assertFalse();
      await clickWhenReady(driver, ON.id('tag-recommend-add-all'), 10000);
      await findWhenReady(driver, ON.id('tag-feedback'), 5000);
      const allTags = await workspace.tags();
      expect(allTags.length).assertEqual(10);
      expect(allTags.find(item => item.id === createdTag.id)?.groupName).assertEqual('旅程项目');
      expect(allTags.find(item => item.name === '值得复购')?.groupName).assertEqual('复盘');
      await clickWhenReady(driver, ON.id('tag-recommend-open'), 10000);
      expect(await (await findWhenReady(driver, ON.id('tag-recommend-add-all'), 5000)).isEnabled()).assertFalse();
      await driver.pressBack();
      await clickWhenReady(driver, ON.id('tag-close'), 10000);

      // Quick single-entry tagging and batch add/undo share the same long-press entry points.
      await clickWhenReady(driver, ON.id('ledger-tab-0'), 10000);
      await clickWhenReady(driver, ON.id('ledger-filter-action'), 10000);
      await clickWhenReady(driver, ON.text('重置'), 10000);
      await clickWhenReady(driver, ON.text('完成'), 10000);
      await driver.delayMs(1500);
      const taggedRow = await findWhenReady(driver, ON.id('tag-ui-expense'), 5000);
      await taggedRow.longClick();
      await clickWhenReady(driver, ON.id('ledger-menu-tags-tag-ui-expense'), 10000);
      await clickWhenReady(driver, ON.id('entrytag-choice-' + delivery.id), 10000);
      await clickWhenReady(driver, ON.id('entrytag-save'), 10000);
      for (let attempt = 0; attempt < 20; attempt++) {
        if (await driver.findComponent(ON.id('entrytag-save')) === null) { break; }
        await driver.delayMs(100);
      }
      const quickDetail = await workspace.entryDetail('tag-ui-expense');
      expect(quickDetail.tags?.some((tagValue) => tagValue.id === delivery.id) ?? false).assertTrue();

      await findWhenReady(driver, ON.id('tag-ui-untagged'), 5000);
      const batchStartRow = await findWhenReady(driver, ON.id('tag-ui-expense'), 5000);
      await batchStartRow.longClick();
      await clickWhenReady(driver, ON.id('ledger-menu-batch-tag-ui-expense'), 10000);
      await findWhenReady(driver, ON.id('tag-batch-bar'), 5000);
      await clickWhenReady(driver, ON.id('tag-ui-untagged'), 10000);
      await clickWhenReady(driver, ON.id('tag-batch-open'), 10000);
      await clickWhenReady(driver, ON.id('entrytag-choice-' + gift.id), 10000);
      await clickWhenReady(driver, ON.id('entrytag-add'), 10000);
      for (let attempt = 0; attempt < 20; attempt++) {
        if (await driver.findComponent(ON.id('entrytag-add')) === null) { break; }
        await driver.delayMs(100);
      }
      expect((await workspace.entryDetail('tag-ui-expense')).tags?.some((tagValue) => tagValue.id === gift.id) ?? false).assertTrue();
      expect((await workspace.entryDetail('tag-ui-untagged')).tags?.some((tagValue) => tagValue.id === gift.id) ?? false).assertTrue();
      const undo = await findWhenReady(driver, ON.text('撤销'), 5000);
      await undo.click();
      await driver.delayMs(1000);
      expect((await workspace.entryDetail('tag-ui-expense')).tags?.some((tagValue) => tagValue.id === gift.id) ?? false).assertFalse();
      expect((await workspace.entryDetail('tag-ui-untagged')).tags?.some((tagValue) => tagValue.id === gift.id) ?? false).assertFalse();
    });
  });
}
