import { recoveryError } from '../domain/model/ExpenseRecovery';
import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { BackupFiles } from '../data/backup/BackupFiles';
import { listXlsxSheets, readXlsxRows, XlsxSheetInfo } from '../data/exchange/LedgerXlsxImport';
import { CsvColumnMapping, CsvPreviewRow, detectCsvDelimiter, detectCsvMapping,
  detectHeaderRowIndex, parseCsvRows, previewCsv, readDelimitedText, tableFromRows } from '../data/exchange/LedgerCsvImport';
import { CsvImportMetadata, ImportBatchRowDetail, ImportBatchSummary, ImportPreviewCounts,
  countImportPreview, ImportProfile } from '../data/exchange/ImportProfile';
import { LedgerSnapshot } from '../domain/model/LedgerSnapshot';
import { transferPurposeLabel } from '../domain/model/TransferRecord';
import { I18nText } from '../utils/I18nText';
import { FormFieldContainer, FieldChevron } from './FormFieldContainer';

@Component
export struct LedgerImportPage {
  workspace: LedgerWorkspace | undefined = undefined;
  monthKey: string = '';
  onClose: () => void = () => {};
  onImported: () => Promise<void> = async () => {};
  @State private snapshot: LedgerSnapshot | undefined = undefined;
  @State private loading: boolean = true;
  @State private importBusy: boolean = false;
  @State private importMessage: string = '';
  @State private importError: boolean = false;
  @State private importHeaders: string[] = [];
  @State private importRows: string[][] = [];
  @State private importRawRows: string[][] = [];
  @State private importText: string = '';
  @State private importHeaderIndex: number = 0;
  @State private importPreview: CsvPreviewRow[] = [];
  @State private importMapping: CsvColumnMapping = { date: -1, time: -1, type: -1, amount: -1, category: -1,
    transferAmount: -1, account: -1, toAccount: -1, purpose: -1, fee: -1, coupon: -1, feeBudget: -1, note: -1,
    sourceId: -1, merchant: -1, address: -1, latitude: -1, longitude: -1, includeInBudget: -1, spendingNature: -1, spendingNatureColor: -1, originalEntryId: -1, reimbursementPending: -1, status: -1 };
  @State private importFileName: string = '';
  @State private importSha256: string = '';
  @State private importDelimiter: string = ',';
  @State private importCompleted: number = 0;
  @State private importTotal: number = 0;
  @State private importPreviewMode: number = 0;
  @State private importPreviewLimit: number = 20;
  @State private xlsxUri: string = '';
  @State private xlsxSheets: XlsxSheetInfo[] = [];
  @State private xlsxSheetPath: string = '';
  @State private existingImportIds: string[] = [];
  @State private importApplyBalance: boolean = false;
  @State private createMissingAccounts: boolean = false;
  @State private createMissingCategories: boolean = false;
  @State private importFeeInBudget: boolean = false;
  @State private importProfiles: ImportProfile[] = [];
  @State private selectedImportProfileId: string = '';
  @State private importProfileName: string = '';
  @State private focusedImportSheet: boolean = false;
  @State private focusedImportHeader: boolean = false;
  @State private focusedImportDelimiter: boolean = false;
  @State private focusedImportProfile: boolean = false;
  @State private activeMappingField: string = '';
  @State private importBatches: ImportBatchSummary[] = [];
  @State private selectedImportBatchId: string = '';
  @State private selectedBatchRows: ImportBatchRowDetail[] = [];
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.load(); }

  private statusBarColor(): string {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return '#E5000000'; }
    try {
      return '#' + (host.resourceManager.getColorSync($r('app.color.xq_font_primary').id) >>> 0).toString(16).padStart(8, '0');
    } catch (_) {
      return '#E5000000';
    }
  }

  private async load(): Promise<void> {
    if (this.workspace === undefined) { this.loading = false; return; }
    this.loading = true;
    try {
      this.snapshot = await this.workspace.snapshot(this.monthKey);
      this.existingImportIds = await this.workspace.existingImportIds();
      this.importProfiles = await this.workspace.importProfiles();
      this.importBatches = await this.workspace.recentImportBatches(10);
      this.refreshImportPreview();
    }
    catch (_) { /* 历史导入数据读取失败不阻塞新导入，预览会按空快照校验 */ }
    finally { this.loading = false; }
  }

  private applyImportRows(rawRows: string[][], headerIndex: number, delimiter: string,
    resetMapping: boolean = true): void {
    const safeIndex = Math.max(0, Math.min(rawRows.length - 1, headerIndex));
    const table = tableFromRows(rawRows, delimiter, safeIndex);
    this.importRawRows = rawRows;
    this.importHeaderIndex = safeIndex;
    this.importHeaders = table.headers;
    this.importRows = table.rows;
    this.importDelimiter = delimiter;
    if (resetMapping) { this.importMapping = detectCsvMapping(table.headers); }
    this.refreshImportPreview();
    this.importMessage = I18nText.format($r('app.string.import_rows_read'), table.rows.length);
    this.importError = false;
  }

  private resetProfileSelection(): void {
    this.selectedImportProfileId = '';
    this.importProfileName = '';
  }

  private async chooseImportCsv(): Promise<void> {
    if (this.importBusy || this.snapshot === undefined) { return; }
    this.importBusy = true;
    this.importMessage = '';
    this.importError = false;
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = [I18nText.get($r('app.string.import_1'))];
      const pickerInstance = new picker.DocumentViewPicker(this.getUIContext().getHostContext() as common.UIAbilityContext);
      const sources = await pickerInstance.select(options);
      if (sources.length === 0) { return; }
      const text = await readDelimitedText(sources[0]);
      const rawRows = parseCsvRows(text);
      const delimiter = detectCsvDelimiter(text);
      const headerIndex = detectHeaderRowIndex(rawRows);
      const info = await BackupFiles.info(sources[0], 'import.csv');
      this.importFileName = sources[0].split('/').pop() || 'import.csv';
      this.importSha256 = info.sha256;
      this.importText = text;
      this.importApplyBalance = false;
      this.createMissingAccounts = false;
      this.createMissingCategories = false;
      this.importFeeInBudget = false;
      this.resetProfileSelection();
      this.applyImportRows(rawRows, headerIndex, delimiter);
    } catch (_) {
      this.importMessage = I18nText.get($r('app.string.import_2'));
      this.importError = true;
    } finally { this.importBusy = false; }
  }

  private async chooseImportXlsx(): Promise<void> {
    if (this.importBusy || this.snapshot === undefined) { return; }
    this.importBusy = true;
    this.importMessage = '';
    this.importError = false;
    try {
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = [I18nText.get($r('app.string.import_3'))];
      const pickerInstance = new picker.DocumentViewPicker(this.getUIContext().getHostContext() as common.UIAbilityContext);
      const sources = await pickerInstance.select(options);
      if (sources.length === 0) { return; }
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const sheets = await listXlsxSheets(sources[0], host.cacheDir);
      const path = sheets.length > 0 ? sheets[0].path : '';
      const rawRows = await readXlsxRows(sources[0], host.cacheDir, path);
      const headerIndex = detectHeaderRowIndex(rawRows);
      const info = await BackupFiles.info(sources[0], 'import.xlsx');
      this.xlsxUri = sources[0];
      this.xlsxSheets = sheets;
      this.xlsxSheetPath = path;
      this.importFileName = sources[0].split('/').pop() || 'import.xlsx';
      this.importSha256 = info.sha256;
      this.importApplyBalance = false;
      this.createMissingAccounts = false;
      this.createMissingCategories = false;
      this.importFeeInBudget = false;
      this.importText = '';
      this.resetProfileSelection();
      this.applyImportRows(rawRows, headerIndex, ',');
    } catch (_) {
      this.importMessage = I18nText.get($r('app.string.import_4'));
      this.importError = true;
    } finally { this.importBusy = false; }
  }

  private refreshImportPreview(): void {
    if (this.snapshot === undefined || this.importHeaders.length === 0) { return; }
    const table = tableFromRows(this.importRawRows, this.importDelimiter, this.importHeaderIndex);
    this.importPreview = previewCsv(table, this.importMapping, this.snapshot,
      { createMissingCategories: this.createMissingCategories,
        createMissingAccounts: this.createMissingAccounts, feeInBudget: this.importFeeInBudget,
        existingIds: this.existingImportIds });
    this.importPreviewMode = 0;
    this.importPreviewLimit = 20;
  }

  private filteredImportPreview(): CsvPreviewRow[] {
    if (this.importPreviewMode === 1) {
      return this.importPreview.filter((row: CsvPreviewRow) => row.duplicate);
    }
    if (this.importPreviewMode === 2) {
      return this.importPreview.filter((row: CsvPreviewRow) => !row.valid);
    }
    return this.importPreview;
  }

  private mappingLabel(index: number): string {
    return index >= 0 && index < this.importHeaders.length ? this.importHeaders[index] : I18nText.get($r('app.string.import_5'));
  }

  private importSourceLabel(): string {
    if (/微信|wechat|weixin/i.test(this.importFileName)) { return I18nText.get($r('app.string.import_6')); }
    if (/支付宝|alipay/i.test(this.importFileName)) { return I18nText.get($r('app.string.import_7')); }
    return /\.xlsx$/i.test(this.importFileName) ? I18nText.get($r('app.string.import_8')) : I18nText.get($r('app.string.import_9'));
  }

  private mappingOptions(): SelectOption[] {
    const values: SelectOption[] = [{ value: $r('app.string.import_5') }];
    for (const header of this.importHeaders) { values.push({ value: header }); }
    return values;
  }

  private updateMapping(field: string, selected: number): void {
    const index = selected - 1;
    this.importMapping = {
      date: field === 'date' ? index : this.importMapping.date,
      time: field === 'time' ? index : this.importMapping.time,
      type: field === 'type' ? index : this.importMapping.type,
      amount: field === 'amount' ? index : this.importMapping.amount,
      transferAmount: field === 'transferAmount' ? index : this.importMapping.transferAmount,
      category: field === 'category' ? index : this.importMapping.category,
      account: field === 'account' ? index : this.importMapping.account,
      toAccount: field === 'toAccount' ? index : this.importMapping.toAccount,
      purpose: field === 'purpose' ? index : this.importMapping.purpose,
      fee: field === 'fee' ? index : this.importMapping.fee,
      coupon: field === 'coupon' ? index : this.importMapping.coupon,
      feeBudget: field === 'feeBudget' ? index : this.importMapping.feeBudget,
      note: field === 'note' ? index : this.importMapping.note,
      sourceId: field === 'sourceId' ? index : this.importMapping.sourceId,
      merchant: field === 'merchant' ? index : this.importMapping.merchant,
      address: field === 'address' ? index : this.importMapping.address,
      latitude: field === 'latitude' ? index : this.importMapping.latitude,
      longitude: field === 'longitude' ? index : this.importMapping.longitude,
      includeInBudget: field === 'includeInBudget' ? index : this.importMapping.includeInBudget,
      spendingNature: field === 'spendingNature' ? index : this.importMapping.spendingNature,
      spendingNatureColor: field === 'spendingNatureColor' ? index : this.importMapping.spendingNatureColor,
      originalEntryId: field === 'originalEntryId' ? index : this.importMapping.originalEntryId,
      reimbursementPending: field === 'reimbursementPending' ? index : this.importMapping.reimbursementPending,
      status: field === 'status' ? index : this.importMapping.status
    };
    this.refreshImportPreview();
    this.importMessage = '';
  }

  private headerRowLabel(index: number): string {
    const values = (this.importRawRows[index] || []).filter((value: string) => value.trim().length > 0).slice(0, 3);
    return I18nText.format($r('app.string.import_row_n'), index + 1) +
      (values.length > 0 ? ' · ' + values.join(' / ') : I18nText.get($r('app.string.import_10')));
  }

  private headerRowOptions(): SelectOption[] {
    const values: SelectOption[] = [];
    const count = Math.min(50, this.importRawRows.length);
    for (let index = 0; index < count; index++) { values.push({ value: this.headerRowLabel(index) }); }
    return values;
  }

  private selectHeaderRow(index: number): void {
    if (index < 0 || index >= this.importRawRows.length) { return; }
    this.applyImportRows(this.importRawRows, index, this.importDelimiter);
    this.importMessage = I18nText.format($r('app.string.import_header_switched'), index + 1);
  }

  private sheetMenuOptions(): MenuOptions { return { placement: Placement.Top, borderRadius: 16 }; }
  @Builder
  private sheetMenu() {
    Menu() {
      ForEach(this.xlsxSheets, (s: XlsxSheetInfo, idx: number) => {
        MenuItem({ content: s.name })
          .contentFontColor(idx === this.selectedSheetIndex() ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
          .selected(idx === this.selectedSheetIndex())
          .onClick(() => { this.selectXlsxSheet(idx); })
      }, (s: XlsxSheetInfo, idx: number) => `${s.name}-${idx}`)
    }
  }

  private headerMenuOptions(): MenuOptions { return { placement: Placement.Top, borderRadius: 16 }; }
  @Builder
  private headerMenu() {
    Menu() {
      ForEach(Array.from({ length: Math.min(50, this.importRawRows.length) }, (_v: void, i: number): number => i), (idx: number) => {
        MenuItem({ content: this.headerRowLabel(idx) })
          .contentFontColor(idx === this.importHeaderIndex ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
          .selected(idx === this.importHeaderIndex)
          .onClick(() => { this.selectHeaderRow(idx); })
      }, (idx: number) => `hdr-${idx}`)
    }
  }

  private delimiterMenuOptions(): MenuOptions { return { placement: Placement.Top, borderRadius: 16 }; }
  @Builder
  private delimiterMenu() {
    Menu() {
      ForEach([I18nText.get($r('app.string.import_13')), I18nText.get($r('app.string.import_11')), I18nText.get($r('app.string.import_12'))], (label: string, idx: number) => {
        MenuItem({ content: label })
          .contentFontColor(idx === this.selectedDelimiterIndex() ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
          .selected(idx === this.selectedDelimiterIndex())
          .onClick(() => { this.selectDelimiter(idx); })
      }, (label: string, idx: number) => `delim-${idx}`)
    }
  }

  private profileMenuOptions(): MenuOptions { return { placement: Placement.Top, borderRadius: 16 }; }
  @Builder
  private profileMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.import_14') })
        .contentFontColor(this.selectedImportProfileId.length === 0 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .selected(this.selectedImportProfileId.length === 0)
        .onClick(() => { this.applyImportProfile(0); })
      ForEach(this.importProfiles, (profile: ImportProfile, idx: number) => {
        MenuItem({ content: profile.name })
          .contentFontColor(this.selectedImportProfileId === profile.id ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
          .selected(this.selectedImportProfileId === profile.id)
          .onClick(() => { this.applyImportProfile(idx + 1); })
      }, (profile: ImportProfile, idx: number) => `prof-${profile.id}-${idx}`)
    }
  }

  private delimiterLabel(value: string): string {
    return value === '\t' ? I18nText.get($r('app.string.import_11')) : value === ';' ? I18nText.get($r('app.string.import_12')) : I18nText.get($r('app.string.import_13'));
  }

  private delimiterOptions(): SelectOption[] {
    return [{ value: $r('app.string.import_13') }, { value: $r('app.string.import_11') }, { value: $r('app.string.import_12') }];
  }

  private selectedDelimiterIndex(): number {
    return this.importDelimiter === '\t' ? 1 : this.importDelimiter === ';' ? 2 : 0;
  }

  private selectDelimiter(index: number): void {
    const delimiter = index === 1 ? '\t' : index === 2 ? ';' : ',';
    const rows = parseCsvRows(this.importText, delimiter);
    const headerIndex = Math.min(this.importHeaderIndex, Math.max(0, rows.length - 1));
    this.applyImportRows(rows, headerIndex, delimiter);
    this.importMessage = I18nText.format($r('app.string.import_delimiter_applied'), this.delimiterLabel(delimiter));
  }

  private importProfileOptions(): SelectOption[] {
    const values: SelectOption[] = [{ value: $r('app.string.import_14') }];
    for (const profile of this.importProfiles) { values.push({ value: profile.name }); }
    return values;
  }

  private selectedImportProfileIndex(): number {
    const index = this.importProfiles.findIndex((profile: ImportProfile) =>
      profile.id === this.selectedImportProfileId);
    return index < 0 ? 0 : index + 1;
  }

  private applyImportProfile(index: number): void {
    if (index <= 0 || index > this.importProfiles.length) {
      this.selectedImportProfileId = '';
      return;
    }
    const profile = this.importProfiles[index - 1];
    this.selectedImportProfileId = profile.id;
    this.importProfileName = profile.name;
    this.importMapping = profile.mapping;
    this.createMissingCategories = profile.options.createMissingCategories;
    this.createMissingAccounts = profile.options.createMissingAccounts;
    this.importFeeInBudget = profile.options.feeInBudget;
    if (profile.options.delimiter.length > 0 && this.importText.length > 0) {
      const rows = parseCsvRows(this.importText, profile.options.delimiter);
      this.applyImportRows(rows, profile.options.headerRow - 1, profile.options.delimiter, false);
    } else if (this.importRawRows.length > 0) {
      this.applyImportRows(this.importRawRows, profile.options.headerRow - 1,
        profile.options.delimiter || this.importDelimiter, false);
    } else {
      this.refreshImportPreview();
    }
    this.importMessage = I18nText.format($r('app.string.import_profile_applied'), profile.name);
    this.importError = false;
  }

  private async saveImportProfile(): Promise<void> {
    if (this.workspace === undefined || this.importHeaders.length === 0) { return; }
    try {
      const id = await this.workspace.saveImportProfile(this.selectedImportProfileId,
        this.importProfileName, this.importSourceLabel(), this.importMapping,
        { headerRow: this.importHeaderIndex + 1, delimiter: this.importDelimiter,
          createMissingCategories: this.createMissingCategories,
          createMissingAccounts: this.createMissingAccounts, feeInBudget: this.importFeeInBudget });
      this.selectedImportProfileId = id;
      this.importProfiles = await this.workspace.importProfiles();
      this.importMessage = I18nText.get($r('app.string.import_15'));
      this.importError = false;
    } catch (_) {
      this.importMessage = I18nText.get($r('app.string.import_16'));
      this.importError = true;
    }
  }

  private async deleteImportProfile(): Promise<void> {
    if (this.workspace === undefined || this.selectedImportProfileId.length === 0) { return; }
    const result = await this.getUIContext().getPromptAction().showDialog({
      title: $r('app.string.import_17'),
      message: $r('app.string.import_18'),
      buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_secondary') },
        { text: $r('app.string.catmgmt_13'), color: $r('app.color.xq_warning') }]
    }).catch(() => undefined);
    if (result?.index !== 1 || this.workspace === undefined) { return; }
    await this.workspace.deleteImportProfile(this.selectedImportProfileId);
    this.selectedImportProfileId = '';
    this.importProfileName = '';
    this.importProfiles = await this.workspace.importProfiles();
    this.importMessage = I18nText.get($r('app.string.import_19'));
    this.importError = false;
  }

  private async refreshImportHistory(): Promise<void> {
    if (this.workspace === undefined) { return; }
    this.importBatches = await this.workspace.recentImportBatches(10);
    if (this.selectedImportBatchId.length > 0) {
      this.selectedBatchRows = await this.workspace.importBatchRows(this.selectedImportBatchId);
    }
  }

  private async openImportBatch(id: string): Promise<void> {
    if (this.workspace === undefined) { return; }
    if (this.selectedImportBatchId === id) {
      this.selectedImportBatchId = '';
      this.selectedBatchRows = [];
      return;
    }
    this.selectedImportBatchId = id;
    this.selectedBatchRows = await this.workspace.importBatchRows(id);
  }

  private importCounts(): ImportPreviewCounts {
    return countImportPreview(this.importPreview);
  }

  private issueCategory(issue: string): string {
    if (issue.startsWith('交易状态') || issue === '不计收支，已跳过') { return I18nText.get($r('app.string.import_20')); }
    if (issue.includes('账户')) { return I18nText.get($r('app.string.import_21')); }
    if (issue.includes('日期')) { return I18nText.get($r('app.string.import_22')); }
    if (issue.includes('金额') || issue.includes('优惠')) { return I18nText.get($r('app.string.import_23')); }
    if (issue.includes('分类')) { return I18nText.get($r('app.string.import_24')); }
    if (issue.includes('类型')) { return I18nText.get($r('app.string.import_25')); }
    return issue;
  }

  private issueSummary(): string {
    const counts: Map<string, number> = new Map();
    for (const row of this.importPreview) {
      for (const issue of row.issues) {
        const key = this.issueCategory(issue);
        counts.set(key, (counts.get(key) || 0) + 1);
      }
    }
    const values: string[] = [];
    counts.forEach((count: number, key: string) => { values.push(`${key} ${count}`); });
    return values.join(' · ');
  }

  private importFileDisplayName(name: string): string {
    try { return decodeURIComponent(name); } catch (_) { return name; }
  }

  private batchStatusText(status: string): string {
    return status === 'committed' ? I18nText.get($r('app.string.import_26')) : status === 'committing' ? I18nText.get($r('app.string.import_27')) :
      status === 'failed' ? I18nText.get($r('app.string.import_28')) : status === 'validated' ? I18nText.get($r('app.string.import_29')) : I18nText.get($r('app.string.import_30'));
  }

  private clearImport(): void {
    this.importHeaders = [];
    this.importRows = [];
    this.importRawRows = [];
    this.importText = '';
    this.importHeaderIndex = 0;
    this.importPreview = [];
    this.importFileName = '';
    this.importSha256 = '';
    this.importMessage = '';
    this.importError = false;
    this.xlsxUri = '';
    this.xlsxSheets = [];
    this.xlsxSheetPath = '';
    this.importApplyBalance = false;
    this.createMissingAccounts = false;
    this.createMissingCategories = false;
    this.importFeeInBudget = false;
    this.resetProfileSelection();
  }

  private async selectXlsxSheet(index: number): Promise<void> {
    const sheet = this.xlsxSheets[index];
    if (sheet === undefined || this.xlsxUri.length === 0 || this.importBusy) { return; }
    this.importBusy = true;
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const rawRows = await readXlsxRows(this.xlsxUri, host.cacheDir, sheet.path);
      const headerIndex = detectHeaderRowIndex(rawRows);
      this.xlsxSheetPath = sheet.path;
      this.importText = '';
      this.resetProfileSelection();
      this.applyImportRows(rawRows, headerIndex, ',');
      this.importMessage = I18nText.format($r('app.string.import_sheet_read'), sheet.name);
    } catch (_) {
      this.importMessage = I18nText.format($r('app.string.import_sheet_unreadable'), sheet.name);
      this.importError = true;
    } finally { this.importBusy = false; }
  }

  private sheetOptions(): SelectOption[] {
    const values: SelectOption[] = [];
    for (const sheet of this.xlsxSheets) { values.push({ value: sheet.name }); }
    return values;
  }

  private selectedSheetIndex(): number {
    return Math.max(0, this.xlsxSheets.findIndex((sheet: XlsxSheetInfo) => sheet.path === this.xlsxSheetPath));
  }

  private rawCell(row: CsvPreviewRow, column: number): string {
    return column >= 0 ? (row.raw[column] || '').trim() || I18nText.get($r('app.string.import_31')) : I18nText.get($r('app.string.import_32'));
  }

  private rawPreview(row: CsvPreviewRow): string {
    return I18nText.format($r('app.string.import_raw_preview'),
      this.rawCell(row, this.importMapping.date), this.rawCell(row, this.importMapping.type),
      this.rawCell(row, this.importMapping.amount), this.rawCell(row, this.importMapping.transferAmount),
      this.rawCell(row, this.importMapping.category), this.rawCell(row, this.importMapping.account),
      this.rawCell(row, this.importMapping.toAccount), this.rawCell(row, this.importMapping.purpose),
      this.rawCell(row, this.importMapping.status));
  }

  private mappedPreview(row: CsvPreviewRow): string {
    const kind = I18nText.get(row.type === 'income' ? $r('app.string.bill_30') : row.type === 'expense' ? $r('app.string.bill_29') :
      row.type === 'transfer' ? $r('app.string.editor_103') : row.type === 'refund' ? $r('app.string.recovery_4') : row.type === 'reimbursement' ? $r('app.string.recovery_25') : $r('app.string.import_25'));
    const date = row.date.length > 0 ? row.date + (row.timeKnown ? ' ' + row.time : '') : I18nText.get($r('app.string.import_22'));
    const newPrefix = (name: string): string => I18nText.format($r('app.string.import_new_prefix'), name);
    if (row.type === 'refund' || row.type === 'reimbursement') {
      return I18nText.format($r('app.string.import_mapped_refund'), date, kind, row.amount,
        row.originalEntryId || I18nText.get($r('app.string.import_not_filled')),
        row.accountName || I18nText.get($r('app.string.seed_no_account')));
    }
    if (row.type === 'transfer') {
      const from = row.createAccount ? newPrefix(row.accountName) : this.accountName(row.accountId);
      const to = row.createToAccount === true ? newPrefix(row.toAccountName || '') :
        this.accountName(row.toAccountId || '');
      return I18nText.format($r('app.string.import_mapped_transfer'), date,
        transferPurposeLabel(row.transferPurpose || 'transfer'),
        row.amount || I18nText.get($r('app.string.import_amount_invalid')), from, to,
        row.transferFee || '0.00', row.transferCoupon || '0.00');
    }
    const category = row.createCategory ? newPrefix(row.categoryName) :
      row.categoryName || this.categoryName(row.categoryId);
    const account = row.createAccount ? newPrefix(row.accountName) : row.accountId.length > 0 ?
      this.accountName(row.accountId) : I18nText.get($r('app.string.detail_8'));
    return I18nText.format($r('app.string.import_mapped_default'), date, kind,
      row.amount || I18nText.get($r('app.string.import_amount_invalid')), category, account,
      row.sourceStatus || I18nText.get($r('app.string.import_status_unmapped')));
  }

  private async confirmImportCsv(): Promise<void> {
    if (this.importBusy || this.workspace === undefined || this.snapshot === undefined ||
      this.importPreview.filter((row: CsvPreviewRow) => row.valid && row.selected).length === 0) { return; }
    this.importBusy = true;
    this.importCompleted = 0;
    this.importTotal = this.importPreview.filter((row: CsvPreviewRow) => row.valid && row.selected).length;
    const skippedCount = this.importPreview.length - this.importTotal;
    const duplicateCount = this.importPreview.filter((row: CsvPreviewRow) => row.duplicate).length;
    const applyBalance = this.importApplyBalance;
    this.importMessage = '';
    this.importError = false;
    try {
      const sheetName = this.xlsxSheets[this.selectedSheetIndex()]?.name || '';
      const metadata: CsvImportMetadata = {
        headerRow: this.importHeaderIndex + 1,
        sheetName: sheetName,
        sourceKind: this.importSourceLabel(),
        encoding: this.importText.length > 0 ? 'auto' : 'xlsx',
        profileSnapshot: JSON.stringify({ source: this.importSourceLabel(), version: 1,
          headerRow: this.importHeaderIndex + 1, delimiter: this.importDelimiter,
          mapping: this.importMapping, createMissingCategories: this.createMissingCategories,
          createMissingAccounts: this.createMissingAccounts, feeInBudget: this.importFeeInBudget }),
        feeInBudget: this.importFeeInBudget
      };
      const count = await this.workspace.importCsvBatch(this.importFileName, this.importSha256,
        this.importPreview, this.importDelimiter, this.importApplyBalance, (completed: number, total: number) => {
          this.importCompleted = completed;
          this.importTotal = total;
        }, metadata);
      this.clearImport();
      this.importMessage = I18nText.format($r('app.string.import_result_done'), count, skippedCount) +
        (duplicateCount > 0 ? I18nText.format($r('app.string.import_result_dup'), duplicateCount) : '') +
        I18nText.get($r('app.string.common_1')) +
        (applyBalance ? I18nText.get($r('app.string.import_33')) : I18nText.get($r('app.string.import_34')));
      await this.onImported();
      await this.load();
      await this.refreshImportHistory();
    } catch (error) {
      const code = (error as Error).message;
      this.importMessage = code.includes('RECOVERY_') || code.includes('ACCOUNT_UNAVAILABLE') ? recoveryError(error as Error) : code.startsWith('CSV_CATEGORY_INVALID') ? I18nText.get($r('app.string.import_35')) :
        code === 'CSV_ACCOUNT_INVALID' ? I18nText.get($r('app.string.import_36')) :
        code === 'CSV_TRANSFER_ACCOUNT_INVALID' ? I18nText.get($r('app.string.import_37')) :
        code === 'CSV_TRANSFER_REPAYMENT_ACCOUNT_INVALID' ? I18nText.get($r('app.string.import_38')) :
        code === 'IMPORT_BOOK_CURRENCY_MISMATCH' ? I18nText.get($r('app.string.import_39')) :
        code === 'CSV_NO_VALID_ROWS' ? I18nText.get($r('app.string.import_40')) :
        I18nText.format($r('app.string.import_failed_generic'),
          code || I18nText.get($r('app.string.import_unknown_error')));
      this.importError = true;
    } finally { this.importBusy = false; }
  }

  private categoryName(id: string): string {
    if (id.length === 0) { return '—'; }
    return this.snapshot?.categories.find((item) => item.id === id)?.name ||
      this.snapshot?.incomeCategories.find((item) => item.id === id)?.name || I18nText.get($r('app.string.import_41'));
  }

  private togglePreviewSelection(rowNumber: number): void {
    this.importPreview = this.importPreview.map((row: CsvPreviewRow) => {
      if (row.rowNumber !== rowNumber || !row.valid) { return row; }
      return { rowNumber: row.rowNumber, raw: row.raw, date: row.date, time: row.time, timeKnown: row.timeKnown,
        type: row.type, amount: row.amount, categoryId: row.categoryId, categoryName: row.categoryName,
        createCategory: row.createCategory, accountId: row.accountId, accountName: row.accountName,
        createAccount: row.createAccount, toAccountId: row.toAccountId, toAccountName: row.toAccountName,
        createToAccount: row.createToAccount, transferPurpose: row.transferPurpose,
        transferFee: row.transferFee, transferCoupon: row.transferCoupon, feeInBudget: row.feeInBudget,
        sourceId: row.sourceId, duplicate: row.duplicate,
        duplicateReason: row.duplicateReason, selected: !row.selected, merchant: row.merchant,
        address: row.address, location: row.location, includeInBudget: row.includeInBudget, spendingNatureId: row.spendingNatureId, originalEntryId: row.originalEntryId, reimbursementPending: row.reimbursementPending, sourceStatus: row.sourceStatus, note: row.note,
        valid: row.valid, issues: row.issues };
    });
  }

  private accountName(id: string): string {
    if (id.length === 0) { return I18nText.get($r('app.string.detail_8')); }
    return this.snapshot?.accounts.find((item) => item.id === id)?.name || I18nText.get($r('app.string.import_41'));
  }

  private mappingMenuOptions(): MenuOptions { return { placement: Placement.Top, borderRadius: 16 }; }

  private mappingFieldIndex(): number {
    switch (this.activeMappingField) {
      case 'date': return this.importMapping.date;
      case 'time': return this.importMapping.time;
      case 'type': return this.importMapping.type;
      case 'amount': return this.importMapping.amount;
      case 'category': return this.importMapping.category;
      case 'transferAmount': return this.importMapping.transferAmount;
      case 'account': return this.importMapping.account;
      case 'toAccount': return this.importMapping.toAccount;
      case 'purpose': return this.importMapping.purpose;
      case 'fee': return this.importMapping.fee;
      case 'coupon': return this.importMapping.coupon;
      case 'feeBudget': return this.importMapping.feeBudget;
      case 'note': return this.importMapping.note;
      case 'sourceId': return this.importMapping.sourceId;
      case 'merchant': return this.importMapping.merchant;
      case 'address': return this.importMapping.address;
      case 'latitude': return this.importMapping.latitude ?? -1;
      case 'longitude': return this.importMapping.longitude ?? -1;
      case 'includeInBudget': return this.importMapping.includeInBudget ?? -1;
      case 'spendingNature': return this.importMapping.spendingNature ?? -1;
      case 'spendingNatureColor': return this.importMapping.spendingNatureColor ?? -1;
      case 'originalEntryId': return this.importMapping.originalEntryId ?? -1;
      case 'reimbursementPending': return this.importMapping.reimbursementPending ?? -1;
      case 'status': return this.importMapping.status;
      default: return -1;
    }
  }

  @Builder
  private mappingMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.import_5') })
        .contentFontColor(this.mappingFieldIndex() === -1 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .selected(this.mappingFieldIndex() === -1)
        .onClick(() => { this.updateMapping(this.activeMappingField, -1); })
      ForEach(this.importHeaders, (header: string, idx: number) => {
        MenuItem({ content: header })
          .contentFontColor(this.mappingFieldIndex() === idx ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
          .selected(this.mappingFieldIndex() === idx)
          .onClick(() => { this.updateMapping(this.activeMappingField, idx); })
      }, (header: string, idx: number) => `map-${header}-${idx}`)
    }
  }

  @Builder
  private mappingRow(label: string, field: string, selected: number) {
    Row({ space: 12 }) {
      Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).width(72)
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        FormFieldContainer({ variant: 'page', mode: 'edit', fieldHeight: 48 }) {
          Row() {
            Text(this.mappingLabel(selected)).fontSize('14fp').fontColor(selected >= 0 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary')).layoutWeight(1)
            FieldChevron()
          }.width('100%')
        }
      }.layoutWeight(1).backgroundColor(Color.Transparent).border({ width: 0 })
        .onClick(() => { this.activeMappingField = field; })
        .bindMenu(this.mappingMenu, this.mappingMenuOptions())
    }.width('100%')
  }

  @Builder
  private importSection() {
    Column({ space: 16 }) {
      Column({ space: 10 }) {
        Text($r('app.string.import_42')).fontSize('20fp').fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.xq_font_primary')).width('100%')
        Text($r('app.string.import_43'))
          .fontSize('12fp').lineHeight('18fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        Row({ space: 10 }) {
          Button(this.importBusy ? $r('app.string.import_44') : $r('app.string.import_45'), { type: ButtonType.Capsule }).layoutWeight(1).height(46)
            .fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
            .enabled(!this.loading && !this.importBusy)
            .id('data-import-csv').onClick(() => { this.chooseImportCsv(); })
          Button(this.importBusy ? $r('app.string.import_44') : $r('app.string.import_46'), { type: ButtonType.Capsule }).layoutWeight(1).height(46)
            .fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
            .enabled(!this.loading && !this.importBusy)
            .id('data-import-xlsx').onClick(() => { this.chooseImportXlsx(); })
        }.width('100%')
      }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      if (this.importHeaders.length > 0) {
        Column({ space: 10 }) {
          Row() {
            Text($r('app.string.import_47')).fontSize('16fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_primary'))
            Blank()
            Text(this.importSourceLabel()).fontSize('12fp').fontColor($r('app.color.xq_font_emphasize'))
              .margin({ right: 8 })
            Text(this.importFileName).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '52%' })
          }.width('100%')
          if (this.xlsxSheets.length > 1) {
            Row({ space: 12 }) {
              Text($r('app.string.import_48')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
              Blank()
              Button({ type: ButtonType.Normal, stateEffect: false }) {
                FormFieldContainer({ variant: 'page', mode: 'edit', focused: this.focusedImportSheet, fieldHeight: 48 }) {
                  Row() {
                    Text(this.xlsxSheets[this.selectedSheetIndex()]?.name || I18nText.get($r('app.string.import_48')))
                      .fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).layoutWeight(1)
                    FieldChevron()
                  }.width('100%')
                }
              }.width(180).backgroundColor(Color.Transparent).border({ width: 0 })
                .bindMenu(this.sheetMenu, this.sheetMenuOptions())
            }.width('100%')
          }
          Row({ space: 12 }) {
            Text($r('app.string.import_49')).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).width(64)
            Button({ type: ButtonType.Normal, stateEffect: false }) {
              FormFieldContainer({ variant: 'page', mode: 'edit', focused: this.focusedImportHeader, fieldHeight: 48 }) {
                Row() {
                  Text(this.headerRowLabel(this.importHeaderIndex)).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).layoutWeight(1)
                  FieldChevron()
                }.width('100%')
              }
            }.layoutWeight(1).backgroundColor(Color.Transparent).border({ width: 0 })
              .bindMenu(this.headerMenu, this.headerMenuOptions())
          }.width('100%')
          if (this.importText.length > 0) {
            Row({ space: 12 }) {
              Text($r('app.string.import_50')).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).width(64)
              Button({ type: ButtonType.Normal, stateEffect: false }) {
                FormFieldContainer({ variant: 'page', mode: 'edit', focused: this.focusedImportDelimiter, fieldHeight: 48 }) {
                  Row() {
                    Text(this.delimiterLabel(this.importDelimiter)).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).layoutWeight(1)
                    FieldChevron()
                  }.width('100%')
                }
              }.layoutWeight(1).backgroundColor(Color.Transparent).border({ width: 0 })
                .bindMenu(this.delimiterMenu, this.delimiterMenuOptions())
            }.width('100%')
          }
          Column({ space: 8 }) {
            Row({ space: 10 }) {
              Button({ type: ButtonType.Normal, stateEffect: false }) {
                FormFieldContainer({ variant: 'page', mode: 'edit', focused: this.focusedImportProfile, fieldHeight: 48 }) {
                  Row() {
                    Text(this.selectedImportProfileId.length > 0 ? this.importProfileName : I18nText.get($r('app.string.import_14')))
                      .fontSize('14fp').fontColor(this.selectedImportProfileId.length > 0 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary')).layoutWeight(1)
                    FieldChevron()
                  }.width('100%')
                }
              }.layoutWeight(1).backgroundColor(Color.Transparent).border({ width: 0 })
                .bindMenu(this.profileMenu, this.profileMenuOptions())
              TextInput({ text: this.importProfileName, placeholder: $r('app.string.import_51') })
                .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).placeholderFont({ size: '14fp' })
                .height(48).layoutWeight(1).padding({ left: 14, right: 14 })
                .backgroundColor($r('app.color.xq_app_surface_keyboard')).borderRadius(12)
                .border({ width: 1, color: $r('app.color.xq_app_divider_subtle') })
                .id('data-import-profile-name')
                .onChange((value: string) => { this.importProfileName = value; })
            }.width('100%')
            Row({ space: 10 }) {
              Button(this.selectedImportProfileId.length > 0 ? $r('app.string.import_52') : $r('app.string.import_53'),
                { type: ButtonType.Capsule }).layoutWeight(1).height(36).fontSize('12fp')
                .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
                .enabled(this.importProfileName.trim().length > 0 &&
                  this.importMapping.date >= 0 && this.importMapping.amount >= 0)
                .id('data-import-profile-save').onClick(() => { this.saveImportProfile(); })
              if (this.selectedImportProfileId.length > 0) {
                Button($r('app.string.import_54'), { type: ButtonType.Capsule }).layoutWeight(1).height(36).fontSize('12fp')
                  .fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_page'))
                  .id('data-import-profile-delete').onClick(() => { this.deleteImportProfile(); })
              }
            }.width('100%')
          }.padding(10).width('100%').borderRadius(12).backgroundColor($r('app.color.xq_app_surface_page'))
          this.mappingRow(I18nText.get($r('app.string.import_55')), 'date', this.importMapping.date)
          this.mappingRow(I18nText.get($r('app.string.detail_38')), 'time', this.importMapping.time)
          this.mappingRow(I18nText.get($r('app.string.import_56')), 'type', this.importMapping.type)
          this.mappingRow(I18nText.get($r('app.string.import_57')), 'amount', this.importMapping.amount)
          this.mappingRow(I18nText.get($r('app.string.editor_17')), 'transferAmount', this.importMapping.transferAmount)
          this.mappingRow(I18nText.get($r('app.string.import_58')), 'category', this.importMapping.category)
          this.mappingRow(I18nText.get($r('app.string.acctedit_1')), 'account', this.importMapping.account)
          this.mappingRow(I18nText.get($r('app.string.detail_10')), 'toAccount', this.importMapping.toAccount)
          this.mappingRow(I18nText.get($r('app.string.editor_89')), 'purpose', this.importMapping.purpose)
          this.mappingRow(I18nText.get($r('app.string.detail_26')), 'fee', this.importMapping.fee)
          this.mappingRow(I18nText.get($r('app.string.import_59')), 'coupon', this.importMapping.coupon)
          this.mappingRow(I18nText.get($r('app.string.import_60')), 'feeBudget', this.importMapping.feeBudget)
          this.mappingRow(I18nText.get($r('app.string.detail_39')), 'note', this.importMapping.note)
          this.mappingRow(I18nText.get($r('app.string.import_61')), 'sourceId', this.importMapping.sourceId)
          this.mappingRow(I18nText.get($r('app.string.detail_35')), 'merchant', this.importMapping.merchant)
          this.mappingRow(I18nText.get($r('app.string.detail_36')), 'address', this.importMapping.address)
          this.mappingRow(I18nText.get($r('app.string.import_62')), 'latitude', this.importMapping.latitude ?? -1)
          this.mappingRow(I18nText.get($r('app.string.import_63')), 'longitude', this.importMapping.longitude ?? -1)
          Text($r('app.string.import_64'))
            .fontSize('12fp').lineHeight('18fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
          this.mappingRow(I18nText.get($r('app.string.import_65')), 'includeInBudget', this.importMapping.includeInBudget ?? -1)
          this.mappingRow(I18nText.get($r('app.string.detail_31')), 'spendingNature', this.importMapping.spendingNature ?? -1)
          this.mappingRow(I18nText.get($r('app.string.import_66')), 'spendingNatureColor', this.importMapping.spendingNatureColor ?? -1)
          this.mappingRow(I18nText.get($r('app.string.import_67')), 'originalEntryId', this.importMapping.originalEntryId ?? -1)
          this.mappingRow(I18nText.get($r('app.string.editor_86')), 'reimbursementPending', this.importMapping.reimbursementPending ?? -1)
          Text($r('app.string.import_68')).fontSize('12fp').width('100%')
          this.mappingRow(I18nText.get($r('app.string.import_69')), 'status', this.importMapping.status)
          Text($r('app.string.import_70'))
            .fontSize('12fp').lineHeight('18fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
          Row() {
            Column({ space: 3 }) {
              Text($r('app.string.import_71')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
              Text(this.createMissingCategories ? $r('app.string.import_72') : $r('app.string.import_73'))
                .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
            }.alignItems(HorizontalAlign.Start)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.createMissingCategories })
              .selectedColor($r('app.color.xq_brand')).id('csv-create-categories')
              .onChange((value: boolean) => { this.createMissingCategories = value; this.refreshImportPreview(); })
          }.width('100%')
          Row() {
            Column({ space: 3 }) {
              Text($r('app.string.import_74')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
              Text(this.createMissingAccounts ? $r('app.string.import_75') : $r('app.string.import_76'))
                .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
            }.alignItems(HorizontalAlign.Start)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.createMissingAccounts })
              .selectedColor($r('app.color.xq_brand')).id('csv-create-accounts')
              .onChange((value: boolean) => { this.createMissingAccounts = value; this.refreshImportPreview(); })
          }.width('100%')
          Row() {
            Column({ space: 3 }) {
              Text($r('app.string.import_77')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
              Text(this.importApplyBalance ? $r('app.string.import_78') : $r('app.string.import_79'))
                .fontSize('11fp').fontColor(this.importApplyBalance ?
                  $r('app.color.xq_warning') : $r('app.color.xq_font_secondary'))
            }.alignItems(HorizontalAlign.Start)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.importApplyBalance })
              .selectedColor($r('app.color.xq_warning')).id('csv-apply-balance')
              .onChange((value: boolean) => { this.importApplyBalance = value; })
          }.width('100%')
          Row() {
            Column({ space: 3 }) {
              Text($r('app.string.import_80')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
              Text(this.importFeeInBudget ? $r('app.string.import_81') : $r('app.string.import_82'))
                .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
            }.alignItems(HorizontalAlign.Start)
            Blank()
            Toggle({ type: ToggleType.Switch, isOn: this.importFeeInBudget })
              .selectedColor($r('app.color.xq_brand')).id('csv-fee-in-budget')
              .onChange((value: boolean) => { this.importFeeInBudget = value; this.refreshImportPreview(); })
          }.width('100%')
        }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
        Row() {
          Text(I18nText.format($r('app.string.import_selected_count'), this.importCounts().validSelected)).fontSize('14fp')
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_confirm'))
          Blank()
          Text(I18nText.format($r('app.string.import_issue_dup_count'), this.importCounts().issues, this.importCounts().duplicates)).fontSize('14fp')
            .fontColor($r('app.color.xq_warning'))
        }.width('100%')
        if (this.importCounts().newCategories > 0 || this.importCounts().newAccounts > 0) {
          Text(I18nText.format($r('app.string.import_create_summary'), this.importCounts().newCategories, this.importCounts().newAccounts))
            .fontSize('12fp').fontColor($r('app.color.xq_font_emphasize')).width('100%')
            .id('data-import-create-summary')
        }
        if (this.issueSummary().length > 0) {
          Text(I18nText.format($r('app.string.import_skip_reasons'), this.issueSummary())).fontSize('12fp').lineHeight('18fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%')
            .id('data-import-issue-summary')
        }
        Row({ space: 8 }) {
          Button($r('app.string.bill_25'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
            .fontColor(this.importPreviewMode === 0 ? Color.White : $r('app.color.xq_font_primary'))
            .backgroundColor(this.importPreviewMode === 0 ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_page'))
            .onClick(() => { this.importPreviewMode = 0; this.importPreviewLimit = 20; })
          Button(I18nText.format($r('app.string.import_dup_button'), this.importPreview.filter((row: CsvPreviewRow) => row.duplicate).length),
            { type: ButtonType.Capsule }).height(32).fontSize('12fp')
            .fontColor(this.importPreviewMode === 1 ? Color.White : $r('app.color.xq_font_primary'))
            .backgroundColor(this.importPreviewMode === 1 ? $r('app.color.xq_warning') : $r('app.color.xq_app_surface_page'))
            .id('data-import-preview-duplicates')
            .onClick(() => { this.importPreviewMode = 1; this.importPreviewLimit = 20; })
          Button(I18nText.format($r('app.string.import_issue_button'), this.importPreview.filter((row: CsvPreviewRow) => !row.valid).length),
            { type: ButtonType.Capsule }).height(32).fontSize('12fp')
            .fontColor(this.importPreviewMode === 2 ? Color.White : $r('app.color.xq_font_primary'))
            .backgroundColor(this.importPreviewMode === 2 ? $r('app.color.xq_warning') : $r('app.color.xq_app_surface_page'))
            .id('data-import-preview-issues')
            .onClick(() => { this.importPreviewMode = 2; this.importPreviewLimit = 20; })
        }.width('100%')
        ForEach(this.filteredImportPreview().slice(0, this.importPreviewLimit), (row: CsvPreviewRow) => {
          Column({ space: 5 }) {
            Row() {
              Text(I18nText.format($r('app.string.import_row_n'), row.rowNumber)).fontSize('13fp').fontWeight(FontWeight.Medium)
                .fontColor(row.valid ? $r('app.color.xq_font_primary') : $r('app.color.xq_warning'))
              Blank()
              Text(!row.valid ? row.issues.join('、') : row.duplicate ? row.duplicateReason : $r('app.string.import_83')).fontSize('12fp')
                .fontColor(row.valid && !row.duplicate ? $r('app.color.xq_confirm') : $r('app.color.xq_warning'))
                .maxLines(2)
            }.width('100%')
            Text(I18nText.get($r('app.string.import_84')) + this.rawPreview(row)).fontSize('11fp').lineHeight('17fp')
              .fontColor($r('app.color.xq_font_tertiary')).width('100%').maxLines(4)
            Text(this.mappedPreview(row)).fontSize('11fp').lineHeight('17fp')
              .fontColor($r('app.color.xq_font_primary')).width('100%').maxLines(4)
            if (row.location !== undefined) {
              Text(I18nText.format($r('app.string.import_location'),
                (row.location.latitudeE6 / 1000000).toFixed(6), (row.location.longitudeE6 / 1000000).toFixed(6)))
                .fontSize('11fp').lineHeight('17fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            }
            if (row.valid && (row.createCategory || row.createAccount || row.createToAccount === true)) {
              Text([
                row.createCategory ? I18nText.format($r('app.string.import_will_create_category'), row.categoryName) : '',
                row.createAccount ? I18nText.format($r('app.string.import_will_create_account'), row.accountName) : '',
                row.createToAccount === true ? I18nText.format($r('app.string.import_will_create_to_account'), row.toAccountName || '') : ''
              ].filter((value: string) => value.length > 0).join('；'))
                .fontSize('11fp').fontColor($r('app.color.xq_font_emphasize')).width('100%')
            }
            if (row.duplicate) {
              Button(row.selected ? $r('app.string.import_85') : $r('app.string.import_86'), { type: ButtonType.Capsule })
                .height(32).fontSize('12fp').fontColor($r('app.color.xq_font_emphasize'))
                .backgroundColor($r('app.color.xq_comp_emphasize_tertiary'))
                .id('csv-duplicate-toggle-' + row.rowNumber)
                .onClick(() => { this.togglePreviewSelection(row.rowNumber); })
            }
          }.padding(12).width('100%').borderRadius(12).backgroundColor($r('app.color.xq_app_surface_card'))
        }, (row: CsvPreviewRow) => `${row.rowNumber}:${row.valid}:${row.date}:${row.amount}`)
        if (this.filteredImportPreview().length > this.importPreviewLimit) {
          Button(I18nText.format($r('app.string.import_show_more'), this.filteredImportPreview().length - this.importPreviewLimit),
            { type: ButtonType.Capsule }).width('100%').height(38).fontSize('13fp')
            .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
            .id('data-import-more-preview')
            .onClick(() => { this.importPreviewLimit += 50; })
        }
        Row({ space: 12 }) {
          Button($r('app.string.import_87'), { type: ButtonType.Capsule }).layoutWeight(1).height(44)
            .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_card'))
            .enabled(!this.importBusy).onClick(() => { this.clearImport(); })
          Button(this.importBusy ? $r('app.string.import_27') : $r('app.string.import_88'), { type: ButtonType.Capsule }).layoutWeight(1).height(44)
            .fontColor(Color.White).backgroundColor($r('app.color.xq_brand'))
            .enabled(!this.importBusy && this.importPreview.some((row: CsvPreviewRow) => row.valid && row.selected))
            .id('data-import-confirm').onClick(() => { this.confirmImportCsv(); })
        }.width('100%')
      }
    }.width('100%')
  }

  @Builder
  private importHistorySection() {
    Column({ space: 12 }) {
      Text($r('app.string.import_89')).fontSize('16fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_primary')).width('100%')
      if (this.importBatches.length === 0) {
        Text($r('app.string.import_90')).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
      }
      ForEach(this.importBatches, (batch: ImportBatchSummary) => {
        Column({ space: 4 }) {
          Button({ type: ButtonType.Normal }) {
            Column({ space: 5 }) {
              Row({ space: 8 }) {
                Text(this.importFileDisplayName(batch.fileName)).fontSize('14fp').fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.xq_font_primary')).maxLines(1).layoutWeight(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(this.batchStatusText(batch.status)).fontSize('12fp').maxLines(1).flexShrink(0)
                  .fontColor(batch.status === 'committed' ? $r('app.color.xq_confirm') : $r('app.color.xq_warning'))
              }.width('100%')
              Text(I18nText.format($r('app.string.import_batch_counts'), batch.selectedCount, batch.skippedCount, batch.issueCount))
                .fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              if (batch.sheetName.length > 0) {
                Text(I18nText.format($r('app.string.import_batch_sheet'), batch.sheetName)).fontSize('11fp').maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .fontColor($r('app.color.xq_font_tertiary')).width('100%')
              }
            }.width('100%').alignItems(HorizontalAlign.Start)
          }.width('100%').height(72).backgroundColor($r('app.color.xq_app_surface_page'))
            .id('data-import-batch-' + batch.id).onClick(() => { this.openImportBatch(batch.id); })
          if (this.selectedImportBatchId === batch.id) {
            ForEach(this.selectedBatchRows.slice(0, 50), (row: ImportBatchRowDetail) => {
              Column({ space: 3 }) {
                Row() {
                  Text(I18nText.format($r('app.string.import_row_n'), row.rowNumber)).fontSize('12fp').fontColor($r('app.color.xq_font_primary'))
                  Blank()
                  Text(row.validationStatus === 'valid' ? $r('app.string.import_83') : row.validationStatus === 'duplicate' ?
                    $r('app.string.import_91') : row.validationStatus === 'invalid' ? $r('app.string.import_92') : $r('app.string.import_93')).fontSize('11fp')
                    .fontColor(row.validationStatus === 'valid' ? $r('app.color.xq_confirm') : $r('app.color.xq_warning'))
                }.width('100%')
                Text(row.rawPreview || $r('app.string.import_94')).fontSize('11fp').lineHeight('17fp')
                  .fontColor($r('app.color.xq_font_secondary')).width('100%').maxLines(2)
                if (row.issues.length > 0) {
                  Text(row.issues.join('、')).fontSize('11fp').fontColor($r('app.color.xq_warning')).width('100%')
                }
              }.padding({ left: 10, right: 10, top: 8, bottom: 8 }).width('100%')
                .borderRadius(10).backgroundColor($r('app.color.xq_app_surface_page'))
            }, (row: ImportBatchRowDetail) => `${batch.id}:${row.rowNumber}:${row.validationStatus}`)
            if (this.selectedBatchRows.length > 50) {
              Text(I18nText.format($r('app.string.import_rows_truncated'), this.selectedBatchRows.length)).fontSize('11fp')
                .fontColor($r('app.color.xq_font_tertiary')).width('100%')
            }
          }
        }.width('100%')
      }, (batch: ImportBatchSummary) => `${batch.id}:${batch.status}:${batch.issueCount}`)
    }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('data-import-history')
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          this.importSection()
          if (this.importMessage.length > 0) {
            Text(this.importMessage).fontSize('13fp').width('100%')
              .fontColor(this.importError ? $r('app.color.xq_warning') : $r('app.color.xq_confirm'))
              .id('data-import-message')
          }
          if (this.importBusy && this.importTotal > 0) {
            Column({ space: 8 }) {
              Row() {
                Text($r('app.string.import_95')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
                Blank()
                Text(`${this.importCompleted} / ${this.importTotal}`).fontSize('13fp')
                  .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
                  .id('data-import-progress-text')
              }.width('100%')
              Progress({ value: this.importCompleted, total: this.importTotal, type: ProgressType.Linear })
                .width('100%').height(5).color($r('app.color.xq_brand'))
                .backgroundColor($r('app.color.xq_comp_background_tertiary'))
                .id('data-import-progress')
            }.width('100%').padding(12).borderRadius(12).backgroundColor($r('app.color.xq_app_surface_card'))
          }
          this.importHistorySection()
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.id('ledger-import-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        content: { title: { mainTitle: $r('app.string.import_96') }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'ledger-import-close', action: () => { if (!this.importBusy) { this.onClose(); } } } },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(),
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() },
        { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .id('ledger-import-page')
  }
}
