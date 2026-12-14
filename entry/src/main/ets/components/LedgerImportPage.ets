import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { recoveryError } from '../domain/model/ExpenseRecovery';
import { LedgerLoadingIndicator } from './LedgerLoadingSkeleton';
import { MascotIllustration } from './MascotIllustration';
import { common } from '@kit.AbilityKit';
import { fileUri, picker } from '@kit.CoreFileKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { LengthMetrics, window } from '@kit.ArkUI';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { BackupFiles } from '../data/backup/BackupFiles';
import { Diag } from '../data/Diag';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerXlsxExport } from '../data/exchange/LedgerXlsxExport';
import { readXlsxImport, readXlsxRows, XlsxSheetInfo } from '../data/exchange/LedgerXlsxImport';
import { CsvColumnMapping, CsvPreviewRow, ImportReceiptAccountChoice, detectCsvDelimiter, detectCsvMapping,
  detectHeaderRowIndex, genericTemplateMapping, matchesPlatformHeaders, parseCsvRows, previewCsv, readDelimitedText, tableFromRows } from '../data/exchange/LedgerCsvImport';
import { detectExternalImport } from '../data/exchange/LedgerCsvImport';
import { EXTERNAL_IMPORT_URI_KEY } from '../utils/ExternalImport';
import { CsvImportMetadata, ImportBatchRowDetail, ImportBatchSummary, ImportPreviewCounts,
  countImportPreview, ImportProfile } from '../data/exchange/ImportProfile';
import { ExpenseCategory, LedgerAccount, LedgerSnapshot, SavedLedgerEntry } from '../domain/model/LedgerSnapshot';
import { currencyDefinition, currencyUnit } from '../core/money/Currencies';
import { Money } from '../core/money/Money';
import { LedgerEntry, presentEntry, displayAmount } from '../presentation/ledger/LedgerOverview';
import { categoryIcon } from '../presentation/ledger/CategoryIcons';
import { CategoryIconBadge } from './CategoryIconBadge';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors } from '../presentation/ledger/TransactionColors';
import { SeedNames } from '../utils/SeedNames';
import { transferPurposeLabel } from '../domain/model/TransferRecord';
import { I18nText } from '../utils/I18nText';
import { FormFieldContainer, FieldChevron } from './FormFieldContainer';

const INITIAL_IMPORT_PREVIEW_ROWS: number = 20;

enum ImportStage {
  Sources,
  Mapping,
  Preview
}

interface ImportPreviewLine {
  row: CsvPreviewRow;
  startsDay: boolean;
  endsDay: boolean;
  dayIncomeMinor: string;
  dayExpenseMinor: string;
  key: string;
}

interface ImportDayTotals {
  income: bigint;
  expense: bigint;
}

interface ImportSourceCell {
  column: number;
  header: string;
  value: string;
}

interface PendingCategoryGroup {
  source: string;
  type: string;
  count: number;
}

interface ImportCategoryOption {
  id: string;
  label: string;
  iconKey: string;
}

class ImportPreviewDataSource implements IDataSource {
  private lines: ImportPreviewLine[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number { return this.lines.length; }

  getData(index: number): ImportPreviewLine { return this.lines[index]; }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (!this.listeners.includes(listener)) { this.listeners.push(listener); }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    this.listeners = this.listeners.filter((item: DataChangeListener) => item !== listener);
  }

  replace(lines: ImportPreviewLine[]): void {
    this.lines = lines;
    this.listeners.forEach((listener: DataChangeListener) => listener.onDataReloaded());
  }
}

interface ImportPlatform {
  id: string;
  name: Resource;
  icon: Resource;
  csv: boolean;
  xlsx: boolean;
}

const IMPORT_PLATFORMS: ImportPlatform[] = [
  { id: 'generic', name: $r('app.string.import_platform_generic'), icon: $r('app.media.import_source_generic'), csv: true, xlsx: true },
  { id: 'alipay', name: $r('app.string.import_platform_alipay'), icon: $r('app.media.import_source_alipay'), csv: true, xlsx: false },
  { id: 'wechat', name: $r('app.string.import_platform_wechat'), icon: $r('app.media.import_source_wechat_pay'), csv: true, xlsx: true },
  { id: 'qianji', name: $r('app.string.import_platform_qianji'), icon: $r('app.media.import_source_qianji'), csv: false, xlsx: false },
  { id: 'miaomiao', name: $r('app.string.import_platform_miaomiao'), icon: $r('app.media.import_source_miaomiao'), csv: true, xlsx: true },
  { id: 'icost', name: $r('app.string.import_platform_icost'), icon: $r('app.media.import_source_icost'), csv: false, xlsx: false },
  { id: 'yimu', name: $r('app.string.import_platform_yimu'), icon: $r('app.media.import_source_yimu'), csv: false, xlsx: false },
  { id: 'koudai', name: $r('app.string.import_platform_koudai'), icon: $r('app.media.import_source_koudai'), csv: false, xlsx: false },
  { id: 'kapi', name: $r('app.string.import_platform_kapi'), icon: $r('app.media.import_source_kapi'), csv: false, xlsx: false },
  { id: 'tuantuan', name: $r('app.string.import_platform_tuantuan'), icon: $r('app.media.import_source_tuantuan'), csv: false, xlsx: false },
  { id: 'xiaoqingzhang', name: $r('app.string.import_platform_xiaoqingzhang'), icon: $r('app.media.import_source_xiaoqingzhang'), csv: false, xlsx: false },
  { id: 'wacai', name: $r('app.string.import_platform_wacai'), icon: $r('app.media.import_source_wacai'), csv: false, xlsx: false },
  { id: 'achai', name: $r('app.string.import_platform_achai'), icon: $r('app.media.import_source_achai'), csv: false, xlsx: false },
  { id: 'suishouji', name: $r('app.string.import_platform_suishouji'), icon: $r('app.media.import_source_suishouji'), csv: false, xlsx: false },
  { id: 'shayu', name: $r('app.string.import_platform_shayu'), icon: $r('app.media.import_source_shayu'), csv: false, xlsx: false }
];

@Builder
function emptyImportPreviewRow(_entry: LedgerEntry, _note: string, _accountId: string, _toAccountId: string,
  _sourceCurrency: string) {}

@CustomDialog
struct ImportCommitDialog {
  @Link completed: number;
  @Link total: number;
  @Link failure: string;
  @Link readingFile: boolean;
  @Link phase: string;
  private controller?: CustomDialogController;

  private phaseLabel(): Resource {
    if (this.phase === 'preparing') { return $r('app.string.import_phase_preparing'); }
    if (this.phase === 'creating') { return $r('app.string.import_phase_creating'); }
    return $r('app.string.import_95');
  }

  build() {
    Column({ space: 16 }) {
      Text(this.failure.length > 0 ? $r('app.string.import_28') :
        this.readingFile ? $r('app.string.import_44') : this.phaseLabel())
        .width('100%').fontSize('18fp').fontWeight(FontWeight.Bold).fontColor($r('app.color.xq_font_primary'))
      if (this.failure.length > 0) {
        Text(this.failure).width('100%').fontSize('14fp').fontColor($r('app.color.xq_warning'))
          .id('data-import-commit-error')
        Button($r('app.string.editor_96'), { type: ButtonType.Capsule })
          .width('100%').constraintSize({ minHeight: 40 }).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
          .onClick(() => { this.controller?.close(); }).id('data-import-commit-close')
      } else if (this.readingFile) {
        LoadingProgress().width(24).height(24).color($r('app.color.xq_brand')).id('data-import-file-loading')
      } else {
        Text(`${this.completed} / ${this.total}`).width('100%').fontSize('14fp')
          .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_secondary'))
          .id('data-import-progress-text')
        Progress({ value: this.completed, total: this.total, type: ProgressType.Linear })
          .width('100%').height(5).color($r('app.color.xq_brand'))
          .backgroundColor($r('app.color.xq_comp_background_tertiary')).id('data-import-progress')
      }
    }.width('calc(100% - 32vp)').constraintSize({ maxWidth: 400 }).padding(24)
      .backgroundColor($r('app.color.xq_app_surface_card')).borderRadius(32).id('data-import-commit-dialog')
  }
}

@Component
export struct LedgerImportPage {
  @BuilderParam previewRow: (entry: LedgerEntry, note: string, accountId: string, toAccountId: string,
    sourceCurrency: string) => void = emptyImportPreviewRow;
  workspace: LedgerWorkspace | undefined = undefined;
  monthKey: string = '';
  @Prop transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  @Prop @Watch('onExternalUri') externalUri: string = '';
  private consumedExternalUri: string = '';
  onClose: () => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  @State private showGenericImport: boolean = false;
  @State private showReceiptAccounts: boolean = false;
  @State private receiptRowNumber: number = 0;
  @State private categoryRowNumber: number = 0;
  private readonly categoryChoices: Map<number, string> = new Map();
  @State private showImportMapping: boolean = false;
  @State private needsManualMapping: boolean = false;
  @State private genericImportMessage: string = '';
  @State private genericImportError: boolean = false;
  @State private genericSheetBottomInset: number = 0;
  onImported: () => Promise<void> = async () => {};
  @State private snapshot: LedgerSnapshot | undefined = undefined;
  @State private loading: boolean = true;
  @State private importBusy: boolean = false;
  @State private loadedPlatform: string = '';
  @State private importMessage: string = '';
  @State private importResultSummary: string = '';
  @State private importResultBalance: string = '';
  @State private importError: boolean = false;
  @State private importHeaders: string[] = [];
  @State private importStage: ImportStage = ImportStage.Sources;
  @State private leavingStage: ImportStage | undefined = undefined;
  @State private importRawRows: string[][] = [];
  @State private importText: string = '';
  @State private importHeaderIndex: number = 0;
  @State private importPreview: CsvPreviewRow[] = [];
  @State private receiptAccountChoices: ImportReceiptAccountChoice[] = [];
  private previewRevision: number = 0;
  private readonly previewLines: ImportPreviewDataSource = new ImportPreviewDataSource();
  @State private importMapping: CsvColumnMapping = { date: -1, time: -1, type: -1, amount: -1, category: -1,
    transferAmount: -1, account: -1, toAccount: -1, purpose: -1, fee: -1, coupon: -1, feeBudget: -1, note: -1,
    sourceId: -1, merchant: -1, address: -1, latitude: -1, longitude: -1, includeInBudget: -1, spendingNature: -1, spendingNatureColor: -1, originalEntryId: -1, reimbursementPending: -1, status: -1 };
  @State private importFileName: string = '';
  @State private importSha256: string = '';
  @State private importDelimiter: string = ',';
  @State private importCompleted: number = 0;
  @State private importTotal: number = 0;
  @State private importPhase: string = '';
  @State private importCommitFailure: string = '';
  @State private readingImportFile: boolean = false;
  private readonly importCommitDialog: CustomDialogController = new CustomDialogController({
    builder: ImportCommitDialog({ completed: $importCompleted, total: $importTotal, phase: $importPhase,
      failure: $importCommitFailure, readingFile: $readingImportFile }),
    alignment: DialogAlignment.Center,
    customStyle: true,
    autoCancel: false,
    onWillDismiss: (action: DismissDialogAction) => {
      if (!this.importBusy) { action.dismiss(); }
    }
  });
  @State private importPreviewMode: number = 0;
  @State private remainingPreviewCount: number = 0;
  private showFullPreview: boolean = false;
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
  @State private importHistoryLoaded: boolean = false;
  @State private selectedImportBatchId: string = '';
  @State private selectedBatchRows: ImportBatchRowDetail[] = [];
  private readonly scroller: Scroller = new Scroller();
  private readonly mappingScroller: Scroller = new Scroller();
  private readonly previewScroller: Scroller = new Scroller();
  private readonly genericSheetScroller: Scroller = new Scroller();
  private readonly receiptAccountScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.measureGenericSheetBottomInset();
    this.onRegisterBack(() => this.handleBack());
    this.load();
  }

  /** Opens a file handed in from another application once data is ready. */
  private consumeExternalUri(): void {
    if (this.externalUri.length === 0 || this.loading || this.importBusy || this.snapshot === undefined) { return; }
    if (this.consumedExternalUri === this.externalUri) { return; }
    const uri = this.externalUri;
    this.consumedExternalUri = uri;
    AppStorage.setOrCreate(EXTERNAL_IMPORT_URI_KEY, '');
    const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
    this.importBusy = true;
    this.loadImportUri(uri, '', host.cacheDir).then((loaded: boolean) => {
      this.importBusy = false;
      if (this.readingImportFile) {
        if (this.importCommitFailure.length === 0) { this.importCommitDialog.close(); }
        this.readingImportFile = false;
      }
      if (loaded) { this.slideToStage(this.showImportMapping ? ImportStage.Mapping : ImportStage.Preview); }
      else if (this.importMessage.length === 0 && this.importCommitFailure.length === 0) {
        this.importMessage = I18nText.get($r('app.string.import_generic_unreadable'));
        this.importError = true;
      }
    }).catch((error: Error) => {
      Diag.error('LedgerImportPage.consumeExternalUri', error);
      this.importBusy = false;
      this.readingImportFile = false;
      this.importMessage = I18nText.get($r('app.string.import_generic_unreadable'));
      this.importError = true;
    });
  }

  private onExternalUri(): void { this.consumeExternalUri(); }

  aboutToDisappear(): void { this.onRegisterBack(() => false); }

  private handleBack(): boolean {
    if (this.importBusy || this.leavingStage !== undefined) { return true; }
    if (this.showReceiptAccounts) { this.showReceiptAccounts = false; return true; }
    if (this.showGenericImport) {
      this.showGenericImport = false;
      return true;
    }
    if (this.importStage !== ImportStage.Sources) {
      if (this.importStage === ImportStage.Preview && !this.automaticImportOptions()) {
        this.showImportMapping = true;
        this.importError = false;
        this.importMessage = '';
        this.slideToStage(ImportStage.Mapping);
        return true;
      }
      this.returnToSources();
      return true;
    }
    return false;
  }

  private slideToStage(stage: ImportStage, onFinish: () => void = () => {}): void {
    if (stage === this.importStage) {
      onFinish();
      return;
    }
    this.leavingStage = this.importStage;
    this.getUIContext().animateTo({
      duration: 250, curve: Curve.EaseInOut, onFinish: () => {
        this.leavingStage = undefined;
        onFinish();
      }
    }, () => { this.importStage = stage; });
  }

  private stageOffset(stage: ImportStage): string {
    if (stage === this.importStage) { return '0%'; }
    return stage < this.importStage ? '-25%' : '100%';
  }

  private async returnToSources(): Promise<void> {
    await new Promise<void>((resolve: () => void) => { this.slideToStage(ImportStage.Sources, resolve); });
    this.clearImport();
  }

  private openGenericImport(): void {
    if (this.loading || this.importBusy || this.snapshot === undefined) { return; }
    this.genericImportMessage = '';
    this.genericImportError = false;
    this.showGenericImport = true;
  }

  private async measureGenericSheetBottomInset(): Promise<void> {
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.genericSheetBottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) {
      Diag.error('LedgerImportPage.measureGenericSheetBottomInset', error);
      this.genericSheetBottomInset = 0;
    }
  }

  private async downloadImportTemplate(): Promise<void> {
    if (this.importBusy) { return; }
    this.importBusy = true;
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const options = new picker.DocumentSaveOptions();
      options.newFileNames = [I18nText.get($r('app.string.import_template_title')) + '.xlsx'];
      const destinations = await new picker.DocumentViewPicker(host).save(options);
      if (destinations.length === 0) { return; }
      const headers = I18nText.get($r('app.string.import_template_headers')).split('|');
      await LedgerXlsxExport.exportImportTemplate(destinations[0], headers, host);
      this.genericImportMessage = I18nText.get($r('app.string.import_template_saved'));
      this.genericImportError = false;
    } catch (error) {
      Diag.error('LedgerImportPage.downloadImportTemplate', error);
      this.genericImportMessage = I18nText.get($r('app.string.export_6'));
      this.genericImportError = true;
    } finally { this.importBusy = false; }
  }

  private hasRequiredMapping(): boolean {
    const required = [this.importMapping.date, this.importMapping.amount];
    if (!required.every((column: number) => column >= 0 && column < this.importHeaders.length)) { return false; }
    const mapped = [this.importMapping.date, this.importMapping.type, this.importMapping.amount]
      .filter((column: number) => column >= 0 && column < this.importHeaders.length);
    return new Set<number>(mapped).size === mapped.length;
  }

  private platformHeaderUnrecognized(): boolean {
    return this.loadedPlatform.length > 0 && this.loadedPlatform !== 'generic' &&
      !matchesPlatformHeaders(this.importHeaders, this.loadedPlatform, this.importMapping);
  }

  private confirmMapping(): void {
    if (this.importBusy || !this.hasRequiredMapping()) { return; }
    this.showImportMapping = false;
    this.refreshImportPreview();
    this.importMessage = '';
    this.slideToStage(ImportStage.Preview);
  }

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
    this.loading = true;
    this.importHistoryLoaded = false;
    try {
      if (this.workspace === undefined) {
        const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const name = AppStorage.get<string>('ledgerDatabaseName') || 'xiaoqiao.db';
        this.workspace = await LedgerWorkspace.open(context, name);
      }
      this.snapshot = await this.workspace.snapshot(this.monthKey);
      this.existingImportIds = await this.workspace.existingImportIds();
      this.importProfiles = await this.workspace.importProfiles();
      this.importBatches = await this.workspace.recentImportBatches(10);
      this.importHistoryLoaded = true;
      this.refreshImportPreview();
    }
    catch (error) { Diag.error('LedgerImportPage.load', error); }
    finally {
      this.loading = false;
      this.consumeExternalUri();
    }
  }

  private applyImportRows(rawRows: string[][], headerIndex: number, delimiter: string,
    resetMapping: boolean = true): void {
    this.categoryChoices.clear();
    const safeIndex = Math.max(0, Math.min(rawRows.length - 1, headerIndex));
    const table = tableFromRows(rawRows, delimiter, safeIndex);
    this.importRawRows = rawRows;
    this.importHeaderIndex = safeIndex;
    this.importHeaders = table.headers;
    this.importDelimiter = delimiter;
    if (resetMapping) {
      const template = this.loadedPlatform === 'generic' ? genericTemplateMapping(table.headers) : undefined;
      this.importMapping = template || detectCsvMapping(table.headers, this.loadedPlatform);
    }
    this.refreshImportPreview();
    this.importError = this.platformHeaderUnrecognized();
    this.importMessage = this.importError ? I18nText.get($r('app.string.import_platform_header_unrecognized')) :
      (this.showImportMapping ? I18nText.format($r('app.string.import_rows_read'), table.rows.length) : '');
  }

  private resetProfileSelection(): void {
    this.selectedImportProfileId = '';
    this.importProfileName = '';
  }

  private platform(id: string): ImportPlatform | undefined {
    return IMPORT_PLATFORMS.find((item: ImportPlatform) => item.id === id);
  }

  private async choosePlatformFile(platformId: string): Promise<void> {
    if (this.loading || this.importBusy || this.snapshot === undefined) { return; }
    const platform = this.platform(platformId);
    const allowCsv = platform?.csv === true;
    const allowXlsx = platform?.xlsx === true;
    if (!allowCsv && !allowXlsx) { return; }

    this.importBusy = true;
    const isGeneric = platformId === 'generic';
    let nextStage: ImportStage | undefined = undefined;
    let errorMessage: Resource = isGeneric ? $r('app.string.import_generic_unreadable') :
      $r('app.string.import_platform_file_format');
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const options = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.selectMode = picker.DocumentSelectMode.FILE;
      options.fileSuffixFilters = [allowCsv && allowXlsx ? '.csv,.xlsx' : allowCsv ? '.csv' : '.xlsx'];
      // Older system versions ignore suffix filters in the document aggregation view.
      if (deviceInfo.deviceType === 'phone' && deviceInfo.apiAvailable('26.0.0')) {
        options.mergeMode = picker.MergeTypeMode.DOCUMENT;
      }
      const sources = await new picker.DocumentViewPicker(host).select(options);
      if (sources.length === 0) { return; }
      if (sources.length !== 1) {
        this.showFileReadError(isGeneric, $r('app.string.import_platform_single_file'));
        return;
      }
      const uri = sources[0];
      const pickedName = new fileUri.FileUri(uri).name;
      const pickedXlsx = /\.xlsx$/i.test(pickedName);
      if (pickedXlsx ? !allowXlsx : !allowCsv || !/\.csv$/i.test(pickedName)) {
        this.showFileReadError(isGeneric, errorMessage);
        return;
      }
      nextStage = await this.loadImportUri(uri, platformId, host.cacheDir) ? this.showImportMapping ? ImportStage.Mapping : ImportStage.Preview : undefined;
    } catch (error) {
      Diag.error('LedgerImportPage.choosePlatformFile', error);
      if (this.readingImportFile) {
        this.importCommitFailure = I18nText.get(errorMessage);
      } else {
        this.showFileReadError(isGeneric, errorMessage);
      }
    } finally {
      if (this.readingImportFile) {
        if (this.importCommitFailure.length === 0) { this.importCommitDialog.close(); }
        this.readingImportFile = false;
      }
      this.importBusy = false;
    }
    if (nextStage !== undefined) { this.slideToStage(nextStage); }
  }

  /** Reads one import file and applies platform auto-detection when platformId is empty (external open). Returns true when rows loaded. */
  private async loadImportUri(uri: string, platformId: string, cacheDir: string): Promise<boolean> {
    const isGeneric = platformId === 'generic';
    try {
      const fileName = new fileUri.FileUri(uri).name;
      const isXlsx = /\.xlsx$/i.test(fileName);
      if (!isXlsx && !/\.csv$/i.test(fileName)) {
        this.importMessage = I18nText.get($r('app.string.import_platform_file_format'));
        this.importError = true;
        return false;
      }
      this.importCommitFailure = '';
      this.readingImportFile = true;
      this.importCommitDialog.open();
      const workbook = isXlsx ? await readXlsxImport(uri, cacheDir, platformId !== 'generic' || platformId.length === 0,
        (rows: string[][]) => platformId.length === 0 ? detectExternalImport(rows).headerIndex :
          detectHeaderRowIndex(rows, platformId)) : undefined;
      const text = isXlsx ? '' : await readDelimitedText(uri);
      const delimiter = isXlsx ? ',' : detectCsvDelimiter(text);
      const rawRows = workbook?.rows ?? parseCsvRows(text, delimiter);
      let headerIndex: number;
      let detectedPlatform = platformId;
      if (platformId.length === 0) {
        const detection = detectExternalImport(rawRows);
        detectedPlatform = detection.platform;
        headerIndex = detection.headerIndex;
      } else {
        headerIndex = workbook?.headerIndex ?? detectHeaderRowIndex(rawRows, platformId);
      }
      if (headerIndex < 0) {
        if (platformId.length === 0 || isGeneric) { throw new Error('CSV_EMPTY'); }
        this.clearImport();
        this.importCommitFailure = I18nText.get($r('app.string.import_platform_header_unrecognized'));
        return false;
      }
      const info = await BackupFiles.info(uri, isXlsx ? 'import.xlsx' : 'import.csv');
      this.clearImport();
      this.loadedPlatform = detectedPlatform;
      this.importFileName = fileName;
      this.importSha256 = info.sha256;
      this.importText = text;
      this.xlsxUri = isXlsx ? uri : '';
      this.xlsxSheets = workbook?.sheets ?? [];
      this.xlsxSheetPath = workbook?.sheetPath ?? '';
      const effectiveGeneric = detectedPlatform === 'generic';
      this.needsManualMapping = effectiveGeneric && genericTemplateMapping(rawRows[headerIndex]) === undefined;
      this.showImportMapping = this.needsManualMapping;
      this.applyImportRows(rawRows, headerIndex, delimiter);
      if (effectiveGeneric) { this.showGenericImport = false; }
      return true;
    } catch (error) {
      Diag.error('LedgerImportPage.loadImportUri', error);
      if (!this.readingImportFile) {
        this.showFileReadError(isGeneric || platformId.length === 0,
          platformId === 'generic' ? $r('app.string.import_generic_unreadable') :
            platformId.length > 0 ? $r('app.string.import_platform_file_format') :
              /\.xlsx$/i.test(new fileUri.FileUri(uri).name) ? $r('app.string.import_4') : $r('app.string.import_2'));
      }
      return false;
    }
  }

  private showFileReadError(isGeneric: boolean, message: Resource): void {
    if (isGeneric) {
      this.genericImportMessage = I18nText.get(message);
      this.genericImportError = true;
    } else {
      this.importMessage = I18nText.get(message);
      this.importError = true;
    }
  }

  private automaticImportOptions(): boolean {
    return !this.needsManualMapping;
  }

  private refreshImportPreview(resetPosition: boolean = true): void {
    if (this.platformHeaderUnrecognized()) {
      this.importPreview = [];
      this.previewLines.replace([]);
      this.remainingPreviewCount = 0;
      return;
    }
    if (this.showImportMapping || this.snapshot === undefined || this.importHeaders.length === 0) { return; }
    const table = tableFromRows(this.importRawRows, this.importDelimiter, this.importHeaderIndex);
    const automatic = this.automaticImportOptions();
    const selectedDuplicates = resetPosition ? [] :
      this.importPreview.filter((row: CsvPreviewRow) => row.duplicate && row.selected).map((row: CsvPreviewRow) => row.rowNumber);
    const preview = previewCsv(table, this.importMapping, this.snapshot,
      { platform: this.loadedPlatform, receiptAccountChoices: this.receiptAccountChoices, categoryChoices: this.categoryChoices,
        fileSha256: this.importSha256, sheetName: this.xlsxSheets[this.selectedSheetIndex()]?.name || '',
        createMissingCategories: automatic || this.createMissingCategories,
        createMissingAccounts: automatic || this.createMissingAccounts, feeInBudget: !automatic && this.importFeeInBudget,
        includeExpensesInBudget: automatic,
        existingIds: this.existingImportIds });
    for (const row of preview) {
      if (row.valid && row.duplicate && selectedDuplicates.includes(row.rowNumber)) { row.selected = true; }
    }
    this.importPreview = preview;
    this.previewRevision++;
    if (resetPosition) { this.importPreviewMode = 0; this.showFullPreview = false; }
    this.syncPreviewLines();
  }

  private filteredImportPreview(): CsvPreviewRow[] {
    if (this.importPreviewMode === 2) {
      return this.importPreview.filter((row: CsvPreviewRow) => !row.valid);
    }
    const rows = this.importPreviewMode === 1 ?
      this.importPreview.filter((row: CsvPreviewRow) => row.duplicate) : this.importPreview.slice();
    return rows.sort((left: CsvPreviewRow, right: CsvPreviewRow) => {
      if (left.valid !== right.valid) { return left.valid ? -1 : 1; }
      return right.date.localeCompare(left.date) ||
        (right.timeKnown ? right.time : '12:00').localeCompare(left.timeKnown ? left.time : '12:00') ||
        (right.occurredAtMs ?? 0) - (left.occurredAtMs ?? 0) ||
        left.rowNumber - right.rowNumber;
    });
  }

  private syncPreviewLines(): void {
    const rows = this.filteredImportPreview();
    const visibleCount = this.showFullPreview ? rows.length : Math.min(rows.length, INITIAL_IMPORT_PREVIEW_ROWS);
    this.remainingPreviewCount = rows.length - visibleCount;
    const totalsByDate = new Map<string, ImportDayTotals>();
    for (const row of rows) {
      if (!row.valid || row.type === 'transfer' || row.type === 'balance_snapshot' ||
        row.type === 'refund' || row.type === 'reimbursement') { continue; }
      let minor: bigint;
      try { minor = BigInt(row.fx?.bookMinor || Money.parse(row.amount, currencyUnit(row.currencyId || 'CNY')).minor.toString()); }
      catch (error) { continue; }
      const totals: ImportDayTotals = totalsByDate.get(row.date) || { income: BigInt(0), expense: BigInt(0) };
      if (row.type === 'income') { totals.income += minor; } else { totals.expense += minor; }
      totalsByDate.set(row.date, totals);
    }
    this.previewLines.replace(rows.slice(0, visibleCount).map((row: CsvPreviewRow, index: number): ImportPreviewLine => {
      const startsDay = row.valid && (index === 0 || row.date !== rows[index - 1].date);
      const next = index + 1 < rows.length ? rows[index + 1] : undefined;
      const totals = totalsByDate.get(row.date);
      return { row: row, startsDay: startsDay,
        endsDay: row.valid && (next === undefined || next.date !== row.date),
        dayIncomeMinor: (totals?.income || BigInt(0)).toString(),
        dayExpenseMinor: (totals?.expense || BigInt(0)).toString(),
        key: `${this.previewRevision}:${row.rowNumber}:${row.selected}:${startsDay}` };
    }));
  }

  private selectPreviewMode(mode: number): void {
    if (this.importPreviewMode === mode) { return; }
    this.importPreviewMode = mode;
    this.showFullPreview = false;
    this.syncPreviewLines();
  }

  private showRemainingPreviewRows(): void {
    this.showFullPreview = true;
    this.syncPreviewLines();
  }

  private mappingLabel(index: number): string {
    return index >= 0 && index < this.importHeaders.length ? this.importHeaders[index] : I18nText.get($r('app.string.import_5'));
  }

  private importSourceLabel(): string {
    if (this.loadedPlatform === 'wechat') { return I18nText.get($r('app.string.import_6')); }
    if (this.loadedPlatform === 'alipay') { return I18nText.get($r('app.string.import_7')); }
    const platform = this.platform(this.loadedPlatform);
    if (platform !== undefined && platform.id !== 'generic') { return I18nText.get(platform.name); }
    if (/微信|wechat|weixin/i.test(this.importFileName)) { return I18nText.get($r('app.string.import_6')); }
    if (/支付宝|alipay/i.test(this.importFileName)) { return I18nText.get($r('app.string.import_7')); }
    return /\.xlsx$/i.test(this.importFileName) ? I18nText.get($r('app.string.import_8')) : I18nText.get($r('app.string.import_9'));
  }

  private mappingOptions(): SelectOption[] {
    const values: SelectOption[] = [{ value: $r('app.string.import_5') }];
    for (const header of this.importHeaders) { values.push({ value: header }); }
    return values;
  }

  private updateMapping(field: string, index: number): void {
    this.categoryChoices.clear();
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

  private sheetMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.Top, borderRadius: 16 };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
    return options;
  }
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

  private headerMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.Top, borderRadius: 16 };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
    return options;
  }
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

  private delimiterMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.Top, borderRadius: 16 };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
    return options;
  }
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

  private profileMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.Top, borderRadius: 16 };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
    return options;
  }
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
    this.categoryChoices.clear();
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
    } catch (error) {
      const reason = (error as Error).message;
      Diag.error('LedgerImportPage.saveImportProfile', error as Error);
      this.importMessage = I18nText.get(reason === 'IMPORT_PROFILE_NAME_REQUIRED' ?
        $r('app.string.import_16') : $r('app.string.import_profile_update_failed'));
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
    try {
      await this.workspace.deleteImportProfile(this.selectedImportProfileId);
      this.selectedImportProfileId = '';
      this.importProfileName = '';
      this.importProfiles = await this.workspace.importProfiles();
      this.importMessage = I18nText.get($r('app.string.import_19'));
      this.importError = false;
    } catch (error) {
      Diag.error('LedgerImportPage.deleteImportProfile', error as Error);
      this.importMessage = I18nText.get($r('app.string.import_profile_update_failed'));
      this.importError = true;
    }
  }

  private async refreshImportHistory(): Promise<void> {
    if (this.workspace === undefined) { return; }
    this.importBatches = await this.workspace.recentImportBatches(10);
    this.importHistoryLoaded = true;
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
    if (issue === 'IMPORT_CATEGORY_REVIEW' || issue === 'IMPORT_FLOW_REVIEW') { return this.reviewIssueText(issue); }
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
    this.loadedPlatform = '';
    this.needsManualMapping = false;
    this.showImportMapping = false;
    this.importHeaders = [];
    this.importRawRows = [];
    this.importText = '';
    this.importHeaderIndex = 0;
    this.importPreview = [];
    this.previewLines.replace([]);
    this.remainingPreviewCount = 0;
    this.showFullPreview = false;
    this.receiptAccountChoices = [];
    this.categoryChoices.clear();
    this.categoryRowNumber = 0;
    this.showReceiptAccounts = false;
    this.receiptRowNumber = 0;
    this.importFileName = '';
    this.importSha256 = '';
    this.importMessage = '';
    this.importResultSummary = '';
    this.importResultBalance = '';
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
    this.importCommitFailure = '';
    this.readingImportFile = true;
    let nextStage: ImportStage | undefined = undefined;
    try {
      this.importCommitDialog.open();
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const rawRows = await readXlsxRows(this.xlsxUri, host.cacheDir, sheet.path);
      const headerIndex = detectHeaderRowIndex(rawRows, this.loadedPlatform);
      if (headerIndex < 0) {
        if (this.loadedPlatform === 'generic') { throw new Error('CSV_EMPTY'); }
        this.importCommitFailure = I18nText.get($r('app.string.import_platform_header_unrecognized'));
        return;
      }
      this.xlsxSheetPath = sheet.path;
      this.importText = '';
      this.receiptAccountChoices = [];
      this.resetProfileSelection();
      this.needsManualMapping = this.loadedPlatform === 'generic' && genericTemplateMapping(rawRows[headerIndex]) === undefined;
      this.showImportMapping = this.needsManualMapping;
      this.applyImportRows(rawRows, headerIndex, ',');
      if (this.showImportMapping) {
        this.importMessage = I18nText.format($r('app.string.import_sheet_read'), sheet.name);
      }
      nextStage = this.showImportMapping ? ImportStage.Mapping : ImportStage.Preview;
    } catch (_) {
      this.importCommitFailure = I18nText.format($r('app.string.import_sheet_unreadable'), sheet.name);
    } finally {
      if (this.importCommitFailure.length === 0) { this.importCommitDialog.close(); }
      this.readingImportFile = false;
      this.importBusy = false;
    }
    if (nextStage !== undefined) { this.slideToStage(nextStage); }
  }

  private sheetOptions(): SelectOption[] {
    const values: SelectOption[] = [];
    for (const sheet of this.xlsxSheets) { values.push({ value: sheet.name }); }
    return values;
  }

  private selectedSheetIndex(): number {
    return Math.max(0, this.xlsxSheets.findIndex((sheet: XlsxSheetInfo) => sheet.path === this.xlsxSheetPath));
  }

  private sourceCells(row: CsvPreviewRow): ImportSourceCell[] {
    const headers = this.importRawRows[this.importHeaderIndex] || [];
    const cells: ImportSourceCell[] = [];
    for (let index = 0; index < Math.max(headers.length, row.raw.length); index++) {
      const header = headers[index] ?? '';
      cells.push({ column: index, header: header.trim().length > 0 ? header : `#${index + 1}`,
        value: row.raw[index] ?? '' });
    }
    return cells;
  }

  private projectedEntry(row: CsvPreviewRow): LedgerEntry {
    const income = row.type === 'income';
    const transfer = row.type === 'transfer';
    const recovery = row.type === 'refund' || row.type === 'reimbursement';
    const categories = (income ? this.snapshot?.incomeCategories : this.snapshot?.categories) || [];
    const category = categories.find((item: ExpenseCategory) => item.id === row.categoryId);
    const parent = recovery ? this.snapshot?.entries.find((item: SavedLedgerEntry) => item.id === row.originalEntryId) : undefined;
    const account = this.snapshot?.accounts.find((item: LedgerAccount) => item.id === row.accountId);
    const toAccount = this.snapshot?.accounts.find((item: LedgerAccount) => item.id === row.toAccountId);
    const sourceCurrency = currencyUnit(row.fx?.currencyId || row.currencyId || 'CNY');
    const amount = Money.parse(row.amount, sourceCurrency);
    const fee = Money.parse(transfer ? row.transferFee || '0' : '0', sourceCurrency);
    const coupon = Money.parse(transfer ? row.transferCoupon || '0' : '0', sourceCurrency);
    const outgoing = transfer ? amount.add(fee).subtract(coupon) : amount;
    const bookMinor = row.fx?.bookMinor || amount.minor.toString();
    const occurred = row.occurredAtMs === undefined ?
      new Date(row.date + 'T' + (row.timeKnown ? row.time : '12:00') + ':00') : new Date(row.occurredAtMs);
    const path = row.categoryName.split(/\s*[\/>]\s*/).filter((name: string) => name.trim().length > 0);
    const entry: SavedLedgerEntry = {
      id: 'import-preview-' + row.rowNumber, note: row.note,
      category: transfer ? transferPurposeLabel(row.transferPurpose || 'transfer') :
        SeedNames.category(parent?.category || category?.name || path[path.length - 1] || ''),
      iconKey: parent?.iconKey || category?.iconKey || (income ? 'icon00373' : 'other'),
      account: SeedNames.account(account?.name || (row.createAccount ? row.accountName : '')),
      toAccount: toAccount?.name || (row.createToAccount ? row.toAccountName : ''),
      date: row.date, occurredAtMs: occurred.getTime(), offsetMinutes: -occurred.getTimezoneOffset(),
      income: income, transfer: transfer, transferPurpose: row.transferPurpose, recoveryKind: recovery ? row.type : undefined,
      reimbursementPending: row.reimbursementPending, fx: row.fx,
      minor: recovery ? (-BigInt(bookMinor)).toString() : transfer ? outgoing.minor.toString() : bookMinor,
      grossMinor: row.fx?.grossMinor || amount.minor.toString(), discountMinor: row.fx?.discountMinor || '0',
      transferFeeMinor: fee.minor.toString()
    };
    return presentEntry(entry);
  }

  private async confirmImportCsv(): Promise<void> {
    if (this.importBusy || this.showImportMapping || this.platformHeaderUnrecognized() || this.pendingCategoryGroups().length > 0 ||
      this.workspace === undefined || this.snapshot === undefined ||
      this.importPreview.filter((row: CsvPreviewRow) => row.valid && row.selected).length === 0) { return; }
    this.importBusy = true;
    this.importCompleted = 0;
    this.importPhase = 'preparing';
    this.importTotal = this.importPreview.filter((row: CsvPreviewRow) => row.valid && row.selected).length;
    const skippedCount = this.importPreview.length - this.importTotal;
    const duplicateCount = this.importPreview.filter((row: CsvPreviewRow) => row.duplicate).length;
    const automatic = this.automaticImportOptions();
    const applyBalance = !automatic && this.importApplyBalance;
    const feeInBudget = !automatic && this.importFeeInBudget;
    this.importMessage = '';
    this.importError = false;
    this.importCommitFailure = '';
    let count: number;
    try {
      this.importCommitDialog.open();
      const sheetName = this.xlsxSheets[this.selectedSheetIndex()]?.name || '';
      const metadata: CsvImportMetadata = {
        headerRow: this.importHeaderIndex + 1,
        sheetName: sheetName,
        sourceKind: this.importSourceLabel(),
        encoding: this.importText.length > 0 ? 'auto' : 'xlsx',
        profileSnapshot: JSON.stringify({ source: this.importSourceLabel(), version: 1,
          headerRow: this.importHeaderIndex + 1, delimiter: this.importDelimiter,
          mapping: this.importMapping, createMissingCategories: automatic || this.createMissingCategories,
          createMissingAccounts: automatic || this.createMissingAccounts,
          includeExpensesInBudget: automatic, feeInBudget: feeInBudget }),
        feeInBudget: feeInBudget
      };
      count = await this.workspace.importCsvBatch(this.importFileName, this.importSha256,
        this.importPreview, this.importDelimiter, applyBalance, (completed: number, total: number, phase: string) => {
          this.importCompleted = completed;
          this.importTotal = total;
          this.importPhase = phase;
        }, metadata);
    } catch (error) {
      Diag.error('LedgerImportPage.confirmImportCsv', error);
      const code = (error as Error)?.message || '';
      this.importCommitFailure = code.includes('RECOVERY_') || code.includes('ACCOUNT_UNAVAILABLE') ? recoveryError(error as Error) : code.startsWith('CSV_CATEGORY_INVALID') ? I18nText.get($r('app.string.import_35')) :
        code === 'CSV_ACCOUNT_INVALID' ? I18nText.get($r('app.string.import_36')) :
        code === 'CSV_TRANSFER_ACCOUNT_INVALID' ? I18nText.get($r('app.string.import_37')) :
        code === 'CSV_TRANSFER_REPAYMENT_ACCOUNT_INVALID' ? I18nText.get($r('app.string.import_38')) :
        code === 'IMPORT_BOOK_CURRENCY_MISMATCH' ? I18nText.get($r('app.string.import_39')) :
        code === 'CSV_NO_VALID_ROWS' ? I18nText.get($r('app.string.import_40')) :
        I18nText.format($r('app.string.import_failed_generic'),
          code || I18nText.get($r('app.string.import_unknown_error')));
      this.importBusy = false;
      return;
    }
    this.importCommitDialog.close();
    try {
      await this.returnToSources();
      this.importResultSummary = I18nText.format($r('app.string.import_result_done'), count, skippedCount) +
        (duplicateCount > 0 ? I18nText.format($r('app.string.import_result_dup'), duplicateCount) : '');
      this.importResultBalance = I18nText.get(applyBalance ? $r('app.string.import_33') : $r('app.string.import_34'));
      await this.onImported();
      await this.load();
      await this.refreshImportHistory();
    } catch (error) {
      Diag.error('LedgerImportPage.refreshAfterImport', error);
    } finally { this.importBusy = false; }
  }

  private togglePreviewSelection(rowNumber: number): void {
    this.importPreview = this.importPreview.map((row: CsvPreviewRow) => {
      if (row.rowNumber !== rowNumber || !row.valid) { return row; }
      return { balanceSnapshotRawAmount: row.balanceSnapshotRawAmount, receiptSourceAccounts: row.receiptSourceAccounts, receiptSourceColumn: row.receiptSourceColumn, receiptAccountCurrencyId: row.receiptAccountCurrencyId, fx: row.fx, currencyId: row.currencyId, occurredAtMs: row.occurredAtMs, rowNumber: row.rowNumber, raw: row.raw, date: row.date, time: row.time, timeKnown: row.timeKnown,
        type: row.type, amount: row.amount, categoryId: row.categoryId, categoryName: row.categoryName, categoryReview: row.categoryReview,
        createCategory: row.createCategory, accountId: row.accountId, accountName: row.accountName,
        createAccount: row.createAccount, toAccountId: row.toAccountId, toAccountName: row.toAccountName,
        createToAccount: row.createToAccount, transferPurpose: row.transferPurpose,
        transferFee: row.transferFee, transferCoupon: row.transferCoupon, feeInBudget: row.feeInBudget,
        sourceId: row.sourceId, duplicate: row.duplicate,
        duplicateReason: row.duplicateReason, selected: !row.selected, merchant: row.merchant,
        address: row.address, location: row.location, includeInBudget: row.includeInBudget, spendingNatureId: row.spendingNatureId, originalEntryId: row.originalEntryId, reimbursementPending: row.reimbursementPending, sourceStatus: row.sourceStatus, note: row.note,
        valid: row.valid, issues: row.issues };
    });
    this.syncPreviewLines();
  }

  private mappingMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.Top, borderRadius: 16 };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
    return options;
  }

  private mappingFieldIndex(): number {
    return this.mappingValue(this.activeMappingField);
  }

  private mappingValue(field: string): number {
    switch (field) {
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
  private mappingRow(label: string, field: string) {
    Row({ space: 12 }) {
      Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).width(72)
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        FormFieldContainer({ variant: 'page', mode: 'edit', fieldHeight: 48 }) {
          Row() {
            Text(this.mappingLabel(this.mappingValue(field))).fontSize('14fp')
              .fontColor(this.mappingValue(field) >= 0 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary')).layoutWeight(1)
            FieldChevron()
          }.width('100%')
        }
      }.layoutWeight(1).backgroundColor(Color.Transparent).border({ width: 0 })
        .onClick(() => { this.activeMappingField = field; })
        .bindMenu(this.mappingMenu, this.mappingMenuOptions())
    }.width('100%')
  }

  @Builder
  private platformTile(platform: ImportPlatform) {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 4 }) {
        Image(platform.icon).width(36).height(36).borderRadius(8).objectFit(ImageFit.Contain).margin({ bottom: 4 }).draggable(false)
        Text(platform.name).fontSize('12fp').fontWeight(FontWeight.Medium).textAlign(TextAlign.Center)
          .fontColor(this.loadedPlatform === platform.id ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        if (!platform.csv && !platform.xlsx) {
          Text($r('app.string.import_platform_unavailable')).fontSize('10fp')
            .fontColor($r('app.color.xq_font_secondary')).textAlign(TextAlign.Center)
        }
      }.width('100%').constraintSize({ minHeight: 76 }).padding({ left: 4, right: 4, top: 8, bottom: 8 })
        .justifyContent(FlexAlign.Center)
    }.layoutWeight(1).padding(0).borderRadius(12)
      .backgroundColor(this.loadedPlatform === platform.id ? $r('app.color.xq_comp_emphasize_tertiary') : $r('app.color.xq_app_surface_page'))
      .enabled((platform.csv || platform.xlsx) && !this.loading && !this.importBusy && this.snapshot !== undefined).id('data-import-platform-' + platform.id)
      .accessibilityText(I18nText.get(platform.name) + (platform.csv || platform.xlsx ? '' :
        ' ' + I18nText.get($r('app.string.import_platform_unavailable'))))
      .onClick(() => {
        if (platform.id === 'generic') { this.openGenericImport(); }
        else { this.choosePlatformFile(platform.id); }
      })
  }

  private platformRows(platforms: ImportPlatform[]): ImportPlatform[][] {
    const rows: ImportPlatform[][] = [];
    for (let index = 0; index < platforms.length; index += 3) {
      rows.push(platforms.slice(index, index + 3));
    }
    return rows;
  }

  @Builder
  private platformGrid(platforms: ImportPlatform[]) {
    Column({ space: 8 }) {
      ForEach(this.platformRows(platforms), (row: ImportPlatform[]) => {
        Flex({ alignItems: ItemAlign.Stretch, space: { main: LengthMetrics.vp(8) } }) {
          ForEach(row, (platform: ImportPlatform) => {
            this.platformTile(platform)
          }, (platform: ImportPlatform) => platform.id + ':' + this.loadedPlatform)
          if (row.length < 3) { Blank().layoutWeight(1) }
          if (row.length < 2) { Blank().layoutWeight(1) }
        }.width('100%')
      }, (row: ImportPlatform[]) => row[0].id)
    }.width('100%')
  }

  @Builder
  private importSection(stage: ImportStage) {
    Column({ space: 16 }) {
      if (stage === ImportStage.Sources) {
        Column({ space: 10 }) {
          Text($r('app.string.import_platform_heading')).fontSize('16fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).width('100%')
          if (this.loading) { LedgerLoadingIndicator({ label: $r('app.string.idx_105') }) }
          this.platformGrid(IMPORT_PLATFORMS)
        }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      }
      if (stage !== ImportStage.Sources && this.importHeaders.length > 0) {
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Text(this.importSourceLabel()).fontSize('12fp').fontColor($r('app.color.xq_font_emphasize'))
              .flexShrink(0)
            Text(this.importFileName).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
              .layoutWeight(1).wordBreak(WordBreak.BREAK_ALL)
          }.width('100%').alignItems(VerticalAlign.Top)
          if (stage === ImportStage.Mapping) {
            Text($r('app.string.import_mapping_instruction')).fontSize('13fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%').id('data-import-mapping')
          } else if (this.automaticImportOptions() && !this.platformHeaderUnrecognized()) {
            Text($r('app.string.import_automatic_options')).fontSize('12fp').lineHeight('18fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%')
          }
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
          if (stage === ImportStage.Mapping) {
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
            this.mappingRow(I18nText.get($r('app.string.import_55')), 'date')
            this.mappingRow(I18nText.get($r('app.string.detail_38')), 'time')
            this.mappingRow(I18nText.get($r('app.string.import_56')), 'type')
            this.mappingRow(I18nText.get($r('app.string.import_57')), 'amount')
            this.mappingRow(I18nText.get($r('app.string.editor_17')), 'transferAmount')
            this.mappingRow(I18nText.get($r('app.string.import_58')), 'category')
            this.mappingRow(I18nText.get($r('app.string.acctedit_1')), 'account')
            this.mappingRow(I18nText.get($r('app.string.detail_10')), 'toAccount')
            this.mappingRow(I18nText.get($r('app.string.editor_89')), 'purpose')
            this.mappingRow(I18nText.get($r('app.string.detail_26')), 'fee')
            this.mappingRow(I18nText.get($r('app.string.import_59')), 'coupon')
            this.mappingRow(I18nText.get($r('app.string.import_60')), 'feeBudget')
            this.mappingRow(I18nText.get($r('app.string.detail_39')), 'note')
            this.mappingRow(I18nText.get($r('app.string.import_61')), 'sourceId')
            this.mappingRow(I18nText.get($r('app.string.detail_35')), 'merchant')
            this.mappingRow(I18nText.get($r('app.string.detail_36')), 'address')
            this.mappingRow(I18nText.get($r('app.string.import_62')), 'latitude')
            this.mappingRow(I18nText.get($r('app.string.import_63')), 'longitude')
            Text($r('app.string.import_64'))
              .fontSize('12fp').lineHeight('18fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
            this.mappingRow(I18nText.get($r('app.string.import_65')), 'includeInBudget')
            this.mappingRow(I18nText.get($r('app.string.detail_31')), 'spendingNature')
            this.mappingRow(I18nText.get($r('app.string.import_66')), 'spendingNatureColor')
            this.mappingRow(I18nText.get($r('app.string.import_67')), 'originalEntryId')
            this.mappingRow(I18nText.get($r('app.string.editor_86')), 'reimbursementPending')
            Text($r('app.string.import_68')).fontSize('12fp').width('100%')
            this.mappingRow(I18nText.get($r('app.string.import_69')), 'status')
            Text($r('app.string.import_70'))
              .fontSize('12fp').lineHeight('18fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
          }
          if (!this.automaticImportOptions()) {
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
          }
          if (stage === ImportStage.Mapping) {
            Button($r('app.string.import_mapping_preview'), { type: ButtonType.Capsule })
              .width('100%').height(48).fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
              .enabled(!this.importBusy && this.hasRequiredMapping()).id('data-import-mapping-preview')
              .onClick(() => { this.confirmMapping(); })
          }
        }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
        if (stage === ImportStage.Preview && !this.platformHeaderUnrecognized()) {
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
          ForEach(this.pendingCategoryGroups(), (group: PendingCategoryGroup) => {
            Button(I18nText.format($r('app.string.import_category_keep_group'), group.source, group.count), { type: ButtonType.Capsule })
              .constraintSize({ minHeight: 40 }).fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_comp_emphasize_tertiary'))
              .enabled(!this.importBusy).onClick(() => { this.keepCategoryGroup(group); })
          }, (group: PendingCategoryGroup) => group.type + ':' + group.source + ':' + group.count)
          Row({ space: 8 }) {
            Button($r('app.string.bill_25'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
              .fontColor(this.importPreviewMode === 0 ? Color.White : $r('app.color.xq_font_primary'))
              .backgroundColor(this.importPreviewMode === 0 ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_page'))
              .onClick(() => { this.selectPreviewMode(0); })
            Button(I18nText.format($r('app.string.import_dup_button'), this.importPreview.filter((row: CsvPreviewRow) => row.duplicate).length),
              { type: ButtonType.Capsule }).height(32).fontSize('12fp')
              .fontColor(this.importPreviewMode === 1 ? Color.White : $r('app.color.xq_font_primary'))
              .backgroundColor(this.importPreviewMode === 1 ? $r('app.color.xq_warning') : $r('app.color.xq_app_surface_page'))
              .id('data-import-preview-duplicates')
              .onClick(() => { this.selectPreviewMode(1); })
            Button(I18nText.format($r('app.string.import_issue_button'), this.importPreview.filter((row: CsvPreviewRow) => !row.valid).length),
              { type: ButtonType.Capsule }).height(32).fontSize('12fp')
              .fontColor(this.importPreviewMode === 2 ? Color.White : $r('app.color.xq_font_primary'))
              .backgroundColor(this.importPreviewMode === 2 ? $r('app.color.xq_warning') : $r('app.color.xq_app_surface_page'))
              .id('data-import-preview-issues')
              .onClick(() => { this.selectPreviewMode(2); })
          }.width('100%')
        }
      }
    }.width('100%')
  }

  private applyReceiptAccountChoice(choice: ImportReceiptAccountChoice): void {
    this.showReceiptAccounts = false;
    this.receiptAccountChoices = [...this.receiptAccountChoices.filter((item: ImportReceiptAccountChoice) =>
      item.rowNumber !== choice.rowNumber), choice];
    this.refreshImportPreview(false);
  }

  private activeReceipt(): CsvPreviewRow | undefined {
    return this.importPreview.find((row: CsvPreviewRow) => row.rowNumber === this.receiptRowNumber && row.receiptSourceAccounts !== undefined);
  }

  private receiptAccounts(): LedgerAccount[] {
    const code = this.activeReceipt()?.receiptAccountCurrencyId;
    return this.snapshot?.accounts.filter((account: LedgerAccount) => account.currencyId === code) || [];
  }

  private receiptAccountSelected(accountId: string): boolean {
    const row = this.activeReceipt();
    return row?.receiptSourceColumn === undefined && row?.accountId === accountId;
  }

  private selectReceiptAccount(accountId: string): void {
    const row = this.activeReceipt();
    if (this.importBusy || row === undefined || !this.receiptAccounts().some((account: LedgerAccount) => account.id === accountId)) {
      return;
    }
    this.applyReceiptAccountChoice({ rowNumber: row.rowNumber, accountId: accountId });
  }

  private receiptSourceAccountOptions(): string[] {
    return this.activeReceipt()?.receiptSourceAccounts || [];
  }

  private selectReceiptSourceAccount(column: number): void {
    const row = this.activeReceipt();
    const name = this.receiptSourceAccountOptions()[column];
    if (this.importBusy || row === undefined || !name?.trim()) { return; }
    this.applyReceiptAccountChoice({ rowNumber: row.rowNumber, sourceColumn: column });
  }

  private receiptAccountLabel(row: CsvPreviewRow): string {
    if (row.accountName) { return row.accountName; }
    const sourceName = row.receiptSourceAccounts?.[row.receiptSourceColumn ?? -1]?.trim();
    return sourceName || I18nText.get($r('app.string.editor_69'));
  }

  private reviewIssueText(issue: string): string {
    if (issue === 'IMPORT_CATEGORY_REVIEW') { return I18nText.get($r('app.string.import_category_review_pending')); }
    if (issue === 'IMPORT_FLOW_REVIEW') { return I18nText.get($r('app.string.import_flow_review')); }
    return issue;
  }

  private pendingCategoryGroups(): PendingCategoryGroup[] {
    const groups = new Map<string, PendingCategoryGroup>();
    for (const row of this.importPreview) {
      if (row.categoryReview?.state !== 'pending' || row.issues.length !== 1 || row.duplicate) { continue; }
      const source = row.categoryReview.source;
      const key = row.type + ':' + source;
      const group = groups.get(key);
      if (group) { group.count++; }
      else { groups.set(key, { type: row.type, source: source, count: 1 }); }
    }
    return Array.from(groups.values());
  }

  private keepCategoryGroup(group: PendingCategoryGroup): void {
    if (this.importBusy) { return; }
    for (const row of this.importPreview) {
      if (row.categoryReview?.state === 'pending' && row.type === group.type && row.categoryReview.source === group.source &&
        row.issues.length === 1 && !row.duplicate) { this.categoryChoices.set(row.rowNumber, ''); }
    }
    this.refreshImportPreview(false);
  }

  private activeCategoryRow(): CsvPreviewRow | undefined {
    return this.importPreview.find((row: CsvPreviewRow) => row.rowNumber === this.categoryRowNumber && !!row.categoryReview);
  }

  private categoryOptions(row: CsvPreviewRow): ImportCategoryOption[] {
    const categories = (row.type === 'income' ? this.snapshot?.incomeCategories : this.snapshot?.categories) || [];
    const byId = new Map<string, ExpenseCategory>();
    categories.forEach((category: ExpenseCategory) => { byId.set(category.id, category); });
    return categories.map((category: ExpenseCategory): ImportCategoryOption => {
      const path = [category.name];
      const visited = new Set<string>([category.id]);
      let parent = byId.get(category.parentId);
      while (parent && !visited.has(parent.id)) {
        path.unshift(parent.name); visited.add(parent.id); parent = byId.get(parent.parentId);
      }
      return { id: category.id, label: path.join(' / '), iconKey: category.iconKey };
    }).sort((left: ImportCategoryOption, right: ImportCategoryOption) => left.label.localeCompare(right.label));
  }

  private selectReviewCategory(categoryId: string): void {
    const row = this.activeCategoryRow();
    if (this.importBusy || !row || (categoryId && !this.categoryOptions(row).some((option: ImportCategoryOption) => option.id === categoryId))) { return; }
    this.categoryChoices.set(row.rowNumber, categoryId);
    this.showReceiptAccounts = false;
    this.refreshImportPreview(false);
  }

  private reviewCategoryLabel(row: CsvPreviewRow): string {
    if (!row.categoryId) {
      return I18nText.format($r('app.string.import_category_keep_source'), row.categoryName);
    }
    const catalog = row.type === 'income' ? this.snapshot?.incomeCategories : this.snapshot?.categories;
    const name = catalog?.find((category: ExpenseCategory) => category.id === row.categoryId)?.name || row.categoryName;
    return row.categoryReview?.state === 'suggested' ? I18nText.format($r('app.string.import_category_suggested'), name) : name;
  }

  @Builder
  private receiptAccountField(row: CsvPreviewRow) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 8 }) {
        Text(row.type === 'balance_snapshot' ? $r('app.string.acctedit_1') : $r('app.string.editor_80')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        Text(this.receiptAccountLabel(row))
          .fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).layoutWeight(1)
          .textAlign(TextAlign.End).wordBreak(WordBreak.BREAK_ALL)
        FieldChevron()
      }.width('100%')
    }.width('100%').constraintSize({ minHeight: 44 }).padding({ left: 12, right: 12, top: 8, bottom: 8 }).margin({ top: 8 })
      .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12).enabled(!this.importBusy)
      .id(`import-receipt-account-${row.rowNumber}`)
      .onClick(() => {
        this.categoryRowNumber = 0;
        this.receiptRowNumber = row.rowNumber;
        this.showReceiptAccounts = true;
      })
  }

  @Builder
  private previewLine(row: CsvPreviewRow) {
    if (row.valid && row.type === 'balance_snapshot') {
      Column({ space: 6 }) {
        Row({ space: 8 }) {
          Text($r('app.string.balance_snapshot_title')).fontSize('14fp').fontWeight(FontWeight.Medium)
            .layoutWeight(1).fontColor($r('app.color.xq_font_primary'))
          Text((row.amount.startsWith('-') ? '−' : '') + currencyDefinition(row.currencyId || 'CNY').symbol +
            (row.amount.startsWith('-') ? row.amount.slice(1) : row.amount)).fontSize('16fp')
            .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
        }.width('100%')
        Text(row.date + (row.timeKnown ? ' ' + row.time : ''))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        Text(I18nText.get($r('app.string.import_84')) + ' ' + (row.balanceSnapshotRawAmount || ''))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        if (row.note) {
          Text(row.note).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        }
      }.width('100%').padding(12).borderRadius(12).backgroundColor($r('app.color.xq_app_surface_card'))
    } else if (row.valid) {
      this.previewRow(this.projectedEntry(row), row.note, row.accountId, row.toAccountId || '',
        row.fx === undefined ? row.currencyId || 'CNY' : '')
      if (row.duplicate || row.createCategory || row.createAccount || row.createToAccount === true) {
        Column({ space: 6 }) {
          if (row.duplicate) {
            Row({ space: 8 }) {
              Text(row.duplicateReason).fontSize('12fp').fontColor($r('app.color.xq_warning')).layoutWeight(1)
              Button(row.selected ? $r('app.string.import_85') : $r('app.string.import_86'), { type: ButtonType.Capsule })
                .height(32).fontSize('12fp').fontColor($r('app.color.xq_font_emphasize'))
                .backgroundColor($r('app.color.xq_comp_emphasize_tertiary'))
                .id('csv-duplicate-toggle-' + row.rowNumber)
                .onClick(() => { this.togglePreviewSelection(row.rowNumber); })
            }.width('100%')
          }
          if (row.createCategory || row.createAccount || row.createToAccount === true) {
            Text([
              row.createCategory ? I18nText.format($r('app.string.import_will_create_category'), row.categoryName) : '',
              row.createAccount ? I18nText.format($r('app.string.import_will_create_account'), row.accountName) : '',
              row.createToAccount === true ? I18nText.format($r('app.string.import_will_create_to_account'), row.toAccountName || '') : ''
            ].filter((value: string) => value.length > 0).join('；'))
              .fontSize('11fp').fontColor($r('app.color.xq_font_emphasize')).width('100%')
          }
        }.width('100%').padding({ left: 12, right: 12, top: 6, bottom: 10 })
      }
    } else {
      Column({ space: 5 }) {
        Text(I18nText.format($r('app.string.import_row_n'), row.rowNumber)).fontSize('13fp')
          .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_warning')).width('100%')
        if (row.issues.length > 0) {
          Text(row.issues.map((issue: string) => this.reviewIssueText(issue)).join('、')).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
        }
        Column() {
          ForEach(this.sourceCells(row), (cell: ImportSourceCell) => {
            Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
            Row({ space: 12 }) {
              Text(cell.header).width('32%').flexShrink(0).fontSize('12fp')
                .fontColor($r('app.color.xq_font_secondary')).wordBreak(WordBreak.BREAK_ALL)
              Text(cell.value.length > 0 ? cell.value : I18nText.get($r('app.string.import_31')))
                .layoutWeight(1).fontSize('12fp').wordBreak(WordBreak.BREAK_ALL)
                .fontColor(cell.value.length > 0 ? $r('app.color.xq_font_primary') : $r('app.color.xq_font_tertiary'))
            }.width('100%').alignItems(VerticalAlign.Top).padding({ top: 6, bottom: 6 })
          }, (cell: ImportSourceCell) => cell.column.toString())
        }.width('100%').id(`data-import-source-row-${row.rowNumber}`)
      }.padding(12).width('100%').borderRadius(12).backgroundColor($r('app.color.xq_app_surface_card'))
    }
    if (row.categoryReview) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 8 }) {
          Column({ space: 4 }) {
            Text(I18nText.format($r('app.string.import_category_source'), row.categoryReview.source))
              .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            if (row.categoryReview.product) {
              Text(row.categoryReview.product).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).width('100%')
            }
            if (row.note) {
              Text(row.note).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).width('100%')
            }
            Text(this.reviewCategoryLabel(row)).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).width('100%')
          }.layoutWeight(1)
          FieldChevron()
        }.width('100%')
      }.width('100%').constraintSize({ minHeight: 48 }).padding(12).margin({ top: 8 })
        .backgroundColor($r('app.color.xq_app_surface_card')).borderRadius(12).enabled(!this.importBusy)
        .id('import-review-category-' + row.rowNumber)
        .onClick(() => { this.categoryRowNumber = row.rowNumber; this.showReceiptAccounts = true; })
    }
    if (row.receiptSourceAccounts !== undefined) { this.receiptAccountField(row) }
  }

  @Builder
  private importResultCard() {
    Row({ space: 12 }) {
      Image($r('app.media.lucide_check1')).width(18).height(18).draggable(false)
        .fillColor($r('app.color.xq_confirm')).flexShrink(0).accessibilityLevel('no')
      Column({ space: 4 }) {
        Text(this.importResultSummary).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).width('100%')
        Text(this.importResultBalance).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('data-import-result')
  }

  @Builder
  private importHistorySection() {
    Column() {
      Text($r('app.string.import_89')).fontSize('16fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_primary')).width('100%').padding({ left: 8, right: 8, bottom: 8 })
      if (this.importHistoryLoaded && !this.loading && this.importBatches.length === 0) {
        Column({ space: 6 }) {
          MascotIllustration({ artwork: $r('app.media.mascot_import_history_empty'), displayWidth: 88 })
          Text($r('app.string.import_90')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%').textAlign(TextAlign.Center)
        }.width('100%').padding({ bottom: 8 })
      }
      ForEach(this.importBatches, (batch: ImportBatchSummary) => {
        Column() {
          if (batch.id !== this.importBatches[0]?.id) {
            Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
          }
          Button({ type: ButtonType.Normal }) {
            Row({ space: 8 }) {
              Column({ space: 4 }) {
                Text(this.importFileDisplayName(batch.fileName)).fontSize('14fp').fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.xq_font_primary')).width('100%').textAlign(TextAlign.Start)
                  .maxLines(2).wordBreak(WordBreak.BREAK_ALL).textOverflow({ overflow: TextOverflow.Ellipsis })
                Text(I18nText.format($r('app.string.import_batch_counts'), batch.selectedCount, batch.skippedCount, batch.issueCount))
                  .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%').textAlign(TextAlign.Start)
                if (batch.sheetName.length > 0) {
                  Text(I18nText.format($r('app.string.import_batch_sheet'), batch.sheetName)).fontSize('11fp').maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Start)
                    .fontColor($r('app.color.xq_font_tertiary')).width('100%')
                }
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Text(this.batchStatusText(batch.status)).fontSize('12fp').constraintSize({ maxWidth: '35%' })
                .flexShrink(0).fontColor(batch.status === 'failed' ? $r('app.color.xq_warning') : $r('app.color.xq_font_secondary'))
              Image(this.selectedImportBatchId === batch.id ? $r('app.media.lucide_chevron_up1') :
                $r('app.media.lucide_chevron_down1')).width(14).height(14).draggable(false).flexShrink(0)
                .fillColor($r('app.color.xq_icon_secondary')).accessibilityLevel('no')
            }.width('100%')
          }.width('100%').constraintSize({ minHeight: 56 }).padding({ top: 12, bottom: 12, left: 0, right: 0 })
            .borderRadius(8).fontColor($r('app.color.xq_font_primary')).backgroundColor(Color.Transparent)
            .id('data-import-batch-' + batch.id).onClick(() => { this.openImportBatch(batch.id); })
          if (this.selectedImportBatchId === batch.id) {
            Column({ space: 8 }) {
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
                    Text(row.issues.map((issue: string) => this.reviewIssueText(issue)).join('、')).fontSize('11fp').fontColor($r('app.color.xq_warning')).width('100%')
                  }
                }.padding({ left: 10, right: 10, top: 8, bottom: 8 }).width('100%')
                  .borderRadius(10).backgroundColor($r('app.color.xq_app_surface_page'))
              }, (row: ImportBatchRowDetail) => `${batch.id}:${row.rowNumber}:${row.validationStatus}`)
              if (this.selectedBatchRows.length > 50) {
                Text(I18nText.format($r('app.string.import_rows_truncated'), this.selectedBatchRows.length)).fontSize('11fp')
                  .fontColor($r('app.color.xq_font_tertiary')).width('100%')
              }
            }.width('100%').padding({ bottom: 12 })
          }
        }.width('100%')
      }, (batch: ImportBatchSummary) => [batch.id, batch.status, batch.issueCount, batch.selectedCount,
        batch.skippedCount, batch.fileName, batch.sheetName].join(':'))
    }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('data-import-history')
  }

  private genericImportSheetOptions(): SheetOptions {
    const options: SheetOptions = {
      height: 300,
      showClose: false,
      onAppear: () => { this.measureGenericSheetBottomInset(); },
      onWillDismiss: (action: DismissSheetAction) => { if (!this.importBusy) { action.dismiss(); } }
    };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) {
      applyPopupMaterial(options, this.sheetMaterial);
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  private receiptAccountSheetOptions(): SheetOptions {
    const options = this.genericImportSheetOptions();
    options.height = 440;
    return options;
  }

  @Builder
  private receiptAccountItems() {
        ForEach(this.receiptSourceAccountOptions(), (name: string, column: number) => {
          if (name.trim().length > 0) {
            ListItem() {
              Button({ type: ButtonType.Normal }) {
                Row({ space: 10 }) {
                  Column({ space: 3 }) {
                    Text(column === 0 ? $r('app.string.import_receipt_source_left') : $r('app.string.import_receipt_source_right'))
                      .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                    Text(name).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                      .width('100%').wordBreak(WordBreak.BREAK_ALL)
                  }.layoutWeight(1)
                  if (this.activeReceipt()?.receiptSourceColumn === column) {
                    Image($r('app.media.lucide_check1')).width(18).height(18)
                      .fillColor($r('app.color.xq_icon_primary')).draggable(false)
                  }
                }.width('100%')
              }.width('100%').constraintSize({ minHeight: 52 }).padding({ left: 14, right: 14, top: 8, bottom: 8 })
                .backgroundColor($r('app.color.xq_exchange_form_panel_background')).borderRadius(12)
                .id(`import-receipt-source-option-${column}`).onClick(() => { this.selectReceiptSourceAccount(column); })
            }.width('100%')
          }
        }, (_name: string, column: number) => column.toString())
        if (this.receiptAccounts().length === 0 && !this.receiptSourceAccountOptions().some((name: string) => name.trim().length > 0)) {
          ListItem() {
            Text($r('app.string.prepaid_22')).fontSize('14fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%').padding(12)
          }
        }
        ForEach(this.receiptAccounts(), (account: LedgerAccount) => {
          ListItem() {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 10 }) {
                Text(account.name).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                  .layoutWeight(1).textAlign(TextAlign.Start).wordBreak(WordBreak.BREAK_ALL)
                if (this.receiptAccountSelected(account.id)) {
                  Image($r('app.media.lucide_check1')).width(18).height(18)
                    .fillColor($r('app.color.xq_icon_primary')).draggable(false)
                }
              }.width('100%')
            }.width('100%').constraintSize({ minHeight: 52 }).padding({ left: 14, right: 14, top: 8, bottom: 8 })
              .backgroundColor(this.receiptAccountSelected(account.id) ? $r('app.color.xq_comp_emphasize_tertiary') :
                $r('app.color.xq_exchange_form_panel_background')).borderRadius(12)
              .id(`import-receipt-account-option-${account.id}`).onClick(() => { this.selectReceiptAccount(account.id); })
          }.width('100%')
        }, (account: LedgerAccount) => account.id)
  }

  @Builder
  private reviewOption(label: string, id: string, selected: boolean, iconKey: string = '', income: boolean = false) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 10 }) {
        if (iconKey.length > 0) {
          CategoryIconBadge({ icon: categoryIcon(iconKey, income), badgeSize: 36, glyphSize: 22 })
        }
        Text(label).layoutWeight(1).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
          .textAlign(TextAlign.Start).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (selected) {
          Image($r('app.media.lucide_check1')).width(18).height(18).fillColor($r('app.color.xq_icon_primary')).draggable(false)
        }
      }.width('100%')
    }.width('100%').constraintSize({ minHeight: 52 }).padding({ left: 12, right: 14, top: 8, bottom: 8 }).borderRadius(12)
      .backgroundColor(selected ? $r('app.color.xq_comp_emphasize_tertiary') : $r('app.color.xq_exchange_form_panel_background'))
      .enabled(!this.importBusy).onClick(() => { this.selectReviewCategory(id); })
  }

  @Builder
  private reviewCategoryItems(row: CsvPreviewRow) {
    ListItem() {
      this.reviewOption(I18nText.format($r('app.string.import_category_keep_source'), row.categoryName), '', !row.categoryId)
    }
    ForEach(this.categoryOptions(row), (option: ImportCategoryOption) => {
      ListItem() { this.reviewOption(option.label, option.id, row.categoryId === option.id, option.iconKey, row.type === 'income') }
    }, (option: ImportCategoryOption) => option.id)
  }

  @Builder
  private receiptAccountSheet() {
    HdsNavigation() {
      List({ space: 8, scroller: this.receiptAccountScroller }) {
        if (this.categoryRowNumber > 0 && this.activeCategoryRow()) {
          this.reviewCategoryItems(this.activeCategoryRow()!)
        } else {
          this.receiptAccountItems()
        }
      }.width('100%').height('100%').padding({ left: 16, right: 16 })
        .contentStartOffset(12).contentEndOffset(this.genericSheetBottomInset)
        .scrollBar(BarState.Off).cachedCount(3, true).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: this.categoryRowNumber > 0 ? $r('app.string.editor_90') :
            this.activeReceipt()?.type === 'balance_snapshot' ? $r('app.string.acctedit_1') : $r('app.string.editor_80') },
          menu: { value: [{ content: { icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
            action: (): void => { this.showReceiptAccounts = false; } } }] },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      }).bindToScrollable([this.receiptAccountScroller])
      .id('import-receipt-account-sheet')
  }

  @Builder
  private genericImportSheet() {
    HdsNavigation() {
      Scroll(this.genericSheetScroller) {
        Column({ space: 12 }) {
          Text($r('app.string.import_generic_instruction')).fontSize('14fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          Row({ space: 8 }) {
            Image($r('app.media.import_source_generic')).width(36).height(36).draggable(false)
            Column({ space: 2 }) {
              Text($r('app.string.import_template_title')).fontSize('14fp').fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.xq_font_primary'))
              Text($r('app.string.import_template_format')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Button($r('app.string.import_template_download'), { type: ButtonType.Capsule })
              .constraintSize({ minHeight: 40 }).fontSize('12fp').fontColor($r('app.color.xq_font_emphasize'))
              .backgroundColor(Color.Transparent).enabled(!this.importBusy).id('data-import-download-template')
              .onClick(() => { this.downloadImportTemplate(); })
          }.width('100%').padding(12).borderRadius(12).backgroundColor($r('app.color.xq_exchange_form_panel_background'))
          if (this.genericImportMessage.length > 0) {
            Text(this.genericImportMessage).fontSize('12fp').width('100%').padding({ left: 8, right: 8 })
              .fontColor(this.genericImportError ? $r('app.color.xq_warning') : $r('app.color.xq_confirm'))
              .id('data-import-generic-feedback')
          }
          Button($r('app.string.import_generic_choose_file'), { type: ButtonType.Capsule })
            .height(48).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(!this.importBusy).id('data-import-generic-choose-file')
            .onClick(() => { this.choosePlatformFile('generic'); })
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.genericSheetBottomInset })
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.import_generic_title') },
          menu: { value: [{ content: { icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
            action: (): void => { this.handleBack(); } } }] },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      }).bindToScrollable([this.genericSheetScroller])
      .id('data-import-generic-sheet')
  }

  @Builder
  private importMessageText() {
    Text(this.importMessage).fontSize('13fp').width('100%').padding({ left: 8, right: 8 })
      .fontColor(this.importError ? $r('app.color.xq_warning') : $r('app.color.xq_confirm'))
      .id('data-import-message')
  }

  @Builder
  private previewActions() {
    Column({ space: 8 }) {
      if (this.importError && this.importMessage.length > 0) {
        this.importMessageText()
      }
      Row({ space: 12 }) {
        Button($r('app.string.import_87'), { type: ButtonType.Capsule }).layoutWeight(1).height(44)
          .fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_card'))
          .enabled(!this.importBusy).id('data-import-cancel').onClick(() => { this.returnToSources(); })
        Button(this.importBusy ? $r('app.string.import_27') : $r('app.string.import_88'), { type: ButtonType.Capsule })
          .layoutWeight(1).height(44).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
          .enabled(!this.importBusy && this.pendingCategoryGroups().length === 0 && this.importPreview.some((row: CsvPreviewRow) => row.valid && row.selected))
          .id('data-import-confirm').onClick(() => { this.confirmImportCsv(); })
      }.width('100%')
    }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 8, bottom: this.genericSheetBottomInset })
      .id('data-import-preview-actions')
  }

  @Builder
  private importDayHeader(line: ImportPreviewLine) {
    Row({ space: 12 }) {
      Text(I18nText.ledgerDayTitle(line.row.date))
        .fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      Row({ space: '16.8fp' }) {
        Text() {
          Span($r('app.string.bill_36'))
          Span(displayAmount(line.dayIncomeMinor, currencyUnit(this.snapshot?.currencyId || 'CNY'))).fontFamily('XiaoQiaoDINRegular')
        }.fontSize('12fp').fontColor(TransactionColors.color('income', this.transactionColorSelection)).maxLines(1)
          .minFontSize('10fp').maxFontSize('12fp').textAlign(TextAlign.End).flexShrink(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text() {
          Span($r('app.string.idx_101'))
          Span(displayAmount(line.dayExpenseMinor, currencyUnit(this.snapshot?.currencyId || 'CNY'))).fontFamily('XiaoQiaoDINRegular')
        }.fontSize('12fp').fontColor(TransactionColors.color('expense', this.transactionColorSelection)).maxLines(1)
          .minFontSize('10fp').maxFontSize('12fp').textAlign(TextAlign.End).flexShrink(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }.constraintSize({ maxWidth: '75%' })
    }.width('100%').padding({ top: 16, left: 12, right: 12, bottom: 12 })
      .alignItems(VerticalAlign.Center).id(`import-day-${line.row.date}`)
  }

  @Builder
  private previewContent(scroller: Scroller, scrollId: string) {
    Column() {
      List({ space: 0, scroller: scroller }) {
        ListItem() {
          Column({ space: 16 }) {
            if (this.platformHeaderUnrecognized() && this.importMessage.length > 0) {
              this.importMessageText()
            }
            Column() { this.importSection(ImportStage.Preview) }.width('100%').margin({ bottom: 16 })
          }.width('100%')
        }.width('100%')
        LazyForEach(this.previewLines, (line: ImportPreviewLine) => {
          ListItem() {
            Column({ space: 0 }) {
              if (line.startsDay) {
                this.importDayHeader(line)
              }
              if (line.row.valid && !line.startsDay) {
                Row() {
                  Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
                }.height(8).width('100%').padding({ left: 72, right: 12 })
              }
              this.previewLine(line.row)
            }.width('100%')
          }.width('100%').margin({ bottom: line.endsDay || !line.row.valid ? 16 : 0 })
        }, (line: ImportPreviewLine) => line.key)
        if (this.remainingPreviewCount > 0) {
          ListItem() {
            Button(I18nText.format($r('app.string.import_show_more'), this.remainingPreviewCount),
              { type: ButtonType.Capsule }).width('100%').height(38).fontSize('13fp')
              .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
              .id('data-import-more-preview')
              .onClick(() => { this.showRemainingPreviewRows(); })
          }.width('100%')
        }
      }.id(scrollId).width('100%').constraintSize({ maxWidth: 640 }).layoutWeight(1)
        .padding({ left: 16, right: 16 }).contentStartOffset(12).contentEndOffset(12)
        .scrollBar(BarState.Off).clip(false).cachedCount(3, true)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      if (!this.platformHeaderUnrecognized()) {
        this.previewActions()
      }
    }.width('100%').height('100%')
      .bindSheet($$this.showReceiptAccounts, this.receiptAccountSheet(), this.receiptAccountSheetOptions())
  }

  @Builder
  private stagePage(stage: ImportStage, scroller: Scroller, title: Resource, pageId: string, scrollId: string,
    backId: string) {
    HdsNavigation() {
      if (stage === ImportStage.Preview) {
        this.previewContent(scroller, scrollId)
      } else {
        Scroll(scroller) {
          Column({ space: 16 }) {
            if ((stage === ImportStage.Mapping || this.importHeaders.length === 0) &&
              this.importError && this.importMessage.length > 0) { this.importMessageText() }
            this.importSection(stage)
            if ((stage === ImportStage.Mapping || this.importHeaders.length === 0) &&
              !this.importError && this.importMessage.length > 0) { this.importMessageText() }
            if (stage === ImportStage.Sources) {
              if (this.importResultSummary.length > 0) { this.importResultCard() }
              this.importHistorySection()
            }
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
        }.id(scrollId).width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: title }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: backId, action: () => { if (!this.handleBack()) { this.onClose(); } } } },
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
      .bindToScrollable([scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .id(pageId)
  }

  @Builder
  private stageLayer(stage: ImportStage, scroller: Scroller, title: Resource, pageId: string, scrollId: string,
    backId: string) {
    Column() {
      this.stagePage(stage, scroller, title, pageId, scrollId, backId)
    }.width('100%').height('100%')
      .translate({ x: this.stageOffset(stage) })
      .visibility(stage === this.importStage || stage === this.leavingStage ? Visibility.Visible : Visibility.Hidden)
  }

  build() {
    Stack() {
      this.stageLayer(ImportStage.Sources, this.scroller, $r('app.string.import_96'), 'ledger-import-page',
        'ledger-import-scroll', 'ledger-import-close')
      this.stageLayer(ImportStage.Mapping, this.mappingScroller, $r('app.string.import_mapping_title'),
        'data-import-mapping-page', 'data-import-mapping-scroll', 'data-import-mapping-back')
      this.stageLayer(ImportStage.Preview, this.previewScroller, $r('app.string.import_preview_title'),
        'data-import-preview-page', 'data-import-preview-scroll', 'data-import-preview-back')
      if (this.leavingStage !== undefined) {
        Column().width('100%').height('100%').hitTestBehavior(HitTestMode.Block)
      }
    }.width('100%').height('100%')
      .bindSheet($$this.showGenericImport, this.genericImportSheet(), this.genericImportSheetOptions())
  }
}
