import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { abilityDelegatorRegistry, Driver, ON } from '@kit.TestKit';
import { describe, expect, it } from '@ohos/hypium';
import { LedgerDatabase, DEFAULT_BOOK_ID } from '../../../main/ets/data/rdb/LedgerDatabase';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { ExpenseCommand } from '../../../main/ets/domain/model/ExpenseRecord';
import { ExpenseLineInput, RecoveryLineAllocationView } from '../../../main/ets/domain/model/ExpenseLine';
import { ExpenseShareMemberInput, ExpenseShareMemberView, ShareRefundAllocationInput, ShareRefundAllocationView } from '../../../main/ets/domain/model/ExpenseShare';
import { StatisticsEntry } from '../../../main/ets/domain/model/LedgerStatistics';
import { Money } from '../../../main/ets/core/money/Money';

function command(workspace: LedgerWorkspace, id: string, account: string, gross: string, discount: string,
  budget: boolean = true, assets: boolean = true, february: boolean = false, note: string = '编辑测试',
  categoryLines?: ExpenseLineInput[], shareMembers?: ExpenseShareMemberInput[], fixtureDate?: Date): ExpenseCommand {
  const date = fixtureDate ?? (february ? new Date(2027, 1, 15, 12, 30) : new Date(2026, 10, 15, 12, 30));
  const amount = Money.parse(gross, workspace.currency);
  const reduction = Money.parse(discount, workspace.currency);
  const paid = amount.subtract(reduction);
  return { id: id, bookId: DEFAULT_BOOK_ID, categoryId: 'expense-food-lunch', gross: amount, discount: reduction, bookPaid: paid,
    accountId: account || undefined, accountPaid: account ? paid : undefined,
    includeInAssets: assets, includeInBudget: budget, note: note, occurredAtMs: date.getTime(),
    categoryLines: categoryLines, shareMembers: shareMembers,
    localDate: localDate(date), timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
    offsetMinutes: -date.getTimezoneOffset() };
}

function localDate(date: Date): string {
  return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
}

function sharedExpense(workspace: LedgerWorkspace, id: string, fixtureDate?: Date, accountId: string = 'account-a'): ExpenseCommand {
  return command(workspace, id, accountId, '240', '0', true, true, false, 'Shared recovery regression',
    [
      { categoryId: 'expense-food-lunch', amountMinor: '14000', bookMinor: '14000' },
      { categoryId: 'expense-transport', amountMinor: '10000', bookMinor: '10000' }
    ],
    [
      { name: 'Self', isSelf: true, shareMinor: '8000', bookShareMinor: '8000' },
      { name: 'Lin', isSelf: false, shareMinor: '8000', bookShareMinor: '8000' },
      { name: 'Chen', isSelf: false, shareMinor: '8000', bookShareMinor: '8000' }
    ], fixtureDate);
}

async function balances(host: common.Context, name: string, first: string, second: string): Promise<void> {
  await LedgerWorkspace.close(name);
  const db = await LedgerDatabase.open(host, name);
  try {
    const rows = await db.querySql('SELECT account_id,CAST(balance_minor AS TEXT) FROM v_account_balances ORDER BY account_id');
    try {
      expect(rows.rowCount).assertEqual(2);
      expect(rows.goToNextRow()).assertTrue(); expect(rows.getString(1)).assertEqual(first);
      expect(rows.goToNextRow()).assertTrue(); expect(rows.getString(1)).assertEqual(second);
    } finally { rows.close(); }
  } finally { await db.close(); }
}

async function seedAccounts(db: relationalStore.RdbStore): Promise<void> {
  for (const id of ['account-a', 'account-b']) {
    await db.insert('accounts', { id: id, name: id, kind: 'asset', currency_id: 'CNY', created_at_ms: 1, updated_at_ms: 1 });
  }
}

async function testContext(): Promise<common.UIAbilityContext> {
  const delegator = abilityDelegatorRegistry.getAbilityDelegator();
  try { return (await delegator.getCurrentTopAbility()).context; }
  catch (_) { /* Class-only runs may start before the UI ability is on top. */ }
  const monitor: abilityDelegatorRegistry.AbilityMonitor = { abilityName: 'EntryAbility', moduleName: 'entry' };
  await delegator.addAbilityMonitor(monitor);
  try {
    await delegator.startAbility({ bundleName: 'cn.oicode.xiaoqiao', abilityName: 'EntryAbility' });
    return (await delegator.waitAbilityMonitor(monitor, 10000)).context;
  } finally { await delegator.removeAbilityMonitor(monitor); }
}

export default function entryEditTest() {
  describe('EntryEdit', () => {
    it('refund_and_settlement_reject_stale_edits_and_keep_split_statistics', 0, async () => {
      const host = await testContext();
      const name = 'xiaoqiao_app_test_recovery_revision_' + util.generateRandomUUID() + '.db';
      const id = 'shared-edit-target';
      try {
        const db = await LedgerDatabase.open(host, name);
        try { await seedAccounts(db); } finally { await db.close(); }
        const workspace = await LedgerWorkspace.open(host, name);
        const expense = sharedExpense(workspace, id);
        await workspace.saveExpense(expense);
        const beforeRefund = await workspace.entryDetail(id);
        const lines = beforeRefund.expenseLines || [];
        const members = beforeRefund.shareMembers || [];
        expect(lines.length).assertEqual(2);
        expect(members.length).assertEqual(3);
        const date = new Date(2026, 11, 5, 12);
        await workspace.saveRecovery({
          id: 'shared-refund', transactionId: id, bookId: DEFAULT_BOOK_ID, kind: 'refund', accountId: 'account-a',
          amountMinor: '6000', bookMinor: '6000', localDate: '2026-12-05', occurredAtMs: date.getTime(),
          offsetMinutes: -date.getTimezoneOffset(), note: '',
          lineAllocations: [
            { lineId: lines[0].id, amountMinor: '3500', bookMinor: '3500' },
            { lineId: lines[1].id, amountMinor: '2500', bookMinor: '2500' }
          ],
          shareMemberRefunds: members.map((member: ExpenseShareMemberView): ShareRefundAllocationInput =>
            ({ memberId: member.id, amountMinor: '2000', bookMinor: '2000' }))
        });
        const stale = command(workspace, id, 'account-b', '240', '0', true, true, false, 'stale-form');
        let conflict = '';
        try { await workspace.updateExpense(stale, beforeRefund.revision); }
        catch (error) { conflict = (error as Error).message; }
        expect(conflict).assertEqual('TRANSACTION_CHANGED');
        const beforeSettlement = await workspace.entryDetail(id);
        expect(beforeSettlement.recoveries?.length).assertEqual(1);
        expect(beforeSettlement.recoveries?.[0].amountMinor).assertEqual('6000');
        expect(beforeSettlement.accountId).assertEqual('account-a');
        expect(beforeSettlement.note).assertEqual(expense.note);
        const personal = await workspace.statistics('2026-11-01', '2026-12-01', 'expense', 'month');
        expect(personal.totalMinor).assertEqual('8000');
        const refunded = await workspace.statisticsEntries('2026-12-01', '2027-01-01', 'expense', '');
        expect(refunded.reduce((sum: bigint, item: StatisticsEntry): bigint =>
          sum + BigInt(item.amountMinor), BigInt(0)).toString()).assertEqual('-2000');
        expect((await workspace.snapshot('2026-12')).budgetUsedMinor).assertEqual('-2000');

        for (const member of members) {
          if (member.isSelf) { continue; }
          await workspace.saveShareSettlement({ memberId: member.id, direction: 'received', accountId: 'account-a',
            amountMinor: '6000', localDate: '2026-12-05', occurredAtMs: date.getTime(), offsetMinutes: -date.getTimezoneOffset() });
        }
        conflict = '';
        try { await workspace.updateExpense(stale, beforeSettlement.revision); }
        catch (error) { conflict = (error as Error).message; }
        expect(conflict).assertEqual('TRANSACTION_CHANGED');
        const final = await workspace.entryDetail(id);
        expect(final.revision).assertEqual(beforeSettlement.revision + 2);
        expect(final.note).assertEqual(expense.note);
        expect(final.paidMinor).assertEqual('24000');
        expect(final.accountId).assertEqual('account-a');
        expect(final.recoveries?.length).assertEqual(1);
        expect(final.shareSettlements?.length).assertEqual(2);
        expect(final.shareMembers?.filter((member: ExpenseShareMemberView): boolean =>
          !member.isSelf && member.pendingMinor === '0').length).assertEqual(2);
        await balances(host, name, '-6000', '0');
      } finally { await LedgerWorkspace.close(name); await relationalStore.deleteRdbStore(host, name); }
    });

    it('records_next_month_refund_and_settlement_from_receipt_ui', 0, async () => {
      const host = await testContext();
      const name = AppStorage.get<string>('ledgerDatabaseName') || '';
      if (!name.startsWith('xiaoqiao_app_test_ui_')) { throw new Error('MISSING_TEST_LEDGER'); }
      const workspace = await LedgerWorkspace.open(host, name);
      const accountId = 'refund-ui-fixture-account';
      await workspace.createAccount({ id: accountId, name: 'Refund fixture account', kind: 'asset',
        styleKey: 'cash', includeInNetAssets: true, opening: Money.parse('0', workspace.currency) });
      const id = 'shared-recovery-ui';
      const now = new Date();
      const prior = new Date(now.getFullYear(), now.getMonth() - 1, 15, 12);
      await workspace.saveExpense(sharedExpense(workspace, id, prior, accountId));
      const driver = Driver.create();
      let step = 'switch to source month';
      try {
        await (await driver.waitForComponent(ON.id('ledger-tab-0'), 10000)).click();
        await (await driver.waitForComponent(ON.id('ledger-month-selector'), 10000)).click();
        if (prior.getFullYear() < now.getFullYear()) {
          await (await driver.waitForComponent(ON.text('上一周期'), 5000)).click();
        }
        await (await driver.waitForComponent(ON.text((prior.getMonth() + 1).toString() + '月'), 5000)).click();
        step = 'open refund editor';
        await (await driver.waitForComponent(ON.id(id), 5000)).click();
        const menuButton = await driver.waitForComponent(ON.id('entry-detail-more').enabled(true), 10000);
        await menuButton.click();
        let refundAction = await driver.waitForComponent(ON.id('entry-detail-menu-refund').enabled(true), 1500);
        if (refundAction === null) {
          await menuButton.click();
          refundAction = await driver.waitForComponent(ON.id('entry-detail-menu-refund').enabled(true), 5000);
        }
        if (refundAction === null) { throw new Error('MISSING_REFUND_MENU_ACTION'); }
        await refundAction.click();
        await (await driver.waitForComponent(ON.id('recovery-amount'), 5000)).click();
        for (const key of ['6', '0']) {
          await (await driver.waitForComponent(ON.id('recovery-amount-key-' + key), 5000)).click();
        }
        await (await driver.waitForComponent(ON.id('recovery-amount-hide-keyboard'), 5000)).click();
        step = 'save refund';
        await (await driver.waitForComponent(ON.id('recovery-save'), 5000)).click();
        for (let i = 0; i < 40 && await driver.findComponent(ON.id('recovery-save')) !== null; i++) {
          await driver.delayMs(100);
        }
        const refunded = await workspace.entryDetail(id);
        const recovery = refunded.recoveries?.[0];
        expect(recovery?.amountMinor).assertEqual('6000');
        expect(recovery?.localDate).assertEqual(localDate(now));
        expect(recovery?.lineAllocations?.length).assertEqual(2);
        expect(recovery?.shareRefunds?.length).assertEqual(3);
        expect(recovery?.lineAllocations?.map((line: RecoveryLineAllocationView): string => line.amountMinor)
          .sort().join(',')).assertEqual('2500,3500');
        expect(recovery?.shareRefunds?.every((member: ShareRefundAllocationView): boolean =>
          member.amountMinor === '2000' && member.bookMinor === '2000')).assertTrue();
        const friend = refunded.shareMembers?.find((member: ExpenseShareMemberView): boolean => !member.isSelf);
        if (friend === undefined) { throw new Error('MISSING_REFUND_MEMBER'); }
        expect(friend.pendingMinor).assertEqual('6000');
        step = 'save member settlement';
        const scroll = await driver.waitForComponent(ON.id('entry-detail-scroll'), 5000);
        const memberRow = await scroll.scrollSearch(ON.id('share-member-' + friend.id));
        await memberRow.click();
        await (await driver.waitForComponent(ON.text('填入剩余'), 5000)).click();
        await (await driver.waitForComponent(ON.id('share-settlement-save'), 5000)).click();
        for (let i = 0; i < 40 && await driver.findComponent(ON.id('share-settlement-save')) !== null; i++) {
          await driver.delayMs(100);
        }
        const settled = await workspace.entryDetail(id);
        expect(settled.shareSettlements?.[0].amountMinor).assertEqual('6000');
        expect(settled.shareMembers?.find((member: ExpenseShareMemberView): boolean => member.id === friend.id)
          ?.pendingMinor).assertEqual('0');
      } catch (error) {
        await driver.screenCap(host.filesDir + '/xiaoqiao-recovery-ui-check.png');
        throw new Error('Recovery UI ' + step + ': ' + (error as Error).message);
      }
    });

    it('edit_moves_account_month_flags_and_rolls_back_conflicts', 0, async () => {
      const ability = await abilityDelegatorRegistry.getAbilityDelegator().getCurrentTopAbility();
      const host = ability.context;
      const name = 'xiaoqiao_app_test_edit_' + util.generateRandomUUID() + '.db';
      try {
        const db = await LedgerDatabase.open(host, name);
        try {
          await seedAccounts(db);
          await db.executeSql("CREATE TRIGGER reject_edit_publish BEFORE UPDATE OF posting_state ON transactions WHEN NEW.posting_state='posted' AND NEW.note='reject-edit' BEGIN SELECT RAISE(ABORT,'edit publish failure'); END");
        } finally { await db.close(); }
        let workspace = await LedgerWorkspace.open(host, name);
        await workspace.saveExpense(command(workspace, 'edit-target', 'account-a', '20', '2'));
        let detail = await workspace.entryDetail('edit-target');
        expect(detail.categoryPath).assertEqual('餐饮 / 午餐');
        expect(detail.imported).assertFalse();
        expect(detail.revision).assertEqual(1); expect(detail.canEdit).assertTrue();
        await balances(host, name, '-1800', '0');
        workspace = await LedgerWorkspace.open(host, name);
        await workspace.updateExpense(command(workspace, 'edit-target', 'account-b', '35', '5', false, true, true), 1);
        expect((await workspace.snapshot('2026-11')).entries.length).assertEqual(0);
        let snapshot = await workspace.snapshot('2027-02');
        expect(snapshot.entries.length).assertEqual(1); expect(snapshot.entries[0].id).assertEqual('edit-target');
        expect(snapshot.expenseMinor).assertEqual('3000'); expect(snapshot.budgetUsedMinor).assertEqual('0');
        await balances(host, name, '0', '-3000');
        workspace = await LedgerWorkspace.open(host, name);
        await workspace.updateExpense(command(workspace, 'edit-target', 'account-b', '35', '5', true, false, true), 2);
        expect((await workspace.snapshot('2027-02')).budgetUsedMinor).assertEqual('3000');
        await balances(host, name, '0', '0');
        workspace = await LedgerWorkspace.open(host, name);
        await workspace.updateExpense(command(workspace, 'edit-target', '', '35', '5', true, true, true), 3);
        let conflict = false;
        try { await workspace.updateExpense(command(workspace, 'edit-target', 'account-a', '99', '0'), 1); }
        catch (error) { conflict = (error as Error).message === 'TRANSACTION_CHANGED'; }
        expect(conflict).assertTrue();
        let rejected = false;
        try { await workspace.updateExpense(command(workspace, 'edit-target', 'account-a', '80', '0', true, true, false, 'reject-edit'), 4); }
        catch (_) { rejected = true; }
        expect(rejected).assertTrue();
        detail = await workspace.entryDetail('edit-target');
        expect(detail.revision).assertEqual(4); expect(detail.paidMinor).assertEqual('3000');
        expect(detail.accountId).assertEqual(''); expect(detail.localDate).assertEqual('2027-02-15');
        snapshot = await workspace.snapshot('2027-02');
        expect(snapshot.entries.length).assertEqual(1); expect(snapshot.budgetUsedMinor).assertEqual('3000');
        await balances(host, name, '0', '0');
        workspace = await LedgerWorkspace.open(host, name);
        await workspace.deleteEntry('edit-target');
        let deleted = false;
        try { await workspace.updateExpense(command(workspace, 'edit-target', '', '1', '0'), 4); } catch (_) { deleted = true; }
        expect(deleted).assertTrue();
        let missing = false;
        try { await workspace.entryDetail('edit-target'); } catch (_) { missing = true; }
        expect(missing).assertTrue();
        await LedgerWorkspace.close(name);
        const verify = await LedgerDatabase.open(host, name);
        try {
          const rows = await verify.querySql("SELECT COUNT(*),SUM(CASE WHEN posting_state='draft' THEN 1 ELSE 0 END) FROM transactions");
          try { expect(rows.goToFirstRow()).assertTrue(); expect(rows.getLong(0)).assertEqual(1); expect(rows.getLong(1)).assertEqual(0); }
          finally { rows.close(); }
        } finally { await verify.close(); }
      } finally { await LedgerWorkspace.close(name); await relationalStore.deleteRdbStore(host, name); }
    });

    it('edit_preserves_import_identity_and_balance_policy', 0, async () => {
      const ability = await abilityDelegatorRegistry.getAbilityDelegator().getCurrentTopAbility();
      const host = ability.context;
      const name = 'xiaoqiao_app_test_edit_import_' + util.generateRandomUUID() + '.db';
      try {
        const db = await LedgerDatabase.open(host, name);
        const date = new Date(2026, 10, 15, 12, 30);
        try {
          await seedAccounts(db);
          await db.insert('import_batches', { id: 'batch', book_id: DEFAULT_BOOK_ID, file_sha256: 'fixture', file_name: 'fixture.csv',
            sheet_name: '', header_row: 1, profile_snapshot_json: '{}', status: 'committing', total_count: 1,
            selected_count: 1, skipped_count: 0, confirmed_at_ms: 1, created_at_ms: 1 });
          await db.insert('import_rows', { id: 'source-row', batch_id: 'batch', row_number: 2, raw_json: '{}', validation_status: 'valid', selected: 1 });
          await db.insert('transactions', { id: 'imported', book_id: DEFAULT_BOOK_ID, kind: 'expense', category_id: 'expense-food-lunch',
            currency_id: 'CNY', gross_minor: 1300, discount_minor: 200, paid_minor: 1100, book_currency_id: 'CNY', book_minor: 1100,
            include_in_budget: 1, include_in_assets: 1, balance_mode: 'preserve', import_batch_id: 'batch', import_row_id: 'source-row',
            occurred_at_ms: date.getTime(), occurred_local_date: '2026-11-15', occurred_timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
            occurred_offset_minutes: -date.getTimezoneOffset(), created_at_ms: 1, updated_at_ms: 1 });
          await db.insert('account_movements', { id: 'leg', transaction_id: 'imported', account_id: 'account-a', currency_id: 'CNY',
            leg: 'expense', delta_minor: -1100, occurred_at_ms: date.getTime() });
          await db.executeSql("UPDATE transactions SET posting_state='posted' WHERE id='imported'");
          await db.executeSql("UPDATE import_batches SET status='committed',committed_at_ms=2 WHERE id='batch'");
        } finally { await db.close(); }
        const workspace = await LedgerWorkspace.open(host, name);
        const detail = await workspace.entryDetail('imported');
        expect(detail.balanceMode).assertEqual('preserve');
        expect(detail.imported).assertTrue();
        await workspace.updateExpense(command(workspace, 'imported', 'account-b', '22', '2'), detail.revision);
        expect((await workspace.entryDetail('imported')).balanceMode).assertEqual('preserve');
        expect((await workspace.entryDetail('imported')).imported).assertTrue();
        expect((await workspace.snapshot('2026-11')).budgetUsedMinor).assertEqual('2000');
        await balances(host, name, '0', '0');
        const verify = await LedgerDatabase.open(host, name);
        try {
          const rows = await verify.querySql("SELECT id,revision,import_row_id,import_batch_id,balance_mode FROM transactions WHERE id='imported'");
          try {
            expect(rows.goToFirstRow()).assertTrue(); expect(rows.getString(0)).assertEqual('imported');
            expect(rows.getLong(1)).assertEqual(2); expect(rows.getString(2)).assertEqual('source-row');
            expect(rows.getString(3)).assertEqual('batch'); expect(rows.getString(4)).assertEqual('preserve');
          } finally { rows.close(); }
        } finally { await verify.close(); }
      } finally { await LedgerWorkspace.close(name); await relationalStore.deleteRdbStore(host, name); }
    });
  });
}
