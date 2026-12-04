import { matchImportedAccount } from '../../domain/model/ImportedAccountMatch';
import { FxEntrySnapshot, parseFxEntry } from '../../domain/model/FxEntrySnapshot';
import { validateConversion } from '../../core/money/FxConversion';
import { RdbFxSnapshots } from './RdbFxSnapshots';
import { OfficialExchangeRates } from '../exchange/OfficialExchangeRates';
import { currencyUnit } from '../../core/money/Currencies';
import { ExchangeRate } from '../../core/money/ExchangeRate';
import { RdbRecoveryRepository } from './RdbRecoveryRepository';
import { relationalStore } from '@kit.ArkData';
import { util } from '@kit.ArkTS';
import { Money } from '../../core/money/Money';
import { validTransferAccounts } from '../../domain/model/TransferRecord';
import { validateLedgerLocation } from '../../domain/model/LedgerLocation';
import { balanceSnapshotImportId, CsvPreviewRow } from '../exchange/LedgerCsvImport';
import { CsvColumnMapping } from '../exchange/LedgerCsvImport';
import { CsvImportMetadata, ImportBatchRowDetail, ImportBatchSummary, ImportProfile,
  ImportProfileOptions } from '../exchange/ImportProfile';
import { Diag } from '../Diag';
import { LedgerScope } from './LedgerScope';

interface StoredImportParseOptions {
  headerRow: number;
  delimiter: string;
}

interface StoredImportValueMapping {
  createMissingCategories: boolean;
  createMissingAccounts: boolean;
  feeInBudget: boolean;
}

/** 导入过程中待创建的分类/账户，key 与主循环缓存键一致。 */
interface PendingCsvCreate {
  kind: string;
  key: string;
  name: string;
  code: string;
  rowType: string;
}

/** CSV/XLSX 导入批次、导入模板与导入时按需创建的分类／账户／商户；由 LedgerWorkspace 转发调用。 */
export class LedgerImportStore {
  private readonly scope: LedgerScope;

  constructor(scope: LedgerScope) { this.scope = scope; }

  async importCsvBatch(fileName: string, fileSha256: string, rows: CsvPreviewRow[],
    delimiter: string, applyBalance: boolean = false,
    onProgress: (completed: number, total: number, phase: string) => void = () => {},
    metadata: CsvImportMetadata = { headerRow: 1, sheetName: '', sourceKind: '', encoding: 'utf-8',
      profileSnapshot: '{"source":"csv","version":1}', feeInBudget: false }): Promise<number> {
    if (fileName.trim().length === 0 || fileSha256.trim().length === 0 || rows.length === 0) {
      throw new Error('INVALID_CSV_BATCH');
    }
    const validRows = rows.filter((row: CsvPreviewRow) => row.valid && row.selected);
    if (validRows.length === 0) { throw new Error('CSV_NO_VALID_ROWS'); }
    const importBookId = this.scope.bookId();
    const importBookCurrency = this.scope.bookCurrency();
    const importFx: Map<number, FxEntrySnapshot> = new Map();
    for (const row of validRows) {
      if (row.type === 'balance_snapshot') { continue; }
      const sourceCurrency = currencyUnit(row.currencyId || 'CNY');
      if (row.fx !== undefined) {
        const snapshot = parseFxEntry(JSON.stringify(row.fx));
        if ((snapshot.bookCurrencyId || 'CNY') !== importBookCurrency.id) { throw new Error('IMPORT_BOOK_CURRENCY_MISMATCH'); }
        importFx.set(row.rowNumber, snapshot);
      } else if (!sourceCurrency.matches(importBookCurrency) && row.type !== 'refund' && row.type !== 'reimbursement') {
        const original = Money.parse(row.amount, sourceCurrency);
        const quote = await OfficialExchangeRates.quote(sourceCurrency.id, importBookCurrency.id, row.date);
        const rate = new ExchangeRate(original.currency, importBookCurrency, quote.rate);
        const fee = Money.parse(row.type === 'transfer' ? row.transferFee || '0' : '0', sourceCurrency);
        importFx.set(row.rowNumber, { currencyId: sourceCurrency.id, bookCurrencyId: importBookCurrency.id,
          paidMinor: original.minor.toString(), grossMinor: original.minor.toString(), discountMinor: '0',
          bookMinor: rate.convert(original).minor.toString(), bookFx: { rate: quote.rate, date: quote.date, source: quote.source === 'same_currency' ? 'manual' : quote.source },
          accountCurrencyId: sourceCurrency.id, accountMinor: original.minor.toString(),
          receivedCurrencyId: row.type === 'transfer' ? sourceCurrency.id : undefined,
          receivedMinor: row.type === 'transfer' ? original.minor.toString() : undefined,
          bookFeeMinor: rate.convert(fee).minor.toString() });
      }
    }
    const provider = metadata.sourceKind.trim().length > 0 ? metadata.sourceKind :
      /微信|wechat|weixin/i.test(fileName) ? 'wechat' :
      /支付宝|alipay/i.test(fileName) ? 'alipay' : /\.xlsx$/i.test(fileName) ? 'xlsx' : 'csv';
    return this.scope.session.write(async (db: relationalStore.RdbStore): Promise<number> => {
      await this.scope.adoptActiveBook(db);
      await this.scope.readBookSettings(db, this.scope.bookId());
      if (this.scope.bookId() !== importBookId || this.scope.bookCurrency().id !== importBookCurrency.id) { throw new Error('LEDGER_BOOK_CHANGED'); }
      const batchId = util.generateRandomUUID();
      const now = Date.now();
      const createdCategories: Map<string, string> = new Map();
      const createdAccounts: Map<string, string> = new Map();
      const insertedAccountTypes: Map<string, string> = new Map();
      const createdMerchants: Map<string, string> = new Map();
      await db.insert('import_batches', { id: batchId, book_id: this.scope.bookId(), file_sha256: fileSha256,
        file_name: fileName, sheet_name: metadata.sheetName, header_row: Math.max(1, metadata.headerRow),
        encoding: metadata.encoding, delimiter: delimiter,
        profile_snapshot_json: metadata.profileSnapshot ||
          JSON.stringify({ source: provider, version: 1, headerRow: metadata.headerRow, delimiter: delimiter }),
        balance_mode: applyBalance ? 'apply' : 'preserve',
        status: 'committing',
        total_count: rows.length, selected_count: validRows.length, skipped_count: rows.length - validRows.length,
        confirmed_at_ms: now, created_at_ms: now });
      // 阶段一：写入导入记录（含重复/无效行），单独汇报进度。
      onProgress(0, rows.length, 'preparing');
      let prepared = 0;
      const importRowIds: Map<number, string> = new Map();
      for (const row of rows) {
        const rowId = util.generateRandomUUID();
        importRowIds.set(row.rowNumber, rowId);
        await db.insert('import_rows', { id: rowId, batch_id: batchId, sheet_name: metadata.sheetName,
          row_number: row.rowNumber,
          raw_json: JSON.stringify(row.raw), normalized_json: JSON.stringify(row),
          validation_status: !row.valid ? 'invalid' : row.duplicate ? 'duplicate' : 'valid',
          issue_codes_json: JSON.stringify(row.issues),
          duplicate_candidate_ids_json: row.duplicate && row.sourceId.length > 0 ?
            JSON.stringify([row.sourceId]) : '[]',
          selected: row.valid && row.selected ? 1 : 0 });
        prepared++;
        if (prepared % 25 === 0 || prepared === rows.length) { onProgress(prepared, rows.length, 'preparing'); }
      }
      // 阶段二：先按需创建缺失的分类与账户，与逐条写账目分开汇报进度。
      const pendingCreates: PendingCsvCreate[] = [];
      const pendingKeys: Set<string> = new Set();
      const queueCreate = (item: PendingCsvCreate): void => {
        const dedupe = item.kind + ':' + item.key;
        if (pendingKeys.has(dedupe)) { return; }
        pendingKeys.add(dedupe);
        pendingCreates.push(item);
      };
      for (const row of validRows) {
        const fx = importFx.get(row.rowNumber);
        const code = fx?.currencyId || row.currencyId || 'CNY';
        const accountCode = row.type === 'transfer' ? code : fx?.accountCurrencyId || code;
        const incomingCode = fx?.receivedCurrencyId || code;
        if (row.accountId.length === 0 && row.createAccount) {
          queueCreate({ kind: 'account', key: accountCode + ':' + row.accountName.trim().toLowerCase(),
            name: row.accountName, code: accountCode, rowType: row.type });
        }
        if (row.type !== 'balance_snapshot' && row.type !== 'refund' && row.type !== 'reimbursement' &&
          (row.toAccountId ?? '').length === 0 && row.createToAccount === true && (row.toAccountName || '').trim().length > 0) {
          queueCreate({ kind: 'account', key: incomingCode + ':' + (row.toAccountName || '').trim().toLowerCase(),
            name: row.toAccountName || '', code: incomingCode, rowType: row.type });
        }
        if (row.type !== 'transfer' && row.type !== 'balance_snapshot' && row.type !== 'refund' &&
          row.type !== 'reimbursement' && row.categoryId.length === 0 && row.createCategory) {
          queueCreate({ kind: 'category', key: row.type + ':' + row.categoryName.trim().toLowerCase().replace(/\s+/g, ''),
            name: row.categoryName, code: '', rowType: row.type });
        }
      }
      if (pendingCreates.length > 0) {
        onProgress(0, pendingCreates.length, 'creating');
        let created = 0;
        for (const item of pendingCreates) {
          if (item.kind === 'account') {
            createdAccounts.set(item.key, await this.ensureCsvAccount(db, item.name, item.code, insertedAccountTypes));
          } else {
            createdCategories.set(item.key, await this.ensureCsvCategory(db, this.scope.bookId(), item.rowType, item.name));
          }
          created++;
          onProgress(created, pendingCreates.length, 'creating');
        }
      }
      const importedExpenses: Map<string, string> = new Map();
      const orderedRows = validRows.filter((row: CsvPreviewRow) => row.type !== 'refund' && row.type !== 'reimbursement')
        .concat(validRows.filter((row: CsvPreviewRow) => row.type === 'refund' || row.type === 'reimbursement'));
      let processed = 0;
      onProgress(0, validRows.length, 'writing');
      for (const row of orderedRows) {
        const fx = importFx.get(row.rowNumber);
        const code = fx?.currencyId || row.currencyId || 'CNY';
        const accountCode = row.type === 'transfer' ? code : fx?.accountCurrencyId || code;
        const incomingCode = fx?.receivedCurrencyId || code;
        let categoryId = row.categoryId;
        let accountId = row.accountId;
        if (accountId.length === 0 && row.createAccount) {
          const key = accountCode + ":" + row.accountName.trim().toLowerCase();
          accountId = createdAccounts.get(key) || '';
          if (accountId.length === 0) {
            accountId = await this.ensureCsvAccount(db, row.accountName, accountCode, insertedAccountTypes);
            createdAccounts.set(key, accountId);
          }
        }
        if (row.type === 'balance_snapshot') {
          await this.validateCsvAccount(db, accountId, false, true, accountCode, insertedAccountTypes);
          const occurred = new Date(row.occurredAtMs ?? NaN);
          if (!Number.isSafeInteger(occurred.getTime())) { throw new Error('INVALID_BALANCE_SNAPSHOT_DATE'); }
          const balance = Money.parse(row.amount, currencyUnit(accountCode));
          await db.insert('imported_balance_snapshots', {
            id: balanceSnapshotImportId(fileSha256, metadata.sheetName, row.rowNumber),
            import_row_id: importRowIds.get(row.rowNumber),
            account_id: accountId, currency_id: accountCode, after_minor: balance.toSafeMinorNumber(),
            raw_amount: row.balanceSnapshotRawAmount ?? row.amount, note: row.note,
            occurred_at_ms: occurred.getTime(), occurred_local_date: row.date,
            occurred_offset_minutes: -occurred.getTimezoneOffset()
          });
          processed++; onProgress(processed, validRows.length, 'writing');
          continue;
        }
        if (row.type === 'refund' || row.type === 'reimbursement') {
          const sourceId = row.originalEntryId || '';
          let parentId = importedExpenses.get(sourceId) || '';
          if (parentId === 'AMBIGUOUS') { throw new Error('RECOVERY_SOURCE_AMBIGUOUS'); }
          if (parentId.length === 0) {
            const exact = await db.querySql("SELECT id FROM v_posted_transactions WHERE book_id=? AND kind='expense' AND id=?", [this.scope.bookId(), sourceId]);
            try { if (exact.goToFirstRow()) { parentId = exact.getString(0); } } finally { exact.close(); }
          }
          if (parentId.length === 0 && sourceId.length > 0) {
            const matches = await db.querySql("SELECT id FROM v_posted_transactions WHERE book_id=? AND kind='expense' AND source_record_id=? LIMIT 2", [this.scope.bookId(), sourceId]);
            try {
              if (matches.rowCount !== 1 || !matches.goToFirstRow()) { throw new Error('RECOVERY_SOURCE_INVALID'); }
              parentId = matches.getString(0);
            } finally { matches.close(); }
          }
          const date = row.occurredAtMs === undefined ?
            new Date(row.date + 'T' + (row.timeKnown ? row.time + ':00' : '12:00:00')) : new Date(row.occurredAtMs);
          await RdbRecoveryRepository.save(db, { id: util.generateRandomUUID(), transactionId: parentId, bookId: this.scope.bookId(),
            kind: row.type === 'refund' ? 'refund' : 'reimbursement', currencyId: code, amountMinor: Money.parse(row.amount, currencyUnit(code)).minor.toString(), accountMinor: fx?.accountMinor, accountFx: fx?.accountFx,
            accountId: accountId, bookMinor: fx?.bookMinor, occurredAtMs: date.getTime(), localDate: row.date,
            offsetMinutes: -date.getTimezoneOffset(), note: row.note }, batchId, row.sourceId || String(row.rowNumber), applyBalance,
            importRowIds.get(row.rowNumber) || '');
          processed++; onProgress(processed, validRows.length, 'writing');
          continue;
        }
        let toAccountId = row.toAccountId || '';
        if (toAccountId.length === 0 && row.createToAccount === true && (row.toAccountName || '').trim().length > 0) {
          const key = incomingCode + ':' + (row.toAccountName || '').trim().toLowerCase();
          toAccountId = createdAccounts.get(key) || '';
          if (toAccountId.length === 0) {
            toAccountId = await this.ensureCsvAccount(db, row.toAccountName || '', incomingCode, insertedAccountTypes);
            createdAccounts.set(key, toAccountId);
          }
        }
        await this.validateCsvAccount(db, accountId, false, false, accountCode, insertedAccountTypes);
        await this.validateCsvAccount(db, toAccountId,
          row.type === 'transfer' && (row.transferPurpose === 'credit_repayment' || row.transferPurpose === 'loan_repayment'),
          false, incomingCode, insertedAccountTypes);
        if (row.type === 'transfer') {
          if (!validTransferAccounts(row.transferPurpose || 'transfer', accountId, toAccountId)) {
            throw new Error('CSV_TRANSFER_ACCOUNT_INVALID');
          }
        } else {
          let createdCategory = false;
          if (categoryId.length === 0 && row.createCategory) {
            const key = row.type + ':' + row.categoryName.trim().toLowerCase().replace(/\s+/g, '');
            categoryId = createdCategories.get(key) || '';
            if (categoryId.length === 0) {
              categoryId = await this.ensureCsvCategory(db, this.scope.bookId(), row.type, row.categoryName);
              createdCategories.set(key, categoryId);
            }
            createdCategory = true;
          }
          if (categoryId.length === 0) { throw new Error('CSV_CATEGORY_INVALID'); }
          if (!createdCategory) {
            const category = await db.querySql('SELECT kind FROM categories WHERE id=? AND book_id=? AND deleted_at_ms IS NULL',
              [categoryId, this.scope.bookId()]);
            try {
              const actualKind = category.goToFirstRow() ? category.getString(0) : 'missing';
              if (actualKind !== row.type) { throw new Error('CSV_CATEGORY_INVALID'); }
            } finally { category.close(); }
          }
        }
        const occurred = row.occurredAtMs === undefined ?
          new Date(row.date + 'T' + (row.timeKnown ? (row.time + ':00') : '12:00:00')) : new Date(row.occurredAtMs);
        const transactionId = util.generateRandomUUID();
        const amount = Money.parse(row.amount, currencyUnit(code)).toSafeMinorNumber();
        let merchantId: string | null = null;
        if (row.merchant.trim().length > 0) {
          const merchantKey = row.merchant.trim().toLowerCase().replace(/\s+/g, '');
          merchantId = createdMerchants.get(merchantKey) || '';
          if (merchantId.length === 0) {
            merchantId = await this.ensureCsvMerchant(db, importBookId, row.merchant, row.address);
            createdMerchants.set(merchantKey, merchantId);
          }
        }
        const location = validateLedgerLocation(row.location);
        await db.insert('transactions', { id: transactionId, book_id: this.scope.bookId(), kind: row.type,
          category_id: row.type === 'transfer' ? null : categoryId,
          currency_id: code, gross_minor: fx === undefined ? amount : Number(fx.grossMinor), discount_minor: fx === undefined ? 0 : Number(fx.discountMinor),
          paid_minor: amount, book_currency_id: importBookCurrency.id, book_minor: fx === undefined ? amount : Number(fx.bookMinor), include_in_budget: row.type === 'expense' && row.includeInBudget ? 1 : 0,
          spending_nature_id: row.type === 'expense' ? row.spendingNatureId || null : null,
          include_in_assets: accountId.length > 0 || (row.type === 'transfer' && toAccountId.length > 0) ? 1 : 0, balance_mode: applyBalance ? 'apply' : 'preserve',
          reimbursement_status: row.type === 'expense' && row.reimbursementPending ? 'pending' : 'none',
          merchant_id: merchantId,
          merchant_name_snapshot: row.merchant.length > 0 ? row.merchant : null,
          address_text: row.address.length > 0 ? row.address : null, note: row.note,
          latitude_e6: location === undefined || location === null ? null : location.latitudeE6,
          longitude_e6: location === undefined || location === null ? null : location.longitudeE6,
          import_batch_id: batchId, import_row_id: importRowIds.get(row.rowNumber),
          source_provider: provider, source_namespace: fileSha256, source_record_id: row.sourceId || String(row.rowNumber),
          duplicate_override: row.duplicate ? 1 : 0,
          occurred_at_ms: occurred.getTime(), occurred_local_date: row.date,
          occurred_timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          occurred_offset_minutes: -occurred.getTimezoneOffset(), created_at_ms: now, updated_at_ms: now });
        if (row.type === 'transfer') {
          const fee = Money.parse(row.transferFee || '0', currencyUnit(code));
          const coupon = Money.parse(row.transferCoupon || '0', currencyUnit(code));
          const outgoing = Money.fromMinorText(String(amount), currencyUnit(code)).add(fee).subtract(coupon);
          if (fx !== undefined) {
            const bookFee = Money.fromMinorText(fx.bookFeeMinor || '0', importBookCurrency);
            if (fee.minor > BigInt(0)) { validateConversion(fee, bookFee, fx.bookFx); }
            else if (bookFee.minor !== BigInt(0)) { throw new Error('FX_AMOUNT_MISMATCH'); }
          }
          await db.insert('fx_transfer_details', { transaction_id: transactionId,
            to_currency_id: incomingCode, principal_minor: amount, book_fee_minor: fx === undefined ? fee.toSafeMinorNumber() : Number(fx.bookFeeMinor || '0'),
            purpose: row.transferPurpose || 'transfer', currency_id: code,
            from_account_id: accountId || null, to_account_id: toAccountId || null,
            out_minor: outgoing.toSafeMinorNumber(), in_minor: fx === undefined ? amount : Number(fx.receivedMinor || fx.paidMinor),
            fee_minor: fee.toSafeMinorNumber(), coupon_minor: coupon.toSafeMinorNumber(),
            fee_in_expense: 1, fee_in_budget: row.feeInBudget === true || metadata.feeInBudget ? 1 : 0 });
          if (accountId && outgoing.minor > BigInt(0)) {
            await db.insert('account_movements', { id: util.generateRandomUUID(), transaction_id: transactionId,
              account_id: accountId, currency_id: code, leg: 'transfer_out',
              delta_minor: -outgoing.toSafeMinorNumber(), occurred_at_ms: occurred.getTime() });
          }
          if (toAccountId) {
            await db.insert('account_movements', { id: util.generateRandomUUID(), transaction_id: transactionId,
              account_id: toAccountId, currency_id: incomingCode, leg: 'transfer_in',
              delta_minor: fx === undefined ? amount : Number(fx.receivedMinor || fx.paidMinor), occurred_at_ms: occurred.getTime() });
          }
        } else if (accountId.length > 0) {
          await db.insert('account_movements', { id: util.generateRandomUUID(), transaction_id: transactionId,
            account_id: accountId, currency_id: accountCode, leg: row.type,
            delta_minor: (row.type === 'income' ? 1 : -1) * (fx === undefined ? amount : Number(fx.accountMinor)), occurred_at_ms: occurred.getTime() });
        }
        if (fx !== undefined) {
          const original = Money.fromMinorText(fx.paidMinor, currencyUnit(code));
          await RdbFxSnapshots.insert(db, transactionId, original, Money.fromMinorText(fx.bookMinor, importBookCurrency), fx.bookFx);
          const movement = await db.querySql('SELECT id,currency_id,CAST(abs(delta_minor) AS TEXT) FROM account_movements WHERE transaction_id=? AND leg=?', [transactionId, row.type === 'transfer' ? 'transfer_in' : row.type]);
          try { if (movement.goToFirstRow()) { await RdbFxSnapshots.insert(db, transactionId, original, Money.fromMinorText(movement.getString(2), currencyUnit(movement.getString(1))), fx.accountFx, movement.getString(0)); } } finally { movement.close(); }
        }
        await db.executeSql("UPDATE transactions SET posting_state='posted' WHERE id=?", [transactionId]);
        if (row.type === 'expense' && row.sourceId.length > 0) {
          importedExpenses.set(row.sourceId, importedExpenses.has(row.sourceId) ? 'AMBIGUOUS' : transactionId);
        }
        processed++;
        onProgress(processed, validRows.length, 'writing');
      }
      const committed = await db.update({ status: 'committed', committed_at_ms: Date.now() },
        new relationalStore.RdbPredicates('import_batches').equalTo('id', batchId).equalTo('status', 'committing'));
      if (committed !== 1) { throw new Error('CSV_BATCH_COMMIT_FAILED'); }
      return validRows.length;
    });
  }

  async existingImportIds(): Promise<string[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<string[]> => {
      await this.scope.adoptActiveBook(db);
      const values: string[] = [];
      const rows = await db.querySql("SELECT id,COALESCE(source_record_id,''),COALESCE(import_row_id,'') " +
        'FROM transactions WHERE book_id=?', [this.scope.bookId()]);
      try {
        while (rows.goToNextRow()) {
          values.push(rows.getString(0));
          if (rows.getString(1).length > 0) { values.push(rows.getString(1)); }
          if (rows.getString(2).length > 0) { values.push(rows.getString(2)); }
        }
      } finally { rows.close(); }
      const recovered = await db.querySql("SELECT id,COALESCE(source_record_id,'') FROM expense_recoveries WHERE book_id=?", [this.scope.bookId()]);
      try { while (recovered.goToNextRow()) { values.push(recovered.getString(0)); if (recovered.getString(1)) { values.push(recovered.getString(1)); } } } finally { recovered.close(); }
      const snapshots = await db.querySql('SELECT id FROM imported_balance_snapshots');
      try { while (snapshots.goToNextRow()) { values.push(snapshots.getString(0)); } } finally { snapshots.close(); }
      return values;
    });
  }

  async importProfiles(): Promise<ImportProfile[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<ImportProfile[]> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      const profiles: ImportProfile[] = [];
      const rows = await db.querySql('SELECT id,name,source_kind,profile_version,parse_options_json,' +
        'column_mapping_json,value_mapping_json,updated_at_ms FROM import_profiles WHERE book_id=? ORDER BY updated_at_ms DESC,id', [bookId]);
      try {
        while (rows.goToNextRow()) {
          const parse = JSON.parse(rows.getString(4)) as StoredImportParseOptions;
          const rawMapping = JSON.parse(rows.getString(5)) as CsvColumnMapping;
          const values = JSON.parse(rows.getString(6)) as StoredImportValueMapping;
          const options: ImportProfileOptions = {
            headerRow: Number.isInteger(parse.headerRow) ? parse.headerRow : 1,
            delimiter: parse.delimiter || ',',
            createMissingCategories: values.createMissingCategories === true,
            createMissingAccounts: values.createMissingAccounts === true,
            feeInBudget: values.feeInBudget === true
          };
          profiles.push({ id: rows.getString(0), name: rows.getString(1), sourceKind: rows.getString(2),
            profileVersion: rows.getLong(3), mapping: this.normalizeImportMapping(rawMapping),
            options: options, updatedAtMs: rows.getLong(7) });
        }
      } finally { rows.close(); }
      return profiles;
    });
  }

  async saveImportProfile(id: string, name: string, sourceKind: string, mapping: CsvColumnMapping,
    options: ImportProfileOptions): Promise<string> {
    const profileName = name.trim();
    if (profileName.length === 0) { throw new Error('IMPORT_PROFILE_NAME_REQUIRED'); }
    return this.scope.session.write(async (db: relationalStore.RdbStore): Promise<string> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      const now = Date.now();
      const creating = id.trim().length === 0;
      const profileId = creating ? util.generateRandomUUID() : id;
      const parse: StoredImportParseOptions = { headerRow: Math.max(1, options.headerRow),
        delimiter: options.delimiter || ',' };
      const values: StoredImportValueMapping = {
        createMissingCategories: options.createMissingCategories,
        createMissingAccounts: options.createMissingAccounts,
        feeInBudget: options.feeInBudget
      };
      const payload: relationalStore.ValuesBucket = { name: profileName, source_kind: sourceKind,
        profile_version: 1, parse_options_json: JSON.stringify(parse),
        column_mapping_json: JSON.stringify(this.normalizeImportMapping(mapping)),
        value_mapping_json: JSON.stringify(values), updated_at_ms: now };
      if (creating) {
        payload['id'] = profileId;
        payload['book_id'] = bookId;
        payload['created_at_ms'] = now;
        await db.insert('import_profiles', payload);
      } else {
        const changed = await db.update(payload,
          new relationalStore.RdbPredicates('import_profiles').equalTo('id', profileId).equalTo('book_id', bookId));
        if (changed !== 1) { throw new Error('IMPORT_PROFILE_CHANGED'); }
      }
      return profileId;
    });
  }

  async deleteImportProfile(id: string): Promise<void> {
    if (id.trim().length === 0) { return; }
    await this.scope.session.write(async (db: relationalStore.RdbStore): Promise<void> => {
      const bookId = await this.scope.activeBookFromMeta(db);
      const removed = await db.delete(new relationalStore.RdbPredicates('import_profiles').equalTo('id', id).equalTo('book_id', bookId));
      if (removed !== 1) { throw new Error('IMPORT_PROFILE_CHANGED'); }
    });
  }

  async recentImportBatches(limit: number = 20): Promise<ImportBatchSummary[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<ImportBatchSummary[]> => {
      await this.scope.adoptActiveBook(db);
      const batchLimit = Math.max(1, Math.min(100, Math.floor(limit)));
      const batches: ImportBatchSummary[] = [];
      const rows = await db.querySql('SELECT b.id,b.file_name,COALESCE(b.sheet_name,\'\'),b.status,b.balance_mode,' +
        'b.total_count,b.selected_count,b.skipped_count,COALESCE(b.committed_at_ms,0),' +
        "(SELECT COUNT(*) FROM import_rows r WHERE r.batch_id=b.id AND r.validation_status IN ('invalid','duplicate')) " +
        'FROM import_batches b WHERE b.book_id=? ORDER BY b.created_at_ms DESC,b.id DESC LIMIT ' + batchLimit,
        [this.scope.bookId()]);
      try {
        while (rows.goToNextRow()) {
          batches.push({ id: rows.getString(0), fileName: rows.getString(1), sheetName: rows.getString(2),
            status: rows.getString(3), balanceMode: rows.getString(4), totalCount: rows.getLong(5),
            selectedCount: rows.getLong(6), skippedCount: rows.getLong(7), committedAtMs: rows.getLong(8),
            issueCount: rows.getLong(9) });
        }
      } finally { rows.close(); }
      return batches;
    });
  }

  async importBatchRows(batchId: string): Promise<ImportBatchRowDetail[]> {
    return this.scope.session.read(async (db: relationalStore.RdbStore): Promise<ImportBatchRowDetail[]> => {
      await this.scope.adoptActiveBook(db);
      const details: ImportBatchRowDetail[] = [];
      const rows = await db.querySql('SELECT r.row_number,r.validation_status,r.selected,r.issue_codes_json,' +
        'r.raw_json,COALESCE(r.normalized_json,\'{}\') FROM import_rows r JOIN import_batches b ON b.id=r.batch_id ' +
        'WHERE b.id=? AND b.book_id=? ORDER BY r.row_number', [batchId, this.scope.bookId()]);
      try {
        while (rows.goToNextRow()) {
          let rawPreview = '';
          let normalizedType = '';
          let normalizedDate = '';
          let normalizedAmount = '';
          try {
            const raw = JSON.parse(rows.getString(4)) as string[];
            rawPreview = raw.filter((value: string) => value.trim().length > 0).slice(0, 8).join(' | ');
          } catch (_) { rawPreview = ''; }
          try {
            const normalized = JSON.parse(rows.getString(5)) as CsvPreviewRow;
            normalizedType = normalized.type || '';
            normalizedDate = normalized.date || '';
            normalizedAmount = normalized.amount || '';
          } catch (_) { /* Keep partial history readable for older batches. */ }
          let issues: string[] = [];
          try { issues = JSON.parse(rows.getString(3)) as string[]; } catch (_) { issues = []; }
          details.push({ rowNumber: rows.getLong(0), validationStatus: rows.getString(1),
            selected: rows.getLong(2) === 1, issues: issues, rawPreview: rawPreview,
            normalizedType: normalizedType, normalizedDate: normalizedDate, normalizedAmount: normalizedAmount });
        }
      } finally { rows.close(); }
      return details;
    });
  }

  private normalizeImportMapping(mapping: CsvColumnMapping): CsvColumnMapping {
    const index = (value: number): number => Number.isInteger(value) && value >= 0 ? value : -1;
    return {
      date: index(mapping.date), time: index(mapping.time), type: index(mapping.type),
      amount: index(mapping.amount), transferAmount: index(mapping.transferAmount),
      category: index(mapping.category), account: index(mapping.account),
      toAccount: index(mapping.toAccount), purpose: index(mapping.purpose), fee: index(mapping.fee),
      coupon: index(mapping.coupon), feeBudget: index(mapping.feeBudget), note: index(mapping.note),
      sourceId: index(mapping.sourceId), merchant: index(mapping.merchant),
      address: index(mapping.address), latitude: index(mapping.latitude ?? -1),
      longitude: index(mapping.longitude ?? -1), includeInBudget: index(mapping.includeInBudget ?? -1),
      spendingNature: index(mapping.spendingNature ?? -1), originalEntryId: index(mapping.originalEntryId ?? -1),
      reimbursementPending: index(mapping.reimbursementPending ?? -1), fx: index(mapping.fx ?? -1), currency: index(mapping.currency ?? -1), status: index(mapping.status)
    };
  }

  private async ensureCsvCategory(db: relationalStore.RdbStore, bookId: string, kind: string,
    path: string): Promise<string> {
    try {
      const parts = path.split(/\s*[\/>]\s*/).map((part: string) => part.trim())
        .filter((part: string) => part.length > 0);
      const names = parts.length > 0 ? parts : ['未分类'];
      let parentId: string | null = null;
      for (const name of names) {
        let id = '';
        let revision = 0;
        let archived = false;
        const existing = await db.querySql('SELECT id,revision,archived_at_ms FROM categories ' +
          'WHERE book_id=? AND kind=? AND COALESCE(parent_id,\'\')=? AND name_key=? AND deleted_at_ms IS NULL LIMIT 1',
          [bookId, kind, parentId || '', name]);
        try {
          if (existing.goToFirstRow()) {
            id = existing.getString(0); revision = existing.getLong(1); archived = !existing.isColumnNull(2);
          }
        } finally { existing.close(); }
        if (id.length > 0) {
          if (archived) {
            await db.update({ archived_at_ms: null, revision: revision + 1, updated_at_ms: Date.now() },
              new relationalStore.RdbPredicates('categories').equalTo('id', id).equalTo('revision', revision));
          }
          parentId = id;
          continue;
        }
        const order = await db.querySql('SELECT COALESCE(MAX(sort_order),-1)+1 FROM categories ' +
          'WHERE book_id=? AND kind=? AND COALESCE(parent_id,\'\')=? AND deleted_at_ms IS NULL',
          [bookId, kind, parentId || '']);
        let sortOrder = 0;
        try { if (order.goToFirstRow()) { sortOrder = order.getLong(0); } } finally { order.close(); }
        const now = Date.now();
        id = util.generateRandomUUID();
        await db.insert('categories', { id: id, book_id: bookId, kind: kind, parent_id: parentId,
          name: name, name_key: name, icon_key: kind === 'income' ? 'icon00373' : 'other', sort_order: sortOrder, created_at_ms: now, updated_at_ms: now });
        parentId = id;
      }
      return parentId || '';
    } catch (error) {
      Diag.error('LedgerImportStore.ensureCsvCategory', error);
      throw error as Error;
    }
  }

  private async ensureCsvAccount(db: relationalStore.RdbStore, name: string, currency: string,
    insertedAccountTypes: Map<string, string>): Promise<string> {
    try {
      const accountName = name.trim();
      if (accountName.length === 0) { return ''; }
      let id = '';
      let revision = 0;
      let archived = false;
      const existing = await db.querySql("SELECT id,revision,archived_at_ms FROM accounts WHERE name=? AND currency_id=? " +
        'AND deleted_at_ms IS NULL LIMIT 1', [accountName, currency]);
      try {
        if (existing.goToFirstRow()) {
          id = existing.getString(0); revision = existing.getLong(1); archived = !existing.isColumnNull(2);
        }
      } finally { existing.close(); }
      if (id.length > 0) {
        if (archived) {
          await db.update({ archived_at_ms: null, revision: revision + 1, updated_at_ms: Date.now() },
            new relationalStore.RdbPredicates('accounts').equalTo('id', id).equalTo('revision', revision));
        }
        return id;
      }
      const matched = matchImportedAccount(accountName);
      const order = await db.querySql('SELECT COALESCE(MAX(sort_order),-1)+1 FROM accounts WHERE deleted_at_ms IS NULL');
      let sortOrder = 0;
      try { if (order.goToFirstRow()) { sortOrder = order.getLong(0); } } finally { order.close(); }
      const now = Date.now();
      id = util.generateRandomUUID();
      await db.insert('accounts', { id: id, name: accountName, kind: matched.kind,
        currency_id: currency, brand: matched.style.brand, icon_key: matched.style.key, icon_variant: matched.style.variant || 'monochrome',
        account_type: matched.accountType, issuer_key: matched.issuerKey, card_tail: matched.cardTail, note: '',
        brand_color: matched.style.color, include_in_net_assets: 1, sort_order: sortOrder, created_at_ms: now, updated_at_ms: now });
      insertedAccountTypes.set(id, currency + ':' + matched.kind);
      return id;
    } catch (error) {
      Diag.error('LedgerImportStore.ensureCsvAccount', error);
      throw error as Error;
    }
  }

  private async validateCsvAccount(db: relationalStore.RdbStore, id: string, requireLiability: boolean,
    required: boolean, currency: string, insertedAccountTypes: Map<string, string>): Promise<void> {
    try {
      if (id.length === 0) {
        if (required) { throw new Error('CSV_ACCOUNT_INVALID'); }
        return;
      }
      // Only successful inserts in this transaction enter the cache. Separate readers may
      // not see those rows until commit, so validate against their exact inserted metadata.
      const inserted = insertedAccountTypes.get(id);
      if (inserted !== undefined) {
        if (inserted !== currency + ':asset' && inserted !== currency + ':liability') {
          throw new Error('CSV_ACCOUNT_INVALID');
        }
        if (requireLiability && inserted !== currency + ':liability') {
          throw new Error('CSV_TRANSFER_REPAYMENT_ACCOUNT_INVALID');
        }
        return;
      }
      const account = await db.querySql('SELECT kind FROM accounts WHERE id=? AND currency_id=? AND deleted_at_ms IS NULL', [id, currency]);
      try {
        if (!account.goToFirstRow() || (requireLiability && account.getString(0) !== 'liability')) {
          throw new Error(requireLiability ? 'CSV_TRANSFER_REPAYMENT_ACCOUNT_INVALID' : 'CSV_ACCOUNT_INVALID');
        }
      } finally { account.close(); }
    } catch (error) {
      Diag.error('LedgerImportStore.validateCsvAccount', error);
      throw error as Error;
    }
  }

  private async ensureCsvMerchant(db: relationalStore.RdbStore, bookId: string, name: string, address: string): Promise<string> {
    try {
      const merchantName = name.trim();
      const normalized = merchantName.toLowerCase().replace(/\s+/g, '');
      if (normalized.length === 0) { return ''; }
      let id = '';
      let revision = 0;
      let existingAddress = '';
      const existing = await db.querySql("SELECT id,revision,COALESCE(default_address,'') FROM merchants " +
        'WHERE book_id=? AND normalized_name=? AND deleted_at_ms IS NULL ORDER BY created_at_ms,id LIMIT 1', [bookId, normalized]);
      try {
        if (existing.goToFirstRow()) {
          id = existing.getString(0); revision = existing.getLong(1); existingAddress = existing.getString(2);
        }
      } finally { existing.close(); }
      const now = Date.now();
      if (id.length > 0) {
        if (existingAddress.length === 0 && address.trim().length > 0) {
          await db.update({ default_address: address.trim(), updated_at_ms: now, revision: revision + 1 },
            new relationalStore.RdbPredicates('merchants').equalTo('id', id).equalTo('book_id', bookId).equalTo('revision', revision));
        }
        return id;
      }
      id = util.generateRandomUUID();
      await db.insert('merchants', { id: id, book_id: bookId, name: merchantName, normalized_name: normalized,
        default_address: address.trim().length > 0 ? address.trim() : null,
        created_at_ms: now, updated_at_ms: now });
      return id;
    } catch (error) {
      Diag.error('LedgerImportStore.ensureCsvMerchant', error);
      throw error as Error;
    }
  }
}
