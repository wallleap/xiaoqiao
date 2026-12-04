import { deviceInfo } from '@kit.BasicServicesKit';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { AccountSortPage } from '../components/AccountSortPage';
import { SupportPage } from '../components/SupportPage';
import { SupportPageKind } from '../presentation/support/SupportContent';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { CurrencyFlagBadge } from '../components/CurrencyFlagBadge';
import { enabledCurrencies } from '../core/money/CurrencySettings';
import { ExchangeRatesPage } from '../components/ExchangeRatesPage';
import { BookCoverBadge } from '../components/BookCoverBadge';
import { BookCoverPicker } from '../components/BookCoverPicker';
import { SearchField } from '../components/FormFieldContainer';
import { LedgerAttachmentDraft, MAX_LEDGER_ATTACHMENTS } from '../domain/model/LedgerAttachment';
import { CategoryIconBadge } from '../components/CategoryIconBadge';
import { AccountAvatar } from '../components/AccountAvatar';
import { LedgerSearchPage } from '../components/LedgerSearchPage';
import { MascotIllustration } from '../components/MascotIllustration';
import { LedgerLoadingSkeleton } from '../components/LedgerLoadingSkeleton';
import { BillDetailsPage } from '../components/BillDetailsPage';
import { PrepaidPage } from '../components/PrepaidPage';
import { currencyUnit, currencyDefinition, CurrencyDefinition } from '../core/money/Currencies';
import { recoveryError } from '../domain/model/ExpenseRecovery';
import { transferPurposeLabel } from '../domain/model/TransferRecord';
import { ChipGroup, ChipSize, window } from '@kit.ArkUI';
import { HdsTabs, hdsMaterial, HdsNavigation, HdsNavigationTitleMode,
  HdsSnackBar, SnackBarOperationType, ScrollEffectType, DividerShowType, IconStyleMode, TextStyleMode,
  HdsNavigationMenuItemOptions, BottomBuilderShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { AccountsPage } from '../components/AccountsPage';
import { AccountDetailPage } from '../components/AccountDetailPage';
import { AccountAdjustmentHistoryPage } from '../components/AccountAdjustmentHistoryPage';
import { AccountStatementItem } from '../domain/model/AccountStatement';
import { WeekStartSettings } from '../data/settings/WeekStartSettings';
import { LocalBackupPage, MyOperationCounts } from '../components/LocalBackupPage';
import { BackupRestorePage } from '../components/BackupRestorePage';
import { HuaweiCloudPage } from '../components/HuaweiCloudPage';
import { SettingsPage } from '../components/SettingsPage';
import { SpendingNaturePage } from '../components/SpendingNaturePage';
import { BudgetPage } from '../components/BudgetPage';
import { CategoryManagementPage } from '../components/CategoryManagementPage';
import { StatisticsPage } from '../components/StatisticsPage';
import { TagManagementPage } from '../components/TagManagementPage';
import { ShareManagePage } from '../components/ShareManagePage';
import { RecurrenceManagePage } from '../components/RecurrenceManagePage';
import { RecurrenceEditPage } from '../components/RecurrenceEditPage';
import { InstallmentManagePage } from '../components/InstallmentManagePage';
import { InstallmentDetailPage } from '../components/InstallmentDetailPage';
import { InstallmentEditPage } from '../components/InstallmentEditPage';
import { LedgerImportPage } from '../components/LedgerImportPage';
import { LedgerExportPage } from '../components/LedgerExportPage';
import { MoneyAmountField } from '../components/MoneyAmountField';
import { AccountEditor } from '../components/AccountEditor';
import { AccountProfile, AccountOverview } from '../domain/model/AccountProfile';
import { matchImportedAccount } from '../domain/model/ImportedAccountMatch';
import { AmountText } from '../components/AmountText';
import { ExpenseEditor } from '../components/ExpenseEditor';
import { EntryDetailPage } from '../components/EntryDetailPage';
import { LedgerSwipeActions } from '../components/LedgerSwipeActions';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ApiInfo } from '../utils/ApiInfo';
import { util } from '@kit.ArkTS';
import { FilterMaterials } from '../presentation/materials/FilterMaterials';
import { LedgerDatabase } from '../data/rdb/LedgerDatabase';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { SavedLedgerEntry, LedgerSnapshot, LedgerUsageSummary, ExpenseCategory, LedgerAccount, SpendingNatureChoice, TagChoice } from '../domain/model/LedgerSnapshot';
import { LedgerBook } from '../domain/model/LedgerBook';
import { EntryDetail } from '../domain/model/EntryDetail';
import { MonthlyBudget, BudgetProgress, DEFAULT_MONTHLY_BUDGET_MINOR } from '../domain/model/MonthlyBudget';
import { Money } from '../core/money/Money';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { LedgerEntry, LedgerKind, DailyTotals, displayAmount, filterEntries, previewEntries, presentEntry, dailyTotals, isToday, navigationHandoff } from '../presentation/ledger/LedgerOverview';
import { tagBackground, tagTextColor } from '../presentation/ledger/TagStyles';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { Diag } from '../data/Diag';

const SEARCH_ACTION_ID = 'ledger-search-action';
const FILTER_ACTION_ID = 'ledger-filter-action';
const FILTER_CHIPS_ID = 'ledger-filters';
const MONTH_SELECTOR_ID = 'ledger-month-selector';
const PREPAID_NOTICE_ID = 'prepaid-notice';
const PREPAID_NOTICE_GO_ID = 'prepaid-notice-go';
const FILE_NOT_FOUND = 13900002;

interface EntryDeleteTarget { id: string; category: string; minor: string; }

interface LedgerRowAccount {
  name: string;
  iconKey: string;
  iconVariant: string;
  brandColor: string;
}

interface LedgerRowPreview {
  note: string;
  accountId: string;
  toAccountId: string;
  sourceCurrency: string;
}

/** 某一行在某个筛选（全部/支出/收入）下的展示信息。 */
interface LedgerKindView {
  visible: boolean;
  head: boolean;
  headTop: number;
  divider: boolean;
  incomeMinor: string;
  expenseMinor: string;
}

/** 一条账目对应一份常驻行，三个筛选只切换 views，不重建行组件。 */
interface LedgerRecordRow {
  id: string;
  entry: LedgerEntry;
  date: string;
  views: LedgerKindView[];
}

class LedgerRecordSource {
  private rows: LedgerRecordRow[] = [];

  replace(rows: LedgerRecordRow[]): void { this.rows = rows; }

  list(): LedgerRecordRow[] { return this.rows; }

  visibleCount(kindIndex: number): number {
    let count = 0;
    for (const row of this.rows) { if (row.views[kindIndex].visible) { count++; } }
    return count;
  }
}

@Entry
@Component
struct Index {
  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  @StorageProp('ledgerPreview') @Watch('syncRecordSource') private preview: boolean = false;
  @StorageProp('ledgerScrollPreview') @Watch('syncRecordSource') private scrollPreview: boolean = false;
  @StorageProp('ledgerForceLegacyMaterials') private forceLegacyMaterials: boolean = false;
  @State private selectedTab: number = 0;
  @State private backupBusy: boolean = false;
  @State private showSpendingNatures: boolean = false;
  @State private showBudgetPage: boolean = false;
  @State private showCategories: boolean = false;
  private categoryBackHandler: () => boolean = () => false;
  @State private showTags: boolean = false;
  @State private showShareManage: boolean = false;
  @State private showRecurrenceManage: boolean = false;
  @State private showRecurrenceEdit: boolean = false;
  @State private recurrenceEditMode: string = 'create';
  @State private recurrenceEditRuleId: string = '';
  private recurrenceManageBackHandler: () => boolean = () => false;
  private recurrenceEditBackHandler: () => boolean = () => false;
  @State private showInstallmentManage: boolean = false;
  @State private installmentManageMode: string = 'book';
  @State private installmentManageAccountId: string = '';
  @State private installmentManageAccountName: string = '';
  @State private showInstallmentDetail: boolean = false;
  @State private installmentDetailPlanId: string = '';
  @State private installmentEntryDetailOpen: boolean = false;
  @State private showInstallmentEdit: boolean = false;
  private installmentEditBackHandler: () => boolean = () => false;
  private installmentDetailBackHandler: () => boolean = () => false;
  @State private showLedgerImport: boolean = false;
  private ledgerImportBackHandler: () => boolean = () => false;
  @State private showLedgerExport: boolean = false;
  @State private showHuaweiCloud: boolean = false;
  @State private prepaidProjectId: string = '';
  private prepaidInitialAction: string = '';
  @State private categoryPrepaidRefresh: number = 0;
  @State private showPrepaid: boolean = false;
  @State private showBillDetails: boolean = false;
  @State private showSearchPage: boolean = false;
  @State private searchPendingReimbursements: boolean = false;
  @State private prepaidCount: number = 0;
  @State private pendingPrepaidCount: number = 0;
  @State private myOperationCounts: MyOperationCounts | undefined = undefined;
  private myOperationRequest: number = 0;
  @State private expenseFromPrepaid: boolean = false;
  @State private prepaidBusy: boolean = false;
  private prepaidBackHandler: () => boolean = () => false;
  @State private showBackupRestore: boolean = false;
  private settingsBackHandler: () => boolean = () => false;
  @State private showSettings: boolean = false;
  @State private showAccountSort: boolean = false;
  private accountSortBackHandler: () => boolean = () => false;
  @State private supportPage: SupportPageKind | '' = '';
  private supportBackHandler: () => boolean = () => false;
  private supportReturnOffset: number = 0;
  @State private showExchangeRates: boolean = false;
  @State private accountOverview: AccountOverview | undefined = undefined;
  @State private accountError: string = '';
  @State private accountOverviewLoading: boolean = false;
  @State private personalNetMinor: string = '';
  @State private personalNetError: string = '';
  @State private showAccountEditor: boolean = false;
  @State private showAccountDetail: boolean = false;
  @State private detailAccountId: string = '';
  @State private showDetailPrepaid: boolean = false;
  @State private detailPrepaidProjectId: string = '';
  private detailPrepaidInitialAction: string = '';
  @State private showDetailAdjustments: boolean = false;
  @State private weekStartDay: number = WeekStartSettings.day();
  @State private editingAccount: AccountProfile | undefined = undefined;
  @State private accountSaving: boolean = false;
  @State private kind: LedgerKind = LedgerKind.All;
  /** 收支筛选切换时的滑入/淡入进度，1 表示完全就位。 */
  @State private kindReveal: number = 1;
  /** 滑入方向：1 从右侧进入，-1 从左侧进入。 */
  @State private kindSlideDirection: number = 1;
  @State @Watch('syncRecordSource') private keyword: string = '';
  @State private showSelection: boolean = false;
  @State private selectionKind: number = 0;
  @State private bookManagement: boolean = false;
  @State private showBookManagement: boolean = false;
  @State private archivedBooksExpanded: boolean = false;
  @State private bookBottomInset: number = 0;
  private readonly bookScroller: Scroller = new Scroller();
  private readonly bookSheetScroller: Scroller = new Scroller();
  private readonly bookCurrencyScroller: Scroller = new Scroller();
  private readonly filterSheetScroller: Scroller = new Scroller();
  private readonly budgetSheetScroller: Scroller = new Scroller();
  @State private showMonthSheet: boolean = false;
  @State private monthPickerYear: number = new Date().getFullYear();
  private readonly monthSheetScroller: Scroller = new Scroller();
  private bookSelectionMaterial: SystemUiMaterial | undefined = undefined;
  private preparingBookSelectionMaterial: Promise<void> | undefined = undefined;
  @State @Watch('syncRecordSource') private account: string = '';
  @State private pendingAccount: string = '';
  @State @Watch('syncRecordSource') private selectedTagIds: string[] = [];
  @State private pendingTagIds: string[] = [];
  @State private books: LedgerBook[] = [];
  @State private bookName: string = '';
  @State private bookCurrencyId: string = 'CNY';
  @State private bookCurrencySearch: string = '';
  @State private showBookCurrencySheet: boolean = false;
  @State private bookNameFocused: boolean = false;
  @State private bookMonthStartDay: number = 1;
  @State private bookPalette: string = 'butter';
  @State private bookIcon: string = 'lucide_notebook_text1';
  @State private editingBook: LedgerBook | undefined = undefined;
  @State private bookEditing: boolean = false;
  @State private bookBusy: boolean = false;
  @State private bookError: string = '';
  @State private viewportWidth: number = 390;
  @State private bodyViewportHeight: number = 0;
  @State private headerScrolled: boolean = false;
  @State private ledger: LedgerSnapshot | undefined = undefined;
  @State @Watch('syncRecordSource') private ledgerVersion: number = 0;
  @State private usage: LedgerUsageSummary | undefined = undefined;
  @State private usageLoading: boolean = false;
  @State private usageError: string = '';
  @State private loadError: string = '';
  @State private upgradeRequired: boolean = false;
  @State private loading: boolean = true;
  private ledgerLoadRequest: number = 0;
  private syncingRecurring: boolean = false;
  @State private initializingEmptyLedger: boolean = false;
  @State private showExpense: boolean = false;
  @State private expenseCreatedOption: string = '';
  @State private showDetail: boolean = false;
  @State private detail: EntryDetail | undefined = undefined;
  @State private editingEntry: EntryDetail | undefined = undefined;
  @State private detailLoading: boolean = false;
  @State private detailAttachmentBusy: boolean = false;
  @State private detailAttachmentError: string = '';
  @State private detailError: string = '';
  private detailId: string = '';
  private detailRequest: number = 0;
  @State private savingExpense: boolean = false;
  @State private selectedMonth: string = '';
  @State private failedThumbnailPaths: string[] = [];
  @State private budgetInput: string = '';
  private readonly budgetController: TextInputController = new TextInputController();
  @State private budgetError: string = '';
  @State private budgetSaving: boolean = false;
  @State private materialReady: boolean = false;
  @State private filtersInNavigation: boolean = false;
  @State private navigationTitleOpacity: number = 1;
  @State private navigationFilterOffset: number = 56;
  private readonly filterHeight: number = 56;
  @State private activeSwipeId: string = '';
  @State private deleting: boolean = false;
  private deletePromptOpen: boolean = false;
  private filterStartOffset: number = Number.POSITIVE_INFINITY;
  private filterMaterials: FilterMaterials | undefined = undefined;
  private workspace: LedgerWorkspace | undefined = undefined;
  private readonly bodyScroller: ListScroller = new ListScroller();
  private snackBar: HdsSnackBar | undefined = undefined;
  @State private prepaidNoticeId: string = '';
  @State private prepaidNoticeProgress: number = 100;
  private prepaidNoticeTimer: number = -1;
  private readonly labels: string[] = [I18nText.get($r('app.string.idx_2')), I18nText.get($r('app.string.stat_49')), I18nText.get($r('app.string.idx_3')), I18nText.get($r('app.string.accounts_18')), I18nText.get($r('app.string.idx_4'))];
  private readonly tabIcons: Resource[] = [$r('app.media.tab_ledger'),
    $r('app.media.tab_statistics'), $r('app.media.lucide_plus1'),
    $r('app.media.tab_assets'), $r('app.media.tab_profile')];
  private readonly selectedTabIcons: Resource[] = [$r('app.media.tab_ledger_selected'),
    $r('app.media.tab_statistics_selected'), $r('app.media.lucide_plus1'),
    $r('app.media.tab_assets_selected'), $r('app.media.tab_profile_selected')];

  private entries(kind: LedgerKind = this.kind): LedgerEntry[] {
    const saved = this.ledger?.entries.map(presentEntry) || [];
    return filterEntries(this.preview ? previewEntries(this.scrollPreview) : saved, kind, this.keyword, this.account,
      this.selectedTagIds);
  }

  private readonly recordSource: LedgerRecordSource = new LedgerRecordSource();

  private kindIndex(): number {
    return this.kind === LedgerKind.Expense ? 1 : this.kind === LedgerKind.Income ? 2 : 0;
  }

  private kindOf(index: number): LedgerKind {
    return index === 1 ? LedgerKind.Expense : index === 2 ? LedgerKind.Income : LedgerKind.All;
  }

  /** 与 filterEntries 的筛选口径一致，用于逐行决定三个筛选下是否显示。 */
  private matchesKind(entry: LedgerEntry, kind: LedgerKind): boolean {
    if (kind === LedgerKind.All) { return true; }
    if (entry.prepaidId) { return false; }
    if (entry.transfer) { return kind === LedgerKind.Expense && BigInt(entry.expenseMinor || '0') > BigInt(0); }
    return entry.income === (kind === LedgerKind.Income);
  }

  /** 账目行只构建一次，三个筛选各自是否显示/日期头/分隔线/当天合计预先算好。 */
  private buildRecordRows(): LedgerRecordRow[] {
    const entries = this.entries(LedgerKind.All);
    const groups: LedgerEntry[][] = [];
    const dates: string[] = [];
    for (const entry of entries) {
      if (dates.length === 0 || dates[dates.length - 1] !== entry.date) {
        dates.push(entry.date);
        groups.push([]);
      }
      groups[groups.length - 1].push(entry);
    }
    const rows: LedgerRecordRow[] = [];
    const daySeen: boolean[] = [false, false, false];
    for (let g = 0; g < groups.length; g++) {
      const dayEntries = groups[g];
      const firstIndex: number[] = [-1, -1, -1];
      const matched: LedgerEntry[][] = [[], [], []];
      for (let i = 0; i < dayEntries.length; i++) {
        for (let k = 0; k < 3; k++) {
          if (this.matchesKind(dayEntries[i], this.kindOf(k))) {
            if (firstIndex[k] < 0) { firstIndex[k] = i; }
            matched[k].push(dayEntries[i]);
          }
        }
      }
      const totals: DailyTotals[] = [dailyTotals(matched[0], dates[g]), dailyTotals(matched[1], dates[g]),
        dailyTotals(matched[2], dates[g])];
      for (let i = 0; i < dayEntries.length; i++) {
        const entry = dayEntries[i];
        const views: LedgerKindView[] = [];
        for (let k = 0; k < 3; k++) {
          const visible = this.matchesKind(entry, this.kindOf(k));
          const head = firstIndex[k] === i;
          views.push({
            visible: visible,
            head: head,
            headTop: head ? (daySeen[k] ? 12 : 0) : 0,
            divider: visible && firstIndex[k] < i,
            incomeMinor: totals[k].incomeMinor,
            expenseMinor: totals[k].expenseMinor
          });
        }
        rows.push({
          id: entry.id + ':' + entry.date + ':' + entry.minor + ':' + entry.category + ':' +
            (entry.recoveryBadges || []).join(',') + ':' + (entry.featureBadges || []).join(','),
          entry: entry,
          date: dates[g],
          views: views
        });
      }
      for (let k = 0; k < 3; k++) { if (firstIndex[k] >= 0) { daySeen[k] = true; } }
    }
    return rows;
  }

  /** 数据或关键字/账户/标签变化时重建行；切换全部/支出/收入不触发重建。 */
  private syncRecordSource(): void {
    this.recordSource.replace(this.buildRecordRows());
  }

  private rowView(row: LedgerRecordRow): LedgerKindView {
    return row.views[this.kindIndex()];
  }

  private visibleRecordCount(): number {
    return this.recordSource.visibleCount(this.kindIndex());
  }

  private todayText(): string { const now = new Date(); return now.getFullYear().toString() + '-' + String(now.getMonth() + 1).padStart(2, '0') + '-' + String(now.getDate()).padStart(2, '0'); }
  private bookCode(): string { return this.ledger?.currencyId || 'CNY'; }
  private bookSymbol(): string { return currencyDefinition(this.bookCode()).symbol; }
  private bookAmount(minor: string): string { return displayAmount(minor, currencyUnit(this.bookCode())); }
  private cycleLabel(): string {
    if (!this.ledger?.periodStart || !this.ledger?.periodEndExclusive || (this.ledger.monthStartDay || 1) === 1) { return ''; }
    const end = new Date(this.ledger.periodEndExclusive + 'T12:00:00'); end.setDate(end.getDate() - 1);
    return this.ledger.periodStart.replace(/-/g, '/') + ' — ' + end.getFullYear().toString() + '/' + String(end.getMonth() + 1).padStart(2, '0') + '/' + String(end.getDate()).padStart(2, '0');
  }

  private month(): string {
    const now = new Date();
    if (this.preview) { return I18nText.get($r('app.string.idx_5')); }
    if (this.selectedMonth.length > 0) {
      const parts = this.selectedMonth.split('-');
      return I18nText.monthTitle(Number(parts[0]), Number(parts[1]));
    }
    return I18nText.monthTitle(now.getFullYear(), now.getMonth() + 1);
  }

  aboutToAppear(): void {
    const fonts = this.getUIContext().getFont();
    fonts.registerFont({ familyName: 'YouSheBiaoTiHei',
      familySrc: $rawfile('fonts/YouSheBiaoTiHei.ttf') });
    fonts.registerFont({ familyName: 'XiaoQiaoDINRegular',
      familySrc: $rawfile('fonts/D-DIN-PRO-400-Regular.ttf') });
    fonts.registerFont({ familyName: 'XiaoQiaoDINMedium',
      familySrc: $rawfile('fonts/D-DIN-PRO-500-Medium.ttf') });
    fonts.registerFont({ familyName: 'XiaoQiaoDINBold',
      familySrc: $rawfile('fonts/D-DIN-PRO-700-Bold.ttf') });
    const now = new Date();
    this.selectedMonth = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, '0')}`;
    this.loadLedger().then(() => { this.refreshRecurringOnShow(); });
    this.loadFilterMaterials();
  }

  onPageShow(): void { this.refreshRecurringOnShow(); }

  private async refreshRecurringOnShow(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.preview || this.syncingRecurring || this.loading || this.backupBusy ||
      this.loadError.length > 0) { return; }
    const bookId = workspace.bookId();
    this.syncingRecurring = true;
    try {
      const changed = await workspace.syncRecurringOccurrences();
      if (changed > 0 && this.workspace === workspace && workspace.bookId() === bookId && !this.backupBusy) {
        await this.loadLedger();
      }
    } catch (error) {
      Diag.error('Index.refreshRecurringOnShow', error as Error);
    } finally {
      this.syncingRecurring = false;
    }
  }

  private async loadFilterMaterials(): Promise<void> {
    // The native uiMaterial module itself is new in API 26, so guard the module import, not just its constructor.
    if (!ApiInfo.isLightSenseApiAvailable() || this.forceLegacyMaterials) { return; }
    try {
      const factory = await import('../presentation/materials/ImmersiveFilterMaterials');
      this.filterMaterials = factory.createFilterMaterials();
      this.materialReady = this.filterMaterials !== undefined;
    } catch (_) { this.materialReady = false; }
  }

  private hasLocalLedger(context: common.Context, name: string): boolean {
    try {
      return fs.accessSync(context.databaseDir + '/rdb/' + name);
    } catch (error) {
      if ((error as BusinessError).code === FILE_NOT_FOUND) { return false; }
      Diag.error('Index.hasLocalLedger', error as Error);
      return true;
    }
  }

  private showLoadingSkeleton(): boolean {
    return !this.preview && this.loading && !this.initializingEmptyLedger;
  }

  private async loadLedger(): Promise<void> {
    const request = ++this.ledgerLoadRequest;
    this.loading = true;
    this.prepaidCount = 0; this.pendingPrepaidCount = 0;
    this.myOperationRequest++; this.myOperationCounts = undefined;
    this.loadError = ''; this.upgradeRequired = false;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      // Nonpersistent override exists only for isolated device tests; normal launch always uses xiaoqiao.db.
      const name = AppStorage.get<string>('ledgerDatabaseName') || 'xiaoqiao.db';
      if (this.workspace === undefined) { this.initializingEmptyLedger = !this.hasLocalLedger(context, name); }
      const workspace = await LedgerWorkspace.open(context, name);
      if (request !== this.ledgerLoadRequest) { return; }
      this.workspace = workspace;
      const books = await workspace.books();
      const activeBook = books.find((book: LedgerBook) => book.id === workspace.bookId());
      if (activeBook === undefined) { throw new Error('LEDGER_BOOK_UNAVAILABLE'); }
      const bookChanged = this.ledger?.bookId !== activeBook.id;
      const month = bookChanged ? MonthlyBudget.monthForDate(this.todayText(), activeBook.monthStartDay || 1) : this.selectedMonth;
      const ledger = await workspace.snapshot(month);
      if (request !== this.ledgerLoadRequest || ledger.bookId !== activeBook.id || workspace.bookId() !== activeBook.id) { return; }
      const colors = await workspace.transactionColors(ledger.bookId);
      if (request !== this.ledgerLoadRequest || workspace.bookId() !== ledger.bookId) { return; }
      if (bookChanged) {
        this.kind = LedgerKind.All;
        this.account = ''; this.selectedTagIds = []; this.keyword = ''; this.activeSwipeId = '';
        this.pendingAccount = ''; this.pendingTagIds = [];
        this.bodyScroller.scrollTo({ xOffset: 0, yOffset: 0 });
      }
      this.selectedMonth = month;
      this.ledger = ledger;
      this.books = books;
      TransactionColors.publish(colors);
      const availableTags = new Set(ledger.tags.map((tag: TagChoice) => tag.id));
      this.selectedTagIds = this.selectedTagIds.filter((id: string) => availableTags.has(id));
      this.ledgerVersion++;
      await this.refreshAccountOverview(workspace);
      if (request !== this.ledgerLoadRequest) { return; }
      await this.refreshUsage(workspace);
      if (request !== this.ledgerLoadRequest) { return; }
      const projects = await workspace.prepaidProjects();
      if (request !== this.ledgerLoadRequest || workspace.bookId() !== ledger.bookId) { return; }
      this.prepaidCount = projects.length;
      let pending = 0;
      for (const project of projects) { if (BigInt(project.remainingMinor) > BigInt(0)) { pending++; } }
      this.pendingPrepaidCount = pending;
      if (this.selectedTab === 4) { this.refreshMyOperationCounts(workspace); }
    } catch (error) {
      if (request !== this.ledgerLoadRequest) { return; }
      Diag.error('Index.loadLedger', error as Error);
      const code = (error as Error).message;
      this.upgradeRequired = code === 'LEDGER_UPGRADE_REQUIRED';
      if (code === 'BACKUP_RECOVERY_REQUIRED') { this.showRecoveryError(); }
      else { this.loadError = this.upgradeRequired ? I18nText.get($r('app.string.idx_6')) : I18nText.get($r('app.string.idx_7')); }
    } finally {
      if (request === this.ledgerLoadRequest) {
        this.loading = false;
        this.initializingEmptyLedger = false;
      }
    }
  }

  private async openBookSheet(management: boolean = false): Promise<void> {
    this.bookManagement = management;
    this.archivedBooksExpanded = false;
    await this.measureBookBottomInset();
    if (!management) { await this.prepareBookSelectionMaterial(); }
    if (this.preview) {
      this.books = [{ id: 'preview-book', name: I18nText.get($r('app.string.idx_8')), revision: 1, archived: false }];
      this.selectionKind = 0; this.bookEditing = false; this.editingBook = undefined;
      this.bookError = ''; this.showSelection = !management; this.showBookManagement = management;
      return;
    }
    if (this.workspace === undefined || this.loading) { this.notify(I18nText.get($r('app.string.idx_9'))); return; }
    this.selectionKind = 0;
    this.bookEditing = false;
    this.editingBook = undefined;
    this.bookError = '';
    try {
      this.books = await this.workspace.books();
      this.showSelection = !management; this.showBookManagement = management;
    } catch (_) { this.notify(I18nText.get($r('app.string.idx_10'))); }
  }

  private async measureBookBottomInset(): Promise<void> {
    this.bookBottomInset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.bookBottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (_) { /* Keep the normal 16 vp list clearance if the window is unavailable. */ }
  }

  private prepareBookSelectionMaterial(): Promise<void> {
    if (!this.materialReady || this.forceLegacyMaterials || this.filterMaterials === undefined) { return Promise.resolve(); }
    if (this.preparingBookSelectionMaterial === undefined) { this.preparingBookSelectionMaterial = this.loadBookSelectionMaterial(); }
    return this.preparingBookSelectionMaterial;
  }

  private async loadBookSelectionMaterial(): Promise<void> {
    try {
      const factory = await import('../presentation/exchange/ExchangeSheetMaterial');
      this.bookSelectionMaterial = factory.createExchangeSheetMaterial();
    } catch (_) { /* Same themed fallback as the currency manager; do not reuse interactive menu material. */ }
  }

  private beginCreateBook(): void {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_11'))); return; }
    if (this.showBookManagement) { this.bookScroller.scrollTo({ xOffset: 0, yOffset: 0 }); }
    this.showSelection = false; this.showBookManagement = true; this.bookManagement = true;
    this.bookEditing = true;
    this.editingBook = undefined;
    this.bookName = '';
    this.bookCurrencyId = 'CNY'; this.bookMonthStartDay = 1;
    this.bookPalette = 'butter'; this.bookIcon = 'lucide_notebook_text1';
    this.bookError = '';
  }

  private beginEditBook(book: LedgerBook): void {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_11'))); return; }
    if (this.showBookManagement) { this.bookScroller.scrollTo({ xOffset: 0, yOffset: 0 }); }
    this.showSelection = false; this.showBookManagement = true; this.bookManagement = true;
    this.bookEditing = true;
    this.editingBook = book;
    this.bookName = book.name;
    this.bookCurrencyId = book.currencyId || 'CNY'; this.bookMonthStartDay = book.monthStartDay || 1;
    this.bookPalette = book.coverPalette || 'butter'; this.bookIcon = book.coverIcon || 'lucide_notebook_text1';
    this.bookError = '';
  }

  private backFromBookManagement(): void {
    if (this.bookBusy) { return; }
    this.getUIContext().getFocusController().clearFocus();
    if (this.bookEditing) { this.bookEditing = false; this.editingBook = undefined; this.bookError = ''; }
    else { this.showBookManagement = false; this.bookManagement = false; this.loadLedger(); }
  }

  private pickBookSetting(currency: boolean): void {
    if (this.bookBusy || (currency && this.editingBook?.currencyLocked)) { return; }
    if (currency) { this.bookCurrencySearch = ''; this.showBookCurrencySheet = true; return; }
    const days: string[] = []; for (let day = 1; day <= 31; day++) { days.push(I18nText.get($r('app.string.idx_12')) + day.toString() + I18nText.get($r('app.string.idx_13'))); }
    this.getUIContext().showTextPickerDialog({ range: days,
      selected: this.bookMonthStartDay - 1,
      selectedTextStyle: { color: $r('app.color.xq_brand') }, acceptButtonStyle: { fontColor: $r('app.color.xq_brand') },
      onAccept: (result: TextPickerResult) => {
        const index = typeof result.index === 'number' ? result.index : result.index[0];
        if (index >= 0 && index < 31) { this.bookMonthStartDay = index + 1; }
      } });
  }

  private bookCurrencyChoices(): CurrencyDefinition[] {
    const keyword = this.bookCurrencySearch.trim().toLowerCase();
    return enabledCurrencies(this.bookCurrencyId).filter((item: CurrencyDefinition) => !keyword || (item.code + ' ' + item.name).toLowerCase().includes(keyword));
  }

  private bookCurrencySheetOptions(): SheetOptions {
    const options: SheetOptions = { height: '75%', showClose: false, dragBar: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE };
    if (ApiInfo.isLightSenseApiAvailable() && this.materialReady && !this.forceLegacyMaterials && this.bookSelectionMaterial !== undefined) {
      applyPopupMaterial(options, this.bookSelectionMaterial);
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }

  private applyBookCurrency(currency: CurrencyDefinition): void {
    if (this.bookBusy || this.editingBook?.currencyLocked) { return; }
    this.bookCurrencyId = currency.code;
    this.bookError = '';
    this.showBookCurrencySheet = false;
  }

  private async switchBook(book: LedgerBook): Promise<void> {
    if (this.preview) { this.showSelection = false; return; }
    if (this.bookBusy || book.archived || this.workspace === undefined) { return; }
    if (this.ledger !== undefined && this.ledger.bookId === book.id) {
      this.showSelection = false; return;
    }
    this.bookBusy = true;
    try {
      await this.workspace.selectBook(book.id);
      await this.loadLedger();
      this.showSelection = false;
    } catch (error) {
      Diag.error('Index.switchBook', error as Error);
      this.bookError = I18nText.get($r('app.string.idx_14'));
    }
    finally { this.bookBusy = false; }
  }

  private async saveBook(): Promise<void> {
    const workspace = this.workspace;
    if (this.bookBusy || workspace === undefined) { return; }
    const name = this.bookName.trim();
    if (name.length === 0) { this.bookError = I18nText.get($r('app.string.idx_15')); return; }
    if (name.length > 40) { this.bookError = I18nText.get($r('app.string.idx_16')); return; }
    this.bookBusy = true;
    this.bookError = '';
    try {
      if (this.editingBook === undefined) {
        await workspace.createBook(name, util.generateRandomUUID(), { coverPalette: this.bookPalette, coverIcon: this.bookIcon, currencyId: this.bookCurrencyId, monthStartDay: this.bookMonthStartDay });
      } else {
        await workspace.updateBook(this.editingBook.id, name, this.editingBook.revision, { coverPalette: this.bookPalette, coverIcon: this.bookIcon, currencyId: this.bookCurrencyId, monthStartDay: this.bookMonthStartDay });
      }
      if (this.editingBook !== undefined && this.editingBook.id === this.ledger?.bookId) {
        this.selectedMonth = MonthlyBudget.monthForDate(this.todayText(), this.bookMonthStartDay);
      }
      await this.loadLedger();
      this.bookEditing = false;
      this.editingBook = undefined;
      this.bookName = '';
    } catch (error) {
      const code = (error as Error).message;
      this.bookError = code === 'LEDGER_BOOK_NAME_EXISTS' ? I18nText.get($r('app.string.idx_17')) :
        code.includes('book currency is in use') ? I18nText.get($r('app.string.idx_18')) :
        code === 'LEDGER_BOOK_CHANGED' ? I18nText.get($r('app.string.idx_19')) : I18nText.get($r('app.string.idx_20'));
    } finally { this.bookBusy = false; }
  }

  private async deleteBook(book: LedgerBook): Promise<void> {
    const workspace = this.workspace;
    if (!book.archived || this.bookBusy || this.preview || workspace === undefined) { return; }
    this.bookBusy = true; this.bookError = '';
    try {
      const answer = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.idx_21'),
        message: '“' + book.name + I18nText.get($r('app.string.idx_22')) + (book.entryCount || '0') + I18nText.get($r('app.string.idx_23')),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') }, { text: $r('app.string.idx_24'), color: $r('app.color.xq_warning') }] });
      if (answer.index !== 1) { return; }
      const result = await workspace.deleteArchivedBook(book.id, book.revision);
      this.books = await workspace.books();
      await this.loadLedger();
      this.notify(result.cleanupPending ? I18nText.get($r('app.string.idx_25')) : I18nText.get($r('app.string.idx_26')));
    } catch (error) {
      const code = (error as Error).message;
      this.bookError = code.includes('BOOK_DELETE_PREPAID_OPEN') ? I18nText.get($r('app.string.idx_27')) :
        code.includes('BOOK_DELETE_CHANGED') || code.includes('BOOK_DELETE_UNAVAILABLE') ? I18nText.get($r('app.string.idx_28')) :
        I18nText.get($r('app.string.idx_29'));
    } finally { this.bookBusy = false; }
  }

  private archiveBook(book: LedgerBook): void {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_11'))); return; }
    if (this.bookBusy || this.workspace === undefined) { return; }
    const archive = !book.archived;
    this.getUIContext().getPromptAction().showDialog({
      title: archive ? $r('app.string.idx_30') : $r('app.string.idx_31'),
      message: I18nText.format(archive ? $r('app.string.idx_archive_confirm') : $r('app.string.idx_restore_confirm'), book.name),
      buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') },
        { text: archive ? $r('app.string.nature_10') : $r('app.string.nature_11'), color: $r('app.color.xq_font_emphasize') }]
    }).then(async (result) => {
      if (result.index !== 1 || this.workspace === undefined) { return; }
      this.bookBusy = true; this.bookError = '';
      try {
        await this.workspace.archiveBook(book.id, book.revision, archive);
        this.books = await this.workspace.books();
        if (archive && this.ledger?.bookId === book.id) { await this.loadLedger(); }
        this.notify(archive ? I18nText.get($r('app.string.idx_32')) : I18nText.get($r('app.string.backup_16')));
      } catch (error) {
        this.bookError = (error as Error).message === 'LAST_ACTIVE_LEDGER_BOOK' ? I18nText.get($r('app.string.idx_33')) : I18nText.get($r('app.string.idx_34'));
      } finally { this.bookBusy = false; }
    }).catch(() => {});
  }

  private showRecoveryError(): void {
    this.loadError = I18nText.get($r('app.string.idx_35'));
    this.accountError = this.loadError;
  }

  private async refreshMyOperationCounts(workspace: LedgerWorkspace): Promise<void> {
    const bookId = this.ledger?.bookId;
    if (this.preview || bookId === undefined || workspace.bookId() !== bookId) { return; }
    const request = ++this.myOperationRequest;
    try {
      const shares = await workspace.shareOverview();
      const rules = await workspace.recurringOverview();
      const plans = await workspace.installmentPlans();
      const pendingReimbursements = await workspace.pendingReimbursementCount(bookId);
      if (request !== this.myOperationRequest || this.ledger?.bookId !== bookId || workspace.bookId() !== bookId) { return; }
      this.myOperationCounts = {
        pendingShares: shares[0].filter((entry) => BigInt(entry.pendingMinor) > BigInt(0)).length,
        ongoingRules: rules.filter((rule) => rule.status === 'active' ||
          rule.pendingCount > 0 || rule.failedCount > 0).length,
        ongoingInstallments: plans.filter((plan) => plan.planState === 'active').length,
        pendingReimbursements: pendingReimbursements
      };
    } catch (error) {
      Diag.error('Index.refreshMyOperationCounts', error);
      if (request === this.myOperationRequest) { this.myOperationCounts = undefined; }
    }
  }

  private async refreshUsage(workspace: LedgerWorkspace): Promise<void> {
    if (this.usageLoading) { return; }
    this.usageLoading = true; this.usageError = '';
    try { this.usage = await workspace.usageSummary(); this.usageError = ''; }
    catch (_) { this.usageError = I18nText.get($r('app.string.idx_36')); }
    finally { this.usageLoading = false; }
  }

  private async refreshAccountOverview(workspace: LedgerWorkspace): Promise<void> {
    if (this.accountOverviewLoading) { return; }
    this.accountOverviewLoading = true; this.personalNetError = '';
    try {
      const overview = await workspace.accountOverview();
      this.accountOverview = overview; this.accountError = '';
      if (overview.netMinor.length > 0) {
        this.personalNetMinor = overview.netMinor;
      } else {
        this.personalNetError = (overview.valuationMissing || []).length > 0 ?
          I18nText.get($r('app.string.idx_37')) + (overview.valuationMissing || []).join(I18nText.get($r('app.string.common_3'))) + I18nText.get($r('app.string.idx_38')) : I18nText.get($r('app.string.idx_39'));
      }
    } catch (_) {
      this.accountError = I18nText.get($r('app.string.idx_40'));
      this.personalNetError = I18nText.get($r('app.string.idx_41'));
    } finally { this.accountOverviewLoading = false; }
  }

  private async refreshAfterDeletion(workspace: LedgerWorkspace): Promise<void> {
    const request = this.ledgerLoadRequest;
    try {
      const ledger = await workspace.snapshot(this.selectedMonth);
      if (request !== this.ledgerLoadRequest || ledger.bookId !== this.ledger?.bookId || workspace.bookId() !== ledger.bookId) { return; }
      this.ledger = ledger;
      this.ledgerVersion++;
      this.loadError = '';
      await this.refreshUsage(workspace);
      if (this.selectedTab === 4) { this.refreshMyOperationCounts(workspace); }
    } catch (error) {
      Diag.error('Index.refreshAfterDeletion', error as Error);
      if (request === this.ledgerLoadRequest) { this.loadError = I18nText.get($r('app.string.idx_42')); }
    }
  }

  private confirmDatabaseUpgrade(): void {
    if (this.loading) { return; }
    this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.idx_43'),
      message: $r('app.string.idx_44'),
      buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') }, { text: $r('app.string.idx_45'), color: $r('app.color.xq_font_emphasize') }]
    }).then(async (result) => {
      if (result.index !== 1) { return; }
      this.loading = true;
      try {
        const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
        await LedgerDatabase.upgrade(host); await this.loadLedger();
      } catch (error) {
        Diag.error('Index.confirmDatabaseUpgrade', error as Error);
        this.loadError = I18nText.get($r('app.string.idx_46'));
      }
      finally { this.loading = false; }
    }).catch(() => {});
  }

  private openAccount(account: AccountProfile | undefined = undefined): void {
    if (this.preview || this.loading || this.workspace === undefined || this.accountError.length > 0) {
      this.notify(I18nText.get($r('app.string.idx_47'))); return;
    }
    const current = account === undefined ? undefined : this.accountOverview?.accounts.find((item: AccountProfile) => item.id === account.id);
    if (account !== undefined && current === undefined) { this.notify(I18nText.get($r('app.string.idx_48'))); return; }
    this.editingAccount = current; this.showAccountEditor = true;
  }

  private detailAccount(): AccountProfile | undefined {
    return this.accountOverview?.accounts.find((item: AccountProfile) => item.id === this.detailAccountId);
  }

  private openAccountDetail(account: AccountProfile): void {
    if (this.preview || this.loading || this.workspace === undefined || this.accountError.length > 0) {
      this.notify(I18nText.get($r('app.string.idx_47'))); return;
    }
    const current = this.accountOverview?.accounts.find((item: AccountProfile) => item.id === account.id);
    if (current === undefined) { this.notify(I18nText.get($r('app.string.idx_48'))); return; }
    this.detailAccountId = current.id; this.showAccountDetail = true;
  }

  private closeAccountDetail(): void {
    this.showAccountDetail = false; this.detailAccountId = '';
    this.showDetailPrepaid = false; this.detailPrepaidProjectId = ''; this.detailPrepaidInitialAction = '';
    this.showDetailAdjustments = false;
  }

  private openDetailPrepaid(projectId: string, action: string): void {
    if (this.preview || this.workspace === undefined || this.loading || this.deleting || this.prepaidBusy || projectId === '') { return; }
    this.activeSwipeId = '';
    this.detailPrepaidProjectId = projectId; this.detailPrepaidInitialAction = action;
    this.showDetailPrepaid = true;
  }

  private deleteAccountFromDetail(account: AccountProfile): void {
    if (this.accountSaving || this.workspace === undefined) { return; }
    this.getUIContext().getPromptAction().showDialog({
      title: $r('app.string.acctdetail_15'), message: $r('app.string.acctdetail_16'),
      buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') },
        { text: $r('app.string.acctdetail_3'), color: $r('app.color.xq_warning') }]
    }).then(async (result) => {
      if (result.index !== 1 || this.workspace === undefined) { return; }
      this.accountSaving = true;
      try {
        await this.workspace.archiveAccount(account.id, account.revision, true);
        this.closeAccountDetail();
        await this.loadLedger();
        this.notify(I18nText.get($r('app.string.idx_54')));
      } catch (_) { this.notify(I18nText.get($r('app.string.idx_56'))); }
      finally { this.accountSaving = false; }
    }).catch(() => {});
  }

  private async accountSaved(): Promise<void> {
    this.showAccountEditor = false; this.editingAccount = undefined;
    await this.loadLedger(); this.notify(I18nText.get($r('app.string.idx_49')));
  }

  private archiveAccount(): void {
    const account = this.editingAccount;
    if (account === undefined || this.accountSaving) { return; }
    const archive = !account.archived;
    this.getUIContext().getPromptAction().showDialog({ title: archive ? $r('app.string.idx_50') : $r('app.string.idx_51'),
      message: archive ? $r('app.string.idx_52') : $r('app.string.idx_53'),
      buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') },
        { text: archive ? $r('app.string.nature_10') : $r('app.string.acctedit_35'), color: $r('app.color.xq_font_emphasize') }]
    }).then(async (result) => {
      if (result.index !== 1 || this.workspace === undefined) { return; }
      this.accountSaving = true;
      try {
        await this.workspace.archiveAccount(account.id, account.revision, archive);
        this.showAccountEditor = false; this.editingAccount = undefined; await this.loadLedger();
        this.notify(archive ? I18nText.get($r('app.string.idx_54')) : I18nText.get($r('app.string.idx_55')));
      } catch (_) { this.notify(I18nText.get($r('app.string.idx_56'))); }
      finally { this.accountSaving = false; }
    }).catch(() => {});
  }

  @Builder
  private accountsPage() {
    AccountsPage({ overview: this.accountOverview, loading: this.loading, error: this.upgradeRequired ? I18nText.get($r('app.string.idx_57')) : this.accountError,
      menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onSort: () => { if (!this.preview && !this.loading && this.workspace !== undefined && this.accountOverview !== undefined && this.accountError.length === 0) { this.showAccountSort = true; } },
      onCreate: () => { this.openAccount(); }, onOpen: (account: AccountProfile) => { this.openAccountDetail(account); },
      onRetry: () => { this.loadLedger(); } })
  }

  @Builder
  private spendingNaturePage() {
    SpendingNaturePage({
      workspace: this.workspace,
      onFeedback: (message: string) => { if (this.showSpendingNatures) { this.notify(message); } },
      onCreated: (id: string) => { if (this.showExpense) { this.expenseCreatedOption = 'natures:' + id; } },
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      segmentMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.segment : undefined,
      onClose: () => {
        this.showSpendingNatures = false;
        this.loadLedger();
      }
    })
  }

  @Builder
  private budgetPage() {
    BudgetPage({
      workspace: this.workspace,
      monthKey: this.selectedMonth,
      monthLabel: this.month(),
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onClose: () => {
        this.showBudgetPage = false;
        this.loadLedger();
      }
    })
  }

  @Builder
  private categoryManagementPage() {
    Stack() {
      Column() {
        CategoryManagementPage({
          prepaidRefresh: this.categoryPrepaidRefresh,
          onOpenPrepaid: (id: string) => { this.prepaidProjectId = id; this.prepaidInitialAction = ''; this.showPrepaid = true; },
          onRegisterBack: (handler: () => boolean) => { this.categoryBackHandler = handler; },
          workspace: this.workspace,
          onCreated: (id: string) => { if (this.showExpense) { this.expenseCreatedOption = 'categories:' + id; } },
          sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
          segmentMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.segment : undefined,
          onClose: () => {
            this.showCategories = false;
            this.loadLedger();
          }
        })
      }.width('100%').height('100%').visibility(this.showPrepaid ? Visibility.Hidden : Visibility.Visible)
      if (this.showPrepaid) { this.prepaidPage() }
    }.width('100%').height('100%')
  }

  @Builder
  private tagManagementPage() {
    TagManagementPage({
      workspace: this.workspace,
      onCreated: (id: string) => { if (this.showExpense) { this.expenseCreatedOption = 'tags:' + id; } },
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onClose: () => {
        this.showTags = false;
        this.loadLedger();
      }
    })
  }

  @Builder
  private shareManagePage() {
    ShareManagePage({
      workspace: this.workspace,
      refreshToken: this.ledgerVersion,
      bookName: this.ledger?.bookName || '',
      onClose: () => { this.showShareManage = false; },
      onOpenEntry: (id: string) => { this.openDetail(id); }
    })
  }

  private openRecurrenceEdit(mode: string, ruleId: string): void {
    this.recurrenceEditMode = mode;
    this.recurrenceEditRuleId = ruleId;
    this.showRecurrenceEdit = true;
  }

  private closeRecurrenceManage(): void {
    if (!this.recurrenceManageBackHandler()) {
      this.showRecurrenceManage = false;
      this.loadLedger();
    }
  }

  @Builder
  private recurrenceManagePage() {
    RecurrenceManagePage({
      workspace: this.workspace,
      refreshToken: this.ledgerVersion,
      bookName: this.ledger?.bookName || '',
      accounts: this.ledger?.accounts || [],
      sheetMaterial: this.filterMaterials?.menu,
      onRegisterBack: (handler: () => boolean) => { this.recurrenceManageBackHandler = handler; },
      onClose: () => { this.closeRecurrenceManage(); },
      onOpenRule: (ruleId: string) => { this.openRecurrenceEdit('edit', ruleId); },
      onOpenEntry: (id: string) => { this.openDetail(id); }
    })
  }

  @Builder
  private recurrenceEditPage() {
    RecurrenceEditPage({
      workspace: this.workspace,
      mode: this.recurrenceEditMode,
      ruleId: this.recurrenceEditRuleId,
      sourceEntry: this.detail,
      onRegisterBack: (handler: () => boolean) => { this.recurrenceEditBackHandler = handler; },
      onClose: () => { this.showRecurrenceEdit = false; },
      onAmountSaved: () => {
        this.loadLedger();
        this.notify(I18nText.get($r('app.string.recurring_toast_saved')));
      },
      onSaved: () => {
        this.showRecurrenceEdit = false;
        this.loadLedger();
        this.notify(I18nText.get($r('app.string.recurring_toast_saved')));
      }
    })
  }

  private openInstallmentManage(): void {
    this.installmentManageMode = 'book';
    this.showInstallmentManage = true;
  }

  private openInstallmentManageForAccount(accountId: string, accountName: string): void {
    this.installmentManageMode = 'account';
    this.installmentManageAccountId = accountId;
    this.installmentManageAccountName = accountName;
    this.showInstallmentManage = true;
  }

  private openInstallmentDetail(planId: string): void {
    this.installmentDetailPlanId = planId;
    this.installmentEntryDetailOpen = false;
    this.showInstallmentDetail = true;
  }

  private closeInstallmentDetail(): void {
    this.showInstallmentDetail = false;
    this.installmentEntryDetailOpen = false;
    this.loadLedger();
  }

  @Builder
  private installmentManagePage() {
    InstallmentManagePage({
      workspace: this.workspace,
      refreshToken: this.ledgerVersion,
      mode: this.installmentManageMode,
      accountId: this.installmentManageAccountId,
      accountName: this.installmentManageAccountName,
      bookName: this.ledger?.bookName || '',
      onClose: () => { this.showInstallmentManage = false; },
      onOpenPlan: (planId: string) => { this.openInstallmentDetail(planId); }
    })
  }

  @Builder
  private installmentDetailPage() {
    InstallmentDetailPage({
      workspace: this.workspace,
      planId: this.installmentDetailPlanId,
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onRegisterBack: (handler: () => boolean) => { this.installmentDetailBackHandler = handler; },
      onClose: () => { this.closeInstallmentDetail(); },
      onOpenEntry: (id: string) => { this.installmentEntryDetailOpen = true; this.openDetail(id); }
    })
  }

  @Builder
  private installmentEditPage() {
    InstallmentEditPage({
      workspace: this.workspace,
      sourceEntry: this.detail,
      onRegisterBack: (handler: () => boolean) => { this.installmentEditBackHandler = handler; },
      onClose: () => { this.showInstallmentEdit = false; },
      onSaved: () => {
        this.showInstallmentEdit = false;
        this.loadLedger();
        this.notify(I18nText.get($r('app.string.installment_toast_created')));
        if (this.showDetail) { this.openDetail(this.detailId); }
      }
    })
  }

  private openPrepaidFromMyPage(mode: 'consume' | 'refund' | ''): void {
    this.prepaidProjectId = '';
    this.prepaidInitialAction = mode;
    this.showPrepaid = true;
  }

  @Builder
  private prepaidPage() {
    PrepaidPage({
      returnToCaller: this.prepaidProjectId.length > 0,
      onInitialActionHandled: () => { if (this.prepaidInitialAction !== 'all') { this.prepaidInitialAction = ''; } },
      initialAction: this.prepaidInitialAction, initialProjectId: this.prepaidProjectId,
      workspace: this.workspace, accounts: this.ledger?.accounts || [],
      categories: this.ledger?.categories || [], incomeCategories: this.ledger?.incomeCategories || [],
      spendingNatures: this.ledger?.spendingNatures || [],
      sheetMaterial:this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onRegisterBack:(handler:()=>boolean)=>{this.prepaidBackHandler=handler;},
      onBusy:(value:boolean)=>{this.prepaidBusy=value;},
      onClose: () => {
        if (this.prepaidBusy) { return; }
        this.showPrepaid = false;
        if (this.showCategories) { this.categoryPrepaidRefresh++; }
        this.prepaidProjectId = ''; this.prepaidInitialAction = ''; this.prepaidBackHandler = () => false;
      },
      onCreate:()=>{this.openExpense(true);},
      onChanged:async ():Promise<void>=>{await this.loadLedger();}
    })
  }

  @Builder
  private backupRestorePage() {
    BackupRestorePage({
      getBackup: () => this.workspace?.backup,
      ready: !this.preview && !this.loading && !this.deleting && this.loadError.length === 0 && this.ledger !== undefined,
      onBusy: (busy: boolean) => { this.backupBusy = busy; },
      onClose: () => { if (!this.backupBusy) { this.showBackupRestore = false; } },
      onOpenHuaweiCloud: () => { this.showHuaweiCloud = true; },
      onRecoveryRequired: () => { this.showRecoveryError(); },
      onRestored: async (): Promise<boolean> => {
        this.kind = LedgerKind.All;
        this.account = ''; this.selectedTagIds = []; this.keyword = '';
        await this.workspace?.currencySettings.load();
        await this.loadLedger();
        return this.loadError.length === 0 && this.accountError.length === 0;
      }
    })
  }

  @Builder
  private huaweiCloudPage() {
    HuaweiCloudPage({
      getBackup: () => this.workspace?.backup,
      menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      ready: !this.preview && !this.loading && !this.deleting && this.loadError.length === 0 && this.ledger !== undefined,
      onBusy: (busy: boolean) => { this.backupBusy = busy; },
      onClose: () => { if (!this.backupBusy) { this.showHuaweiCloud = false; } },
      onRecoveryRequired: () => { this.showRecoveryError(); },
      onRestored: async (): Promise<boolean> => {
        this.kind = LedgerKind.All;
        this.account = ''; this.selectedTagIds = []; this.keyword = '';
        await this.workspace?.currencySettings.load();
        await this.loadLedger();
        return this.loadError.length === 0 && this.accountError.length === 0;
      }
    })
  }

  @Builder
  private ledgerImportPage() {
    LedgerImportPage({
      workspace: this.workspace,
      monthKey: this.selectedMonth,
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onRegisterBack: (handler: () => boolean) => { this.ledgerImportBackHandler = handler; },
      previewRow: (entry: LedgerEntry, note: string, accountId: string, toAccountId: string, sourceCurrency: string) => {
        this.ledgerRow(entry, LedgerKind.All, { note: note, accountId: accountId, toAccountId: toAccountId,
          sourceCurrency: sourceCurrency });
      },
      onImported: async () => { await this.loadLedger(); },
      onClose: () => { this.showLedgerImport = false; this.loadLedger(); }
    })
  }

  @Builder
  private ledgerExportPage() {
    LedgerExportPage({
      workspace: this.workspace,
      monthKey: this.selectedMonth,
      accountProfiles: this.accountError.length === 0 ? (this.accountOverview?.accounts || []) : [],
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onClose: () => { this.showLedgerExport = false; }
    })
  }

  @Builder
  private accountDetailPage(account: AccountProfile | undefined) {
    if (account !== undefined) {
      AccountDetailPage({ workspace: this.workspace, account: account, refreshToken: this.ledgerVersion,
        sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
        segmentMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.segment : undefined,
        weekStartDay: this.weekStartDay,
        onClose: () => { this.closeAccountDetail(); },
        onEdit: (value: AccountProfile) => { this.openAccount(value); },
        onDelete: (value: AccountProfile) => { this.deleteAccountFromDetail(value); },
        onOpenEntry: (transactionId: string) => { this.openDetail(transactionId); },
        onEditEntry: (transactionId: string) => { this.openDetail(transactionId, true); },
        onDeleteEntry: (item: AccountStatementItem, label: string) => { this.deleteStatementEntry(item, label); },
        onOpenPrepaid: (projectId: string, action: string) => { this.openDetailPrepaid(projectId, action); },
        onOpenAdjustments: () => { this.showDetailAdjustments = true; },
        onOpenInstallments: () => { this.openInstallmentManageForAccount(account.id, account.name); },
        editable: !this.preview, busy: this.deleting,
        menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined })
    }
  }

  @Builder
  private detailPrepaidPage() {
    PrepaidPage({ returnToCaller: true,
      initialAction: this.detailPrepaidInitialAction,
      onInitialActionHandled: () => { this.detailPrepaidInitialAction = ''; },
      initialProjectId: this.detailPrepaidProjectId,
      workspace: this.workspace, accounts: this.ledger?.accounts || [],
      categories: this.ledger?.categories || [], incomeCategories: this.ledger?.incomeCategories || [],
      spendingNatures: this.ledger?.spendingNatures || [],
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onRegisterBack: (handler: () => boolean) => { this.prepaidBackHandler = handler; },
      onBusy: (value: boolean) => { this.prepaidBusy = value; },
      onClose: () => {
        if (!this.prepaidBusy) {
          this.showDetailPrepaid = false; this.detailPrepaidProjectId = '';
          this.detailPrepaidInitialAction = ''; this.prepaidBackHandler = () => false;
        }
      },
      onCreate: () => { this.openExpense(true); },
      onChanged: async (): Promise<void> => { await this.loadLedger(); } })
  }

  @Builder
  private detailAdjustmentHistoryPage() {
    AccountAdjustmentHistoryPage({ account: this.detailAccount(), workspace: this.workspace,
      onClose: () => { this.showDetailAdjustments = false; } })
  }

  @Builder
  private accountEditorPage() {
    AccountEditor({ workspace: this.workspace, original: this.editingAccount, operationBusy: this.accountSaving,
      onCreated: (id: string) => { if (this.showExpense) { this.expenseCreatedOption = 'accounts:' + id; } },
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onClose: () => { if (!this.accountSaving) { this.showAccountEditor = false; this.editingAccount = undefined; } },
      onBusy: (busy: boolean) => { this.accountSaving = busy; }, onSaved: () => { this.accountSaved(); },
      onArchive: () => { this.archiveAccount(); } })
  }

  private openExpense(fromPrepaid: boolean = false): void {
    if (this.backupBusy) { return; }
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_58'))); return; }
    if (this.loading || this.workspace === undefined || this.loadError.length > 0 || this.ledger === undefined) {
      this.notify(I18nText.get($r('app.string.idx_59'))); return;
    }
    this.editingEntry = undefined;
    this.showDetail = false;
    this.expenseFromPrepaid = fromPrepaid;
    if (fromPrepaid) { this.showPrepaid = false; }
    this.showExpense = true;
  }

  private openPrepaidAction(entry: LedgerEntry, action: string): void {
    if (this.preview || this.workspace === undefined || this.loading || this.deleting || this.prepaidBusy || !entry.prepaidId) { return; }
    this.activeSwipeId = ''; this.dismissPrepaidNotice();
    this.prepaidProjectId = entry.prepaidId; this.prepaidInitialAction = action;
    this.showPrepaid = true;
  }

  private async openDetail(id: string, edit: boolean = false): Promise<void> {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_60'))); return; }
    if (this.workspace === undefined || this.detailLoading || this.deleting || this.detailAttachmentBusy) { return; }
    const prepaid=this.ledger?.entries.find((item:SavedLedgerEntry)=>item.id===id)?.prepaidId;
    if (prepaid) { this.prepaidProjectId=prepaid; this.showPrepaid=true; return; }
    this.activeSwipeId = ''; this.detailId = id; this.detail = undefined;
    this.showDetail = true; this.detailLoading = true; this.detailError = ''; this.detailAttachmentError = '';
    const request = ++this.detailRequest;
    try {
      const detail = await this.workspace.entryDetail(id);
      if (request !== this.detailRequest || !this.showDetail) { return; }
      this.detail = detail; this.detailId = detail.id;
      if (edit && id === detail.id) { this.editDetail(); }
      else if (edit) { this.notify(I18nText.get($r('app.string.idx_61'))); }
    } catch (_) {
      if (request === this.detailRequest) { this.detailError = I18nText.get($r('app.string.idx_62')); }
    } finally { if (request === this.detailRequest) { this.detailLoading = false; } }
  }

  private async switchToDetailBook(): Promise<void> {
    const entry = this.detail;
    const book = this.books.find((item: LedgerBook) => item.id === entry?.bookId);
    if (entry === undefined || book === undefined || book.archived || this.bookBusy) { return; }
    await this.switchBook(book);
    if (!this.showDetail || this.detail?.id !== entry.id) { return; }
    if (this.ledger?.bookId === book.id && this.workspace?.bookId() === book.id) {
      await this.openDetail(entry.id);
    } else {
      this.notify(I18nText.get($r('app.string.idx_14')));
    }
  }

  private editDetail(): void {
    if (this.detail === undefined || this.detail.bookId !== this.ledger?.bookId || !this.detail.canEdit ||
      this.deleting || this.detailAttachmentBusy || this.bookBusy) { return; }
    this.editingEntry = this.detail; this.showExpense = true;
  }

  private async addDetailImages(): Promise<void> {
    const workspace = this.workspace;
    const entry = this.detail;
    const remaining = MAX_LEDGER_ATTACHMENTS - (entry?.attachments || []).length;
    if (workspace === undefined || entry === undefined || !entry.canEdit || remaining <= 0 ||
      this.detailLoading || this.detailAttachmentBusy || this.deleting || this.deletePromptOpen) { return; }
    this.detailAttachmentBusy = true;
    this.detailAttachmentError = '';
    try {
      const options = new photoAccessHelper.PhotoSelectOptions();
      options.maxSelectNumber = remaining;
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.isSearchSupported = true;
      const selected = await new photoAccessHelper.PhotoViewPicker().select(options);
      if (selected.photoUris.length === 0) { return; }
      await workspace.addEntryImages(entry, selected.photoUris);
      try { this.detail = await workspace.entryDetail(entry.id); }
      catch (error) {
        Diag.error('Index.addDetailImages.refresh', error as Error);
        this.detailError = I18nText.get($r('app.string.idx_62'));
      }
      await this.loadLedger();
    } catch (error) {
      Diag.error('Index.addDetailImages', error as Error);
      const reason = (error as Error).message;
      this.detailAttachmentError = I18nText.get(reason === 'PACKAGE_SIZE' ? $r('app.string.editor_12') :
        reason === 'RESOURCE_FORMAT' ? $r('app.string.editor_13') :
        reason === 'ENTRY_IMAGES_CHANGED' ? $r('app.string.editor_47') : $r('app.string.editor_14'));
    } finally { this.detailAttachmentBusy = false; }
  }

  private closeDetail(): void {
    this.detailRequest++; this.detailLoading = false; this.showDetail = false; this.detail = undefined;
  }

  private closeEditor(): void {
    this.showExpense = false; this.editingEntry = undefined;
    if (this.expenseFromPrepaid) {
      this.expenseFromPrepaid = false; this.showPrepaid = true; return;
    }
    if (this.showDetail) { this.openDetail(this.detailId); }
  }

  private async expenseSaved(date: string): Promise<void> {
    const edited = this.editingEntry !== undefined;
    if (this.expenseFromPrepaid) {
      this.showExpense = false; this.editingEntry = undefined; this.expenseFromPrepaid = false;
      await this.loadLedger(); this.showPrepaid = true;
      return;
    }
    this.selectedTab = 0;
    this.showExpense = false; this.editingEntry = undefined;
    this.selectedMonth = MonthlyBudget.monthForDate(date, this.ledger?.monthStartDay || 1);
    this.kind = LedgerKind.All;
    this.account = ''; this.selectedTagIds = []; this.keyword = '';
    this.bodyScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    await this.loadLedger();
    if (edited) { await this.openDetail(this.detailId); this.notify(I18nText.get($r('app.string.idx_63'))); }
  }

  private editCategories(income: boolean = false): ExpenseCategory[] {
    const values = (income ? this.ledger?.incomeCategories : this.ledger?.categories)?.slice() || [];
    const entry = this.editingEntry;
    if (entry !== undefined && entry.kind !== 'transfer' && (entry.kind === 'income') === income && !values.some((item: ExpenseCategory) => item.id === entry.categoryId)) {
      values.push({ id: entry.categoryId, name: entry.categoryName, parentId: '', iconKey: entry.iconKey });
    }
    return values;
  }

  private editAccounts(): LedgerAccount[] {
    const values = this.ledger?.accounts.slice() || [];
    const entry = this.editingEntry;
    if (entry !== undefined && entry.accountId.length > 0 && !values.some((item: LedgerAccount) => item.id === entry.accountId)) {
      values.push({ id: entry.accountId, name: entry.accountName, currencyId: entry.currencyId, kind: entry.accountKind });
    }
    if (entry?.kind === 'transfer' && entry.toAccountId && !values.some((item: LedgerAccount) => item.id === entry.toAccountId)) {
      values.push({ id: entry.toAccountId, name: entry.toAccountName || I18nText.get($r('app.string.detail_10')), currencyId: entry.currencyId, kind: entry.toAccountKind });
    }
    return values;
  }

  private editSpendingNatures(): SpendingNatureChoice[] {
    const values = this.ledger?.spendingNatures.slice() || [];
    const entry = this.editingEntry;
    if (entry !== undefined && entry.spendingNatureId !== undefined && entry.spendingNatureId.length > 0 &&
      !values.some((item: SpendingNatureChoice) => item.id === entry.spendingNatureId)) {
      values.push({ id: entry.spendingNatureId, name: entry.spendingNatureName || I18nText.get($r('app.string.idx_64')),
        colorKey: entry.spendingNatureColor || 'neutral' });
    }
    return values;
  }

  private editTags(): TagChoice[] {
    const values = this.ledger?.tags.slice() || [];
    for (const tag of this.editingEntry?.tags || []) {
      if (!values.some((item: TagChoice) => item.id === tag.id)) { values.push(tag); }
    }
    return values;
  }

  @Builder
  private detailPage() {
    EntryDetailPage({ workspace: this.workspace, refreshToken: this.ledgerVersion, accounts: this.editAccounts(),
      accountProfiles: this.accountError.length === 0 ? this.accountOverview?.accounts || [] : [],
      menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onRecoveryChanged: async (): Promise<void> => { await this.loadLedger(); if (this.workspace !== undefined) { await this.refreshAccountOverview(this.workspace); } if (this.showDetail) { await this.openDetail(this.detailId); } },
      entry: this.detail, loading: this.detailLoading, error: this.detailError,
      busy: this.deleting || this.detailAttachmentBusy || this.bookBusy,
      crossBook: this.detail !== undefined && this.detail.bookId !== this.ledger?.bookId,
      canSwitchBook: this.books.some((book: LedgerBook) => book.id === this.detail?.bookId && !book.archived),
      onSwitchBook: () => { this.switchToDetailBook(); },
      onSetRecurring: () => { this.openRecurrenceEdit('create', ''); },
      onOpenRecurringRule: (ruleId: string) => { this.openRecurrenceEdit('edit', ruleId); },
      onAddInstallment: () => { this.showInstallmentEdit = true; },
      onOpenInstallmentPlan: (planId: string) => { this.openInstallmentDetail(planId); },
      attachmentBusy: this.detailAttachmentBusy, attachmentError: this.detailAttachmentError,
      onAddImages: () => { this.addDetailImages(); },
      onClose: () => { this.closeDetail(); }, onEdit: () => { this.editDetail(); },
      onRetry: () => { this.openDetail(this.detailId); }, onDelete: () => {
        if (this.detail !== undefined && this.detail.bookId === this.ledger?.bookId && !this.bookBusy) {
          this.confirmDelete({ id: this.detail.id, category: this.detail.kind === 'transfer' ? transferPurposeLabel(this.detail.transferPurpose || 'transfer') : this.detail.categoryPath, minor: this.detail.kind === 'transfer' ? (this.detail.transferOutMinor || this.detail.bookMinor) : this.detail.bookMinor });
        }
      } })
  }

  private confirmDeleteLedgerEntry(entry: LedgerEntry): void {
    this.confirmDelete({ id: entry.id,
      category: entry.recoveryKind ? (entry.recoveryKind === 'refund' ? I18nText.get($r('app.string.recovery_4')) : I18nText.get($r('app.string.recovery_25'))) : entry.category,
      minor: entry.recoveryKind ? (-BigInt(entry.minor)).toString() : entry.minor });
  }

  private async deleteStatementEntry(item: AccountStatementItem, label: string): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || item.transactionId.length === 0 || this.bookBusy) { return; }
    try {
      const detail = await workspace.entryDetail(item.transactionId);
      if (detail.bookId !== this.ledger?.bookId) {
        await this.openDetail(item.transactionId);
        return;
      }
      const delta = BigInt(item.deltaMinor);
      await this.confirmDelete({ id: item.transactionId, category: label,
        minor: (delta < BigInt(0) ? -delta : delta).toString() });
    } catch (error) {
      Diag.error('Index.deleteStatementEntry', error as Error);
      this.notify(I18nText.get($r('app.string.idx_62')));
    }
  }

  private async confirmDelete(entry: EntryDeleteTarget): Promise<void> {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_65'))); return; }
    const workspace = this.workspace;
    if (this.deleting || this.deletePromptOpen || workspace === undefined || this.loading) { return; }
    const prepaid = this.ledger?.entries.find((item: SavedLedgerEntry) => item.id === entry.id)?.prepaidId;
    if (prepaid) { this.showPrepaidNotice(prepaid); return; }
    this.deletePromptOpen = true;
    try {
      const choice = await this.getUIContext().getPromptAction().showDialog({
        title: $r('app.string.idx_66'),
        message: I18nText.format($r('app.string.idx_delete_message'), entry.category,
          this.bookSymbol() + this.bookAmount(entry.minor)),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_secondary') },
          { text: $r('app.string.catmgmt_13'), color: $r('app.color.xq_warning') }]
      });
      if (choice.index !== 1) { return; }
      this.deleting = true;
      try { await workspace.deleteEntry(entry.id); }
      catch (error) { this.notify(recoveryError(error as Error)); return; }
      this.activeSwipeId = '';
      if (this.showDetail && (this.detailId === entry.id || this.detail?.id === entry.id)) { this.closeDetail(); }
      // Refresh both views after the committed write without replacing the list with a loading view.
      await Promise.all([this.refreshAfterDeletion(workspace), this.refreshAccountOverview(workspace)]);
      this.notify(this.loadError.length > 0 || this.accountError.length > 0 ? I18nText.get($r('app.string.idx_67')) : I18nText.get($r('app.string.idx_68')));
    } catch (_) { /* Dismissing the native confirmation does not write any data. */ }
    finally { this.deleting = false; this.deletePromptOpen = false; }
  }

  private budgetProgress(): BudgetProgress {
    return MonthlyBudget.progress(this.preview ? '300000' : this.ledger?.budgetTotalMinor || DEFAULT_MONTHLY_BUDGET_MINOR,
      this.preview ? '248600' : this.ledger?.budgetUsedMinor || '0');
  }

  private budgetRemaining(): string {
    const remaining = BigInt(this.budgetProgress().remainingMinor);
    return this.bookAmount((remaining < BigInt(0) ? -remaining : remaining).toString());
  }

  private dailyAvailable(): string {
    const now = new Date();
    const today = now.getFullYear().toString() + '-' + String(now.getMonth() + 1).padStart(2, '0') + '-' + String(now.getDate()).padStart(2, '0');
    if (!this.preview && this.ledger === undefined) { return '—'; }
    const period = MonthlyBudget.period(this.selectedMonth, this.ledger?.monthStartDay || 1);
    if (today >= period.endExclusive) { return '—'; }
    const from = today > period.start ? today : period.start;
    const days = Math.round((Date.parse(period.endExclusive + 'T12:00:00Z') - Date.parse(from + 'T12:00:00Z')) / 86400000);
    if (!Number.isInteger(days) || days <= 0) { return '—'; }
    const remaining = BigInt(this.budgetProgress().remainingMinor);
    const daily = remaining > BigInt(0) ? remaining / BigInt(days) : BigInt(0);
    return this.bookSymbol() + this.bookAmount(daily.toString());
  }

  private openBudget(): void {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_69'))); return; }
    const workspace = this.workspace;
    if (workspace === undefined || this.ledger === undefined || this.loading || this.loadError.length > 0) {
      this.notify(I18nText.get($r('app.string.idx_59'))); return;
    }
    this.showBudgetPage = true;
  }

  private async saveBudget(): Promise<void> {
    const workspace = this.workspace;
    if (this.budgetSaving || workspace === undefined) { return; }
    this.budgetError = '';
    let amount: string;
    try { amount = ExpenseAmountInput.nonnegative(this.budgetInput, workspace.bookCurrency).toDecimalString(); }
    catch (_) { this.budgetError = I18nText.get($r('app.string.idx_70')); return; }
    this.budgetController.stopEditing();
    this.budgetSaving = true;
    try {
      await workspace.setMonthlyBudget(this.selectedMonth, amount);
      await this.loadLedger();
      this.showSelection = false;
    } catch (_) { this.budgetError = I18nText.get($r('app.string.idx_71')); }
    finally { this.budgetSaving = false; }
  }

  private validBudget(): boolean {
    if (this.workspace === undefined) { return false; }
    try { ExpenseAmountInput.nonnegative(this.budgetInput, this.workspace.bookCurrency); return true; } catch (_) { return false; }
  }

  private primaryStatusBarColor(): string {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return '#E5000000'; }
    try {
      return '#' + (host.resourceManager.getColorSync($r('app.color.xq_font_primary').id) >>> 0).toString(16).padStart(8, '0');
    } catch (_) {
      return '#E5000000';
    }
  }

  private async restoreStatusBar(): Promise<void> {
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      // A freshly recreated navigation can briefly retain the previous page's status-bar style.
      if (canIUse('SystemCapability.WindowManager.WindowManager.Core')) {
        await mainWindow.setWindowSystemBarProperties({
          statusBarContentColor: this.selectedTab === 0 && this.headerScrolled ? '#FFFFFFFF' : this.primaryStatusBarColor()
        });
      }
    } catch (_) { /* HdsNavigation still owns subsequent native scroll-style updates. */ }
  }

  private expenseManagementVisible(): boolean {
    return this.showCategories || this.showTags || this.showSpendingNatures || this.showAccountEditor;
  }

  private openExpenseManagement(kind: string): void {
    if (!this.showExpense || this.savingExpense) { return; }
    this.expenseCreatedOption = '';
    if (kind === 'categories') { this.showCategories = true; }
    else if (kind === 'tags') { this.showTags = true; }
    else if (kind === 'natures') { this.showSpendingNatures = true; }
    else if (kind === 'accounts') { this.editingAccount = undefined; this.showAccountEditor = true; }
  }

  @Builder
  private expenseWithManagement() {
    Stack() {
      // Keep the draft component mounted so text, attachments, and keyboard state survive management.
      Column() { this.expensePage() }.width('100%').height('100%')
        .visibility(this.expenseManagementVisible() ? Visibility.Hidden : Visibility.Visible)
      if (this.showCategories) { this.categoryManagementPage() }
      else if (this.showTags) { this.tagManagementPage() }
      else if (this.showSpendingNatures) { this.spendingNaturePage() }
      else if (this.showAccountEditor) { this.accountEditorPage() }
    }.width('100%').height('100%')
  }

  @Builder
  private expensePage() {
    if (this.workspace !== undefined && this.ledger !== undefined) {
      ExpenseEditor({ workspace: this.workspace, bookId: this.ledger.bookId, bookCurrencyId: this.bookCode(), initialPrepaid: this.expenseFromPrepaid,
        chipMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.chip : undefined,
        sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
        editingEntry: this.editingEntry, categories: this.editCategories(), incomeCategories: this.editCategories(true), accounts: this.editAccounts(),
        spendingNatures: this.editSpendingNatures(),
        accountProfiles: this.accountError.length === 0 ? (this.accountOverview?.accounts || []) : [],
        tags: this.editTags(), managementCreatedOption: this.expenseCreatedOption, managementVisible: this.expenseManagementVisible(),
        onManage: (kind: string) => { this.openExpenseManagement(kind); },
        onSavingChange: (saving: boolean) => { this.savingExpense = saving; },
        onClose: () => { this.closeEditor(); }, onSaved: (date: string) => { this.expenseSaved(date); } })
    }
  }

  onBackPress(): boolean {
    if (this.showAccountSort) { if (!this.accountSortBackHandler()) { this.showAccountSort = false; } return true; }
    if (this.supportPage !== '') { if (!this.supportBackHandler()) { this.supportPage = ''; } return true; }
    if (this.showBookManagement) { this.backFromBookManagement(); return true; }
    if (this.showSettings) { if (!this.settingsBackHandler()) { this.showSettings = false; } return true; }
    if (this.showExchangeRates) { this.showExchangeRates = false; return true; }
    if (this.showPrepaid) { if (!this.prepaidBusy) { this.prepaidBackHandler(); } return true; }
    if (this.showHuaweiCloud) { if (!this.backupBusy) { this.showHuaweiCloud = false; } return true; }
    if (this.showBackupRestore) { if (!this.backupBusy) { this.showBackupRestore = false; } return true; }
    if (this.showBudgetPage) { this.showBudgetPage = false; this.loadLedger(); return true; }
    if (this.showCategories) {
      if (this.categoryBackHandler()) { return true; }
      this.showCategories = false; this.loadLedger(); return true;
    }
    if (this.showTags) { this.showTags = false; this.loadLedger(); return true; }
    if (this.showLedgerImport) {
      if (!this.ledgerImportBackHandler()) { this.showLedgerImport = false; this.loadLedger(); }
      return true;
    }
    if (this.showLedgerExport) { this.showLedgerExport = false; return true; }
    if (this.showSpendingNatures) { this.showSpendingNatures = false; this.loadLedger(); return true; }
    if (this.showAccountEditor) { if (!this.accountSaving) { this.showAccountEditor = false; this.editingAccount = undefined; } return true; }
    if (this.showExpense) { if (!this.savingExpense) { this.closeEditor(); } return true; }
    // 周期规则编辑最深；管理页之下打开的账目详情由下方 showDetail 分支先关闭。
    if (this.showRecurrenceEdit) { if (!this.recurrenceEditBackHandler()) { this.showRecurrenceEdit = false; } return true; }
    if (this.showInstallmentEdit) { if (!this.installmentEditBackHandler()) { this.showInstallmentEdit = false; } return true; }
    if (this.showInstallmentDetail && !this.installmentEntryDetailOpen) {
      if (!this.installmentDetailBackHandler()) { this.closeInstallmentDetail(); }
      return true;
    }
    if (this.showDetail) { if (!this.deleting && !this.detailAttachmentBusy) { this.closeDetail(); } return true; }
    if (this.showDetailPrepaid) { if (!this.prepaidBusy) { this.prepaidBackHandler(); } return true; }
    if (this.showDetailAdjustments) { this.showDetailAdjustments = false; return true; }
    if (this.showShareManage) { this.showShareManage = false; return true; }
    if (this.showRecurrenceManage) { this.closeRecurrenceManage(); return true; }
    if (this.showInstallmentManage) { this.showInstallmentManage = false; return true; }
    if (this.showAccountDetail) { this.closeAccountDetail(); return true; }
    if (this.showSearchPage) {
      this.getUIContext().getFocusController().clearFocus(); this.showSearchPage = false; return true;
    }
    if (this.showBillDetails) { this.showBillDetails = false; return true; }
    return false;
  }

  aboutToDisappear(): void {
    this.dismissPrepaidNotice();
    this.snackBar?.dismiss();
  }

  private dismissPrepaidNotice(): void {
    if (this.prepaidNoticeTimer !== -1) { clearInterval(this.prepaidNoticeTimer); this.prepaidNoticeTimer = -1; }
    this.prepaidNoticeId = '';
  }

  private showPrepaidNotice(projectId: string): void {
    this.dismissPrepaidNotice(); this.snackBar?.dismiss();
    this.prepaidNoticeId = projectId; this.prepaidNoticeProgress = 100;
    const started = Date.now();
    this.prepaidNoticeTimer = setInterval(() => {
      this.prepaidNoticeProgress = Math.max(0, 100 * (1 - (Date.now() - started) / 5000));
      if (this.prepaidNoticeProgress <= 0) { this.dismissPrepaidNotice(); }
    }, 50);
  }

  @Builder
  private prepaidNotice() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      Stack({ alignContent: Alignment.Start }) {
        Row() {}.width('100%').height('100%').backgroundColor('#D9141414').hitTestBehavior(HitTestMode.None)
        Row() {}.width(this.prepaidNoticeProgress.toString() + '%').height('100%')
          .backgroundColor($r('app.color.xq_brand')).opacity(0.9)
          .animation({ duration: 50, curve: Curve.Linear }).hitTestBehavior(HitTestMode.None)
        Row({ space: 8 }) {
          Text($r('app.string.idx_72')).fontSize('14fp')
            .fontColor(Color.White).layoutWeight(1).maxLines(2)
          Button($r('app.string.idx_73'), { type: ButtonType.Capsule }).fontSize('14fp').height(36)
            .fontColor(Color.White).backgroundColor('#26FFFFFF').padding({ left: 10, right: 10 })
            .onClick(() => {
              const projectId = this.prepaidNoticeId;
              this.dismissPrepaidNotice(); this.prepaidProjectId = projectId; this.showPrepaid = true;
            }).id(PREPAID_NOTICE_GO_ID)
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.lucide_x1')).width(18).height(18).fillColor(Color.White).draggable(false)
          }.width(32).height(32).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText($r('app.string.idx_74')).onClick(() => { this.dismissPrepaidNotice(); })
        }.width('100%').padding({ left: 16, right: 12, top: 10, bottom: 10 })
      }.width('100%').height(72).borderRadius(20).clip(true)
        .systemMaterial(this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined)
        .shadow({ radius: 16, color: '#18000000', offsetY: 4 }).id(PREPAID_NOTICE_ID)
        .accessibilityDescription($r('app.string.idx_75'))
    } else {
      Stack({ alignContent: Alignment.Start }) {
        Row() {}.width('100%').height('100%').backgroundColor('#D9141414').hitTestBehavior(HitTestMode.None)
        Row() {}.width(this.prepaidNoticeProgress.toString() + '%').height('100%')
          .backgroundColor($r('app.color.xq_brand')).opacity(0.9)
          .animation({ duration: 50, curve: Curve.Linear }).hitTestBehavior(HitTestMode.None)
        Row({ space: 8 }) {
          Text($r('app.string.idx_72')).fontSize('14fp')
            .fontColor(Color.White).layoutWeight(1).maxLines(2)
          Button($r('app.string.idx_73'), { type: ButtonType.Capsule }).fontSize('14fp').height(36)
            .fontColor(Color.White).backgroundColor('#26FFFFFF').padding({ left: 10, right: 10 })
            .onClick(() => {
              const projectId = this.prepaidNoticeId;
              this.dismissPrepaidNotice(); this.prepaidProjectId = projectId; this.showPrepaid = true;
            }).id(PREPAID_NOTICE_GO_ID)
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.lucide_x1')).width(18).height(18).fillColor(Color.White).draggable(false)
          }.width(32).height(32).padding(0).backgroundColor(Color.Transparent)
            .accessibilityText($r('app.string.idx_74')).onClick(() => { this.dismissPrepaidNotice(); })
        }.width('100%').padding({ left: 16, right: 12, top: 10, bottom: 10 })
      }.width('100%').height(72).borderRadius(20).clip(true)
        .shadow({ radius: 16, color: '#18000000', offsetY: 4 }).id(PREPAID_NOTICE_ID)
        .accessibilityDescription($r('app.string.idx_75'))
    }
  }

  private notify(message: string): void {
    if (this.snackBar === undefined) {
      this.snackBar = new HdsSnackBar(this.getUIContext());
    }
    this.dismissPrepaidNotice();
    this.snackBar.dismiss();
    this.snackBar.show({}, { content: message }, {
      operationType: SnackBarOperationType.CLOSE_BUTTON_ONLY,
      onCloseButtonClick: () => { this.snackBar?.dismiss(); }, closeButtonAccessibilityText: $r('app.string.idx_74')
    }, { duration: 3000, pressBackCallback: () => {
      // HDS owns back dispatch while its overlay is visible; preserve the page's navigation rules.
      this.snackBar?.dismiss();
      this.onBackPress();
    } });
  }

  @Builder
  private searchGlyph() {
    Image($r('app.media.lucide_search1')).width(22).height(22).draggable(false)
      .fillColor(this.headerScrolled ? $r('app.color.xq_icon_on_primary') : $r('app.color.xq_icon_primary'))
  }

  @Builder
  private searchAction() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.materialReady && !this.forceLegacyMaterials) {
        Button({ type: ButtonType.Circle }) { this.searchGlyph() }
          .width(40).height(40).padding(0).backgroundColor(Color.Transparent)
          .systemMaterial(this.filterMaterials?.action)
          .id(SEARCH_ACTION_ID).accessibilityText(I18nText.get($r('app.string.idx_1'))).onClick(() => { this.openLedgerSearch(); })
      } else {
        Button({ type: ButtonType.Circle }) { this.searchGlyph() }
          .width(40).height(40).padding(0).backgroundColor($r('app.color.xq_app_surface_card'))
          .id(SEARCH_ACTION_ID).accessibilityText(I18nText.get($r('app.string.idx_1'))).onClick(() => { this.openLedgerSearch(); })
      }
    } else {
      Button({ type: ButtonType.Circle }) { this.searchGlyph() }
        .width(40).height(40).padding(0).backgroundColor($r('app.color.xq_app_surface_card'))
        .id(SEARCH_ACTION_ID).accessibilityText(I18nText.get($r('app.string.idx_1'))).onClick(() => { this.openLedgerSearch(); })
    }
  }

  private openLedgerSearch(pendingReimbursements: boolean = false): void {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_76'))); return; }
    if (this.loading || this.workspace === undefined || this.backupBusy) { return; }
    this.dismissPrepaidNotice(); this.snackBar?.dismiss();
    this.searchPendingReimbursements = pendingReimbursements;
    this.showSearchPage = true;
  }

  private searchCovered(): boolean {
    return this.showExpense || this.showPrepaid || this.showAccountEditor ||
      this.showInstallmentManage || this.showInstallmentDetail || this.showInstallmentEdit;
  }

  @Builder
  private bookTitle() {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 6 }) {
          BookCoverBadge({ paletteKey: this.books.find((book: LedgerBook) => book.id === this.ledger?.bookId)?.coverPalette || 'butter',
            iconKey: this.books.find((book: LedgerBook) => book.id === this.ledger?.bookId)?.coverIcon || 'lucide_notebook_text1', current: true, coverWidth: 24 })
          Text(this.preview ? $r('app.string.idx_8') : this.ledger?.bookName || $r('app.string.idx_8')).fontSize('24fp').fontWeight(FontWeight.Bold)
            .fontColor(this.headerScrolled ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_primary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 'calc(100% - 30vp)' })
        }.width('100%').justifyContent(FlexAlign.Start)
      }.id('ledger-book-selector').backgroundColor(Color.Transparent).padding(0).height(48)
        .stateEffect(false).layoutWeight(1)
      .accessibilityText(I18nText.format($r('app.string.idx_a11y_book'),
        this.ledger?.bookName || I18nText.get($r('app.string.seed_book_default'))))
      .onClick(() => { this.openBookSheet(); })
      this.navigationMonth()
      this.searchAction()
    }.width('100%').padding({ left: this.viewportWidth >= 600 ? 32 : 16, right: this.viewportWidth >= 600 ? 32 : 16 })
      .opacity(this.navigationTitleOpacity).id('ledger-title-content')
      .hitTestBehavior(this.navigationTitleOpacity > 0 ? HitTestMode.Default : HitTestMode.None)
  }

  private openMonthPicker(): void {
    if (this.loading || this.bookBusy || this.backupBusy) { return; }
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_77'))); return; }
    const year = Number((this.selectedMonth || '').split('-')[0]);
    this.monthPickerYear = year > 1900 ? Math.min(year, new Date().getFullYear()) : new Date().getFullYear();
    this.showMonthSheet = true;
  }

  private monthGridLabel(month: number): Resource {
    switch (month) {
      case 0: return $r('app.string.acctdetail_26');
      case 1: return $r('app.string.acctdetail_27');
      case 2: return $r('app.string.acctdetail_28');
      case 3: return $r('app.string.acctdetail_29');
      case 4: return $r('app.string.acctdetail_30');
      case 5: return $r('app.string.acctdetail_31');
      case 6: return $r('app.string.acctdetail_32');
      case 7: return $r('app.string.acctdetail_33');
      case 8: return $r('app.string.acctdetail_34');
      case 9: return $r('app.string.acctdetail_35');
      case 10: return $r('app.string.acctdetail_36');
      default: return $r('app.string.acctdetail_37');
    }
  }

  /** 该年份可选的最后一个月（0 基）：本年截止到本月，往年 12 个月，未来年份不可选。 */
  private lastSelectableMonth(year: number): number {
    const now = new Date();
    return year < now.getFullYear() ? 11 : year === now.getFullYear() ? now.getMonth() : -1;
  }

  private monthSelectable(year: number, month: number): boolean {
    return month >= 0 && month <= this.lastSelectableMonth(year);
  }

  private monthSelected(year: number, month: number): boolean {
    return this.selectedMonth === year.toString() + '-' + (month + 1).toString().padStart(2, '0');
  }

  private shiftMonthPickerYear(step: number): void {
    const next = this.monthPickerYear + step;
    if (next < 1900 || next > new Date().getFullYear()) { return; }
    this.monthPickerYear = next;
  }

  private applyLedgerMonth(year: number, month: number): void {
    if (!this.monthSelectable(year, month)) { return; }
    const key = year.toString() + '-' + (month + 1).toString().padStart(2, '0');
    this.showMonthSheet = false;
    if (key === this.selectedMonth || this.loading || this.bookBusy || this.backupBusy) { return; }
    this.selectedMonth = key;
    this.activeSwipeId = '';
    this.bodyScroller.scrollTo({ xOffset: 0, yOffset: 0 });
    this.loadLedger();
  }

  /** 当前账期对应的月份键，与首页初始账期一致。 */
  private currentMonthKey(): string {
    const startDay = this.workspace?.monthStartDay || this.ledger?.monthStartDay || 1;
    return MonthlyBudget.monthForDate(this.todayText(), startDay);
  }

  /** 「回到本月」仅在当前账期不是本月时出现，关闭入口始终最右。 */
  private monthSheetMenu(): HdsNavigationMenuItemOptions[] {
    const items: HdsNavigationMenuItemOptions[] = [];
    if (this.selectedMonth !== this.currentMonthKey()) {
      items.push({
        content: {
          label: $r('app.string.acctdetail_24'), type: TextStyleMode.NORMAL,
          action: (): void => {
            const now = new Date();
            this.applyLedgerMonth(now.getFullYear(), now.getMonth());
          }
        }
      });
    }
    items.push({
      content: {
        icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
        action: (): void => { this.showMonthSheet = false; }
      }
    });
    return items;
  }

  private monthSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 352, showClose: false };
    if (ApiInfo.isLightSenseApiAvailable() && this.materialReady && !this.forceLegacyMaterials &&
      this.filterMaterials !== undefined) {
      applyPopupMaterial(options, this.filterMaterials.menu);
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }

  @Builder
  private monthPickerHeader() {
    Row() {
      Row({ space: 12 }) {
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.lucide_arrow_left1')).width(18).height(18).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
        }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
          .backgroundColor(Color.Transparent)
          .enabled(this.monthPickerYear > 1900).opacity(this.monthPickerYear > 1900 ? 1 : 0.35)
          .accessibilityText($r('app.string.bill_23'))
          .onClick(() => { this.shiftMonthPickerYear(-1); })
        Text(I18nText.yearTitle(this.monthPickerYear)).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).flexShrink(1).textAlign(TextAlign.Center)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.lucide_arrow_right1')).width(18).height(18).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
        }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
          .backgroundColor(Color.Transparent)
          .enabled(this.monthPickerYear < new Date().getFullYear())
          .opacity(this.monthPickerYear < new Date().getFullYear() ? 1 : 0.35)
          .accessibilityText($r('app.string.bill_24'))
          .onClick(() => { this.shiftMonthPickerYear(1); })
      }.constraintSize({ maxWidth: 320 }).alignItems(VerticalAlign.Center)
    }.width('100%').height(40).justifyContent(FlexAlign.Center)
  }

  @Builder
  private monthPickerGrid() {
    Column({ space: 4 }) {
      ForEach([0, 1, 2, 3], (rowIndex: number) => {
        Row() {
          ForEach([0, 1, 2], (colIndex: number) => {
            Text(this.monthGridLabel(rowIndex * 3 + colIndex)).fontSize('14fp').layoutWeight(1)
              .textAlign(TextAlign.Center).height(40).borderRadius(12)
              .backgroundColor(this.monthSelected(this.monthPickerYear, rowIndex * 3 + colIndex) ?
                $r('app.color.xq_brand') : Color.Transparent)
              .fontColor(this.monthSelected(this.monthPickerYear, rowIndex * 3 + colIndex) ?
                $r('app.color.xq_font_on_primary') :
                this.monthSelectable(this.monthPickerYear, rowIndex * 3 + colIndex) ?
                  $r('app.color.xq_font_primary') : $r('app.color.xq_font_tertiary'))
              .enabled(this.monthSelectable(this.monthPickerYear, rowIndex * 3 + colIndex))
              .onClick(() => { this.applyLedgerMonth(this.monthPickerYear, rowIndex * 3 + colIndex); })
          }, (colIndex: number) => '' + colIndex)
        }.width('100%').height(44)
      }, (rowIndex: number) => '' + rowIndex)
    }.width('100%')
      .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
        .onActionEnd((event: GestureEvent) => {
          if (event.offsetX <= -28) { this.shiftMonthPickerYear(1); }
          else if (event.offsetX >= 28) { this.shiftMonthPickerYear(-1); }
        }))
  }

  @Builder
  private monthPickerSheet() {
    HdsNavigation() {
      Scroll(this.monthSheetScroller) {
        Column({ space: 12 }) {
          this.monthPickerHeader()
          this.monthPickerGrid()
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 16 }).alignItems(HorizontalAlign.Start)
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.idx_138') },
          menu: {
            value: this.monthSheetMenu()
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.monthSheetScroller])
  }

  private navigationMonthLabel(): string {
    if (this.preview) { return '2026/10'; }
    const now = new Date();
    return (this.selectedMonth || now.getFullYear().toString() + '-' +
      (now.getMonth() + 1).toString().padStart(2, '0')).replace('-', '/');
  }

  @Builder
  private navigationMonth() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 4 }) {
          Text(this.navigationMonthLabel()).fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor(this.headerScrolled ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_primary'))
            .maxLines(1)
          Image($r('app.media.lucide_chevron_down1')).width(12).height(12).draggable(false)
            .fillColor(this.headerScrolled ? $r('app.color.xq_icon_on_primary') : $r('app.color.xq_icon_primary'))
        }
      }.padding({ left: 10, right: 10 }).height(36)
        .backgroundColor(this.materialReady && !this.forceLegacyMaterials ? Color.Transparent : $r('app.color.xq_app_surface_card'))
        .systemMaterial(this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.action : undefined)
        .enabled(!this.loading && !this.bookBusy && !this.backupBusy)
        .accessibilityText(I18nText.get($r('app.string.idx_78')) + this.month()).id(MONTH_SELECTOR_ID)
        .onClick(() => { this.openMonthPicker(); })
    } else {
      Button({ type: ButtonType.Capsule }) {
        Row({ space: 4 }) {
          Text(this.navigationMonthLabel()).fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor(this.headerScrolled ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_primary'))
            .maxLines(1)
          Image($r('app.media.lucide_chevron_down1')).width(12).height(12).draggable(false)
            .fillColor(this.headerScrolled ? $r('app.color.xq_icon_on_primary') : $r('app.color.xq_icon_primary'))
        }
      }.padding({ left: 10, right: 10 }).height(36)
        .backgroundColor($r('app.color.xq_app_surface_card'))
        .enabled(!this.loading && !this.bookBusy && !this.backupBusy)
        .accessibilityText(I18nText.get($r('app.string.idx_78')) + this.month()).id(MONTH_SELECTOR_ID)
        .onClick(() => { this.openMonthPicker(); })
    }
  }

  @Builder
  private summaryFigure(income: boolean) {
    Text(this.preview ? (income ? '8,600.00' : '2,486.00') :
      this.bookAmount((income ? this.ledger?.incomeMinor : this.ledger?.expenseMinor) || '0'))
      .fontFamily('XiaoQiaoDINRegular').fontSize('12fp').fontWeight(FontWeight.Regular)
      .id(income ? 'ledger-income-total' : 'ledger-expense-total')
      .minFontSize('10fp').maxFontSize('12fp').maxLines(1).constraintSize({ maxWidth: 92 })
      .fontColor(TransactionColors.onDark(income ? 'income' : 'expense',this.transactionColorSelection))
      .accessibilityText(currencyDefinition(this.bookCode()).name + (this.preview ? (income ? '8,600.00' : '2,486.00') :
        this.bookAmount((income ? this.ledger?.incomeMinor : this.ledger?.expenseMinor) || '0')) + this.bookCode())
      .onClick(() => {
        const amount = this.preview ? (income ? '8,600.00' : '2,486.00') :
          this.bookAmount((income ? this.ledger?.incomeMinor : this.ledger?.expenseMinor) || '0');
        this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.amounttext_1'), message: `${this.bookSymbol()}${amount}`,
          buttons: [{ text: $r('app.string.amounttext_2'), color: $r('app.color.xq_font_emphasize') }] });
      })
  }

  @Builder
  private summary() {
    if (this.showLoadingSkeleton() && this.ledger === undefined) {
      LedgerLoadingSkeleton({ variant: 'summary' })
    } else {
      this.summaryCard()
    }
  }

  @Builder
  private summaryCard() {
    Column({ space: 16 }) {
      Row() {
        Text(this.budgetProgress().overBudget ? $r('app.string.idx_79') : $r('app.string.idx_80')).fontSize('12fp')
          .fontColor($r('app.color.xq_font_on_secondary'))
        Blank()
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 4 }) {
            Text() {
              Span(I18nText.get($r('app.string.idx_81')) + this.bookSymbol())
              Span(this.preview ? '3,000.00' : this.bookAmount(this.ledger?.budgetTotalMinor || DEFAULT_MONTHLY_BUDGET_MINOR))
                .fontFamily('XiaoQiaoDINRegular')
            }.fontSize('12fp').maxLines(1)
              .fontColor($r('app.color.xq_font_on_primary'))
            Image($r('app.media.lucide_pencil1')).width(12).height(12).draggable(false)
              .fillColor($r('app.color.xq_icon_on_primary'))
          }
        }.height(28).padding({ left: 10, right: 10 }).backgroundColor($r('app.color.xq_app_summary_action_fill'))
        .responseRegion({ x: 0, y: -8, width: '100%', height: 44 }).flexShrink(1)
        .id('ledger-edit-budget').accessibilityText($r('app.string.idx_82'))
        .onClick(() => { this.openBudget(); })
      }.width('100%')
      Row({ space: 12 }) {
        if (this.preview || this.ledger !== undefined) {
          Column({ space: 12 }) {
            AmountText({ currencySymbol: this.bookSymbol(), amount: this.budgetRemaining(), amountSize: 38, fractionSize: 24, bold: true, color: $r('app.color.xq_font_on_primary') })
            Text() {
              Span($r('app.string.idx_83'))
              Span(this.dailyAvailable()).fontFamily('XiaoQiaoDINRegular')
            }.fontSize('10fp').fontColor($r('app.color.xq_font_on_secondary')).width('100%')
              .maxLines(1).minFontSize('8fp').maxFontSize('10fp').id('ledger-daily-available')
          }.layoutWeight(1).alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Start)
          Stack() {
            Progress({ value: this.budgetProgress().ringValue, total: 100, type: ProgressType.Ring })
              .width(64).height(64).color($r('app.color.xq_app_summary_accent'))
              .backgroundColor($r('app.color.xq_app_summary_track')).style({ strokeWidth: 6 })
            Text() {
              if (this.budgetProgress().overBudget) {
                Span($r('app.string.idx_84'))
              } else if (this.budgetProgress().percentText.endsWith('%')) {
                Span(this.budgetProgress().percentText.slice(0, -1))
                Span('%').fontSize('9fp')
              } else {
                Span(this.budgetProgress().percentText)
              }
            }
              .fontFamily('XiaoQiaoDINMedium').fontSize('12fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_app_summary_accent'))
          }.accessibilityText(I18nText.get($r('app.string.idx_85')) + this.budgetProgress().percentText)
        } else {
          Text('—').fontSize('38fp').fontColor($r('app.color.xq_font_on_primary'))
        }
      }.width('100%').alignItems(VerticalAlign.Center).constraintSize({ minHeight: 64 })
      Row({ space: 16 }) {
        Row({ space: 6 }) {
          Image($r('app.media.lucide_arrow_down1')).width(16).height(16).fillColor(TransactionColors.onDark('income',this.transactionColorSelection)).draggable(false)
          Text($r('app.string.bill_30')).fontSize('12fp').fontColor($r('app.color.xq_font_on_secondary'))
          this.summaryFigure(true)
        }.layoutWeight(1).accessibilityText($r('app.string.idx_86'))
        Row({ space: 6 }) {
          Image($r('app.media.lucide_arrow_up1')).width(16).height(16).fillColor(TransactionColors.onDark('expense',this.transactionColorSelection)).draggable(false)
          Text($r('app.string.bill_29')).fontSize('12fp').fontColor($r('app.color.xq_font_on_secondary'))
          this.summaryFigure(false)
        }.layoutWeight(1).justifyContent(FlexAlign.End).accessibilityText($r('app.string.idx_87'))
      }.width('100%').height(20).alignItems(VerticalAlign.Center)
    }.id('ledger-summary').padding(16).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_summary'))
      .linearGradient({ angle: 122, colors: [[$r('app.color.xq_app_surface_summary'), 0],
        [$r('app.color.xq_app_summary_gradient_end'), 1]] })
  }

  private entryAccountProfile(entry: LedgerEntry, incoming: boolean = false,
    preview?: LedgerRowPreview): LedgerRowAccount | undefined {
    if (this.accountError.length > 0) { return undefined; }
    const accounts = this.accountOverview?.accounts || [];
    if (preview !== undefined) {
      const id = incoming ? preview.toAccountId : preview.accountId;
      const name = incoming ? entry.toAccount || '' : entry.account;
      if (id.length > 0) { return this.ledgerRowAccount(accounts.find((item: AccountProfile) => item.id === id)); }
      if (name.length === 0) { return undefined; }
      const style = matchImportedAccount(name).style;
      return { name: name, iconKey: style.key, iconVariant: style.variant || 'monochrome', brandColor: style.color };
    }
    const accountId = incoming ? '' : this.ledger?.entries.find((item: SavedLedgerEntry) => item.id === entry.id)?.accountId || '';
    if (accountId) { return this.ledgerRowAccount(accounts.find((item: AccountProfile) => item.id === accountId)); }
    const name = incoming ? entry.toAccount || '' : entry.account;
    if (!name || name === '不使用账户') { return undefined; }
    const matches = accounts.filter((item: AccountProfile) => item.name === name);
    return this.ledgerRowAccount(matches.length === 1 ? matches[0] : undefined);
  }

  private ledgerRowAccount(account: AccountProfile | undefined): LedgerRowAccount | undefined {
    if (account === undefined) { return undefined; }
    return { name: account.name, iconKey: account.iconKey, iconVariant: account.iconVariant, brandColor: account.brandColor };
  }

  @Builder
  private entryAccountAvatar(profile: LedgerRowAccount, transfer: boolean = false) {
    Row({ space: 3 }) {
      AccountAvatar({ iconKey: profile.iconKey, brandColor: profile.brandColor,
        iconVariant: profile.iconVariant, diameter: 14 }).flexShrink(0)
      Text(profile.name).fontSize('10fp').fontColor($r('app.color.xq_font_secondary'))
        .constraintSize({ maxWidth: transfer ? 33 : 98 })
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
    }.constraintSize({ maxWidth: transfer ? 50 : 115 }).flexShrink(1).accessibilityText(profile.name)
  }

  @Builder
  private entryAccountIcons(entry: LedgerEntry, preview?: LedgerRowPreview) {
    if (this.entryAccountProfile(entry, false, preview) !== undefined || (entry.transfer && this.entryAccountProfile(entry, true, preview) !== undefined)) {
      Row({ space: 3 }) {
        if (this.entryAccountProfile(entry, false, preview) !== undefined) { this.entryAccountAvatar(this.entryAccountProfile(entry, false, preview)!, entry.transfer === true) }
        if (entry.transfer && this.entryAccountProfile(entry, true, preview) !== undefined) {
          if (this.entryAccountProfile(entry, false, preview) !== undefined) {
            Image($r('app.media.lucide_arrow_right1')).width(8).height(8).fillColor($r('app.color.xq_icon_tertiary')).flexShrink(0).draggable(false)
          }
          this.entryAccountAvatar(this.entryAccountProfile(entry, true, preview)!, true)
        }
      }.height(20).constraintSize({ maxWidth: 128 }).padding({ left: 3, right: 6, top: 3, bottom: 3 })
        .borderRadius(10).backgroundColor($r('app.color.xq_ledger_account_capsule_background'))
        .clip(true)
        .justifyContent(FlexAlign.End).margin({ top: 3 })
        .accessibilityText(entry.transfer ? I18nText.get($r('app.string.idx_88')) + entry.account + I18nText.get($r('app.string.idx_89')) + (entry.toAccount || '') : I18nText.get($r('app.string.idx_90')) + entry.account)
        .id('ledger-entry-account-icons-' + entry.id)
    }
  }

  private entryAmountHasDetails(entry: LedgerEntry, preview?: LedgerRowPreview): boolean {
    return (!entry.transfer && entry.fx !== undefined && entry.fx.currencyId !== this.bookCode()) ||
      (entry.transfer === true && BigInt(entry.transferFeeMinor || '0') > BigInt(0)) ||
      (!entry.income && BigInt(entry.discountMinor) > BigInt(0)) ||
      this.entryAccountProfile(entry, false, preview) !== undefined ||
      (entry.transfer === true && this.entryAccountProfile(entry, true, preview) !== undefined);
  }

  @Builder
  private entryAmount(entry: LedgerEntry, pageKind: LedgerKind, preview?: LedgerRowPreview) {
    Column({ space: 3 }) {
      AmountText({ currencySymbol: entry.fx !== undefined && !(entry.transfer && pageKind === LedgerKind.Expense) ? currencyDefinition(entry.fx.currencyId).symbol : currencyDefinition(preview?.sourceCurrency || this.bookCode()).symbol,
        amount: entry.fx !== undefined && !(entry.transfer && pageKind === LedgerKind.Expense) ? Money.fromMinorText(entry.transfer ? entry.minor : entry.fx.paidMinor, currencyUnit(entry.fx.currencyId)).toDecimalString() : displayAmount(entry.recoveryKind ? (-BigInt(entry.minor)).toString() : entry.transfer && pageKind === LedgerKind.Expense ? (entry.expenseMinor || '0') : entry.minor, currencyUnit(preview?.sourceCurrency || this.bookCode())), amountSize: 16, bold: true, currencyBottom: 0,
        sign: entry.prepaidId ? (entry.prepaidKind==='refund' ? '+' : '−') : entry.recoveryKind ? '+' : entry.transfer && pageKind !== LedgerKind.Expense ? '' : entry.income ? '+' : '−',
        onOpen: () => { if (preview === undefined) { this.openDetail(entry.id); } },
        color: this.transactionColor(entry.prepaidId ? (entry.prepaidKind === 'refund' ? 'income' : 'transfer') : entry.recoveryKind ? 'income' : entry.transfer && pageKind !== LedgerKind.Expense ? 'transfer' : entry.income ? 'income' : 'expense') })
      if (!entry.transfer && entry.fx !== undefined && entry.fx.currencyId !== this.bookCode()) {
        Text('≈ ' + this.bookSymbol() + this.bookAmount(entry.recoveryKind ? (-BigInt(entry.minor)).toString() : entry.minor)).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
      }
      if (entry.transfer && BigInt(entry.transferFeeMinor || '0') > BigInt(0)) {
        Text(pageKind === LedgerKind.Expense ? I18nText.get($r('app.string.idx_91')) + this.bookAmount(entry.minor) : I18nText.get($r('app.string.idx_92')) + Money.fromMinorText(entry.transferFeeMinor || '0',currencyUnit(entry.fx?.currencyId || 'CNY')).toDecimalString() + ' ' + (entry.fx?.currencyId || 'CNY')).fontSize('12fp')
          .fontColor(this.transactionColor(pageKind === LedgerKind.Expense ? 'transfer' : 'expense')).maxLines(1).id(`ledger-transfer-fee-${entry.id}`)
      }
      if (!entry.income && BigInt(entry.discountMinor) > BigInt(0)) {
        Row({ space: 6 }) {
          Text(currencyDefinition(entry.fx?.currencyId || 'CNY').symbol + Money.fromMinorText(entry.grossMinor,currencyUnit(entry.fx?.currencyId || 'CNY')).toDecimalString()).fontFamily('XiaoQiaoDINRegular').fontSize('12fp')
            .fontColor($r('app.color.xq_font_tertiary')).decoration({ type: TextDecorationType.LineThrough })
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1).id(`ledger-original-${entry.id}`)
          Text() {
            Span($r('app.string.detail_15'))
            Span(Money.fromMinorText(entry.discountMinor,currencyUnit(entry.fx?.currencyId || 'CNY')).toDecimalString()).fontFamily('XiaoQiaoDINRegular')
          }.fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1).id(`ledger-discount-value-${entry.id}`)
        }.justifyContent(FlexAlign.End).id(`ledger-discount-${entry.id}`)
      }
      this.entryAccountIcons(entry, preview)
    }.alignItems(HorizontalAlign.End).padding({ top: 8, bottom: 8, right: 16 })
      .constraintSize({ maxWidth: 160 })
      .alignSelf(this.entryAmountHasDetails(entry, preview) ? ItemAlign.Start : ItemAlign.Center)

  }

  private entrySubtitle(entry: LedgerEntry, preview?: LedgerRowPreview): string {
    const rawNote = preview?.note ?? this.ledger?.entries.find((item: SavedLedgerEntry) => item.id === entry.id)?.note ?? '';
    const note = rawNote.trim().replace(/\s+/g, ' ');
    return entry.time + (note ? ' ' + note : '');
  }

  private entryCategoryTitle(entry: LedgerEntry): string {
    if (entry.recoveryKind) { return entry.recoveryKind === 'refund' ? I18nText.get($r('app.string.recovery_4')) : I18nText.get($r('app.string.recovery_25')); }
    return entry.category;
  }

  @Builder
  private categoryBadge(entry: LedgerEntry) {
    Row() {
      CategoryIconBadge({ icon: entry.icon, badgeSize: 48, glyphSize: 28, glyphId: `ledger-category-glyph-${entry.id}` })
        .id(`ledger-category-disc-${entry.id}`)
    }.width(68).height(48).padding({ left: 12, right: 8 })
  }

  @Builder
  private entryContent(entry: LedgerEntry, preview?: LedgerRowPreview) {
    Row({ space: 0 }) {
      this.categoryBadge(entry)
      Column({ space: 4 }) {
        Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center }) {
          Text(this.entryCategoryTitle(entry)).fontSize('16fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: '100%' })
            .margin({ right: (entry.recoveryBadges?.length || entry.featureBadges?.length) ? 6 : 0 })
            .id('ledger-entry-title-' + entry.id)
          ForEach(entry.recoveryBadges || [], (label: string) => {
            Text(label).fontSize('10fp').fontWeight(FontWeight.Medium)
              .fontColor(label === '待报销' ? $r('app.color.xq_font_emphasize') :
                label.startsWith('部分') ? $r('app.color.xq_font_secondary') : this.transactionColor('income'))
              .backgroundColor($r('app.color.xq_ledger_status_badge_background')).borderRadius(4)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 }).margin({ right: 4, top: 2, bottom: 2 })
              .maxLines(1).accessibilityText(label).id('ledger-recovery-badge-' + entry.id + '-' + label)
          }, (label: string) => label)
          ForEach(entry.featureBadges || [], (label: string) => {
            Text(label).fontSize('10fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_secondary'))
              .border({ width: 1, color: $r('app.color.xq_comp_divider') }).borderRadius(4)
              .padding({ left: 4, right: 4, top: 1, bottom: 1 }).margin({ right: 4, top: 2, bottom: 2 })
              .maxLines(1).accessibilityText(label).id('ledger-feature-badge-' + entry.id + '-' + label)
          }, (label: string) => label)
        }.width('100%')
        Text(this.entrySubtitle(entry, preview)).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
          .width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).id(`ledger-entry-subtitle-${entry.id}`)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start).justifyContent(FlexAlign.Center)
        .constraintSize({ minHeight: 48 }).padding({ left: 4 })
    }.layoutWeight(1).padding({ top: 8, bottom: 8 })
      .alignItems(VerticalAlign.Center)
  }

  private entryImages(entry: LedgerEntry): LedgerAttachmentDraft[] {
    if (this.workspace === undefined) { return []; }
    return this.ledger?.entries.find((item: SavedLedgerEntry) => item.id === entry.id)?.attachments || [];
  }

  @Builder
  private entryThumbnails(entry: LedgerEntry) {
    if (this.entryImages(entry).length > 0) {
      Scroll() {
        Row({ space: 6 }) {
          ForEach(this.entryImages(entry), (attachment: LedgerAttachmentDraft) => {
            Stack() {
              if (attachment.mimeType === 'application/pdf') {
                Image($r('app.media.attachment_pdf_icon')).width(36).height(36).draggable(false)
              } else if (this.failedThumbnailPaths.includes(attachment.relativePath)) {
                Image($r('app.media.lucide_image_off1')).width(20).height(20).draggable(false)
                  .fillColor($r('app.color.xq_icon_tertiary'))
              } else {
                Image('file://' + this.workspace!.backup.resources.root + '/' + attachment.relativePath).draggable(false)
                  .width(52).height(52).objectFit(ImageFit.Cover)
                  .onError(() => {
                    if (!this.failedThumbnailPaths.includes(attachment.relativePath)) {
                      this.failedThumbnailPaths = [...this.failedThumbnailPaths, attachment.relativePath];
                    }
                  })
              }
            }.width(52).height(52).borderRadius(8).clip(true)
              .backgroundColor($r('app.color.xq_ledger_account_capsule_background'))
              .accessibilityText(attachment.mimeType === 'application/pdf' ?
                $r('app.string.attachment_pdf_tile') : $r('app.string.idx_93'))
              .id('ledger-thumbnail-' + entry.id + '-' + attachment.sha256)
          }, (attachment: LedgerAttachmentDraft) => attachment.sha256)
        }
      }.align(Alignment.TopStart).scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Off)
        .width('100%').height(52).margin({ top: 2, bottom: 8 })
    }
  }

  @Builder
  private ledgerRow(entry: LedgerEntry, pageKind: LedgerKind, preview?: LedgerRowPreview) {
    Column() {
      Row({ space: 8 }) {
        this.entryContent(entry, preview)
        this.entryAmount(entry, pageKind, preview)
      }.width('100%').alignItems(VerticalAlign.Top)
      if (preview === undefined && this.entryImages(entry).length > 0) {
        Row() { this.entryThumbnails(entry) }.width('100%').padding({ left: 72, right: 8 })
      }
    }.width('100%').borderRadius(16)
      .backgroundColor($r('app.color.xq_comp_common_contrary'))
      .id(entry.id).onClick(() => { if (preview === undefined) { this.openDetail(entry.id); } })
  }

  @Builder
  private emptyState(filtered: boolean) {
    Column({ space: 12 }) {
      MascotIllustration({ artwork: filtered ? $r('app.media.mascot_search_empty') :
        $r('app.media.mascot_ledger_empty'), displayWidth: 160 }).id('ledger-empty-illustration')
      Column({ space: 6 }) {
        Text(filtered ? $r('app.string.idx_94') : $r('app.string.idx_95'))
          .fontSize('16fp').fontWeight(FontWeight.Regular).lineHeight('22fp')
          .fontColor($r('app.color.xq_font_secondary')).textAlign(TextAlign.Center).width('100%')
        Text(filtered ? $r('app.string.idx_96') : $r('app.string.idx_97'))
          .fontSize('12fp').fontWeight(FontWeight.Regular).lineHeight('18fp')
          .fontColor($r('app.color.xq_font_tertiary')).textAlign(TextAlign.Center).width('100%')
      }.width('100%')
      if (!filtered) {
        Button($r('app.string.idx_98'), { type: ButtonType.Capsule }).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
          .constraintSize({ minHeight: 40 }).padding({ top: 8, bottom: 8, left: 24, right: 24 }).margin({ top: 12 })
          .enabled(!this.loading)
          .onClick(() => { this.openExpense(); })
      }
    }.width('100%').padding({ top: 24, bottom: 24, left: 16, right: 16 })
  }

  @Builder
  private filterGlyph() {
    Image($r('app.media.lucide_funnel1')).width(22).height(22).draggable(false)
      .fillColor(this.account.length > 0 || this.selectedTagIds.length > 0 ?
        $r('app.color.xq_icon_emphasize') : $r('app.color.xq_icon_primary'))
      .opacity(0.7).id('ledger-filter-glyph')
  }

  @Builder
  private filterSuffix() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.materialReady && !this.forceLegacyMaterials) {
        Button({ type: ButtonType.Circle }) { this.filterGlyph() }
          .width(40).height(40).padding(0).backgroundColor(Color.Transparent)
          .systemMaterial(this.filterMaterials?.action).id(FILTER_ACTION_ID)
          .accessibilityText(this.account.length > 0 || this.selectedTagIds.length > 0 ? $r('app.string.idx_99') : $r('app.string.idx_100'))
          .onClick(() => { this.openAccountFilter(); })
      } else {
        Button({ type: ButtonType.Circle }) { this.filterGlyph() }
          .width(40).height(40).padding(0).backgroundColor($r('app.color.xq_app_surface_card'))
          .id(FILTER_ACTION_ID)
          .accessibilityText(this.account.length > 0 || this.selectedTagIds.length > 0 ? $r('app.string.idx_99') : $r('app.string.idx_100'))
          .onClick(() => { this.openAccountFilter(); })
      }
    } else {
      Button({ type: ButtonType.Circle }) { this.filterGlyph() }
        .width(40).height(40).padding(0).backgroundColor($r('app.color.xq_app_surface_card'))
        .id(FILTER_ACTION_ID)
        .accessibilityText(this.account.length > 0 || this.selectedTagIds.length > 0 ? $r('app.string.idx_99') : $r('app.string.idx_100'))
        .onClick(() => { this.openAccountFilter(); })
    }
  }

  private openAccountFilter(): void {
    this.pendingAccount = this.account;
    this.pendingTagIds = this.selectedTagIds.slice();
    this.selectionKind = 1;
    this.showSelection = true;
  }

  private togglePendingTag(id: string): void {
    this.pendingTagIds = this.pendingTagIds.includes(id) ?
      this.pendingTagIds.filter((value: string) => value !== id) : [...this.pendingTagIds, id];
  }

  private selectKind(selected: number[]): void {
    if (selected.length !== 1) { return; }
    const next = selected[0] === 1 ? LedgerKind.Expense : selected[0] === 2 ? LedgerKind.Income : LedgerKind.All;
    if (next === this.kind) { return; }
    this.activeSwipeId = '';
    this.kindSlideDirection = next > this.kind ? 1 : -1;
    this.kindReveal = 0;
    this.kind = next;
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.kindReveal = 1;
    });
  }

  @Builder
  private filterChips() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      ChipGroup({
        items: [{ label: { text: I18nText.get($r('app.string.bill_25')) }, allowClose: false }, { label: { text: I18nText.get($r('app.string.bill_29')) }, allowClose: false },
          { label: { text: I18nText.get($r('app.string.bill_30')) }, allowClose: false }],
        multiple: false, selectedIndexes: [this.kind],
        itemStyle: { size: ChipSize.NORMAL, backgroundColor: $r('app.color.xq_app_filter_unselected'),
          fontColor: $r('app.color.xq_font_primary'), selectedBackgroundColor: $r('app.color.xq_brand'),
          selectedFontColor: $r('app.color.xq_font_on_primary') },
        backgroundSystemMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.chip : undefined,
        chipGroupSpace: { startSpace: 0, endSpace: 0, itemSpace: 8 },
        chipGroupPadding: { top: 4, bottom: 4 },
        onChange: (selected: number[]) => { this.selectKind(selected); }
      }).id(FILTER_CHIPS_ID).width('100%')
    } else {
      ChipGroup({
        items: [
          { label: { text: I18nText.get($r('app.string.bill_25')) }, allowClose: false },
          { label: { text: I18nText.get($r('app.string.bill_29')) }, allowClose: false },
          { label: { text: I18nText.get($r('app.string.bill_30')) }, allowClose: false }
        ],
        multiple: false,
        selectedIndexes: [this.kind],
        itemStyle: {
          size: ChipSize.NORMAL,
          backgroundColor: $r('app.color.xq_app_filter_unselected'),
          fontColor: $r('app.color.xq_font_primary'),
          selectedBackgroundColor: $r('app.color.xq_brand'),
          selectedFontColor: $r('app.color.xq_font_on_primary')
        },
        chipGroupSpace: { startSpace: 0, endSpace: 0, itemSpace: 8 },
        chipGroupPadding: { top: 4, bottom: 4 },
        onChange: (selected: number[]) => {
          this.selectKind(selected);
        }
      }).id(FILTER_CHIPS_ID).width('100%')
    }
  }

  @Builder
  private filterSurface() {
    Row({ space: 12 }) {
      Column() { this.filterChips() }.layoutWeight(1)
      this.filterSuffix()
    }.width('100%').height(this.filterHeight).alignItems(VerticalAlign.Center)
      .padding({ bottom: this.filtersInNavigation ? 0 : 8 })
      .id(this.materialReady && !this.forceLegacyMaterials ? 'ledger-filter-surface-native' : 'ledger-filter-surface-legacy')
  }

  @Builder
  private filterRow() {
    Row({ space: 0 }) {
      if (this.viewportWidth >= 720) { Blank().width(344) }
      Column() { this.filterSurface() }.layoutWeight(1)
    }.width('100%')
  }

  @Builder
  private navigationFilters() {
    Column() { this.filterSurface() }.width('100%').height(56).justifyContent(FlexAlign.Center)
      .padding({ left: this.viewportWidth >= 600 ? 32 : 16, right: this.viewportWidth >= 600 ? 32 : 16 })
      .translate({ y: this.navigationFilterOffset })
      .id('ledger-navigation-filters')
  }

  @Builder
  private navigationTitle() {
    Row() {
      if (this.filtersInNavigation) { this.navigationFilters() } else { this.bookTitle() }
    }.width('100%').height(56).clip(false).id('ledger-navigation-title')
  }

  private updateFilterPlacement(): void {
    const offset = this.bodyScroller.currentOffset().yOffset;
    const scrolled = offset > 0;
    if (this.headerScrolled !== scrolled) { this.headerScrolled = scrolled; }
    // The first ListItem is before the filter placeholder. Do not use the moving toolbar's bounds.
    const handoff = navigationHandoff(offset, this.filterStartOffset, 56);
    this.navigationTitleOpacity = handoff.titleOpacity;
    this.navigationFilterOffset = handoff.filterOffset;
    if (handoff.inNavigation !== this.filtersInNavigation) { this.filtersInNavigation = handoff.inNavigation; }
  }

  @Builder
  private dailyFigure(date: string, income: boolean, incomeMinor: string, expenseMinor: string) {
    Text() {
      Span(income ? $r('app.string.bill_36') : $r('app.string.idx_101')).fontColor(this.transactionColor(income ? 'income' : 'expense'))
      Span(this.bookAmount(income ? incomeMinor : expenseMinor)).fontFamily('XiaoQiaoDINRegular')
    }.fontSize('12fp').fontColor(this.transactionColor(income ? 'income' : 'expense')).maxLines(1)
      .minFontSize('10fp').maxFontSize('12fp').textAlign(TextAlign.End).flexShrink(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis }).id(`ledger-day-${income ? 'income' : 'expense'}-${date}`)
  }

  @Builder
  private dateHeader(date: string, incomeMinor: string, expenseMinor: string) {
    Row({ space: 12 }) {
      Column({ space: 2 }) {
        if (isToday(date)) {
          Text($r('app.string.idx_102')).fontSize('16fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
        }
        Text(I18nText.ledgerDayTitle(date))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      }.alignItems(HorizontalAlign.Start)
      Blank()
      if (isToday(date)) {
        Column({ space: 2 }) {
          this.dailyFigure(date, true, incomeMinor, expenseMinor)
          this.dailyFigure(date, false, incomeMinor, expenseMinor)
        }.alignItems(HorizontalAlign.End).constraintSize({ maxWidth: '75%' })
      } else {
        Row({ space: '16.8fp' }) {
          this.dailyFigure(date, true, incomeMinor, expenseMinor)
          this.dailyFigure(date, false, incomeMinor, expenseMinor)
        }.constraintSize({ maxWidth: '75%' })
      }
    }.width('100%').padding({ top: 16, left: 12, right: 12 })
      .alignItems(VerticalAlign.Center).id(`ledger-day-${date}`)
  }

  @Builder
  private filterSummaryHints() {
    if (this.account.length > 0) {
      Text(I18nText.format($r('app.string.idx_account_line'), this.account)).fontSize('12fp').fontColor($r('app.color.xq_font_emphasize')).width('100%')
    }
    if (this.selectedTagIds.length > 0) {
      Text(I18nText.get($r('app.string.idx_103')) + this.selectedTagIds.map((id: string) =>
        '#' + (this.ledger?.tags.find((tag: TagChoice) => tag.id === id)?.name || I18nText.get($r('app.string.idx_104')))).join('  '))
        .fontSize('12fp').fontColor($r('app.color.xq_font_emphasize')).width('100%')
    }
  }

  /** 常驻账目行：切换筛选只改可见性/日期头/分隔线，不重建行组件。 */
  @Builder
  private recordRowItem(row: LedgerRecordRow) {
    Column({ space: 0 }) {
      if (this.rowView(row).head) {
        Column() { this.dateHeader(row.date, this.rowView(row).incomeMinor, this.rowView(row).expenseMinor) }
          .width('100%').margin({ top: this.rowView(row).headTop, bottom: 12 })
      }
      if (this.rowView(row).divider) {
        Row() {
          Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
        }.height(8).width('100%').padding({ left: 72, right: 12 })
          .id('ledger-entry-divider-' + row.entry.id)
      }
      LedgerSwipeActions({ entryId: row.entry.id, activeId: this.activeSwipeId, busy: this.deleting,
        editable: !this.preview, prepaid: !!row.entry.prepaidId,
        onPrepaidAction: (action: string) => { this.openPrepaidAction(row.entry, action); },
        onEdit: () => { this.openDetail(row.entry.id, true); },
        menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
        content: () => { this.ledgerRow(row.entry, this.kind); }, onDelete: () => {
          this.confirmDelete({ id: row.entry.id, category: row.entry.recoveryKind ? (row.entry.recoveryKind === 'refund' ? I18nText.get($r('app.string.recovery_4')) : I18nText.get($r('app.string.recovery_25'))) : row.entry.category, minor: row.entry.recoveryKind ? (-BigInt(row.entry.minor)).toString() : row.entry.minor });
        } }).width('100%')
    }.width('100%').visibility(this.rowView(row).visible ? Visibility.Visible : Visibility.None)
  }

  @Builder
  private records() {
    Column({ space: 12 }) {
      this.filterSummaryHints()
      if (this.showLoadingSkeleton()) {
        LedgerLoadingSkeleton()
      } else if (!this.preview && this.loadError.length > 0) {
        Text(this.loadError).fontSize('14fp').fontColor($r('app.color.xq_warning')).padding(16)
        Button(this.upgradeRequired ? $r('app.string.idx_106') : $r('app.string.idx_107'))
          .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
          .onClick(() => {
            if (this.upgradeRequired) { this.confirmDatabaseUpgrade(); } else { this.loadLedger(); }
          }).id('ledger-upgrade-or-retry')
      } else if (this.visibleRecordCount() === 0) {
        if (this.preview || this.kind !== LedgerKind.All || this.keyword.length > 0 || this.account.length > 0 ||
          this.selectedTagIds.length > 0) {
          this.emptyState(true)
        } else {
          this.emptyState(false)
        }
      } else {
        Column({ space: 0 }) {
          ForEach(this.recordSource.list().slice(), (row: LedgerRecordRow) => {
            this.recordRowItem(row)
          }, (row: LedgerRecordRow) => row.entry.transfer ? row.id + ':' + this.kind : row.id)
          Text($r('app.string.bill_40')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
            .width('100%').textAlign(TextAlign.Center).padding({ top: 24, bottom: 16 })
        }.width('100%')
      }
    }.width('100%')
      .opacity(this.kindReveal)
      .translate({ x: (1 - this.kindReveal) * 28 * this.kindSlideDirection })
      // Fill the remaining viewport so a shorter filter result cannot clamp the list above the docking threshold.
      // Include the 56vp handoff travel so empty results can retain the fully docked position.
      .constraintSize({ minHeight: Math.max(0, this.bodyViewportHeight - this.filterHeight - 112 + 56 + 2) })
  }

  @Builder
  private prepaidEntry() {
    if (!this.preview && this.prepaidCount > 0 && !this.upgradeRequired) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 10 }) {
          CategoryIconBadge({ icon: $r('app.media.colorful_icon00350'), badgeSize: 32, glyphSize: 24 })
          Text($r('app.string.prepaid_91')).fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).maxLines(1).layoutWeight(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.prepaidCount.toString() + I18nText.get($r('app.string.bill_32'))).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).flexShrink(0)
          if (this.pendingPrepaidCount > 0) {
            Text(I18nText.get($r('app.string.idx_108')) + this.pendingPrepaidCount.toString()).fontSize('11fp')
              .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
              .padding({ left: 8, right: 8, top: 4, bottom: 4 }).borderRadius(8).flexShrink(0)
          }
          Image($r('app.media.lucide_chevron_right1')).width(14).height(14).draggable(false)
            .fillColor($r('app.color.xq_icon_tertiary')).flexShrink(0)
        }.width('100%')
      }.width('100%').height(52).padding({ left: 14, right: 14 }).borderRadius(16)
        .backgroundColor($r('app.color.xq_ledger_prepaid_entry_background')).margin({ top: 12 })
        .enabled(!this.loading).id('ledger-prepaid-entry')
        .onClick(() => { this.prepaidProjectId = ''; this.showPrepaid = true; })
    }
  }

  @Builder
  private overview() {
    List({ scroller: this.bodyScroller }) {
      ListItem() {
        Column({ space: 0 }) {
          if (this.cycleLabel()) {
            // Card-adjacent captions use an 8 vp inset from the card's outer edge.
            Text(this.cycleLabel()).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
              .width('100%').padding({ left: 8, right: 8 }).margin({ bottom: 8 })
          }
          if (this.viewportWidth < 720 && !this.upgradeRequired) { this.summary(); this.prepaidEntry(); }
        }.width('100%').padding({ top: 12, bottom: 24 })
          .onAreaChange((_previous: Area, current: Area) => {
            this.filterStartOffset = Number(current.height);
            this.updateFilterPlacement();
          })
      }
      ListItem() {
        Column() {
          if (!this.filtersInNavigation) { this.filterRow() }
        }.width('100%').height(this.filterHeight).id('ledger-filter-placeholder')
      }
      ListItemGroup() {
        ListItem() {
          if (this.viewportWidth >= 720) {
            Row({ space: 24 }) {
              Column() { if (!this.upgradeRequired) { this.summary(); this.prepaidEntry(); } }.width(320).alignSelf(ItemAlign.Start)
              Column() { this.records() }.layoutWeight(1)
            }.width('100%').alignItems(VerticalAlign.Top)
          } else {
            this.records()
          }
        }
      }.width('100%')
    }.id('ledger-scroll').width('100%').height('100%').constraintSize({ maxWidth: 1040 })
      // HDS keeps the initial content below its title safe area; scrolling may paint behind it.
      .clip(false).cachedCount(3, true)
      .padding({ left: this.viewportWidth >= 600 ? 32 : 16, right: this.viewportWidth >= 600 ? 32 : 16 })
      .listDirection(Axis.Vertical).enableScrollInteraction(true)
      // HDS title-bar component safe area supplies the top inset.
      .contentEndOffset(112)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .onAreaChange((_previous: Area, current: Area) => {
        const height = Number(current.height);
        if (height > 0 && height !== this.bodyViewportHeight) { this.bodyViewportHeight = height; }
      })
      .onDidScroll(() => { this.updateFilterPlacement(); })
      .scrollBar(BarState.Off).align(Alignment.Top)
  }

  @Builder
  private tabItem(index: number) {
    if (index === 2) {
      Button({ type: ButtonType.Circle }) {
        Image(this.tabIcons[index]).width(28).height(28).fillColor(Color.White).draggable(false)
      }.width(52).height(52).accessibilityText($r('app.string.idx_3'))
        .linearGradient({ angle: 110, colors: [[$r('app.color.xq_app_gradient_start'), 0],
          [$r('app.color.xq_app_gradient_end'), 1]] })
        .id('ledger-add-expense').onClick(() => { this.openExpense(); })
    } else {
      Column({ space: 4 }) {
        Image(index === this.selectedTab ? this.selectedTabIcons[index] : this.tabIcons[index]).width(26).height(26).draggable(false)
        Text(this.labels[index]).fontSize('10fp')
          .fontColor(index === this.selectedTab ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_secondary'))
      }.id(`ledger-tab-${index}`).height(56).width('100%').justifyContent(FlexAlign.Center)
    }
  }

  private selectionSheetOptions(): SheetOptions {
    const bookHeight: number | SheetSize = this.bookEditing ? SheetSize.LARGE : Math.min(620, 340 + Math.max(0, this.books.length - 1) * (this.bookManagement ? 112 : 68));
    const options: SheetOptions = {
      height: this.selectionKind === 0 ? bookHeight : this.selectionKind === 2 ? 360 : 600,
      showClose: false,
      keyboardAvoidMode: this.selectionKind === 2 ? SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE : SheetKeyboardAvoidMode.TRANSLATE_AND_SCROLL
    };
    if (this.selectionKind === 0) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        if (this.materialReady && !this.forceLegacyMaterials && this.bookSelectionMaterial !== undefined) { applyPopupMaterial(options, this.bookSelectionMaterial); }
        else { options.backgroundColor = $r('app.color.xq_app_surface_page'); }
      } else {
        options.backgroundColor = $r('app.color.xq_app_surface_page');
      }
    } else if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.materialReady && !this.forceLegacyMaterials && this.filterMaterials !== undefined) {
        applyPopupMaterial(options, this.filterMaterials.menu);
      } else {
        options.backgroundColor = $r('app.color.xq_app_surface_card');
      }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  @Builder
  private bookContextMenu(book: LedgerBook) {
    Menu() {
      MenuItem({ content: $r('app.string.idx_109') }).enabled(!this.bookBusy && !this.preview && !this.bookEditing)
        .id('ledger-book-edit-' + book.id).onClick(() => { this.beginEditBook(book); })
      MenuItem({ content: book.archived ? $r('app.string.acctedit_35') : $r('app.string.idx_110') }).enabled(!this.bookBusy && !this.preview && !this.bookEditing)
        .id('ledger-book-archive-' + book.id).onClick(() => { this.archiveBook(book); })
      if (book.archived && this.bookManagement) {
        MenuItem({ content: $r('app.string.idx_24') }).contentFontColor($r('app.color.xq_warning')).enabled(!this.bookBusy && !this.preview && !this.bookEditing)
          .id('ledger-book-delete-' + book.id).onClick(() => { this.deleteBook(book); })
      }
    }
  }

  @Builder
  private bookRow(book: LedgerBook) {
    Column({ space: 12 }) {
      Row({ space: 16 }) {
      BookCoverBadge({ paletteKey: book.coverPalette || 'butter', iconKey: book.coverIcon || 'lucide_notebook_text1',
        current: !book.archived && book.id === this.ledger?.bookId, coverWidth: book.archived ? 36 : 46 }).opacity(book.archived ? 0.65 : 1)
      Column({ space: 6 }) {
        Text(SeedNames.book(book.id, book.name)).fontSize(book.archived ? '14fp' : '16fp').fontWeight(FontWeight.Medium).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(book.archived ? $r('app.color.xq_font_secondary') : $r('app.color.xq_font_primary')).width('100%')
        Text(I18nText.get($r('app.string.idx_111')) + (book.entryCount || '0') + I18nText.get($r('app.string.idx_112'))).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (book.archived) {
        Text($r('app.string.accounts_3')).fontSize('10fp').fontColor($r('app.color.xq_font_secondary'))
          .padding({ left: 6, right: 6, top: 3, bottom: 3 }).borderRadius(6).backgroundColor($r('app.color.xq_app_surface_card'))
      }
      if (!book.archived && this.ledger?.bookId === book.id) {
        Image($r('app.media.lucide_check1')).width(22).height(22).draggable(false)
          .fillColor($r('app.color.xq_font_emphasize')).accessibilityText($r('app.string.stat_8'))
      }
      }.width('100%')
      if (this.bookManagement) {
        Row({ space: 8 }) {
          Blank()
          Button($r('app.string.catmgmt_33'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
            .fontColor($r('app.color.xq_font_emphasize')).backgroundColor(book.archived ? $r('app.color.xq_app_surface_card') : $r('app.color.xq_app_surface_keyboard'))
            .enabled(!this.bookBusy && !this.preview && !this.bookEditing).id('ledger-book-edit-button-' + book.id)
            .onClick(() => { this.beginEditBook(book); })
          Button(book.archived ? $r('app.string.acctedit_35') : $r('app.string.nature_10'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).backgroundColor(book.archived ? $r('app.color.xq_app_surface_card') : $r('app.color.xq_app_surface_keyboard'))
            .enabled(!this.bookBusy && !this.preview && !this.bookEditing).id('ledger-book-archive-button-' + book.id)
            .onClick(() => { this.archiveBook(book); })
          if (book.archived) {
            Button($r('app.string.catmgmt_13'), { type: ButtonType.Capsule, stateEffect: false }).height(32).fontSize('12fp')
              .fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_card'))
              .enabled(!this.bookBusy && !this.preview && !this.bookEditing).id('ledger-book-delete-button-' + book.id)
              .onClick(() => { this.deleteBook(book); })
          }
        }.width('100%')
      }
    }.width('100%').padding(this.bookManagement ? 16 : 12).borderRadius(this.bookManagement ? 16 : 14).backgroundColor(book.archived ? $r('app.color.xq_app_surface_keyboard') : this.bookManagement ? $r('app.color.xq_app_surface_card') : $r('app.color.xq_exchange_currency_card_background'))
      .id('ledger-book-row-' + book.id)
      .onClick(() => { if (!book.archived && !this.bookEditing) { this.switchBook(book); } })
      .bindContextMenu(() => { this.bookContextMenu(book); }, ResponseType.LongPress, this.bookContextMenuOptions())
  }

  @Builder
  private bookEditorForm() {
    Column({ space: 20 }) {
      Column({ space: 8 }) {
        Text($r('app.string.idx_113')).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
        TextInput({ text: this.bookName, placeholder: $r('app.string.idx_114') }).height(48).fontSize('14fp').placeholderFont({ size: '14fp' })
          .maxLength(40).fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary'))
          .caretColor($r('app.color.xq_brand')).backgroundColor($r('app.color.xq_app_surface_card'))
          .padding({ left: 14, right: 14 })
          .border({ width: 1, color: this.bookNameFocused ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .enabled(!this.bookBusy).id('ledger-book-name').onChange((value: string) => { this.bookName = value; this.bookError = ''; })
          .onFocus(() => { this.bookNameFocused = true; }).onBlur(() => { this.bookNameFocused = false; })
          .onSubmit(() => { this.saveBook(); })
      }.width('100%')
      Column({ space: 8 }) {
        Text($r('app.string.idx_115')).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
        Row({ space: 10 }) {
          CurrencyFlagBadge({ currencyCode: this.bookCurrencyId, flagWidth: 28 })
          Text(this.bookCurrencyId + ' · ' + SeedNames.currency(this.bookCurrencyId, currencyDefinition(this.bookCurrencyId).name)).fontSize('14fp')
            .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Image(this.editingBook?.currencyLocked ? $r('app.media.lucide_lock_keyhole1') : $r('app.media.lucide_chevron_down1')).draggable(false)
            .width(18).height(18).fillColor($r('app.color.xq_icon_secondary'))
        }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .backgroundColor(this.editingBook?.currencyLocked ? $r('app.color.xq_app_surface_keyboard') : $r('app.color.xq_app_surface_card'))
          .border({ width: 1, color: this.editingBook?.currencyLocked ? $r('app.color.xq_exchange_form_readonly_border') : $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .enabled(!this.bookBusy).onClick(() => { this.pickBookSetting(true); }).id('book-currency-setting')
          .accessibilityText(I18nText.get($r('app.string.idx_116')) + this.bookCurrencyId + I18nText.get(this.editingBook?.currencyLocked ? $r('app.string.idx_117') : $r('app.string.idx_118')))
        Text(this.editingBook?.currencyLocked ? $r('app.string.idx_119') : $r('app.string.idx_120'))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      }.width('100%')
      Column({ space: 8 }) {
        Text($r('app.string.idx_121')).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row({ space: 10 }) {
            Text(I18nText.get($r('app.string.idx_12')) + this.bookMonthStartDay.toString() + I18nText.get($r('app.string.idx_13'))).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
            Image($r('app.media.lucide_chevron_down1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
          }.width('100%')
        }.width('100%').constraintSize({ minHeight: 48 }).padding(14)
          .backgroundColor($r('app.color.xq_app_surface_card'))
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .enabled(!this.bookBusy).onClick(() => { this.pickBookSetting(false); }).id('book-month-start-setting')
        Text($r('app.string.idx_122'))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      }.width('100%')
      BookCoverPicker({ paletteKey: $bookPalette, iconKey: $bookIcon, disabled: this.bookBusy,
        currentBook: this.editingBook !== undefined && this.editingBook.id === this.ledger?.bookId })
    }.width('100%').alignItems(HorizontalAlign.Start).id('ledger-book-editor-form')
  }

  @Builder
  private bookEditorFooter() {
    Row({ space: 12 }) {
      Button($r('app.string.calib_9'), { type: ButtonType.Capsule, stateEffect: false }).layoutWeight(1).height(44).fontSize('14fp')
        .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
        .enabled(!this.bookBusy).onClick(() => { this.backFromBookManagement(); })
      Button(this.bookBusy ? $r('app.string.acctedit_37') : $r('app.string.budget_6'), { type: ButtonType.Capsule, stateEffect: false }).layoutWeight(1).height(44).fontSize('14fp')
        .fontColor(Color.White).backgroundColor($r('app.color.xq_brand')).enabled(!this.bookBusy)
        .id('ledger-book-save').onClick(() => { this.saveBook(); })
    }.width('100%').constraintSize({ maxWidth: 640 })
      .padding({ left: 16, right: 16, top: 12, bottom: 8 })
      .zIndex(1)
  }

  private bookContextMenuOptions(): ContextMenuOptions {
    const options: ContextMenuOptions = {
      preview: MenuPreviewMode.IMAGE, previewBorderRadius: 16, borderRadius: 20, mask: true
    };
    if (this.materialReady && !this.forceLegacyMaterials) {
      applyPopupMaterial(options, this.filterMaterials?.menu);
    }
    return options;
  }

  @Builder
  private bookListContent() {
    Column({ space: this.bookManagement ? 12 : 8 }) {
      ForEach(this.books.filter((book: LedgerBook) => !book.archived), (book: LedgerBook) => {
        this.bookRow(book)
      }, (book: LedgerBook) => book.id)
      if (!this.bookManagement) {
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row({ space: 8 }) {
            Image($r('app.media.lucide_plus1')).width(20).height(20).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
            Text($r('app.string.idx_123')).fontSize('15fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
          }.justifyContent(FlexAlign.Center)
        }.width('100%').height(48).borderRadius(14).backgroundColor($r('app.color.xq_exchange_currency_card_background'))
          .enabled(!this.bookBusy && !this.preview).id('ledger-book-new').onClick(() => { this.beginCreateBook(); })
      }
      if (this.bookManagement && this.books.some((book: LedgerBook) => book.archived)) {
        Column() {
          Button({ type: ButtonType.Normal, stateEffect: false }) {
            Row({ space: 8 }) {
              Text($r('app.string.accounts_3')).fontSize('15fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
              Text(this.books.filter((book: LedgerBook) => book.archived).length.toString())
                .fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
              Image($r('app.media.lucide_chevron_down1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
                .rotate({ angle: this.archivedBooksExpanded ? 180 : 0 })
            }.width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center)
          }.width('100%').height(56).backgroundColor(Color.Transparent)
            .id('ledger-book-archive-toggle').accessibilityText(this.archivedBooksExpanded ? $r('app.string.idx_124') : $r('app.string.idx_125'))
            .onClick(() => {
              this.getUIContext().animateTo({ duration: 260, curve: Curve.EaseInOut }, () => {
                this.archivedBooksExpanded = !this.archivedBooksExpanded;
              });
            })
          if (this.archivedBooksExpanded) {
            Column({ space: 8 }) {
              ForEach(this.books.filter((book: LedgerBook) => book.archived), (book: LedgerBook) => { this.bookRow(book) }, (book: LedgerBook) => book.id)
            }.width('100%').padding({ left: 8, right: 8, bottom: 8 })
              .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 })))
          }
        }.width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
          .id('ledger-book-archive-card')
      }
    }.width('100%')
  }

  @Builder
  private bookListFooter() {
    Row() {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Row({ space: 8 }) {
          Image($r('app.media.lucide_plus1')).width(20).height(20).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
          Text($r('app.string.idx_123')).fontSize('15fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
        }.justifyContent(FlexAlign.Center)
      }.width('100%').height(48).borderRadius(14).backgroundColor($r('app.color.xq_app_surface_card'))
        .enabled(!this.bookBusy && !this.preview).id('ledger-book-management-new').onClick(() => { this.beginCreateBook(); })
    }.width('100%').constraintSize({ maxWidth: 640 })
      .padding({ left: 16, right: 16, top: 12, bottom: 8 })
      .zIndex(1)
  }

  @Builder
  private bookCurrencySearchBar() {
    Row() {
      SearchField({ value: this.bookCurrencySearch, placeholder: I18nText.get($r('app.string.curr_17')),
        material: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.searchControl : undefined,
        fieldId: 'book-currency-search', onChange: (value: string) => { this.bookCurrencySearch = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }
  @Builder
  private bookCurrencySheet() {
    HdsNavigation() {
      List({ space: 8, scroller: this.bookCurrencyScroller }) {
        if (this.bookCurrencyChoices().length === 0) {
          ListItem() {
            Text($r('app.string.fx_11')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          }
        }
        ForEach(this.bookCurrencyChoices(), (currency: CurrencyDefinition) => {
          ListItem() {
            Button({ type: ButtonType.Normal, stateEffect: true }) {
              Row({ space: 12 }) {
                CurrencyFlagBadge({ currencyCode: currency.code, flagWidth: 32 })
                Column({ space: 4 }) {
                  Text(SeedNames.currency(currency.code, currency.name)).fontSize('15fp')
                    .fontWeight(this.bookCurrencyId === currency.code ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(currency.code).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                if (this.bookCurrencyId === currency.code) {
                  Image($r('app.media.lucide_check1')).width(20).height(20).fillColor($r('app.color.xq_brand')).draggable(false)
                }
              }.width('100%').constraintSize({ minHeight: 40 })
            }.width('100%').padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .backgroundColor($r('app.color.xq_exchange_currency_card_background')).borderRadius(14)
              .enabled(!this.bookBusy).accessibilityText(SeedNames.currency(currency.code, currency.name) + ' ' + currency.code +
                (this.bookCurrencyId === currency.code ? I18nText.get($r('app.string.editor_26')) : ''))
              .id('book-currency-' + currency.code).onClick(() => { this.applyBookCurrency(currency); })
          }
        }, (currency: CurrencyDefinition) => currency.code)
      }.width('100%').height('100%').padding({ left: 16, right: 16 })
        .clip(false).cachedCount(3, true)
        .contentStartOffset(12).contentEndOffset(16 + this.bookBottomInset)
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.editor_25') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showBookCurrencySheet = false; }
              }
            }]
          },
          bottomBuilder: { builder: (): void => { this.bookCurrencySearchBar(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.bookCurrencyScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  @Builder
  private bookManagementPage() {
    HdsNavigation() {
      Column() {
        Scroll(this.bookScroller) {
          Column({ space: 16 }) {
          if (this.bookEditing) { this.bookEditorForm() }
          else { this.bookListContent() }
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        if (this.bookError.length > 0) {
          Text(this.bookError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').constraintSize({ maxWidth: 640 })
            .padding({ left: 16, right: 16, bottom: 8 }).id('ledger-book-error')
        }
        if (this.bookEditing) { this.bookEditorFooter() } else { this.bookListFooter() }
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        content: { title: { mainTitle: this.bookEditing ? (this.editingBook === undefined ? $r('app.string.idx_126') : $r('app.string.idx_109')) : $r('app.string.idx_127') },
          backIcon: { action: () => { this.backFromBookManagement(); } }, divider: { showType: DividerShowType.OFF } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .bindToScrollable([this.bookScroller]).systemBarStyle({ statusBarContentColor: this.primaryStatusBarColor() }, { statusBarContentColor: this.primaryStatusBarColor() })
      .backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('book-management-page')
      .bindSheet($$this.showBookCurrencySheet, this.bookCurrencySheet(), this.bookCurrencySheetOptions())
  }

  @Builder
  private bookSheet() {
    HdsNavigation() {
      Scroll(this.bookSheetScroller) { this.bookListContent() }.width('100%').align(Alignment.Top)
        .padding({ left: 16, right: 16, top: 12, bottom: 16 + this.bookBottomInset })
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.idx_128') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showSelection = false; }
              }
            }]
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.bookSheetScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .id('ledger-book-sheet')
  }

  @Builder
  private filterSheet() {
    HdsNavigation() {
      Column({ space: 20 }) {
        Scroll(this.filterSheetScroller) {
          Column({ space: 16 }) {
            Text($r('app.string.detail_7')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            ForEach(this.preview ? ['', $r('app.string.idx_129'), $r('app.string.idx_130')] :
              ['', ...(this.ledger?.accounts.map((item) => item.name) || [])], (name: string) => {
              Row() {
                Text(name.length > 0 ? name : $r('app.string.export_4')).fontSize('16fp').layoutWeight(1)
                Radio({ value: name, group: 'account' })
                  .radioStyle({ checkedBackgroundColor: $r('app.color.xq_brand'), indicatorColor: Color.White })
                  .checked(this.pendingAccount === name)
                  .onChange((checked: boolean) => { if (checked) { this.pendingAccount = name; } })
              }.width('100%').height(44).onClick(() => { this.pendingAccount = name; })
            }, (name: string) => name)
            if (!this.preview) {
              Text($r('app.string.detail_34')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              if ((this.ledger?.tags || []).length === 0) {
                Text($r('app.string.idx_131')).fontSize('12fp')
                  .fontColor($r('app.color.xq_font_tertiary')).width('100%')
              } else {
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.ledger?.tags || [], (tag: TagChoice) => {
                    Button('#' + tag.name, { type: ButtonType.Capsule }).height(36).fontSize('13fp')
                      .fontColor(tagTextColor(tag.colorKey)).backgroundColor(tagBackground(tag.colorKey))
                      .border({ width: this.pendingTagIds.includes(tag.id) ? 1.5 : 0,
                        color: this.pendingTagIds.includes(tag.id) ? tagTextColor(tag.colorKey) : Color.Transparent })
                      .margin({ right: 8, bottom: 8 }).id('ledger-tag-filter-' + tag.id)
                      .onClick(() => { this.togglePendingTag(tag.id); })
                  }, (tag: TagChoice) => tag.id)
                }.width('100%')
                Text($r('app.string.idx_132')).fontSize('12fp')
                  .fontColor($r('app.color.xq_font_tertiary')).width('100%')
              }
            }
          }.width('100%')
        }.layoutWeight(1).width('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        Row({ space: 12 }) {
          Button($r('app.string.idx_133')).layoutWeight(1).height(48)
            .backgroundColor($r('app.color.xq_app_surface_page')).fontColor($r('app.color.xq_font_primary'))
            .onClick(() => { this.pendingAccount = ''; this.pendingTagIds = []; })
          Button($r('app.string.fxfield_1')).layoutWeight(1).height(48).backgroundColor($r('app.color.xq_brand')).fontColor(Color.White)
            .onClick(() => {
              this.account = this.pendingAccount;
              this.selectedTagIds = this.pendingTagIds.slice();
              this.showSelection = false;
            })
        }.width('100%')
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12, bottom: 16 }).id('ledger-filter-sheet')
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.idx_100') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showSelection = false; }
              }
            }]
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.filterSheetScroller])
  }

  @Builder
  private budgetSheet() {
    HdsNavigation() {
      Scroll(this.budgetSheetScroller) {
        Column({ space: 16 }) {
          Text(this.month() + ' · ' + SeedNames.currency(this.bookCode(), currencyDefinition(this.bookCode()).name)).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
          Row({ space: 12 }) {
            MoneyAmountField({ value: $budgetInput, fieldId: 'ledger-budget-input', fontSize: '24fp',
              fontFamily: 'XiaoQiaoDINRegular', fieldHeight: 56, controller: this.budgetController,
              disabled: this.budgetSaving, onSubmit: () => { this.saveBudget(); } }).layoutWeight(1)
            Button(this.budgetSaving ? $r('app.string.acctedit_37') : $r('app.string.budget_6')).id('ledger-budget-save').width(80).height(48)
              .fontSize('16fp').fontColor(Color.White).backgroundColor($r('app.color.xq_brand')).enabled(!this.budgetSaving && this.validBudget())
              .onClick(() => { this.saveBudget(); })
          }.width('100%')
          Text($r('app.string.idx_134')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%')
          if (this.budgetError.length > 0) {
            Text(this.budgetError).fontSize('12fp').fontColor($r('app.color.xq_warning')).id('ledger-budget-error')
          }
        }.width('100%')
      }.width('100%').height('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        .padding({ left: 16, right: 16, top: 12, bottom: 16 })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.budget_19') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showSelection = false; }
              }
            }]
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.budgetSheetScroller])
  }

  @Builder
  private selectionSheet() {
    if (this.selectionKind === 0) {
      this.bookSheet()
    } else if (this.selectionKind === 2) {
      this.budgetSheet()
    } else {
      this.filterSheet()
    }
  }

  @Builder
  private homeNavigation() {
    HdsNavigation() {
      this.overview()
    }
    .mode(NavigationMode.Stack).hideBackButton(true).titleMode(HdsNavigationTitleMode.MINI)
    .dynamicHideTitleBar({ hideTitleArea: false, hideBottomBuilder: false, hideStatusBar: false })
    .bindToScrollable([this.bodyScroller])
    .systemBarStyle({ statusBarContentColor: this.primaryStatusBarColor() }, {
      statusBarContentColor: '#FFFFFFFF'
    })
    .titleBar({
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: true,
      content: {
        title: { mainTitle: '' },
        divider: { showType: DividerShowType.OFF },
        stackBuilder: (): void => { this.navigationTitle(); }
      },
      style: {
        systemMaterialEffect: {
          materialType: ImmersiveUtil.materialType(),
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        },
        scrollEffectOpts: {
          enableScrollEffect: true,
          scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR
        },
        originalStyle: {
          contentStyle: {
            titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') }
          }
        },
        scrollEffectStyle: {
          // ArkUI uses ARGB: pure black at approximately 10% opacity.
          backgroundStyle: { backgroundColor: '#1A000000' },
          contentStyle: {
            titleStyle: { mainTitleColor: $r('app.color.xq_font_on_primary') },
            menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_on_primary') }
          }
        }
      }
    })
    .backgroundColor($r('app.color.xq_comp_common_contrary'))
    .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
    .bindSheet($$this.showMonthSheet, this.monthPickerSheet(), this.monthSheetOptions())
    .onAppear(() => { this.restoreStatusBar(); })
  }

  @Builder
  private homeTabs() {
    HdsTabs({ barPosition: BarPosition.End, index: this.selectedTab }) {
      TabContent() { this.homeNavigation() }.tabBar(this.tabItem(0))
      TabContent() {
        StatisticsPage({ monthStartDay: this.ledger?.monthStartDay || 1, weekStartDay: this.weekStartDay, currencyId: this.bookCode(),
          workspace: this.workspace,
          active: this.selectedTab === 1,
          bookId: this.ledger?.bookId || '',
          bookName: this.ledger?.bookName || '',
          refreshToken: this.ledgerVersion,
          sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
          rangeMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.segment : undefined,
          onOpenEntry: (id: string) => { this.openDetail(id); }
        })
      }.tabBar(this.tabItem(1))
      TabContent() {}.tabBar(this.tabItem(2))
      TabContent() { this.accountsPage() }.tabBar(this.tabItem(3))
      TabContent() {
        LocalBackupPage({
          busy: this.backupBusy, active: this.selectedTab === 4, refreshToken: this.ledgerVersion,
          operationCounts: !this.loading && this.loadError.length === 0 ? this.myOperationCounts : undefined,
          pendingPrepaidCount: !this.loading && !this.preview && this.loadError.length === 0 && this.ledger !== undefined ? this.pendingPrepaidCount : -1,
          netMinor: this.personalNetMinor, netLoading: this.loading || this.accountOverviewLoading,
          netError: this.personalNetError || this.accountError || this.loadError,
          usage: this.usage, usageLoading: this.loading || this.usageLoading, usageError: this.usageError || this.loadError,
          onRetryUsage: () => { if (!this.loading) { if (this.workspace !== undefined && this.loadError.length === 0) { this.refreshUsage(this.workspace); } else { this.loadLedger(); } } },
          onRetryAssets: () => { if (!this.loading) { if (this.workspace !== undefined && this.loadError.length === 0) { this.refreshAccountOverview(this.workspace); } else { this.loadLedger(); } } },
          ready: !this.preview && !this.loading && !this.deleting && this.loadError.length === 0 && this.ledger !== undefined,
          onOpenSpendingNatures: () => { this.showSpendingNatures = true; },
          onOpenCategories: () => { this.showCategories = true; },
          onOpenTags: () => { this.showTags = true; },
          onOpenShareManage: () => { this.showShareManage = true; },
          onOpenRecurrenceManage: () => { this.showRecurrenceManage = true; },
          onOpenInstallmentManage: () => { this.openInstallmentManage(); },
          onOpenPrepaid: (mode) => { this.openPrepaidFromMyPage(mode); },
          onOpenPendingReimbursements: () => { this.openLedgerSearch(true); },
          onOpenImport: () => { this.showLedgerImport = true; },
          onOpenExport: () => { this.showLedgerExport = true; },
          onOpenBackupRestore: () => { this.showBackupRestore = true; },
          onOpenHuaweiCloud: () => { this.showHuaweiCloud = true; },
          onOpenSettings: () => { this.showSettings = true; },
          supportReturnOffset: this.supportReturnOffset,
          onSupportScrollRestored: () => { this.supportReturnOffset = 0; },
          onOpenSupport: (kind: SupportPageKind, offset: number) => {
            if (!this.backupBusy) { this.supportReturnOffset = offset; this.supportPage = kind; }
          },
          onOpenBooks: () => { this.openBookSheet(true); },
          onOpenExchangeRates: () => { this.showExchangeRates = true; },
          onOpenAccounts: () => { this.selectedTab = 3; },
          onOpenBudget: () => { this.openBudget(); },
          onOpenStatistics: () => { this.selectedTab = 1; },
          onOpenRecords: () => { this.showBillDetails = true; },
        })
      }.tabBar(this.tabItem(4))
    }.width('100%').height(LayoutPolicy.matchParent).scrollable(false).barHeight(64)
      .barOverlap(true).vertical(false)
      .barFloatingStyle({ barSideMargin: 16, barBottomMargin: 28,
        systemMaterialEffect: {
          materialType: ImmersiveUtil.materialType(),
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        } })
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .bindSheet($$this.showSelection, this.selectionSheet(), this.selectionSheetOptions())
      .onContentWillChange((_current: number, next: number): boolean => {
        if (this.backupBusy) { return false; }
        if (next === 0 || next === 1 || next === 3 || next === 4) {
          this.selectedTab = next;
          if (next === 4 && this.workspace !== undefined && !this.loading) {
            this.refreshUsage(this.workspace); this.refreshAccountOverview(this.workspace); this.refreshMyOperationCounts(this.workspace);
          }
          return true;
        }
        if (next === 2) { this.openExpense(); } else { this.notify(I18nText.format($r('app.string.idx_page_not_ready'), this.labels[next])); }
        return false;
      })
      .backgroundColor($r('app.color.xq_comp_common_contrary'))
      .onAreaChange((_oldArea: Area, newArea: Area) => { this.viewportWidth = Number(newArea.width); })
  }

  /** 有整页子页面打开；此时隐藏首页但保留其组件，返回时无需重建列表。 */
  private subpageOpen(): boolean {
    return this.showAccountSort || this.supportPage !== '' || this.showExpense || this.showBookManagement ||
      this.showBudgetPage || this.showCategories || this.showTags || this.showShareManage || this.showLedgerImport || this.showLedgerExport ||
      this.showHuaweiCloud || this.showPrepaid || this.showExchangeRates || this.showBackupRestore || this.showSettings ||
      this.showSpendingNatures || (this.showAccountEditor && !this.showAccountDetail) || this.showAccountDetail ||
      this.showBillDetails || this.showRecurrenceManage || this.showRecurrenceEdit ||
      this.showInstallmentManage || this.showInstallmentDetail || this.showInstallmentEdit;
  }

  @Builder
  private routedPage() {
    Stack() {
      // Keep the home tabs mounted while a subpage is open so returning and switching back to 首页 does not rebuild the list.
      Stack() {
        // Keep the existing tabs and list mounted while a receipt is open.
        Stack({ alignContent: Alignment.Bottom }) {
          this.homeTabs()
          if (this.prepaidNoticeId.length > 0) {
            Column() { this.prepaidNotice() }.width('100%').padding({ left: 16, right: 16, bottom: 104 }).zIndex(10)
          }
        }.width('100%').height('100%')
          .visibility(this.showDetail && !this.showSearchPage ? Visibility.Hidden : Visibility.Visible)
        if (this.showDetail && !this.showSearchPage) { this.detailPage() }
      }.width('100%').height('100%')
        .visibility(this.subpageOpen() ? Visibility.Hidden : Visibility.Visible)
      if (this.showAccountSort) {
        AccountSortPage({ workspace: this.workspace, accounts: this.accountOverview?.accounts || [],
          onRegisterBack: (handler: () => boolean) => { this.accountSortBackHandler = handler; },
          onClose: () => { this.showAccountSort = false; },
          onSaved: () => { this.showAccountSort = false; this.loadLedger(); this.notify(I18nText.get($r('app.string.idx_135'))); } })
      }
      else if (this.supportPage !== '') {
        SupportPage({ kind: this.supportPage, onClose: () => { this.supportPage = ''; },
          onRegisterBack: (handler: () => boolean) => { this.supportBackHandler = handler; } })
      }
      else if (this.showExpense) { this.expenseWithManagement() }
      else if (this.showBookManagement) { this.bookManagementPage() }
      else if (this.showBudgetPage) { this.budgetPage() }
      else if (this.showCategories) { this.categoryManagementPage() }
      else if (this.showTags) { this.tagManagementPage() }
      else if (this.showShareManage) {
        Stack() {
          Column() { this.shareManagePage() }.width('100%').height('100%')
            .visibility(this.showDetail && !this.showSearchPage ? Visibility.Hidden : Visibility.Visible)
          if (this.showDetail && !this.showSearchPage) { this.detailPage() }
        }.width('100%').height('100%')
      }
      else if (this.showRecurrenceManage) {
        Stack() {
          Stack() {
            Column() { this.recurrenceManagePage() }.width('100%').height('100%')
              .visibility((this.showDetail && !this.showSearchPage) || this.showRecurrenceEdit ? Visibility.Hidden : Visibility.Visible)
            if (this.showDetail && !this.showSearchPage) { this.detailPage() }
          }.width('100%').height('100%')
            .visibility(this.showRecurrenceEdit ? Visibility.Hidden : Visibility.Visible)
          if (this.showRecurrenceEdit) { this.recurrenceEditPage() }
        }.width('100%').height('100%')
      }
      else if (this.showRecurrenceEdit) { this.recurrenceEditPage() }
      else if (this.showInstallmentManage) {
        Stack() {
          Stack() {
            Column() { this.installmentManagePage() }.width('100%').height('100%')
              .visibility(this.showInstallmentDetail || this.showInstallmentEdit ||
                (this.showDetail && this.installmentEntryDetailOpen) ? Visibility.Hidden : Visibility.Visible)
            if (this.showInstallmentDetail) {
              Stack() {
                Column() { this.installmentDetailPage() }.width('100%').height('100%')
                  .visibility((this.showDetail && this.installmentEntryDetailOpen) || this.showInstallmentEdit ? Visibility.Hidden : Visibility.Visible)
                if (this.showDetail && !this.showSearchPage && this.installmentEntryDetailOpen) { this.detailPage() }
              }.width('100%').height('100%')
            }
          }.width('100%').height('100%')
            .visibility(this.showInstallmentEdit ? Visibility.Hidden : Visibility.Visible)
          if (this.showInstallmentEdit) { this.installmentEditPage() }
        }.width('100%').height('100%')
      }
      else if (this.showInstallmentDetail) {
        Stack() {
          Stack() {
            Column() { this.installmentDetailPage() }.width('100%').height('100%')
              .visibility((this.showDetail && this.installmentEntryDetailOpen) || this.showInstallmentEdit ? Visibility.Hidden : Visibility.Visible)
            if (this.showDetail && !this.showSearchPage && this.installmentEntryDetailOpen) { this.detailPage() }
          }.width('100%').height('100%')
            .visibility(this.showInstallmentEdit ? Visibility.Hidden : Visibility.Visible)
          if (this.showInstallmentEdit) { this.installmentEditPage() }
        }.width('100%').height('100%')
      }
      else if (this.showInstallmentEdit) { this.installmentEditPage() }
      else if (this.showLedgerImport) { this.ledgerImportPage() }
      else if (this.showLedgerExport) { this.ledgerExportPage() }
      else if (this.showHuaweiCloud) { this.huaweiCloudPage() }
      else if (this.showPrepaid) { this.prepaidPage() }
      else if (this.showExchangeRates) {
        ExchangeRatesPage({ workspace: this.workspace, onClose: () => { this.showExchangeRates = false; this.loadLedger(); },
          actionMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.action : undefined,
          searchMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.searchControl : undefined,
          sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined })
      }
      else if (this.showBackupRestore) { this.backupRestorePage() }
      else if (this.showSettings) {
        SettingsPage({ workspace: this.workspace, onRegisterBack: (handler: () => boolean) => { this.settingsBackHandler = handler; }, onClose: () => { this.showSettings = false; },
          onWeekStartChanged: (day: number) => { this.weekStartDay = day; },
          menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined })
      }
      else if (this.showSpendingNatures) { this.spendingNaturePage() }
      else if (this.showAccountEditor && !this.showAccountDetail) { this.accountEditorPage() }
      else if (this.showAccountDetail) {
        Stack() {
          Column() { this.accountDetailPage(this.detailAccount()) }.width('100%').height('100%')
            .visibility(this.showDetail || this.showAccountEditor || this.showDetailPrepaid || this.showDetailAdjustments ?
              Visibility.Hidden : Visibility.Visible)
          if (this.showDetail) { this.detailPage() }
          if (this.showAccountEditor) { this.accountEditorPage() }
          if (this.showDetailAdjustments) { this.detailAdjustmentHistoryPage() }
          if (this.showDetailPrepaid) { this.detailPrepaidPage() }
        }.width('100%').height('100%')
      }
      else if (this.showBillDetails) {
        Stack() {
          Column() {
            BillDetailsPage({ workspace: this.workspace, refreshToken: this.ledgerVersion,
              rangeMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.segment : undefined,
              onSearch: () => { this.openLedgerSearch(); },
              onClose: () => { this.showBillDetails = false; }, onOpenEntry: (entry: LedgerEntry) => {
                if (entry.prepaidId) { this.prepaidProjectId = entry.prepaidId; this.showPrepaid = true; }
                else { this.openDetail(entry.id); }
              },
              onEditEntry: (entry: LedgerEntry) => { this.openDetail(entry.id, true); },
              onDeleteEntry: (entry: LedgerEntry) => { this.confirmDeleteLedgerEntry(entry); },
              onPrepaidAction: (entry: LedgerEntry, action: string) => { this.openPrepaidAction(entry, action); },
              editable: !this.preview, busy: this.deleting,
              menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined })
          }.width('100%').height('100%').visibility(this.showDetail && !this.showSearchPage ? Visibility.Hidden : Visibility.Visible)
          if (this.showDetail && !this.showSearchPage) { this.detailPage() }
        }.width('100%').height('100%')
      }
    }.width('100%').height('100%')
  }

  build() {
    Stack() {
      Column() { this.routedPage() }.width('100%').height('100%')
        .visibility(this.showSearchPage && !this.searchCovered() ? Visibility.Hidden : Visibility.Visible)
      if (this.showSearchPage) {
        Stack() {
          Column() {
            LedgerSearchPage({ workspace: this.workspace, refreshToken: this.ledgerVersion,
              pendingReimbursements: this.searchPendingReimbursements,
              accounts: this.accountOverview?.accounts || [],
              chipMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.searchControl : undefined,
              menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
              onClose: () => { this.showSearchPage = false; }, onOpenEntry: (entry: LedgerEntry) => {
                if (entry.prepaidId) { this.prepaidProjectId = entry.prepaidId; this.showPrepaid = true; }
                else { this.openDetail(entry.id); }
              },
              onEditEntry: (entry: LedgerEntry) => { this.openDetail(entry.id, true); },
              onDeleteEntry: (entry: LedgerEntry) => { this.confirmDeleteLedgerEntry(entry); },
              onPrepaidAction: (entry: LedgerEntry, action: string) => { this.openPrepaidAction(entry, action); },
              editable: !this.preview, busy: this.deleting })
          }.width('100%').height('100%').visibility(this.showDetail ? Visibility.Hidden : Visibility.Visible)
          if (this.showDetail && !this.searchCovered()) { this.detailPage() }
        }.width('100%').height('100%').visibility(this.searchCovered() ? Visibility.Hidden : Visibility.Visible)
      }
    }.width('100%').height('100%')
  }

}
