import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { abilityDelegatorRegistry, Driver, ON } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { DEFAULT_BOOK_ID } from '../../../main/ets/data/rdb/LedgerDatabase';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { RecurringAmountMigration } from '../../../main/ets/data/rdb/RecurringAmountMigration';
import { RdbSession } from '../../../main/ets/data/rdb/RdbSession';
import { Money } from '../../../main/ets/core/money/Money';
import { RecurringOccurrenceView, RecurringRuleView } from '../../../main/ets/domain/model/RecurringEntry';
import { BackupFiles } from '../../../main/ets/data/backup/BackupFiles';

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
  await workspace.saveExpense({ id: 'rent-seed', bookId: DEFAULT_BOOK_ID, categoryId: 'expense-food-0',
    gross: amount, discount: zero, bookPaid: amount, includeInBudget: true, includeInAssets: false,
    note: 'Rent fixture', occurredAtMs: Date.parse('2026-01-01T12:00:00+08:00'), localDate: '2026-01-01',
    timezone: 'Asia/Shanghai', offsetMinutes: 480 });
  const id = await workspace.createRecurringRule({
    name: 'Rent fixture', kind: 'expense', categoryId: 'expense-food-0', currencyId: workspace.currency.id,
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
    it('upgrades_v26_and_restores_dated_amount_changes_without_reposting', 0, async () => {
      const host = await context();
      const name = 'xiaoqiao_app_test_recurring_amount_' + util.generateRandomUUID() + '.db';
      const path = host.cacheDir + '/' + name + '.xqbackup';
      let step = 'seed isolated ledger';
      try {
        let workspace = await LedgerWorkspace.open(host, name);
        const id = await rent(workspace);
        const initial = await chronological(workspace, id);
        expect(initial.length).assertEqual(5);
        await LedgerWorkspace.close(name);
        step = 'prepare V26 fixture';
        const fixture = await relationalStore.getRdbStore(host, { name: name, securityLevel: relationalStore.SecurityLevel.S1 });
        try {
          await RdbSession.forStore(fixture).write(async (db: relationalStore.RdbStore): Promise<void> => {
            await db.executeSql('DROP VIEW v_recurring_amount_occurrences');
            await db.executeSql('DROP TRIGGER recurring_amount_segments_cleanup');
            await db.executeSql('DROP TABLE recurring_amount_segments');
            await db.executeSql("DELETE FROM db_meta WHERE key='recurring_amount_schema_checksum'");
            await db.executeSql('DELETE FROM schema_migrations WHERE version=27');
          });
          expect(await RecurringAmountMigration.status(fixture)).assertEqual(26);
        } finally { await fixture.close(); }
        step = 'upgrade V26';
        workspace = await LedgerWorkspace.open(host, name);
        expect(await fs.access(host.databaseDir + '/rdb/' + RecurringAmountMigration.backupName(name))).assertTrue();
        expect((await rule(workspace, id)).amountSegments.length).assertEqual(0);
        expect((await chronological(workspace, id))[3].amountMinor).assertEqual('170000');

        step = 'save segment and reject stale confirmation';
        const oldRule = await rule(workspace, id);
        let invalidDate = '';
        try {
          await workspace.saveRecurringAmountSegment(id, { effectiveLocalDate: '2026-03-04', amountMinor: '180000' }, oldRule.revision);
        } catch (error) { invalidDate = (error as Error).message; }
        expect(invalidDate).assertEqual('RECURRING_AMOUNT_DATE_INVALID');
        await workspace.saveRecurringAmountSegment(id, { effectiveLocalDate: '2026-03-01', amountMinor: '180000' }, oldRule.revision);
        let stale = '';
        try {
          await workspace.confirmRecurringOccurrence(initial[2].occurrenceId, undefined, initial[2].occurrenceRevision);
        } catch (error) { stale = (error as Error).message; }
        expect(stale).assertEqual('RECURRING_OCCURRENCE_CHANGED');
        const after = await chronological(workspace, id);
        expect(after[0].status).assertEqual('posted');
        expect(after[0].paidMinor).assertEqual('150000');
        expect(after[1].status).assertEqual('skipped');
        expect(after[2].paidMinor).assertEqual('180000');
        expect(after[3].amountMinor).assertEqual('170000');
        expect(after[3].actualLocalDate).assertEqual('2026-04-08');
        expect(after[3].accountId).assertEqual('recurring-amount-wallet');
        expect(after[4].paidMinor).assertEqual('180000');
        const transaction = await workspace.confirmOccurrenceForUser(after[2].occurrenceId);
        expect((await workspace.entryDetail(transaction)).paidMinor).assertEqual('180000');

        step = 'package export and restore';
        await workspace.backup.exportTo(path);
        await workspace.saveRecurringAmountSegment(id, { effectiveLocalDate: '2026-05-01', amountMinor: '190000' },
          (await rule(workspace, id)).revision);
        await workspace.backup.prepare(path);
        await workspace.backup.restore();
        await LedgerWorkspace.close(name);
        workspace = await LedgerWorkspace.open(host, name);
        await workspace.syncRecurringOccurrences();
        await workspace.syncRecurringOccurrences();
        const restored = await chronological(workspace, id);
        expect(restored.length).assertEqual(5);
        expect(restored[0].transactionId).assertEqual('rent-seed');
        expect(restored[1].status).assertEqual('skipped');
        expect(restored[2].transactionId).assertEqual(transaction);
        expect(restored[3].amountMinor).assertEqual('170000');
        expect(restored[4].paidMinor).assertEqual('180000');
        expect((await rule(workspace, id)).amountSegments.length).assertEqual(1);
        await workspace.deleteRecurringRule(id);
        expect((await workspace.recurringOverview()).length).assertEqual(0);
      } catch (error) {
        throw new Error(step + ': ' + (error as Error).message);
      } finally {
        await LedgerWorkspace.close(name);
        await relationalStore.deleteRdbStore(host, name);
        await BackupFiles.remove(path);
        await BackupFiles.remove(host.databaseDir + '/rdb/' + RecurringAmountMigration.backupName(name));
      }
    });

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
