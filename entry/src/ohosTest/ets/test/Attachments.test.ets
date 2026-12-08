import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { abilityDelegatorRegistry, Driver, ON } from '@kit.TestKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { describe, expect, it } from '@ohos/hypium';
import { Money } from '../../../main/ets/core/money/Money';
import { BackupFiles } from '../../../main/ets/data/backup/BackupFiles';
import { BackupZip } from '../../../main/ets/data/backup/BackupZip';
import { exportLedgerCsv } from '../../../main/ets/data/exchange/LedgerCsvExport';
import { LedgerAttachmentZipExport } from '../../../main/ets/data/exchange/LedgerAttachmentZipExport';
import { LedgerWorkspace } from '../../../main/ets/data/rdb/LedgerWorkspace';
import { DEFAULT_BOOK_ID } from '../../../main/ets/data/rdb/LedgerDatabase';
import { ExpenseCommand } from '../../../main/ets/domain/model/ExpenseRecord';
import { LedgerAttachmentDraft } from '../../../main/ets/domain/model/LedgerAttachment';
import { IncomeCommand } from '../../../main/ets/domain/model/IncomeRecord';
import { TransferCommand } from '../../../main/ets/domain/model/TransferRecord';

async function testContext(): Promise<common.UIAbilityContext> {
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

function expense(workspace: LedgerWorkspace, id: string, attachments: LedgerAttachmentDraft[],
  date: Date = new Date(2027, 2, 20, 12, 30), voucherNumber?: string): ExpenseCommand {
  const amount = Money.parse('26.00', workspace.currency);
  return { id: id, bookId: DEFAULT_BOOK_ID, categoryId: 'expense-food-breakfast',
    gross: amount, discount: Money.parse('0', workspace.currency), bookPaid: amount,
    includeInAssets: false, includeInBudget: true, note: '附件闭环',
    attachments: attachments, occurredAtMs: date.getTime(), voucherNumber: voucherNumber,
    localDate: `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`,
    timezone: Intl.DateTimeFormat().resolvedOptions().timeZone, offsetMinutes: -date.getTimezoneOffset() };
}

function pdfFixture(): string {
  const stream = 'q 1 0 0 rg 12 12 120 40 re f Q\n';
  const objects: string[] = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 144 84] /Resources << >> /Contents 4 0 R >>',
    '<< /Length ' + stream.length + ' >>\nstream\n' + stream + 'endstream'
  ];
  let pdf = '%PDF-1.4\n';
  const offsets: string[] = [];
  for (let i = 0; i < objects.length; i++) {
    offsets.push(String(pdf.length).padStart(10, '0') + ' 00000 n \n');
    pdf += (i + 1).toString() + ' 0 obj\n' + objects[i] + '\nendobj\n';
  }
  return pdf + 'xref\n0 5\n0000000000 65535 f \n' + offsets.join('') +
    'trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n' + pdf.length + '\n%%EOF\n';
}

export default function attachmentsTest() {
  describe('Attachments', () => {
    it('renders_pdf_thumbnail_in_both_themes_and_opens_native_preview', 0, async () => {
      const host = await testContext();
      const name = AppStorage.get<string>('ledgerDatabaseName') || '';
      if (!name.startsWith('xiaoqiao_app_test_ui_')) { throw new Error('MISSING_TEST_LEDGER'); }
      const id = 'pdf-followup-entry';
      const source = host.cacheDir + '/pdf-followup-' + util.generateRandomUUID() + '.pdf';
      const driver = Driver.create();
      let resourcePath = '';
      let saved = false;
      const app = host.getApplicationContext();
      const workspace = await LedgerWorkspace.open(host, name);
      try {
        await BackupFiles.write(source, new util.TextEncoder().encodeInto(pdfFixture()).buffer as ArrayBuffer);
        const attachment = await workspace.savePdfAttachment(source);
        resourcePath = workspace.backup.resources.root + '/' + attachment.relativePath;
        const now = new Date();
        const fixtureDate = new Date(now.getFullYear(), now.getMonth() - 1, 15, 12);
        await workspace.saveExpense(expense(workspace, id, [attachment], fixtureDate, 'XQ-PDF-E2E'));
        saved = true;
        const detail = await workspace.entryDetail(id);
        const detailTile = 'entry-attachment-' + detail.attachments?.[0].id;
        await (await driver.waitForComponent(ON.id('ledger-tab-0'), 5000)).click();
        await (await driver.waitForComponent(ON.id('ledger-month-selector'), 10000)).click();
        if (fixtureDate.getFullYear() < now.getFullYear()) {
          await (await driver.waitForComponent(ON.text('上一周期'), 5000)).click();
        }
        await (await driver.waitForComponent(ON.text((fixtureDate.getMonth() + 1).toString() + '月'), 5000)).click();
        const tileId = 'ledger-thumbnail-' + id + '-' + attachment.sha256;
        for (const mode of [ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT, ConfigurationConstant.ColorMode.COLOR_MODE_DARK]) {
          app.setColorMode(mode);
          const tile = await driver.waitForComponent(ON.id(tileId), 5000);
          const bounds = await tile.getBounds();
          expect(bounds.right - bounds.left).assertEqual(bounds.bottom - bounds.top);
          expect(await driver.findComponent(ON.type('Image').within(ON.id(tileId))) !== null).assertTrue();
          await driver.delayMs(500);
          const theme = mode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT ? 'light' : 'dark';
          expect(await driver.screenCap(host.filesDir + '/xiaoqiao-pdf-followup-' + theme + '.png')).assertTrue();
        }
        await (await driver.waitForComponent(ON.id(id), 5000)).click();
        const scroll = await driver.waitForComponent(ON.id('entry-detail-scroll'), 5000);
        const tile = await scroll.scrollSearch(ON.id(detailTile));
        expect(tile !== null).assertTrue();
        await tile.click();
        await driver.delayMs(1500);
        expect(await driver.screenCap(host.filesDir + '/xiaoqiao-pdf-followup-preview.png')).assertTrue();
        const title = await driver.waitForComponent(ON.text('XQ-PDF-E2E · PDF 凭证.pdf'), 5000);
        expect(title !== null).assertTrue();
        await driver.pressBack();
      } finally {
        app.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
        await BackupFiles.remove(source);
        if (saved) { await workspace.deleteEntry(id); }
        if (resourcePath.length > 0) { await BackupFiles.remove(resourcePath); }
      }
    });

    it('stores_links_previews_exports_and_updates_transaction_images', 0, async () => {
      const host = await testContext();
      const name = 'xiaoqiao_app_test_attachments_' + util.generateRandomUUID() + '.db';
      const source = host.cacheDir + '/attachment-source-' + util.generateRandomUUID() + '.png';
      const secondSource = host.cacheDir + '/attachment-source-' + util.generateRandomUUID() + '.png';
      const archive = host.cacheDir + '/attachment-export-' + util.generateRandomUUID() + '.zip';
      let resourceRoot = '';
      let resourceFile = '';
      let secondResourceFile = '';
      try {
        const png = new util.Base64Helper().decodeSync(
          'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR42mP4Eqv0nxLMMGrAqAGjBgwXAwDriXIf1SGMUgAAAABJRU5ErkJggg==');
        await BackupFiles.write(source, png.buffer as ArrayBuffer);
        const workspace = await LedgerWorkspace.open(host, name);
        resourceRoot = workspace.backup.resources.root;
        const draft = await workspace.saveImageAttachment(source, 'original');
        resourceFile = resourceRoot + '/' + draft.relativePath;
        expect((await BackupFiles.read(resourceFile, 1024 * 1024)).byteLength > 0).assertTrue();
        await workspace.saveExpense(expense(workspace, 'attachment-entry', []));
        const before = await workspace.entryDetail('attachment-entry');
        await workspace.addEntryImages(before, []);
        expect((await workspace.entryDetail(before.id)).revision).assertEqual(before.revision);
        await workspace.addEntryImages(before, [source, source]);
        const uploaded = await workspace.entryDetail(before.id);
        expect(uploaded.revision).assertEqual(before.revision + 1);
        expect(uploaded.note).assertEqual(before.note);
        expect(uploaded.paidMinor).assertEqual(before.paidMinor);
        expect((uploaded.attachments || []).length).assertEqual(1);
        let rejected = false;
        try { await workspace.addEntryImages(before, [source]); }
        catch (error) { rejected = (error as Error).message === 'ENTRY_IMAGES_CHANGED'; }
        expect(rejected).assertTrue();
        expect((await workspace.entryDetail(before.id)).revision).assertEqual(uploaded.revision);
        await workspace.createAccount({ id: 'attachment-source-account', name: '附件储蓄卡', kind: 'asset',
          styleKey: 'bank_card', includeInNetAssets: true, opening: Money.parse('100', workspace.currency) });
        await workspace.createAccount({ id: 'attachment-target-account', name: '附件微信', kind: 'asset',
          styleKey: 'wechat_pay', includeInNetAssets: true, opening: Money.parse('0', workspace.currency) });
        const incomeAmount = Money.parse('20', workspace.currency);
        const income: IncomeCommand = { id: 'attachment-income', bookId: DEFAULT_BOOK_ID,
          categoryId: 'income-salary', amount: incomeAmount, bookAmount: incomeAmount,
          accountId: undefined, accountAmount: undefined, includeInAssets: false,
          tagIds: [], attachments: [draft], note: '附件收入', occurredAtMs: new Date(2027, 2, 20, 13).getTime(),
          localDate: '2027-03-20', timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          offsetMinutes: -new Date(2027, 2, 20, 13).getTimezoneOffset() };
        await workspace.saveIncome(income);
        const transferAmount = Money.parse('10', workspace.currency);
        const transfer: TransferCommand = { id: 'attachment-transfer', bookId: DEFAULT_BOOK_ID,
          fromAccountId: 'attachment-source-account', toAccountId: 'attachment-target-account',
          amount: transferAmount, includeInAssets: true, tagIds: [], attachments: [draft],
          note: '附件转账', occurredAtMs: new Date(2027, 2, 20, 14).getTime(),
          localDate: '2027-03-20', timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          offsetMinutes: -new Date(2027, 2, 20, 14).getTimezoneOffset() };
        await workspace.saveTransfer(transfer);
        const snapshot = await workspace.snapshot('2027-03');
        expect(snapshot.entries.length).assertEqual(3);
        for (const entry of snapshot.entries) {
          expect((entry.attachments || []).length).assertEqual(1);
          expect(entry.attachments?.[0].sha256).assertEqual(draft.sha256);
        }
        const detail = await workspace.entryDetail('attachment-entry');
        expect((detail.attachments || []).length).assertEqual(1);
        expect(detail.attachments?.[0].filePath).assertEqual(resourceFile);
        await LedgerAttachmentZipExport.exportTo(archive, snapshot, exportLedgerCsv(snapshot), resourceRoot, host);
        const parts = BackupZip.decodeOffice(await BackupFiles.read(archive));
        expect(parts.some((part) => part.path === 'docProps/xiaoqiao-entries.csv')).assertTrue();
        expect(parts.some((part) => part.path === 'docProps/attachments.json')).assertTrue();
        expect(parts.some((part) => part.path === 'xl/media/' + draft.sha256 + '.png')).assertTrue();
        const secondPng = new util.Base64Helper().decodeSync(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+j2xkAAAAASUVORK5CYII=');
        await BackupFiles.write(secondSource, secondPng.buffer as ArrayBuffer);
        await workspace.addEntryImages(detail, [source, secondSource]);
        const appended = await workspace.entryDetail(detail.id);
        secondResourceFile = appended.attachments?.[1].filePath || '';
        expect((appended.attachments || []).length).assertEqual(2);
        expect(appended.attachments?.[0].id).assertEqual(detail.attachments?.[0].id);
        expect(appended.revision).assertEqual(detail.revision + 1);
        await workspace.addEntryImages(appended, [secondSource]);
        expect((await workspace.entryDetail(detail.id)).revision).assertEqual(appended.revision);
        const changed = expense(workspace, 'attachment-entry', []);
        await workspace.updateExpense(changed, appended.revision);
        expect(((await workspace.entryDetail('attachment-entry')).attachments || []).length).assertEqual(0);
        expect(((await workspace.entryDetail('attachment-income')).attachments || []).length).assertEqual(1);
        expect(((await workspace.entryDetail('attachment-transfer')).attachments || []).length).assertEqual(1);
      } finally {
        await LedgerWorkspace.close(name);
        await relationalStore.deleteRdbStore(host, name);
        if (resourceFile.length > 0) { await BackupFiles.remove(resourceFile); }
        if (secondResourceFile.length > 0) { await BackupFiles.remove(secondResourceFile); }
        if (resourceRoot.length > 0) {
          await BackupFiles.remove(resourceRoot + '/images');
          await BackupFiles.remove(resourceRoot);
        }
        if (await fs.access(source)) { await BackupFiles.remove(source); }
        if (await fs.access(secondSource)) { await BackupFiles.remove(secondSource); }
        if (await fs.access(archive)) { await BackupFiles.remove(archive); }
      }
    });

    it('opens_attachment_section_in_expense_editor', 0, async () => {
      const host = await testContext();
      const driver = Driver.create();
      await driver.waitForComponent(ON.id('ledger-tab-0'), 10000);
      await (await driver.findComponent(ON.id('ledger-tab-0'))).click();
      await (await driver.waitForComponent(ON.id('ledger-add-expense'), 5000)).click();
      const categories = await driver.waitForComponent(ON.id('expense-categories'), 5000);
      const bounds = await categories.getBounds();
      const centerX = Math.round((bounds.left + bounds.right) / 2);
      await driver.swipe(centerX, bounds.bottom - 40, centerX, bounds.top + 40, 600);
      await driver.waitForComponent(ON.id('expense-categories-compact'), 5000);
      const formScroll = await driver.waitForComponent(ON.id('expense-form-scroll'), 5000);
      const card = await formScroll.scrollSearch(ON.id('expense-attachment-card'));
      expect(card !== null).assertTrue();
      expect(await driver.waitForComponent(ON.id('expense-attachment-add').enabled(true), 5000) !== null).assertTrue();
      expect(await driver.waitForComponent(ON.id('expense-attachment-quality'), 5000) !== null).assertTrue();
      expect(await driver.findComponent(ON.id('expense-attachment-list'))).assertNull();
      expect(await driver.screenCap(host.filesDir + '/xiaoqiao-expense-attachments.png')).assertTrue();
      await (await driver.findComponent(ON.id('expense-close'))).click();
      const source = host.cacheDir + '/attachment-ui-' + util.generateRandomUUID() + '.png';
      const databaseName = AppStorage.get<string>('ledgerDatabaseName') || '';
      const workspace = await LedgerWorkspace.open(host, databaseName);
      const png = new util.Base64Helper().decodeSync(
        'iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAGUlEQVR42mP4Eqv0nxLMMGrAqAGjBgwXAwDriXIf1SGMUgAAAABJRU5ErkJggg==');
      try {
        await BackupFiles.write(source, png.buffer as ArrayBuffer);
        const draft = await workspace.saveImageAttachment(source);
        const now = new Date();
        const localDate = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}-` +
          String(now.getDate()).padStart(2, '0');
        const amount = Money.parse('18.00', workspace.currency);
        await workspace.saveExpense({ id: 'attachment-ui-entry', bookId: DEFAULT_BOOK_ID,
          categoryId: 'expense-food-breakfast', gross: amount, discount: Money.parse('0', workspace.currency),
          bookPaid: amount, includeInAssets: false, includeInBudget: false, note: '附件详情截图',
          attachments: [draft], occurredAtMs: now.getTime(), localDate: localDate,
          timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          offsetMinutes: -now.getTimezoneOffset() });
        await (await driver.waitForComponent(ON.id('ledger-tab-4'), 5000)).click();
        const settings = await driver.waitForComponent(ON.id('settings-scroll'), 5000);
        await (await settings.scrollSearch(ON.id('settings-ledger-export'))).click();
        await driver.waitForComponent(ON.id('ledger-export-page'), 5000);
        await (await driver.findComponent(ON.id('ledger-export-close'))).click();
        await (await driver.waitForComponent(ON.id('ledger-tab-0'), 5000)).click();
        const listThumbnail = await driver.waitForComponent(ON.id('ledger-thumbnail-attachment-ui-entry-' + draft.sha256), 5000);
        const subtitle = await driver.waitForComponent(ON.id('ledger-entry-subtitle-attachment-ui-entry'), 5000);
        expect((await listThumbnail.getBounds()).left).assertEqual((await subtitle.getBounds()).left);
        await (await driver.waitForComponent(ON.id('attachment-ui-entry'), 5000)).click();
        const detailScroll = await driver.waitForComponent(ON.id('entry-detail-scroll'), 5000);
        expect(await detailScroll.scrollSearch(ON.id('entry-detail-note-section').within(ON.id('entry-detail-receipt'))) !== null)
          .assertTrue();
        expect(await (await driver.waitForComponent(ON.id('entry-detail-note'), 5000)).getText()).assertEqual('附件详情截图');
        const gallery = await driver.waitForComponent(ON.id('entry-detail-attachments'), 5000);
        const addImage = await driver.waitForComponent(ON.id('entry-detail-add-image').enabled(true), 5000);
        expect(await driver.screenCap(host.filesDir + '/xiaoqiao-entry-attachments.png')).assertTrue();
        const detail = await workspace.entryDetail('attachment-ui-entry');
        const attachmentId = detail.attachments?.[0].id || '';
        const firstImage = await driver.findComponent(ON.id('entry-attachment-' + attachmentId));
        const firstImageBounds = await firstImage.getBounds();
        expect(firstImageBounds.left).assertEqual((await gallery.getBounds()).left);
        expect((await addImage.getBounds()).left > firstImageBounds.right).assertTrue();
        await firstImage.click();
        await driver.waitForComponent(ON.id('entry-attachment-preview-image'), 5000);
        await driver.delayMs(1500);
        expect(await driver.screenCap(host.filesDir + '/xiaoqiao-entry-attachment-preview.png')).assertTrue();
      } finally {
        if (await fs.access(source)) { await BackupFiles.remove(source); }
      }
    });
  });
}
