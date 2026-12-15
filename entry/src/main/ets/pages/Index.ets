import { deviceInfo } from '@kit.BasicServicesKit';
import { EXTERNAL_IMPORT_URI_KEY } from '../utils/ExternalImport';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { AccountSortPage } from '../components/AccountSortPage';
import { SupportPage } from '../components/SupportPage';
import { PrivacyPage } from '../components/PrivacyPage';
import { SupportPageKind } from '../presentation/support/SupportContent';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { ExchangeRatesPage } from '../components/ExchangeRatesPage';
import { BookCoverBadge } from '../components/BookCoverBadge';
import { BookList } from '../components/BookList';
import { LedgerMonthPicker, ledgerMonthSelectable } from '../components/LedgerMonthPicker';
import { LedgerFilterSheet } from '../components/LedgerFilterSheet';
import { BookManagementPage, confirmArchiveBook } from '../components/BookManagementPage';
import { LedgerAttachmentDraft, MAX_LEDGER_ATTACHMENTS } from '../domain/model/LedgerAttachment';
import { CategoryIconBadge } from '../components/CategoryIconBadge';
import { AccountAvatar } from '../components/AccountAvatar';
import { LedgerSearchPage } from '../components/LedgerSearchPage';
import { LedgerImageThumbnail } from '../components/LedgerImageThumbnail';
import { MascotIllustration } from '../components/MascotIllustration';
import { LedgerLoadingSkeleton } from '../components/LedgerLoadingSkeleton';
import { BillDetailsPage } from '../components/BillDetailsPage';
import { PrepaidPage } from '../components/PrepaidPage';
import { currencyUnit, currencyDefinition } from '../core/money/Currencies';
import { recoveryError } from '../domain/model/ExpenseRecovery';
import { installmentErrorText } from '../domain/model/InstallmentPlan';
import { transferPurposeLabel } from '../domain/model/TransferRecord';
import { AnimatorResult, ChipGroup, ChipSize, ColorMetrics, LengthMetrics, RectShape, window } from '@kit.ArkUI';
import { HdsTabs, hdsMaterial, HdsNavigation, HdsNavigationTitleMode,
  HdsSnackBar, SnackBarOperationType, ScrollEffectType, DividerShowType, IconStyleMode, HdsTabsController } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { AccountsPage } from '../components/AccountsPage';
import { AccountDetailPage } from '../components/AccountDetailPage';
import { AccountAdjustmentHistoryPage } from '../components/AccountAdjustmentHistoryPage';
import { AccountStatementItem } from '../domain/model/AccountStatement';
import { WeekStartSettings } from '../data/settings/WeekStartSettings';
import { InstallmentBudgetSettings } from '../data/settings/InstallmentBudgetSettings';
import { LocalBackupPage, MyOperationCounts } from '../components/LocalBackupPage';
import { BackupRestorePage } from '../components/BackupRestorePage';
import { HuaweiCloudPage } from '../components/HuaweiCloudPage';
import { MemberCenterPage } from '../components/MemberCenterPage';
import { LocalBackupRestorePage } from '../components/LocalBackupRestorePage';
import { WebDavBackupPage } from '../components/WebDavBackupPage';
import { MembershipStore } from '../data/membership/MembershipStore';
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
import { EntryDetailPage, ReceiptAccountMotion, ReceiptElementMotion, ReceiptMotion } from '../components/EntryDetailPage';
import { LedgerSwipeActions } from '../components/LedgerSwipeActions';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { ApiInfo } from '../utils/ApiInfo';
import { FilterMaterials } from '../presentation/materials/FilterMaterials';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { LedgerDataChange } from '../data/rdb/LedgerDataChange';
import { SavedLedgerEntry, LedgerSnapshot, LedgerUsageSummary, ExpenseCategory, LedgerAccount, SpendingNatureChoice, TagChoice } from '../domain/model/LedgerSnapshot';
import { LedgerBook } from '../domain/model/LedgerBook';
import { EntryDetail } from '../domain/model/EntryDetail';
import { MonthlyBudget, BudgetProgress, DEFAULT_MONTHLY_BUDGET_MINOR } from '../domain/model/MonthlyBudget';
import { Money } from '../core/money/Money';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { LedgerEntry, LedgerKind, DailyTotals, displayAmount, filterEntries, previewEntries, presentEntry, dailyTotals, isToday, navigationHandoff, splitCategoryLabel, ledgerEntryRenderKey } from '../presentation/ledger/LedgerOverview';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { Diag } from '../data/Diag';
import { TransactionTagSheet } from '../components/TransactionTagSheet';
import { TagBatchBar } from '../components/TagBatchBar';
import { TagBatchSelection } from '../presentation/ledger/TagBatchSelection';
import { TransactionTagBatchResult, TransactionTagBatchUndo, TransactionTagBatchUndoResult } from '../domain/model/EntryTagging';

const SEARCH_ACTION_ID = 'ledger-search-action';
const FILTER_ACTION_ID = 'ledger-filter-action';
const FILTER_CHIPS_ID = 'ledger-filters';
const MONTH_SELECTOR_ID = 'ledger-month-selector';
const PREPAID_NOTICE_ID = 'prepaid-notice';
const PREPAID_NOTICE_GO_ID = 'prepaid-notice-go';
const FILE_NOT_FOUND = 13900002;
const HOME_TAB_BAR_HEIGHT_VP = 64;
const HOME_TAB_BAR_BOTTOM_MARGIN_VP = 28;
const HOME_SNACKBAR_TAB_GAP_VP = 16;
const HOME_TAB_SWITCH_MS = 200;
const PAGE_SLIDE_MS = 250;
const CARD_REVEAL_MS = 300;
const NEW_EXPENSE_ENTER_MS = 240;
const NEW_EXPENSE_EXIT_MS = 200;

interface CardRect { x: number; y: number; width: number; height: number; }
interface CardReveal {
  source: CardRect;
  viewport: CardRect;
  dx: number;
  dy: number;
}

interface EntryDeleteTarget { id: string; category: string; minor: string; }

interface EntryCardLabels { title: string; accountName?: string; }

interface LedgerRowAccount {
  id: string;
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

@Entry
@Component
struct Index {
  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  @StorageProp('ledgerPreview') @Watch('syncRecordSource') private preview: boolean = false;
  @StorageProp('ledgerScrollPreview') @Watch('syncRecordSource') private scrollPreview: boolean = false;
  @StorageProp('ledgerForceLegacyMaterials') private forceLegacyMaterials: boolean = false;
  @State private selectedTab: number = 0;
  @State private bookSheetArchivedExpanded: boolean = false;
  @State private backupBusy: boolean = false;
  @State private showSpendingNatures: boolean = false;
  @State private showBudgetPage: boolean = false;
  @State private showCategories: boolean = false;
  private categoryBackHandler: () => boolean = () => false;
  private tagBackHandler: () => boolean = () => false;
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
  @State private externalImportUri: string = '';
  @StorageProp('xq_foreground_tick') @Watch('foregroundTickChanged') private foregroundTick: number = 0;
  private ledgerImportBackHandler: () => boolean = () => false;
  private detailBackHandler: () => boolean = () => false;
  @State private showLedgerExport: boolean = false;
  @State private showHuaweiCloud: boolean = false;
  @State private showMemberCenter: boolean = false;
  @State private isMember: boolean = false;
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
  @State private expenseSlidesVertically: boolean = false;
  private preparingSavedExpenseExit: boolean = false;
  @State private prepaidBusy: boolean = false;
  private prepaidBackHandler: () => boolean = () => false;
  @State private showBackupRestore: boolean = false;
  @State private showWebDavBackup: boolean = false;
  @State private showLocalBackupRestore: boolean = false;
  private settingsBackHandler: () => boolean = () => false;
  private memberCenterBackHandler: () => boolean = () => false;
  @State private showSettings: boolean = false;
  @State private showAccountSort: boolean = false;
  private accountSortBackHandler: () => boolean = () => false;
  @State private supportPage: SupportPageKind | '' = '';
  private supportBackHandler: () => boolean = () => false;
  @State private showPrivacyPage: boolean = false;
  private privacyBackHandler: () => boolean = () => false;
  private billTagBackHandler: () => boolean = () => false;
  private searchTagBackHandler: () => boolean = () => false;
  private accountTagBackHandler: () => boolean = () => false;
  private supportReturnOffset: number = 0;
  @State private showExchangeRates: boolean = false;
  @State @Watch('syncRecordSource') private accountOverview: AccountOverview | undefined = undefined;
  @State @Watch('syncRecordSource') private accountError: string = '';
  @State private accountOverviewLoading: boolean = false;
  @State private personalNetMinor: string = '';
  @State private personalNetError: string = '';
  @State private showAccountEditor: boolean = false;
  @State private showAccountDetail: boolean = false;
  @State private detailAccountId: string = '';
  private accountDetailClosing: boolean = false;
  @State private accountCardReveal: CardReveal | undefined = undefined;
  @State private accountRevealProgress: number = 1;
  private accountRevealAnimator: AnimatorResult | undefined = undefined;
  @State private showDetailPrepaid: boolean = false;
  @State private detailPrepaidProjectId: string = '';
  private detailPrepaidInitialAction: string = '';
  @State private showDetailAdjustments: boolean = false;
  @State private weekStartDay: number = WeekStartSettings.day();
  @State private editingAccount: AccountProfile | undefined = undefined;
  /** Live account row while the editor is open; the editor keeps its own revision baseline. */
  @State private editingAccountLive: AccountProfile | undefined = undefined;
  @State private accountSaving: boolean = false;
  @State private kind: LedgerKind = LedgerKind.All;
  /** 收支筛选切换时的滑入/淡入进度，1 表示完全就位。 */
  @State private kindReveal: number = 1;
  /** 滑入方向：1 从右侧进入，-1 从左侧进入。 */
  @State private kindSlideDirection: number = 1;
  @State @Watch('syncRecordSource') private keyword: string = '';
  @State private showSelection: boolean = false;
  @State private selectionKind: number = 0;

  @State private showBookManagement: boolean = false;
  /** 账本管理页打开时的初始编辑目标：新建或编辑指定账本；均为空时显示列表。 */
  private bookManagementCreate: boolean = false;
  private bookManagementStart: LedgerBook | undefined = undefined;
  private bookManagementBackHandler: () => boolean = () => false;

  @State private bookBottomInset: number = 0;

  private readonly bookSheetScroller: Scroller = new Scroller();

  private readonly budgetSheetScroller: Scroller = new Scroller();
  @State private showMonthSheet: boolean = false;
  /** 打开月份 Sheet 时定位的年份。 */
  private monthPickerYear: number = new Date().getFullYear();

  private bookSelectionMaterial: SystemUiMaterial | undefined = undefined;
  private preparingBookSelectionMaterial: Promise<void> | undefined = undefined;
  @State @Watch('syncRecordSource') private account: string = '';
  @State private pendingAccount: string = '';
  @State @Watch('syncRecordSource') private selectedTagIds: string[] = [];
  @State private pendingTagIds: string[] = [];
  @State private books: LedgerBook[] = [];

  @State private bookBusy: boolean = false;

  @State private viewportWidth: number = 390;
  @State private bodyViewportHeight: number = 0;
  @State private headerScrolled: boolean = false;
  @State private ledger: LedgerSnapshot | undefined = undefined;
  @State @Watch('syncRecordSource') private ledgerVersion: number = 0;
  @State private recordRows: LedgerRecordRow[] = [];
  @State private usage: LedgerUsageSummary | undefined = undefined;
  @State private usageLoading: boolean = false;
  @State private usageError: string = '';
  @State private loadError: string = '';
  @State private schemaUnsupported: boolean = false;
  @State private loading: boolean = true;
  private ledgerLoadRequest: number = 0;
  private accountOverviewRequest: number = 0;
  private usageRequest: number = 0;
  private lastLoadedRevision: number = 0;
  private targetedRefreshes: number = 0;
  private ledgerReloadTimer: number = 0;
  private ledgerReloadScheduled: boolean = false;
  private readonly ledgerChangeListener = (): void => { this.scheduleLedgerReload(); };
  private syncingRecurring: boolean = false;
  @State private initializingEmptyLedger: boolean = false;
  @State private showExpense: boolean = false;
  @State private expenseCreatedOption: string = '';
  @State private showDetail: boolean = false;
  @State private detail: EntryDetail | undefined = undefined;
  @State private editingEntry: EntryDetail | undefined = undefined;
  @State private detailLoading: boolean = false;
  @State private detailSourceCardId: string = '';
  @State private detailOrigin: string = '';
  private detailSourceLabels: EntryCardLabels | undefined = undefined;
  @State private entryCardReveal: CardReveal | undefined = undefined;
  @State private entryRevealProgress: number = 1;
  @State private entryReceiptMotion: ReceiptMotion | undefined = undefined;
  private entryRevealAnimator: AnimatorResult | undefined = undefined;
  private detailClosing: boolean = false;
  @State private detailAttachmentBusy: boolean = false;
  @State private detailAttachmentError: string = '';
  @State private detailError: string = '';
  private detailId: string = '';
  private detailRequest: number = 0;
  private detailRefreshRequest: number = 0;
  @State private savingExpense: boolean = false;
  @State private selectedMonth: string = '';
  @State private budgetInput: string = '';
  private readonly budgetController: TextInputController = new TextInputController();
  @State private budgetError: string = '';
  @State private budgetSaving: boolean = false;
  @State private materialReady: boolean = false;
  @State private filtersInNavigation: boolean = false;
  @State private navigationTitleOpacity: number = 1;
  @State private navigationFilterOffset: number = 56;
  private readonly filterHeight: number = 56;
  /** 整页滑动转场期间保持底层页面可见；转场结束后再隐藏被覆盖层。 */
  @State private transitionSettled: boolean = true;
  private transitionSignature: string = '';
  private transitionSettleTimer: number = 0;
  @State private activeSwipeId: string = '';
  @State private tagBatchActive: boolean = false;
  @State private tagBatchVersion: number = 0;
  @State private tagBatchCount: number = 0;
  @State private tagBatchAllSelected: boolean = false;
  @State private showEntryTagSheet: boolean = false;
  @State private entryTagMode: 'single' | 'batch' = 'single';
  @State private entryTagTransactionId: string = '';
  @State private entryTagRequestToken: number = 0;
  private readonly tagSelection: TagBatchSelection = new TagBatchSelection();
  private tagUndoBusy: boolean = false;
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
    const accountKey = this.accountRenderKey();
    const colorKey = this.transactionColorSelection;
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
          id: ledgerEntryRenderKey(entry) + ':' + this.recordViewsKey(views) + ':' + accountKey + ':' + colorKey,
          entry: entry,
          date: dates[g],
          views: views
        });
      }
      for (let k = 0; k < 3; k++) { if (firstIndex[k] >= 0) { daySeen[k] = true; } }
    }
    return rows;
  }

  private recordViewsKey(views: LedgerKindView[]): string {
    return JSON.stringify(views.map((view: LedgerKindView): string[] => [String(view.visible), String(view.head),
      String(view.headTop), String(view.divider), view.head ? view.incomeMinor : '', view.head ? view.expenseMinor : '']));
  }

  /** Account avatars and names are resolved at render time, so their key must
   * change with the profile even when the ledger entry itself is unchanged. */
  private accountRenderKey(): string {
    return JSON.stringify((this.accountOverview?.accounts || []).map((account: AccountProfile): string[] =>
      [account.id, String(account.revision), account.name, account.iconKey, account.iconVariant || '',
        account.brandColor, account.currencyId, String(account.archived)]));
  }

  /** 数据或关键字/账户/标签变化时重建行；切换全部/支出/收入不触发重建。 */
  private syncRecordSource(): void {
    this.recordRows = this.buildRecordRows();
    this.refreshTagBatchCount();
  }

  private taggableLedgerEntry(entry: LedgerEntry): boolean {
    return !entry.prepaidId && !entry.recoveryKind;
  }

  private homeTagFilterIds(): string[] {
    return this.entries(LedgerKind.All)
      .filter((entry: LedgerEntry) => this.taggableLedgerEntry(entry) && this.matchesKind(entry, this.kind))
      .map((entry: LedgerEntry) => entry.id);
  }

  private resolveHomeTagTargets(): Promise<string[]> {
    return Promise.resolve(this.tagSelection.resolve(this.homeTagFilterIds()));
  }

  private refreshTagBatchCount(): void {
    if (!this.tagBatchActive) {
      if (this.tagBatchCount !== 0) { this.tagBatchCount = 0; }
      if (this.tagBatchAllSelected) { this.tagBatchAllSelected = false; }
      return;
    }
    const filterIds = this.homeTagFilterIds();
    this.tagBatchCount = this.tagSelection.resolve(filterIds).length;
    this.tagBatchAllSelected = filterIds.length > 0 &&
      filterIds.every((id: string) => this.tagSelection.isSelected(id, true));
  }

  private tagBatchCountText(): string {
    if (this.tagSelection.allFilter) {
      return I18nText.format($r('app.string.entrytag_filter_count'), this.tagBatchCount);
    }
    return I18nText.format($r('app.string.entrytag_selected_count'), this.tagBatchCount);
  }

  private startTagBatch(id: string): void {
    if (this.preview || this.workspace === undefined) { return; }
    this.activeSwipeId = '';
    this.tagSelection.reset(id);
    this.tagBatchActive = true;
    this.refreshTagBatchCount();
    this.tagBatchVersion++;
  }

  private exitTagBatch(): void {
    this.tagBatchActive = false;
    this.tagSelection.reset();
    this.tagBatchCount = 0;
    this.tagBatchAllSelected = false;
    this.tagBatchVersion++;
  }

  private toggleTagBatchAll(): void {
    if (this.tagBatchAllSelected) { this.tagSelection.clearSelection(); }
    else { this.tagSelection.selectAll(); }
    this.refreshTagBatchCount();
    this.tagBatchVersion++;
  }

  private toggleTagBatchSelection(id: string): void {
    if (!this.tagBatchActive) { return; }
    this.tagSelection.toggle(id, true);
    this.refreshTagBatchCount();
    this.tagBatchVersion++;
  }

  private openEntryTags(id: string): void {
    if (this.preview || this.workspace === undefined) { return; }
    this.entryTagMode = 'single';
    this.entryTagTransactionId = id;
    this.entryTagRequestToken++;
    this.showEntryTagSheet = true;
  }

  private openBatchTagSheet(): void {
    this.refreshTagBatchCount();
    if (this.tagBatchCount === 0 || this.workspace === undefined) { return; }
    this.entryTagMode = 'batch';
    this.entryTagTransactionId = '';
    this.entryTagRequestToken++;
    this.showEntryTagSheet = true;
  }

  private entryTagSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 480, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE };
    if (ApiInfo.isLightSenseApiAvailable() && this.materialReady && !this.forceLegacyMaterials &&
      this.filterMaterials !== undefined) {
      applyPopupMaterial(options, this.filterMaterials.menu);
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }

  @Builder
  private entryTagSheet() {
    TransactionTagSheet({ workspace: this.workspace, mode: this.entryTagMode, transactionId: this.entryTagTransactionId,
      requestToken: this.entryTagRequestToken,
      chipMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.searchControl : undefined,
      resolveTargets: (): Promise<string[]> => this.resolveHomeTagTargets(),
      onClose: () => { this.showEntryTagSheet = false; },
      onSingleSaved: () => {
        this.loadLedger();
        this.notify(I18nText.get($r('app.string.entrytag_updated')));
      },
      onBatchApplied: (result: TransactionTagBatchResult) => {
        this.exitTagBatch();
        this.loadLedger();
        this.notifyTagBatch(result);
      } })
  }

  private rowView(row: LedgerRecordRow): LedgerKindView {
    return row.views[this.kindIndex()];
  }

  private visibleRecordCount(): number {
    let count = 0;
    for (const row of this.recordRows) { if (row.views[this.kindIndex()].visible) { count++; } }
    return count;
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
    try {
      const host = this.getUIContext().getHostContext();
      if (host !== undefined) { InstallmentBudgetSettings.initialize(host); MembershipStore.initialize(host); this.isMember = MembershipStore.isMember(); }
    } catch (error) { Diag.error('Index.membership', error); }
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
    LedgerDataChange.subscribe(this.ledgerChangeListener);
    this.loadLedger().then(() => { this.refreshRecurringOnShow(); });
    this.loadFilterMaterials();
  }

  onPageShow(): void {
    this.refreshRecurringOnShow();
    this.consumeExternalImport();
  }

  private consumeExternalImport(): void {
    if (this.preview) { return; }
    const uri = AppStorage.get<string>(EXTERNAL_IMPORT_URI_KEY);
    if (!uri || uri.length === 0) { return; }
    this.externalImportUri = uri;
    this.showLedgerImport = true;
  }

  private foregroundTickChanged(): void { this.consumeExternalImport(); }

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

  /**
   * Any committed write can change rows shown by several tabs. Coalesce bursts
   * (imports, batch tag edits, recurring posting) into one reload, and never
   * start a second reload while one is already running; loadLedger() checks the
   * revision again when it finishes and schedules a trailing reload if needed.
   */
  private scheduleLedgerReload(): void {
    if (this.preview || this.ledgerReloadScheduled) { return; }
    this.ledgerReloadScheduled = true;
    const timer = setTimeout(() => {
      if (this.ledgerReloadTimer !== timer) { return; }
      this.ledgerReloadTimer = 0;
      this.ledgerReloadScheduled = false;
      if (!this.loading && this.targetedRefreshes === 0 &&
        LedgerDataChange.revision() > this.lastLoadedRevision) { this.loadLedger(); }
    }, 40);
    this.ledgerReloadTimer = timer;
  }

  /**
   * True only when this request was still current and its root slices were applied.
   * afterRestore repositions only a current-period view to the restored book's cycle;
   * a month the user deliberately browsed is preserved.
   */
  private async loadLedger(afterRestore: boolean = false): Promise<boolean> {
    if (this.ledgerReloadTimer !== 0) { clearTimeout(this.ledgerReloadTimer); this.ledgerReloadTimer = 0; }
    this.ledgerReloadScheduled = false;
    const request = ++this.ledgerLoadRequest;
    const dataRevision = LedgerDataChange.revision();
    this.loading = true;
    this.prepaidCount = 0; this.pendingPrepaidCount = 0;
    this.myOperationRequest++; this.myOperationCounts = undefined;
    this.loadError = ''; this.schemaUnsupported = false;
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      // Nonpersistent override exists only for isolated device tests; normal launch always uses xiaoqiao.db.
      const name = AppStorage.get<string>('ledgerDatabaseName') || 'xiaoqiao.db';
      if (this.workspace === undefined) { this.initializingEmptyLedger = !this.hasLocalLedger(context, name); }
      const workspace = await LedgerWorkspace.open(context, name);
      if (request !== this.ledgerLoadRequest) { return false; }
      this.workspace = workspace;
      const books = await workspace.books();
      const activeBook = books.find((book: LedgerBook) => book.id === workspace.bookId());
      if (activeBook === undefined) { throw new Error('LEDGER_BOOK_UNAVAILABLE'); }
      const bookChanged = this.ledger?.bookId !== activeBook.id;
      const followingCurrentPeriod = this.selectedMonth.length === 0 ||
        this.selectedMonth === MonthlyBudget.monthForDate(this.todayText(), this.ledger?.monthStartDay || 1);
      const month = bookChanged || (afterRestore && followingCurrentPeriod)
        ? MonthlyBudget.monthForDate(this.todayText(), activeBook.monthStartDay || 1) : this.selectedMonth;
      const ledger = await workspace.snapshot(month);
      if (request !== this.ledgerLoadRequest || ledger.bookId !== activeBook.id || workspace.bookId() !== activeBook.id) { return false; }
      const colors = await workspace.transactionColors(ledger.bookId);
      if (request !== this.ledgerLoadRequest || workspace.bookId() !== ledger.bookId) { return false; }
      if (bookChanged) {
        this.kind = LedgerKind.All;
        this.exitTagBatch();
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
      if (request !== this.ledgerLoadRequest) { return false; }
      await this.refreshUsage(workspace);
      if (request !== this.ledgerLoadRequest) { return false; }
      const projects = await workspace.prepaidProjects();
      if (request !== this.ledgerLoadRequest || workspace.bookId() !== ledger.bookId) { return false; }
      this.prepaidCount = projects.length;
      let pending = 0;
      for (const project of projects) { if (BigInt(project.remainingMinor) > BigInt(0)) { pending++; } }
      this.pendingPrepaidCount = pending;
      // Acknowledge the revision only after every root slice has been re-read;
      // otherwise a failed slice could be marked as loaded until the next write.
      this.lastLoadedRevision = Math.max(this.lastLoadedRevision, dataRevision);
      if (this.selectedTab === 4) { this.refreshMyOperationCounts(workspace); }
      return true;
    } catch (error) {
      if (request !== this.ledgerLoadRequest) { return false; }
      Diag.error('Index.loadLedger', error as Error);
      const code = (error as Error).message;
      this.schemaUnsupported = code === 'UNSUPPORTED_LEDGER_SCHEMA';
      if (code === 'BACKUP_RECOVERY_REQUIRED') { this.showRecoveryError(); }
      else if (this.schemaUnsupported) { this.loadError = I18nText.get($r('app.string.idx_schema_unsupported')); }
      else { this.loadError = I18nText.get($r('app.string.idx_7')); }
      return false;
    } finally {
      if (request === this.ledgerLoadRequest) {
        this.loading = false;
        this.initializingEmptyLedger = false;
        if (LedgerDataChange.revision() !== dataRevision) { this.scheduleLedgerReload(); }
      }
    }
  }

  /**
   * A restore is a full data replacement, including books, accounts and catalogs.
   * Wait for a load that actually wins the request race instead of reporting a
   * successful refresh merely because no error string was written.
   */
  private async reloadLedgerAfterRestore(): Promise<boolean> {
    for (let attempt = 0; attempt < 3; attempt++) {
      const applied = await this.loadLedger(true);
      if (this.loadError.length > 0) { return false; }
      if (applied && this.accountError.length === 0 && this.usageError.length === 0) { return true; }
    }
    return false;
  }

  private async refreshAfterRestore(): Promise<boolean> {
    this.ledgerLoadRequest++;
    // Restore invalidates every pre-replacement root slice, including reads that
    // are already past their request check and would otherwise write stale data.
    this.accountOverviewRequest++;
    this.usageRequest++;
    this.myOperationRequest++;
    this.detailRequest++;
    this.detailRefreshRequest++;
    this.kind = LedgerKind.All;
    this.exitTagBatch();
    this.account = ''; this.selectedTagIds = []; this.keyword = '';
    this.pendingAccount = ''; this.pendingTagIds = []; this.activeSwipeId = '';
    this.accountOverviewLoading = false; this.usageLoading = false; this.detailLoading = false;
    this.accountError = ''; this.usageError = '';
    // Never carry the pre-restore net value into a missing-FX or failed account slice.
    this.personalNetMinor = ''; this.personalNetError = '';
    try {
      await this.workspace?.currencySettings.load();
    } catch (error) {
      // Currency catalog refresh must not block the committed restore from reaching the UI.
      Diag.error('Index.refreshAfterRestore.currency', error as Error);
    }
    const applied = await this.reloadLedgerAfterRestore();
    if (this.showDetail) { await this.refreshOpenDetail(); }
    if (!applied) {
      if (this.loadError.length === 0) { this.loadError = I18nText.get($r('app.string.idx_7')); }
      // Never leave pre-restore amounts visible after a successful database replacement.
      this.ledger = undefined; this.recordRows = []; this.books = [];
      this.accountOverview = undefined; this.usage = undefined;
      this.personalNetMinor = ''; this.personalNetError = '';
      this.myOperationCounts = undefined;
      this.accountOverviewLoading = false; this.usageLoading = false;
      this.prepaidCount = 0; this.pendingPrepaidCount = 0;
    }
    return applied && this.loadError.length === 0 && this.accountError.length === 0 && this.usageError.length === 0;
  }

  private async openBookSheet(management: boolean = false): Promise<void> {
    if (!management) {
      await this.measureBookBottomInset();
      await this.prepareBookSelectionMaterial();
    }
    if (this.preview) {
      this.books = [{ id: 'preview-book', name: I18nText.get($r('app.string.idx_8')), revision: 1, archived: false }];
      this.showBookList(management);
      return;
    }
    if (this.workspace === undefined || this.loading) { this.notify(I18nText.get($r('app.string.idx_9'))); return; }
    try {
      this.books = await this.workspace.books();
      this.showBookList(management);
    } catch (_) { this.notify(I18nText.get($r('app.string.idx_10'))); }
  }

  private showBookList(management: boolean): void {
    if (management) { this.openBookManagement(false, undefined); return; }
    this.selectionKind = 0;
    this.showSelection = true;
  }

  private openBookManagement(create: boolean, book: LedgerBook | undefined): void {
    this.bookManagementCreate = create;
    this.bookManagementStart = book;
    this.showSelection = false;
    this.showBookManagement = true;
  }

  private closeBookManagement(): void {
    this.showBookManagement = false;
    this.bookManagementCreate = false;
    this.bookManagementStart = undefined;
    this.loadLedger();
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
    this.openBookManagement(true, undefined);
  }

  private beginEditBook(book: LedgerBook): void {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_11'))); return; }
    this.openBookManagement(false, book);
  }

  /** 切换活跃账本；返回 false 表示切换失败（由调用方提示）。 */
  private async switchBook(book: LedgerBook): Promise<boolean> {
    if (this.preview) { this.showSelection = false; return true; }
    if (this.bookBusy || book.archived || this.workspace === undefined) { return true; }
    if (this.ledger !== undefined && this.ledger.bookId === book.id) {
      this.showSelection = false; return true;
    }
    this.bookBusy = true;
    try {
      await this.workspace.selectBook(book.id);
      await this.loadLedger();
      this.showSelection = false;
      return true;
    } catch (error) {
      Diag.error('Index.switchBook', error as Error);
      return false;
    }
    finally { this.bookBusy = false; }
  }

  /** 账本选择 Sheet 长按归档／恢复；管理页内的同一操作由 BookManagementPage 处理。 */
  private async archiveBook(book: LedgerBook): Promise<void> {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_11'))); return; }
    const workspace = this.workspace;
    if (this.bookBusy || workspace === undefined) { return; }
    this.bookBusy = true;
    try {
      const books = await confirmArchiveBook(this.getUIContext(), workspace, book);
      if (books === undefined) { return; }
      this.books = books;
      if (!book.archived && this.ledger?.bookId === book.id) { await this.loadLedger(); }
      this.notify(!book.archived ? I18nText.get($r('app.string.idx_32')) : I18nText.get($r('app.string.backup_16')));
    } catch (error) { this.notify((error as Error).message); }
    finally { this.bookBusy = false; }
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
    const request = ++this.usageRequest;
    const bookId = workspace.bookId();
    this.usageLoading = true;
    try {
      const usage = await workspace.usageSummary();
      if (request === this.usageRequest && workspace.bookId() === bookId) {
        this.usage = usage; this.usageError = '';
      }
    }
    catch (error) {
      Diag.error('Index.refreshUsage', error);
      if (request === this.usageRequest && workspace.bookId() === bookId) {
        this.usageError = I18nText.get($r('app.string.idx_36'));
      }
    }
    finally { if (request === this.usageRequest) { this.usageLoading = false; } }
  }

  private async refreshAccountOverview(workspace: LedgerWorkspace): Promise<void> {
    const request = ++this.accountOverviewRequest;
    const bookId = workspace.bookId();
    this.accountOverviewLoading = true;
    try {
      const overview = await workspace.accountOverview();
      if (request !== this.accountOverviewRequest || workspace.bookId() !== bookId) { return; }
      this.accountOverview = overview; this.accountError = '';
      if (this.showAccountEditor && this.editingAccount !== undefined) {
        const refreshed = overview.accounts.find((item: AccountProfile): boolean => item.id === this.editingAccount?.id);
        // Keep the draft's original revision so a concurrent metadata edit still conflicts;
        // the editor separately reads the live balance and can rebase only if metadata is unchanged.
        this.editingAccountLive = refreshed;
      }
      if (overview.netMinor.length > 0) {
        this.personalNetMinor = overview.netMinor;
        this.personalNetError = '';
      } else {
        this.personalNetError = (overview.valuationMissing || []).length > 0 ?
          I18nText.get($r('app.string.idx_37')) + (overview.valuationMissing || []).join(I18nText.get($r('app.string.common_3'))) + I18nText.get($r('app.string.idx_38')) : I18nText.get($r('app.string.idx_39'));
      }
    } catch (error) {
      Diag.error('Index.refreshAccountOverview', error);
      if (request === this.accountOverviewRequest && workspace.bookId() === bookId) {
        this.accountError = I18nText.get($r('app.string.idx_40'));
        this.personalNetError = I18nText.get($r('app.string.idx_41'));
      }
    } finally { if (request === this.accountOverviewRequest) { this.accountOverviewLoading = false; } }
  }

  private async refreshAfterDeletion(workspace: LedgerWorkspace): Promise<void> {
    const request = this.ledgerLoadRequest;
    const dataRevision = LedgerDataChange.revision();
    let failed = false;
    this.targetedRefreshes++;
    try {
      const ledger = await workspace.snapshot(this.selectedMonth);
      if (request !== this.ledgerLoadRequest || ledger.bookId !== this.ledger?.bookId || workspace.bookId() !== ledger.bookId) { return; }
      const colors = await workspace.transactionColors(ledger.bookId);
      if (request !== this.ledgerLoadRequest || workspace.bookId() !== ledger.bookId) { return; }
      const books = await workspace.books();
      if (request !== this.ledgerLoadRequest || workspace.bookId() !== ledger.bookId) { return; }
      this.ledger = ledger;
      this.books = books;
      TransactionColors.publish(colors);
      this.ledgerVersion++;
      this.loadError = '';
      const availableTags = new Set(ledger.tags.map((tag: TagChoice) => tag.id));
      this.selectedTagIds = this.selectedTagIds.filter((id: string) => availableTags.has(id));
      // The targeted path must re-read every slice that loadLedger() owns; otherwise
      // advancing lastLoadedRevision would hide changes committed before this refresh.
      await Promise.all([this.refreshAccountOverview(workspace), this.refreshUsage(workspace)]);
      if (request !== this.ledgerLoadRequest || workspace.bookId() !== ledger.bookId) { return; }
      const projects = await workspace.prepaidProjects();
      if (request !== this.ledgerLoadRequest || workspace.bookId() !== ledger.bookId) { return; }
      this.prepaidCount = projects.length;
      let pending = 0;
      for (const project of projects) { if (BigInt(project.remainingMinor) > BigInt(0)) { pending++; } }
      this.pendingPrepaidCount = pending;
      if (this.selectedTab === 4) { this.refreshMyOperationCounts(workspace); }
      this.lastLoadedRevision = Math.max(this.lastLoadedRevision, dataRevision);
    } catch (error) {
      failed = true;
      Diag.error('Index.refreshAfterDeletion', error as Error);
      if (request === this.ledgerLoadRequest) { this.loadError = I18nText.get($r('app.string.idx_42')); }
    } finally {
      this.targetedRefreshes = Math.max(0, this.targetedRefreshes - 1);
      if (failed && request === this.ledgerLoadRequest) {
        // The targeted path did not cover every slice; fall back to a full read
        // instead of leaving lastLoadedRevision pointing at stale data.
        await this.loadLedger();
      } else if (this.targetedRefreshes === 0 && LedgerDataChange.revision() > this.lastLoadedRevision) {
        this.scheduleLedgerReload();
      }
    }
  }

  private openAccount(account: AccountProfile | undefined = undefined): void {
    if (this.preview || this.loading || this.workspace === undefined || this.accountError.length > 0) {
      this.notify(I18nText.get($r('app.string.idx_47'))); return;
    }
    const current = account === undefined ? undefined : this.accountOverview?.accounts.find((item: AccountProfile) => item.id === account.id);
    if (account !== undefined && current === undefined) { this.notify(I18nText.get($r('app.string.idx_48'))); return; }
    this.editingAccount = current; this.editingAccountLive = current; this.showAccountEditor = true;
  }

  private detailAccount(): AccountProfile | undefined {
    return this.accountOverview?.accounts.find((item: AccountProfile) => item.id === this.detailAccountId);
  }

  private openAccountDetail(account: AccountProfile): void {
    if (this.showAccountDetail || this.accountDetailClosing) { return; }
    if (this.preview || this.loading || this.workspace === undefined || this.accountError.length > 0) {
      this.notify(I18nText.get($r('app.string.idx_47'))); return;
    }
    const current = this.accountOverview?.accounts.find((item: AccountProfile) => item.id === account.id);
    if (current === undefined) { this.notify(I18nText.get($r('app.string.idx_48'))); return; }
    this.accountCardReveal = this.measureCardReveal('index-routed-page', 'account-row-' + current.id);
    this.accountRevealProgress = this.accountCardReveal === undefined ? 1 : 0;
    this.detailAccountId = current.id;
    this.transitionSettled = false;
    this.showAccountDetail = true;
  }

  private measureCardReveal(viewportId: string, cardId: string): CardReveal | undefined {
    try {
      const ui = this.getUIContext();
      const components = ui.getComponentUtils();
      const root = components.getRectangleById(viewportId);
      const card = components.getRectangleById(cardId);
      if (root.size.width <= 0 || root.size.height <= 0 || card.size.width <= 0 || card.size.height <= 0) { return undefined; }
      return {
        source: { x: ui.px2vp(card.windowOffset.x - root.windowOffset.x),
          y: ui.px2vp(card.windowOffset.y - root.windowOffset.y),
          width: ui.px2vp(card.size.width), height: ui.px2vp(card.size.height) },
        viewport: { x: ui.px2vp(root.windowOffset.x), y: ui.px2vp(root.windowOffset.y),
          width: ui.px2vp(root.size.width), height: ui.px2vp(root.size.height) },
        dx: 0, dy: 0
      };
    } catch (error) {
      Diag.error('Index.measureCardReveal', error);
      return undefined;
    }
  }

  private startAccountCardReveal(): void {
    const reveal = this.accountCardReveal;
    if (!this.showAccountDetail || reveal === undefined || this.accountRevealProgress !== 0 ||
      this.accountRevealAnimator !== undefined || this.accountDetailClosing) { return; }
    try {
      const ui = this.getUIContext();
      const card = ui.getComponentUtils().getRectangleById('account-detail-summary-card');
      if (card.size.width > 0 && card.size.height > 0) {
        this.accountCardReveal = this.alignCardReveal(reveal, ui.px2vp(card.windowOffset.x), ui.px2vp(card.windowOffset.y));
      }
    } catch (error) { Diag.error('Index.startAccountCardReveal', error); }
    this.playAccountCardReveal(1);
  }

  private alignCardReveal(reveal: CardReveal, targetX: number, targetY: number): CardReveal {
    return {
      source: reveal.source, viewport: reveal.viewport,
      dx: reveal.source.x + reveal.viewport.x - targetX,
      dy: reveal.source.y + reveal.viewport.y - targetY
    };
  }

  private cardRevealClip(reveal: CardReveal | undefined, progress: number): RectShape | undefined {
    if (reveal === undefined || progress >= 1) { return undefined; }
    if (progress <= 0) { return new RectShape({ width: 0, height: 0 }); }
    const remaining = 1 - progress;
    return new RectShape({
      width: reveal.source.width * remaining + reveal.viewport.width * progress,
      height: reveal.source.height * remaining + reveal.viewport.height * progress
    }).radius(16 * remaining).offset({ x: reveal.source.x * remaining, y: reveal.source.y * remaining });
  }

  private createCardRevealAnimator(begin: number, end: number): AnimatorResult {
    return this.getUIContext().createAnimator({
      duration: CARD_REVEAL_MS, easing: 'ease-in-out', delay: 0,
      fill: 'both', direction: 'normal', iterations: 1, begin: begin, end: end
    });
  }

  private playAccountCardReveal(end: number): void {
    this.cancelAccountCardReveal();
    try {
      const animation = this.createCardRevealAnimator(this.accountRevealProgress, end);
      this.accountRevealAnimator = animation;
      animation.onFrame = (progress: number) => {
        if (this.accountRevealAnimator === animation) { this.accountRevealProgress = Math.max(0, Math.min(1, progress)); }
      };
      animation.onFinish = () => {
        if (this.accountRevealAnimator !== animation) { return; }
        this.accountRevealAnimator = undefined;
        this.accountRevealProgress = end;
        if (end === 0) { this.finishAccountDetailClose(); }
      };
      animation.play();
    } catch (error) {
      Diag.error('Index.playAccountCardReveal', error);
      this.accountRevealAnimator = undefined;
      this.accountRevealProgress = end;
      if (end === 0) { this.finishAccountDetailClose(); }
    }
  }

  private cancelAccountCardReveal(): void {
    const running = this.accountRevealAnimator;
    this.accountRevealAnimator = undefined;
    try { running?.cancel(); }
    catch (error) { Diag.error('Index.cancelAccountCardReveal', error); }
  }

  private finishAccountDetailClose(): void {
    this.showAccountDetail = false;
    this.detailAccountId = '';
    this.accountDetailClosing = false;
    this.accountCardReveal = undefined;
    this.accountRevealProgress = 1;
  }

  private closeAccountDetail(animate: boolean = true): void {
    if (!this.showAccountDetail || this.accountDetailClosing) { return; }
    this.showDetailPrepaid = false; this.detailPrepaidProjectId = ''; this.detailPrepaidInitialAction = '';
    this.showDetailAdjustments = false;
    if (!animate || this.detailAccount() === undefined || this.accountCardReveal === undefined || this.accountRevealProgress === 0) {
      this.cancelAccountCardReveal();
      this.finishAccountDetailClose();
      return;
    }
    this.accountDetailClosing = true;
    this.playAccountCardReveal(0);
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
        this.closeAccountDetail(false);
        await this.loadLedger();
        this.notify(I18nText.get($r('app.string.idx_54')));
      } catch (_) { this.notify(I18nText.get($r('app.string.idx_56'))); }
      finally { this.accountSaving = false; }
    }).catch(() => {});
  }

  private async accountSaved(): Promise<void> {
    this.showAccountEditor = false; this.editingAccount = undefined; this.editingAccountLive = undefined;
    await this.loadLedger(); this.notify(I18nText.get($r('app.string.idx_49')));
  }

  private archiveAccount(): void {
    const account = this.editingAccountLive ?? this.editingAccount;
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
        this.showAccountEditor = false; this.editingAccount = undefined; this.editingAccountLive = undefined; await this.loadLedger();
        this.notify(archive ? I18nText.get($r('app.string.idx_54')) : I18nText.get($r('app.string.idx_55')));
      } catch (_) { this.notify(I18nText.get($r('app.string.idx_56'))); }
      finally { this.accountSaving = false; }
    }).catch(() => {});
  }

  @Builder
  private accountsPage() {
    AccountsPage({ overview: this.accountOverview, loading: this.loading, error: this.accountError || this.loadError,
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
      refreshToken: this.ledgerVersion,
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
      }.width('100%').height('100%').visibility(this.coveredVisibility(this.showPrepaid))
      if (this.showPrepaid) {
        Column() { this.prepaidPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
    }.width('100%').height('100%')
  }

  @Builder
  private tagManagementPage() {
    TagManagementPage({
      workspace: this.workspace,
      onCreated: (id: string) => { if (this.showExpense) { this.expenseCreatedOption = 'tags:' + id; } },
      onRegisterBack: (handler: () => boolean) => { this.tagBackHandler = handler; },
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
      refreshToken: this.ledgerVersion,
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
        if (this.showDetail) { this.refreshOpenDetail(); }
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
      refreshToken: this.ledgerVersion,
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
      onClose: () => { this.showBackupRestore = false; },
      onOpenHuaweiCloud: () => { this.showHuaweiCloud = true; },
      onOpenWebDav: () => { this.showWebDavBackup = true; },
      onOpenLocalBackup: () => { this.showLocalBackupRestore = true; }
    })
  }

  @Builder
  private localBackupRestorePage() {
    LocalBackupRestorePage({
      getBackup: () => this.workspace?.backup,
      ready: !this.preview && !this.loading && !this.deleting && this.loadError.length === 0 && this.ledger !== undefined,
      onBusy: (busy: boolean) => { this.backupBusy = busy; },
      onClose: () => { if (!this.backupBusy) { this.showLocalBackupRestore = false; } },
      onRecoveryRequired: () => { this.showRecoveryError(); },
      onRestored: async (): Promise<boolean> => this.refreshAfterRestore()
    })
  }

  @Builder
  private webDavBackupPage() {
    WebDavBackupPage({
      getBackup: () => this.workspace?.backup,
      ready: !this.preview && !this.loading && !this.deleting && this.loadError.length === 0 && this.ledger !== undefined,
      onBusy: (busy: boolean) => { this.backupBusy = busy; },
      onClose: () => { if (!this.backupBusy) { this.showWebDavBackup = false; } },
      onRecoveryRequired: () => { this.showRecoveryError(); },
      onRestored: async (): Promise<boolean> => this.refreshAfterRestore()
    })
  }

  private closeMemberCenter(): void {
    this.showMemberCenter = false;
    this.isMember = MembershipStore.isMember();
  }

  @Builder
  private memberCenterPage() {
    MemberCenterPage({
      onClose: () => { this.closeMemberCenter(); },
      onRegisterBack: (handler: () => boolean) => { this.memberCenterBackHandler = handler; }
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
      onRestored: async (): Promise<boolean> => this.refreshAfterRestore()
    })
  }

  @Builder
  private ledgerImportPage() {
    LedgerImportPage({
      workspace: this.workspace,
      monthKey: this.selectedMonth,
      transactionColorSelection: this.transactionColorSelection,
      externalUri: this.externalImportUri,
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
      refreshToken: this.ledgerVersion,
      monthKey: this.selectedMonth,
      accountProfiles: this.accountError.length === 0 ? (this.accountOverview?.accounts || []) : [],
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onClose: () => { this.showLedgerExport = false; }
    })
  }

  @Builder
  private accountDetailPage(account: AccountProfile | undefined) {
    if (account !== undefined) {
      Column() {
        AccountDetailPage({ workspace: this.workspace, account: account, refreshToken: this.ledgerVersion,
          sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
          segmentMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.segment : undefined,
          weekStartDay: this.weekStartDay,
        onSummaryLayout: () => { this.startAccountCardReveal(); },
        onClose: () => { this.closeAccountDetail(); },
        onEdit: (value: AccountProfile) => { this.openAccount(value); },
        onDelete: (value: AccountProfile) => { this.deleteAccountFromDetail(value); },
        onOpenEntry: (transactionId: string, sourceCardId?: string, title?: string) => {
          this.openDetail(transactionId, false, sourceCardId || '', { title: title || '' });
        },
        onEditEntry: (transactionId: string) => { this.openDetail(transactionId, true); },
        onDeleteEntry: (item: AccountStatementItem, label: string) => { this.deleteStatementEntry(item, label); },
        onOpenPrepaid: (projectId: string, action: string) => { this.openDetailPrepaid(projectId, action); },
        onOpenAdjustments: () => { this.showDetailAdjustments = true; },
        onOpenInstallments: () => { this.openInstallmentManageForAccount(account.id, account.name); },
        onEntryTagsSaved: () => { this.loadLedger(); this.notify(I18nText.get($r('app.string.entrytag_updated'))); },
        onBatchTagsApplied: (result: TransactionTagBatchResult) => { this.loadLedger(); this.notifyTagBatch(result); },
        onRegisterTagBack: (handler: () => boolean) => { this.accountTagBackHandler = handler; },
        editable: !this.preview, busy: this.deleting,
        menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined })
      }.width('100%').height('100%')
        .translate({ x: this.parallaxX(this.showAccountEditor || this.showDetailPrepaid || this.showDetailAdjustments) })
        .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
    }
  }

  @Builder
  private detailPrepaidPage() {
    PrepaidPage({ returnToCaller: true,
      refreshToken: this.ledgerVersion,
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
      refreshToken: this.ledgerVersion,
      onClose: () => { this.showDetailAdjustments = false; } })
  }

  @Builder
  private accountEditorPage() {
    AccountEditor({ workspace: this.workspace, original: this.editingAccount, liveAccount: this.editingAccountLive,
      operationBusy: this.accountSaving,
      refreshToken: this.ledgerVersion,
      onCreated: (id: string) => { if (this.showExpense) { this.expenseCreatedOption = 'accounts:' + id; } },
      sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onClose: () => { if (!this.accountSaving) {
        this.showAccountEditor = false; this.editingAccount = undefined; this.editingAccountLive = undefined;
      } },
      onBusy: (busy: boolean) => { this.accountSaving = busy; }, onSaved: () => { this.accountSaved(); },
      onArchive: () => { this.archiveAccount(); } })
  }

  private openExpense(fromPrepaid: boolean = false): void {
    if (this.backupBusy || this.detailClosing || this.entryRevealProgress < 1) { return; }
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_58'))); return; }
    if (this.loading || this.workspace === undefined || this.loadError.length > 0 || this.ledger === undefined) {
      this.notify(I18nText.get($r('app.string.idx_59'))); return;
    }
    this.editingEntry = undefined;
    if (this.showDetail || this.detailLoading) { this.closeDetail(false); }
    this.expenseFromPrepaid = fromPrepaid;
    this.expenseSlidesVertically = !fromPrepaid;
    if (fromPrepaid) { this.showPrepaid = false; }
    this.showExpense = true;
  }

  private openPrepaidAction(entry: LedgerEntry, action: string): void {
    if (this.preview || this.workspace === undefined || this.loading || this.deleting || this.prepaidBusy || !entry.prepaidId) { return; }
    this.activeSwipeId = ''; this.dismissPrepaidNotice();
    this.prepaidProjectId = entry.prepaidId; this.prepaidInitialAction = action;
    this.showPrepaid = true;
  }

  private async openDetail(id: string, edit: boolean = false, sourceCardId: string = '', labels?: EntryCardLabels): Promise<void> {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_60'))); return; }
    if (this.workspace === undefined || this.detailLoading || this.detailClosing || this.deleting ||
      this.detailAttachmentBusy || this.entryRevealProgress < 1 ||
      (sourceCardId.startsWith('account-receipt-') && this.accountRevealProgress < 1)) { return; }
    const prepaid=this.ledger?.entries.find((item:SavedLedgerEntry)=>item.id===id)?.prepaidId;
    if (prepaid) { this.prepaidProjectId=prepaid; this.showPrepaid=true; return; }
    const fromCard = !this.showDetail && sourceCardId.length > 0;
    const sourceTab = this.selectedTab;
    const sourceSearch = this.showSearchPage;
    const sourceBills = this.showBillDetails;
    const sourceAccount = this.detailAccountId;
    const sourceSubpage = this.subpageOpen();
    const sourceStillOpen = (): boolean => sourceTab === this.selectedTab && sourceSearch === this.showSearchPage &&
      sourceBills === this.showBillDetails && sourceAccount === this.detailAccountId && sourceSubpage === this.subpageOpen();
    this.activeSwipeId = ''; this.detailId = id; this.detail = undefined;
    this.detailOrigin = sourceCardId.length > 0 ? this.detailOriginFor(sourceCardId) : this.currentDetailOrigin();
    this.detailLoading = true; this.detailError = ''; this.detailAttachmentError = '';
    if (!fromCard) { this.showDetail = true; }
    const request = ++this.detailRequest;
    this.detailRefreshRequest++;
    const dataRevision = LedgerDataChange.revision();
    try {
      const detail = await this.workspace.entryDetail(id);
      if (request !== this.detailRequest || (fromCard && !sourceStillOpen())) { return; }
      if (fromCard) {
        this.entryCardReveal = this.measureEntryCardReveal(sourceCardId);
        this.entryRevealProgress = this.entryCardReveal === undefined ? 1 : 0;
        this.detailSourceCardId = sourceCardId;
        this.detailSourceLabels = labels;
        this.detail = detail;
        this.detailId = detail.id;
        this.detailLoading = false;
        this.showDetail = true;
      } else if (this.showDetail) {
        this.detail = detail; this.detailId = detail.id;
        if (edit && id === detail.id) { this.editDetail(); }
        else if (edit) { this.notify(I18nText.get($r('app.string.idx_61'))); }
      }
      // A commit that landed while entryDetail() was reading must not be masked by
      // the older snapshot; refresh in place once the receipt has data.
      if (request === this.detailRequest && this.detail !== undefined &&
        LedgerDataChange.revision() !== dataRevision) {
        this.refreshOpenDetail();
      }
    } catch (error) {
      Diag.error('Index.openDetail', error);
      if (request === this.detailRequest && (!fromCard || sourceStillOpen())) {
        this.detailError = I18nText.get($r('app.string.idx_62'));
        if (fromCard) { this.showDetail = true; }
      }
    } finally { if (request === this.detailRequest) { this.detailLoading = false; } }
  }

  /**
   * Refresh the open receipt in place after a committed write. This deliberately
   * bypasses openDetail()'s reveal/loading gates: those protect the card transition,
   * not the data, and reusing the user retry path would blank the receipt.
   */
  private async refreshOpenDetail(): Promise<void> {
    const workspace = this.workspace;
    const id = this.detailId;
    if (!this.showDetail || this.detailClosing || this.detail === undefined || workspace === undefined || id.length === 0) { return; }
    const request = ++this.detailRefreshRequest;
    try {
      const detail = await workspace.entryDetail(id);
      if (request === this.detailRefreshRequest && this.showDetail && !this.detailClosing &&
        this.detailId === id && this.detail?.id === id) {
        this.detail = detail;
      }
    } catch (error) {
      Diag.error('Index.refreshOpenDetail', error as Error);
      if ((error as Error).message === 'TRANSACTION_NOT_FOUND' && request === this.detailRefreshRequest &&
        this.showDetail && this.detailId === id) {
        this.closeDetail(false);
      }
    }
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
    this.expenseSlidesVertically = false;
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

  private measureEntryCardReveal(sourceCardId: string): CardReveal | undefined {
    const cardId = sourceCardId.startsWith('home-receipt-') ? sourceCardId.slice('home-receipt-'.length) : sourceCardId;
    const reveal = this.measureCardReveal('index-detail-viewport', cardId);
    if (reveal === undefined) { return undefined; }
    const card = reveal.source;
    if (card.x >= reveal.viewport.width || card.y >= reveal.viewport.height ||
      card.x + card.width <= 0 || card.y + card.height <= 0) { return undefined; }
    return reveal;
  }

  private startEntryCardReveal(source: string, area: Area): void {
    const reveal = this.entryCardReveal;
    if (!this.showDetail || !this.entryRevealFor(source) || reveal === undefined || this.entryRevealProgress !== 0 ||
      this.entryRevealAnimator !== undefined || this.detailClosing ||
      Number(area.width) <= 0 || Number(area.height) <= 0) { return; }
    const openingReveal = this.alignCardReveal(reveal, Number(area.globalPosition.x), Number(area.globalPosition.y));
    // The receipt has laid out at its final position while the zero-size clip still shows the source card.
    this.setEntryCardReveal(openingReveal);
    this.playEntryCardReveal(1);
  }

  private playEntryCardReveal(end: number): void {
    this.cancelEntryCardReveal();
    try {
      const animation = this.createCardRevealAnimator(this.entryRevealProgress, end);
      this.entryRevealAnimator = animation;
      animation.onFrame = (progress: number) => {
        if (this.entryRevealAnimator === animation) { this.entryRevealProgress = Math.max(0, Math.min(1, progress)); }
      };
      animation.onFinish = () => {
        if (this.entryRevealAnimator !== animation) { return; }
        this.entryRevealAnimator = undefined;
        this.finishEntryCardReveal(end);
      };
      animation.play();
    } catch (error) {
      Diag.error('Index.playEntryCardReveal', error);
      this.cancelEntryCardReveal();
      this.finishEntryCardReveal(end);
    }
  }

  private finishEntryCardReveal(end: number): void {
    if (end === 0) {
      this.finishEntryDetailClose();
    } else {
      this.entryRevealProgress = 1;
      this.entryReceiptMotion = undefined;
    }
  }

  private cancelEntryCardReveal(): void {
    const running = this.entryRevealAnimator;
    this.entryRevealAnimator = undefined;
    try { running?.cancel(); }
    catch (error) { Diag.error('Index.cancelEntryCardReveal', error); }
  }

  private finishEntryDetailClose(): void {
    this.showDetail = false;
    this.detail = undefined;
    this.detailSourceCardId = '';
    this.detailOrigin = '';
    this.detailSourceLabels = undefined;
    this.entryCardReveal = undefined;
    this.entryReceiptMotion = undefined;
    this.entryRevealProgress = 1;
    this.detailClosing = false;
  }

  private measureReceiptElementMotion(element: string, destinationId: string, reveal: CardReveal): ReceiptElementMotion | undefined {
    const bounds = this.measureCardReveal('entry-detail-' + this.detailSourceCardId + '-' + element, destinationId);
    if (bounds === undefined) { return undefined; }
    // Measure from the detail element's centre, then subtract the page's own translation.
    return {
      x: bounds.source.x + (bounds.source.width - bounds.viewport.width) / 2 - reveal.dx,
      y: bounds.source.y + (bounds.source.height - bounds.viewport.height) / 2 - reveal.dy,
      scale: Math.min(bounds.source.width / bounds.viewport.width, bounds.source.height / bounds.viewport.height)
    };
  }

  private measureReceiptAccountMotion(role: string, accountId: string, name: string, reveal: CardReveal): ReceiptAccountMotion | undefined {
    if (!accountId || !name) { return undefined; }
    const cardId = this.detailSourceCardId;
    if (cardId.startsWith('home-receipt-')) {
      const target = cardId + '-' + role + '-' + accountId;
      const icon = this.measureReceiptElementMotion(role + '-icon', target + '-icon', reveal);
      const accountName = this.measureReceiptElementMotion(role + '-name', target + '-name', reveal);
      return icon === undefined && accountName === undefined ? undefined : { icon: icon, name: accountName };
    }
    if (role === 'from-account' && this.detailSourceLabels?.accountName === name &&
      (cardId.startsWith('bill-receipt-') || cardId.startsWith('search-receipt-'))) {
      const accountName = this.measureReceiptElementMotion(role + '-name', cardId + '-account-name', reveal);
      return accountName === undefined ? undefined : { icon: undefined, name: accountName };
    }
    return undefined;
  }

  private setEntryCardReveal(reveal: CardReveal): void {
    const detail = this.detail;
    if (detail === undefined) { return; }
    const sourceId = this.detailSourceCardId;
    const home = sourceId.startsWith('home-receipt-');
    const iconId = home ? 'ledger-category-disc-' + detail.id : sourceId + '-icon';
    const titleId = home ? 'ledger-entry-title-' + detail.id : sourceId + '-title';
    const title = detail.kind === 'transfer' ? transferPurposeLabel(detail.transferPurpose || 'transfer') : detail.categoryName;
    this.entryReceiptMotion = {
      icon: this.measureReceiptElementMotion('icon', iconId, reveal),
      amount: this.measureReceiptElementMotion('amount', sourceId + '-amount', reveal),
      title: title && this.detailSourceLabels?.title === title ?
        this.measureReceiptElementMotion('title', titleId, reveal) : undefined,
      fromAccount: this.measureReceiptAccountMotion('from-account', detail.accountId, detail.accountName, reveal),
      toAccount: detail.kind === 'transfer' ?
        this.measureReceiptAccountMotion('to-account', detail.toAccountId || '', detail.toAccountName || '', reveal) : undefined
    };
    this.entryCardReveal = reveal;
  }

  private closeDetail(animate: boolean = true): void {
    if (this.detailClosing) { return; }
    this.detailRequest++;
    this.detailRefreshRequest++;
    this.detailLoading = false;
    const reveal = this.entryCardReveal;
    if (!animate || !this.showDetail || this.detail === undefined || reveal === undefined || this.entryRevealProgress === 0) {
      this.cancelEntryCardReveal();
      this.finishEntryDetailClose();
      return;
    }
    if (this.entryRevealProgress === 1) {
      // 列表编辑或刷新后，优先缩回卡片当前的位置。
      const current = this.measureEntryCardReveal(this.detailSourceCardId);
      if (current === undefined || current.viewport.width !== reveal.viewport.width ||
        current.viewport.height !== reveal.viewport.height) {
        this.cancelEntryCardReveal();
        this.finishEntryDetailClose();
        return;
      }
      const closingReveal = this.alignCardReveal(current,
        reveal.source.x + reveal.viewport.x - reveal.dx, reveal.source.y + reveal.viewport.y - reveal.dy);
      this.setEntryCardReveal(closingReveal);
    }
    this.detailClosing = true;
    this.playEntryCardReveal(0);
  }

  private closeEditor(): void {
    if (this.preparingSavedExpenseExit) { return; }
    this.showExpense = false; this.editingEntry = undefined;
    if (this.expenseFromPrepaid) {
      this.expenseFromPrepaid = false; this.showPrepaid = true; return;
    }
    if (this.showDetail) { this.refreshOpenDetail(); }
  }

  private async expenseSaved(date: string): Promise<void> {
    const edited = this.editingEntry !== undefined;
    if (this.expenseFromPrepaid) {
      this.showExpense = false; this.editingEntry = undefined; this.expenseFromPrepaid = false;
      await this.loadLedger(); this.showPrepaid = true;
      return;
    }
    const slideOutAfterReload = this.expenseSlidesVertically;
    if (slideOutAfterReload) {
      this.preparingSavedExpenseExit = true;
      // The index property changes the page without starting a horizontal HdsTabs animation.
      this.selectedTab = 0;
    } else {
      this.switchTab(0);
      this.showExpense = false; this.editingEntry = undefined;
    }
    this.selectedMonth = MonthlyBudget.monthForDate(date, this.ledger?.monthStartDay || 1);
    this.kind = LedgerKind.All;
    this.account = ''; this.selectedTagIds = []; this.keyword = '';
    if (!slideOutAfterReload) { this.bodyScroller.scrollTo({ xOffset: 0, yOffset: 0 }); }
    try {
      await this.loadLedger();
    } finally {
      if (slideOutAfterReload) {
        this.preparingSavedExpenseExit = false;
        this.showExpense = false;
        this.bodyScroller.scrollTo({ xOffset: 0, yOffset: 0 });
      }
    }
    if (edited) { await this.refreshOpenDetail(); this.notify(I18nText.get($r('app.string.idx_63'))); }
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

  private entryRevealFor(source: string): boolean {
    return this.entryCardReveal !== undefined && source.length > 0 && this.detailSourceCardId.startsWith(source);
  }

  private detailOriginFor(sourceCardId: string): string {
    for (const prefix of ['home-receipt-', 'account-receipt-', 'bill-receipt-', 'search-receipt-']) {
      if (sourceCardId.startsWith(prefix)) { return prefix; }
    }
    return this.currentDetailOrigin();
  }

  private currentDetailOrigin(): string {
    if (this.showSearchPage) { return 'search-receipt-'; }
    if (this.showBillDetails) { return 'bill-receipt-'; }
    if (this.showAccountDetail) { return 'account-receipt-'; }
    return 'home-receipt-';
  }

  /** Only the page that opened the receipt may mount it; otherwise every kept-alive
   * tab runs its own detail lifecycle and duplicate reads on every commit. */
  private detailOriginIs(source: string): boolean {
    return this.detailOrigin === source;
  }

  private entrySourceCovered(): boolean {
    return this.showDetail && this.entryRevealProgress >= 1;
  }

  @Builder
  private detailLayer(source: string = '') {
    Stack() {
      Column() { this.detailPage(source) }.width('100%').height('100%')
        .translate({ x: this.entryRevealFor(source) ? (this.entryCardReveal?.dx || 0) * (1 - this.entryRevealProgress) : 0,
          y: this.entryRevealFor(source) ? (this.entryCardReveal?.dy || 0) * (1 - this.entryRevealProgress) : 0 })
    }.width('100%').height('100%')
      .clipShape(this.entryRevealFor(source) ? this.cardRevealClip(this.entryCardReveal, this.entryRevealProgress) : undefined)
      .transition(this.entryRevealFor(source) ? TransitionEffect.IDENTITY :
        TransitionEffect.scale({ x: 0.92, y: 0.92 })
          .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
  }

  @Builder
  private detailPage(source: string) {
    EntryDetailPage({ workspace: this.workspace, refreshToken: this.ledgerVersion, accounts: this.editAccounts(),
      accountProfiles: this.accountError.length === 0 ? this.accountOverview?.accounts || [] : [],
      menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      onRecoveryChanged: async (): Promise<void> => { await this.loadLedger(); if (this.showDetail) { await this.refreshOpenDetail(); } },
      entry: this.detail, loading: this.detailLoading, error: this.detailError,
      receiptElementId: this.entryRevealFor(source) ? 'entry-detail-' + this.detailSourceCardId : '',
      receiptMotion: this.entryRevealFor(source) ? this.entryReceiptMotion : undefined,
      receiptCardFraction: 1 - this.entryRevealProgress,
      onReceiptLayout: (area: Area) => { this.startEntryCardReveal(source, area); },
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
      onRegisterBack: (handler: () => boolean) => { this.detailBackHandler = handler; },
      onClose: () => { this.closeDetail(); }, onEdit: () => { this.editDetail(); },
      onRefresh: () => { this.refreshOpenDetail(); },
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

  private deleteErrorText(error: Error): string {
    const code = error.message || '';
    if (code.includes('INSTALLMENT_SOURCE_LOCKED')) { return installmentErrorText('INSTALLMENT_SOURCE_LOCKED'); }
    if (code.includes('INSTALLMENT_REPAYMENT_LOCKED')) { return installmentErrorText('INSTALLMENT_REPAYMENT_LOCKED'); }
    if (code.includes('TRANSACTION_NOT_FOUND')) { return I18nText.get($r('app.string.idx_62')); }
    return recoveryError(error);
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
      catch (error) { this.notify(this.deleteErrorText(error as Error)); return; }
      this.activeSwipeId = '';
      if (this.showDetail && (this.detailId === entry.id || this.detail?.id === entry.id)) { this.closeDetail(false); }
      // Refresh both views after the committed write without replacing the list with a loading view.
      await this.refreshAfterDeletion(workspace);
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
    if (!this.showExpense || this.savingExpense || this.preparingSavedExpenseExit) { return; }
    this.expenseCreatedOption = '';
    if (kind === 'categories') { this.showCategories = true; }
    else if (kind === 'tags') { this.showTags = true; }
    else if (kind === 'natures') { this.showSpendingNatures = true; }
    else if (kind === 'accounts') { this.editingAccount = undefined; this.editingAccountLive = undefined; this.showAccountEditor = true; }
  }

  @Builder
  private expenseWithManagement() {
    Stack() {
      // Keep the draft component mounted so text, attachments, and keyboard state survive management.
      Column() { this.expensePage() }.width('100%').height('100%')
        .visibility(this.coveredVisibility(this.expenseManagementVisible()))
        .translate({ x: this.parallaxX(this.expenseManagementVisible()) })
        .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
      if (this.showCategories) {
        Column() { this.categoryManagementPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showTags) {
        Column() { this.tagManagementPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showSpendingNatures) {
        Column() { this.spendingNaturePage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showAccountEditor) {
        Column() { this.accountEditorPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
    }.width('100%').height('100%')
  }

  @Builder
  private expensePage() {
    if (this.workspace !== undefined && this.ledger !== undefined) {
      ExpenseEditor({ workspace: this.workspace, bookId: this.ledger.bookId, bookCurrencyId: this.bookCode(), initialPrepaid: this.expenseFromPrepaid,
        chipMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.chip : undefined,
        chipSelectedMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.selectedChip : undefined,
        chipEmptyMaterial: this.filterMaterials?.empty,
        sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
        editingEntry: this.editingEntry, categories: this.editCategories(), incomeCategories: this.editCategories(true), accounts: this.editAccounts(),
        recentAccountIds: this.ledger.recentAccountIds,
        spendingNatures: this.editSpendingNatures(),
        accountProfiles: this.accountError.length === 0 ? (this.accountOverview?.accounts || []) : [],
        tags: this.editTags(), managementCreatedOption: this.expenseCreatedOption, managementVisible: this.expenseManagementVisible(),
        onManage: (kind: string) => { this.openExpenseManagement(kind); },
        onSavingChange: (saving: boolean) => { this.savingExpense = saving; },
        onClose: () => { this.closeEditor(); }, onSaved: (date: string) => { this.expenseSaved(date); } })
    }
  }

  onBackPress(): boolean {
    if (this.showEntryTagSheet) { this.showEntryTagSheet = false; return true; }
    if (this.detailClosing || this.accountDetailClosing) { return true; }
    if (this.detailLoading && !this.showDetail) { this.closeDetail(); return true; }
    if (this.showAccountSort) { if (!this.accountSortBackHandler()) { this.showAccountSort = false; } return true; }
    if (this.showPrivacyPage) { if (!this.privacyBackHandler()) { this.showPrivacyPage = false; } return true; }
    if (this.supportPage !== '') { if (!this.supportBackHandler()) { this.supportPage = ''; } return true; }
    if (this.showBookManagement) { if (!this.bookManagementBackHandler()) { this.closeBookManagement(); } return true; }
    if (this.showHuaweiCloud) { if (!this.backupBusy) { this.showHuaweiCloud = false; } return true; }
    if (this.showMemberCenter) { if (!this.memberCenterBackHandler()) { this.closeMemberCenter(); } return true; }
    if (this.showWebDavBackup) { if (!this.backupBusy) { this.showWebDavBackup = false; } return true; }
    if (this.showLocalBackupRestore) { if (!this.backupBusy) { this.showLocalBackupRestore = false; } return true; }
    if (this.showBackupRestore) { if (!this.backupBusy) { this.showBackupRestore = false; } return true; }
    if (this.showSettings) { if (!this.settingsBackHandler()) { this.showSettings = false; } return true; }
    if (this.showExchangeRates) { this.showExchangeRates = false; return true; }
    if (this.showPrepaid) { if (!this.prepaidBusy) { this.prepaidBackHandler(); } return true; }
    if (this.showBudgetPage) { this.showBudgetPage = false; this.loadLedger(); return true; }
    if (this.showCategories) {
      if (this.categoryBackHandler()) { return true; }
      this.showCategories = false; this.loadLedger(); return true;
    }
    if (this.showTags) {
      if (!this.tagBackHandler()) { this.showTags = false; this.loadLedger(); }
      return true;
    }
    if (this.showLedgerImport) {
      if (!this.ledgerImportBackHandler()) { this.showLedgerImport = false; this.loadLedger(); }
      return true;
    }
    if (this.showLedgerExport) { this.showLedgerExport = false; return true; }
    if (this.showSpendingNatures) { this.showSpendingNatures = false; this.loadLedger(); return true; }
    if (this.showAccountEditor) { if (!this.accountSaving) {
      this.showAccountEditor = false; this.editingAccount = undefined; this.editingAccountLive = undefined;
    } return true; }
    if (this.showExpense) { if (!this.savingExpense) { this.closeEditor(); } return true; }
    // 周期规则编辑最深；管理页之下打开的账目详情由下方 showDetail 分支先关闭。
    if (this.showRecurrenceEdit) { if (!this.recurrenceEditBackHandler()) { this.showRecurrenceEdit = false; } return true; }
    if (this.showInstallmentEdit) { if (!this.installmentEditBackHandler()) { this.showInstallmentEdit = false; } return true; }
    if (this.showInstallmentDetail && !this.installmentEntryDetailOpen) {
      if (!this.installmentDetailBackHandler()) { this.closeInstallmentDetail(); }
      return true;
    }
    if (this.showDetail) {
      if (!this.detailBackHandler() && !this.deleting && !this.detailAttachmentBusy) { this.closeDetail(); }
      return true;
    }
    if (this.showDetailPrepaid) { if (!this.prepaidBusy) { this.prepaidBackHandler(); } return true; }
    if (this.showDetailAdjustments) { this.showDetailAdjustments = false; return true; }
    if (this.showShareManage) { this.showShareManage = false; return true; }
    if (this.showRecurrenceManage) { this.closeRecurrenceManage(); return true; }
    if (this.showInstallmentManage) { this.showInstallmentManage = false; return true; }
    if (this.showAccountDetail) {
      if (!this.accountTagBackHandler()) { this.closeAccountDetail(); }
      return true;
    }
    if (this.showSearchPage) {
      if (!this.searchTagBackHandler()) {
        this.getUIContext().getFocusController().clearFocus(); this.showSearchPage = false;
      }
      return true;
    }
    if (this.showBillDetails) {
      if (!this.billTagBackHandler()) { this.showBillDetails = false; }
      return true;
    }
    if (this.tagBatchActive) { this.exitTagBatch(); return true; }
    return false;
  }

  aboutToDisappear(): void {
    LedgerDataChange.unsubscribe(this.ledgerChangeListener);
    if (this.ledgerReloadTimer !== 0) { clearTimeout(this.ledgerReloadTimer); this.ledgerReloadTimer = 0; }
    this.ledgerReloadScheduled = false;
    this.ledgerLoadRequest++;
    this.accountOverviewRequest++;
    this.usageRequest++;
    this.myOperationRequest++;
    this.detailRequest++;
    this.detailRefreshRequest++;
    this.cancelAccountCardReveal();
    this.cancelEntryCardReveal();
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
    const bottomTabBarVisible = !this.subpageOpen() && !(this.showDetail && !this.showSearchPage);
    this.snackBar.show({ icon: $r('sys.symbol.info_circle') }, { content: message }, {
      operationType: SnackBarOperationType.CLOSE_BUTTON_ONLY,
      onCloseButtonClick: () => { this.snackBar?.dismiss(); }, closeButtonAccessibilityText: $r('app.string.idx_74')
    }, {
      duration: 3000,
      keyboardDownAvoidHeight: bottomTabBarVisible ?
        LengthMetrics.vp(HOME_TAB_BAR_HEIGHT_VP + HOME_TAB_BAR_BOTTOM_MARGIN_VP + HOME_SNACKBAR_TAB_GAP_VP) : undefined,
      pressBackCallback: () => {
        // HDS owns back dispatch while its overlay is visible; preserve the page's navigation rules.
        this.snackBar?.dismiss();
        this.onBackPress();
      }
    });
  }

  private notifyTagBatch(result: TransactionTagBatchResult): void {
    if (result.changedCount === 0 || result.undo === undefined) {
      this.notify(I18nText.get($r('app.string.entrytag_batch_noop')));
      return;
    }
    const undo = result.undo;
    const message = result.operation === 'add' && result.capSkippedCount > 0 ?
      I18nText.format($r('app.string.entrytag_batch_add_done_cap'), result.changedCount, result.capSkippedCount) :
      I18nText.format(result.operation === 'add' ?
        $r('app.string.entrytag_batch_add_done') : $r('app.string.entrytag_batch_remove_done'), result.changedCount);
    if (this.snackBar === undefined) { this.snackBar = new HdsSnackBar(this.getUIContext()); }
    this.dismissPrepaidNotice();
    this.snackBar.dismiss();
    const bottomTabBarVisible = !this.subpageOpen() && !(this.showDetail && !this.showSearchPage);
    this.snackBar.show({ icon: $r('sys.symbol.info_circle') }, { content: message }, {
      operationType: SnackBarOperationType.TEXT_WITH_CLOSE,
      content: $r('app.string.entrytag_undo'),
      contentColor: ColorMetrics.resourceColor($r('app.color.xq_font_emphasize')),
      contentAccessibilityText: $r('app.string.entrytag_undo'),
      onContentClick: () => { this.undoTagBatch(undo); },
      onCloseButtonClick: () => { this.snackBar?.dismiss(); },
      closeButtonAccessibilityText: $r('app.string.idx_74')
    }, {
      duration: 6000,
      keyboardDownAvoidHeight: bottomTabBarVisible ?
        LengthMetrics.vp(HOME_TAB_BAR_HEIGHT_VP + HOME_TAB_BAR_BOTTOM_MARGIN_VP + HOME_SNACKBAR_TAB_GAP_VP) : undefined,
      pressBackCallback: () => {
        this.snackBar?.dismiss();
        this.onBackPress();
      }
    });
  }

  private undoTagBatch(undo: TransactionTagBatchUndo): void {
    if (this.tagUndoBusy || this.workspace === undefined) { return; }
    this.tagUndoBusy = true;
    this.snackBar?.dismiss();
    const workspace = this.workspace;
    workspace.undoTransactionTagBatch(undo).then(async (result: TransactionTagBatchUndoResult) => {
      await this.loadLedger();
      this.notify(result.skippedCount > 0 ?
        I18nText.format($r('app.string.entrytag_undo_partial'), result.changedCount, result.skippedCount) :
        I18nText.format($r('app.string.entrytag_undo_done'), result.changedCount));
    }).catch((error: Error) => {
      Diag.error('Index.undoTagBatch', error);
      this.notify(I18nText.get($r('app.string.entrytag_undo_failed')));
    }).finally(() => { this.tagUndoBusy = false; });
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
    if (this.tagBatchActive) { this.exitTagBatch(); }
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

  private applyLedgerMonth(year: number, month: number): void {
    if (!ledgerMonthSelectable(year, month)) { return; }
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
  private monthPickerSheet() {
    LedgerMonthPicker({ selectedMonth: this.selectedMonth, currentMonth: this.currentMonthKey(), initialYear: this.monthPickerYear,
      onPick: (year: number, month: number) => { this.applyLedgerMonth(year, month); },
      onClose: () => { this.showMonthSheet = false; } })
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
      return { id: '', name: name, iconKey: style.key, iconVariant: style.variant || 'monochrome', brandColor: style.color };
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
    return { id: account.id, name: account.name, iconKey: account.iconKey, iconVariant: account.iconVariant, brandColor: account.brandColor };
  }

  @Builder
  private entryAccountAvatar(profile: LedgerRowAccount, transfer: boolean, elementId: string) {
    Row({ space: 3 }) {
      AccountAvatar({ iconKey: profile.iconKey, brandColor: profile.brandColor,
        iconVariant: profile.iconVariant, diameter: 14 }).flexShrink(0)
        .id(elementId + '-' + profile.id + '-icon')
      Text(profile.name).fontSize('10fp').fontColor($r('app.color.xq_font_secondary'))
        .constraintSize({ maxWidth: transfer ? 33 : 98 })
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).flexShrink(1)
        .id(elementId + '-' + profile.id + '-name')
    }.constraintSize({ maxWidth: transfer ? 50 : 115 }).flexShrink(1).accessibilityText(profile.name)
  }

  @Builder
  private entryAccountIcons(entry: LedgerEntry, preview?: LedgerRowPreview) {
    if (this.entryAccountProfile(entry, false, preview) !== undefined || (entry.transfer && this.entryAccountProfile(entry, true, preview) !== undefined)) {
      Row({ space: 3 }) {
        if (this.entryAccountProfile(entry, false, preview) !== undefined) {
          this.entryAccountAvatar(this.entryAccountProfile(entry, false, preview)!, entry.transfer === true,
            'home-receipt-' + entry.id + '-from-account')
        }
        if (entry.transfer && this.entryAccountProfile(entry, true, preview) !== undefined) {
          if (this.entryAccountProfile(entry, false, preview) !== undefined) {
            Image($r('app.media.lucide_arrow_right1')).width(8).height(8).fillColor($r('app.color.xq_icon_tertiary')).flexShrink(0).draggable(false)
          }
          this.entryAccountAvatar(this.entryAccountProfile(entry, true, preview)!, true,
            'home-receipt-' + entry.id + '-to-account')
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
      (!entry.income && BigInt(entry.discountMinor) > BigInt(0));
  }

  @Builder
  private entryAmount(entry: LedgerEntry, pageKind: LedgerKind, preview?: LedgerRowPreview) {
    Column({ space: 3 }) {
      AmountText({ currencySymbol: entry.fx !== undefined && !(entry.transfer && pageKind === LedgerKind.Expense) ? currencyDefinition(entry.fx.currencyId).symbol : currencyDefinition(preview?.sourceCurrency || this.bookCode()).symbol,
        amount: entry.fx !== undefined && !(entry.transfer && pageKind === LedgerKind.Expense) ? Money.fromMinorText(entry.transfer ? entry.minor : entry.fx.paidMinor, currencyUnit(entry.fx.currencyId)).toDecimalString() : displayAmount(entry.recoveryKind ? (-BigInt(entry.minor)).toString() : entry.transfer && pageKind === LedgerKind.Expense ? (entry.expenseMinor || '0') : entry.minor, currencyUnit(preview?.sourceCurrency || this.bookCode())), amountSize: 16, bold: true, currencyBottom: 0,
        sign: entry.prepaidId ? (entry.prepaidKind==='refund' ? '+' : '−') : entry.recoveryKind ? '+' : entry.transfer && pageKind !== LedgerKind.Expense ? '' : entry.income ? '+' : '−',
        onOpen: () => { if (preview === undefined) { this.openDetail(entry.id, false, 'home-receipt-' + entry.id, { title: this.entryCategoryTitle(entry) }); } },
        color: this.transactionColor(entry.prepaidId ? (entry.prepaidKind === 'refund' ? 'income' : 'transfer') : entry.recoveryKind ? 'income' : entry.transfer && pageKind !== LedgerKind.Expense ? 'transfer' : entry.income ? 'income' : 'expense') })
        .id('home-receipt-' + entry.id + '-amount')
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
    return splitCategoryLabel(entry.category, entry.splitCount);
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
              } else {
                LedgerImageThumbnail({ localPath: this.workspace!.backup.resources.root + '/' + attachment.relativePath,
                  sha256: attachment.sha256 })
              }
            }.width(52).height(52).borderRadius(8).clip(true)
              .backgroundColor($r('app.color.xq_ledger_account_capsule_background'))
              .accessibilityText(attachment.mimeType === 'application/pdf' ?
                $r('app.string.attachment_pdf_tile') : $r('app.string.idx_93'))
              .id('ledger-thumbnail-' + entry.id + '-' + attachment.sha256)
          }, (attachment: LedgerAttachmentDraft) => this.workspace!.backup.resources.root + '/' + attachment.relativePath)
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
      .id(entry.id).onClick(() => { if (preview === undefined) { this.openDetail(entry.id, false, 'home-receipt-' + entry.id, { title: this.entryCategoryTitle(entry) }); } })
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

  private readonly homeTabsController: HdsTabsController = new HdsTabsController();

  /** 切换底部页签。通过 controller.changeIndex 触发原生内容转场（属性直改不播动画），
   *  onChange 里再同步 selectedTab，避免属性回写打断切换动画。 */
  private switchTab(index: number): void {
    if (index === this.selectedTab || !this.performTabEffects(index)) { return; }
    this.homeTabsController.changeIndex(index);
  }

  /** 页签切换的副作用：退出批量标记、我的页刷新。返回 false 表示该索引不是可切换页签。 */
  private performTabEffects(next: number): boolean {
    if (next === 0 || next === 1 || next === 3 || next === 4) {
      if (next !== 0 && this.tagBatchActive) { this.exitTagBatch(); }
      if (next === 4 && this.workspace !== undefined && !this.loading) {
        this.refreshUsage(this.workspace); this.refreshAccountOverview(this.workspace); this.refreshMyOperationCounts(this.workspace);
      }
      return true;
    }
    return false;
  }

  private selectKind(selected: number[]): void {
    if (selected.length !== 1) { return; }
    const next = selected[0] === 1 ? LedgerKind.Expense : selected[0] === 2 ? LedgerKind.Income : LedgerKind.All;
    if (next === this.kind) { return; }
    this.activeSwipeId = '';
    this.kindSlideDirection = next > this.kind ? 1 : -1;
    this.kindReveal = 0;
    this.kind = next;
    this.refreshTagBatchCount();
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.kindReveal = 1;
    });
  }

  /**
   * ChipGroup 材质取值。UIMaterial ENABLE 模式下传 undefined 会恢复系统默认材质
   * （选中态渲染为系统蓝色），必须显式回退 Material.empty 才能走 itemStyle 的品牌配色。
   */
  private chipSystemMaterial(selected: boolean): SystemUiMaterial | undefined {
    const materials = this.filterMaterials;
    if (materials === undefined) { return undefined; }
    if (!this.materialReady || this.forceLegacyMaterials) { return materials.empty; }
    return selected ? materials.selectedChip : materials.chip;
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
        backgroundSystemMaterial: this.chipSystemMaterial(false),
        selectedBackgroundSystemMaterial: this.chipSystemMaterial(true),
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
        taggable: this.taggableLedgerEntry(row.entry),
        selectionMode: this.tagBatchActive,
        selected: this.tagBatchActive && this.tagBatchVersion >= 0 && this.tagSelection.isSelected(row.entry.id, true),
        onTags: () => { this.openEntryTags(row.entry.id); },
        onBatchSelect: () => { this.startTagBatch(row.entry.id); },
        onToggleSelection: () => { this.toggleTagBatchSelection(row.entry.id); },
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
        if (!this.schemaUnsupported) {
          Button($r('app.string.idx_107'))
            .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
            .onClick(() => { this.loadLedger(); }).id('ledger-retry')
        }
      } else if (this.visibleRecordCount() === 0) {
        if (this.preview || this.kind !== LedgerKind.All || this.keyword.length > 0 || this.account.length > 0 ||
          this.selectedTagIds.length > 0) {
          this.emptyState(true)
        } else {
          this.emptyState(false)
        }
      } else {
        Column({ space: 0 }) {
          ForEach(this.recordRows, (row: LedgerRecordRow) => {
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
    if (!this.preview && this.prepaidCount > 0) {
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
          if (this.viewportWidth < 720) { this.summary(); this.prepaidEntry(); }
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
              Column() { this.summary(); this.prepaidEntry(); }.width(320).alignSelf(ItemAlign.Start)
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
    const bookHeight: number = Math.min(620, 340 + Math.max(0, this.books.length - 1) * 68);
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
  private bookManagementPage() {
    BookManagementPage({ workspace: this.workspace, preview: this.preview, currentBookId: this.ledger?.bookId || '',
      books: $books, busy: $bookBusy, startCreate: this.bookManagementCreate, startBook: this.bookManagementStart,
      menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
      searchMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.searchControl : undefined,
      currencySheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.bookSelectionMaterial : undefined,
      statusBarColor: this.primaryStatusBarColor(),
      onClose: () => { this.closeBookManagement(); },
      onSelect: (book: LedgerBook): Promise<boolean> => this.switchBook(book),
      onChanged: async (): Promise<void> => { await this.loadLedger(); },
      onSaved: async (editedCurrent: boolean, monthStartDay: number): Promise<void> => {
        if (editedCurrent) { this.selectedMonth = MonthlyBudget.monthForDate(this.todayText(), monthStartDay); }
        await this.loadLedger();
      },
      notify: (message: string) => { this.notify(message); },
      onRegisterBack: (handler: () => boolean) => { this.bookManagementBackHandler = handler; } })
  }

  @Builder
  private bookSheet() {
    HdsNavigation() {
      Scroll(this.bookSheetScroller) {
        BookList({ books: this.books, currentBookId: this.ledger?.bookId || '', management: false, busy: this.bookBusy,
          preview: this.preview, archivedExpanded: $bookSheetArchivedExpanded, menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined,
          onSelect: (book: LedgerBook) => { this.switchBook(book); },
          onCreate: () => { this.beginCreateBook(); },
          onEdit: (book: LedgerBook) => { this.beginEditBook(book); },
          onArchive: (book: LedgerBook) => { this.archiveBook(book); } })
      }.width('100%').align(Alignment.Top)
        .padding({ left: 16, right: 16, top: 12, bottom: this.bookBottomInset })
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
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
    LedgerFilterSheet({ preview: this.preview, accountNames: this.ledger?.accounts.map((item: LedgerAccount) => item.name) || [],
      tags: this.ledger?.tags || [], pendingAccount: $pendingAccount, pendingTagIds: $pendingTagIds,
      onApply: () => {
        this.account = this.pendingAccount;
        this.selectedTagIds = this.pendingTagIds.slice();
        this.showSelection = false;
      },
      onClose: () => { this.showSelection = false; } })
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
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.budgetSaving && this.validBudget())
              .onClick(() => { this.saveBudget(); })
          }.width('100%')
          Text($r('app.string.idx_134')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%')
          if (this.budgetError.length > 0) {
            Text(this.budgetError).fontSize('12fp').fontColor($r('app.color.xq_warning')).id('ledger-budget-error')
          }
        }.width('100%')
      }.width('100%').height('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        .padding({ left: 16, right: 16, top: 12, bottom: this.bookBottomInset })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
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
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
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
  private statisticsTabPage() {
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
  }

  @Builder
  private myTabPage() {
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
    onOpenMembership: () => { this.showMemberCenter = true; },
    paidEdition: this.isMember,
    onOpenSettings: () => { this.showSettings = true; },
    supportReturnOffset: this.supportReturnOffset,
    onSupportScrollRestored: () => { this.supportReturnOffset = 0; },
    onOpenSupport: (kind: SupportPageKind, offset: number) => {
      if (!this.backupBusy) { this.supportReturnOffset = offset; this.supportPage = kind; }
    },
    onOpenBooks: () => { this.openBookSheet(true); },
    onOpenExchangeRates: () => { this.showExchangeRates = true; },
    onOpenAccounts: () => { this.switchTab(3); },
    onOpenBudget: () => { this.openBudget(); },
    onOpenStatistics: () => { this.switchTab(1); },
    onOpenRecords: () => { if (this.tagBatchActive) { this.exitTagBatch(); } this.showBillDetails = true; },
  })
  }

  @Builder
  private homeTabs() {
    HdsTabs({ barPosition: BarPosition.End, index: this.selectedTab, controller: this.homeTabsController }) {
      TabContent() { this.homeNavigation() }.tabBar(this.tabItem(0))
      TabContent() { this.statisticsTabPage() }.tabBar(this.tabItem(1))
      TabContent() {}.tabBar(this.tabItem(2))
      TabContent() { this.accountsPage() }.tabBar(this.tabItem(3))
      TabContent() { this.myTabPage() }.tabBar(this.tabItem(4))
    }.width('100%').height(LayoutPolicy.matchParent).scrollable(false).barHeight(HOME_TAB_BAR_HEIGHT_VP)
      .barOverlap(true).vertical(false).animationDuration(HOME_TAB_SWITCH_MS)
      .barFloatingStyle({ barSideMargin: 16, barBottomMargin: HOME_TAB_BAR_BOTTOM_MARGIN_VP,
        systemMaterialEffect: {
          materialType: ImmersiveUtil.materialType(),
          materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
        } })
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .bindSheet($$this.showSelection, this.selectionSheet(), this.selectionSheetOptions())
      .onContentWillChange((_current: number, next: number): boolean => {
        if (this.backupBusy) { return false; }
        if (next === 0 || next === 1 || next === 3 || next === 4) {
          // 不在此处回写 selectedTab：属性变化会以无动画方式二次切换，吞掉原生转场。
          // 副作用交给 onChange，在原生切换完成后同步。
          return true;
        }
        if (next === 2) { this.openExpense(); } else { this.notify(I18nText.format($r('app.string.idx_page_not_ready'), this.labels[next])); }
        return false;
      })
      .onChange((index: number) => {
        if (index === this.selectedTab) { return; }
        this.performTabEffects(index);
        this.selectedTab = index;
      })
      .backgroundColor($r('app.color.xq_comp_common_contrary'))
      .onAreaChange((_oldArea: Area, newArea: Area) => { this.viewportWidth = Number(newArea.width); })
  }

  /** 有整页子页面打开；此时隐藏首页但保留其组件，返回时无需重建列表。 */
  private subpageOpen(): boolean {
    return this.showAccountSort || this.supportPage !== '' || this.showExpense || this.showBookManagement ||
      this.showBudgetPage || this.showCategories || this.showTags || this.showShareManage || this.showLedgerImport || this.showLedgerExport ||
      this.showHuaweiCloud || this.showMemberCenter || this.showPrepaid || this.showExchangeRates || this.showBackupRestore ||
      this.showWebDavBackup || this.showLocalBackupRestore || this.showSettings ||
      this.showSpendingNatures || this.showPrivacyPage || (this.showAccountEditor && !this.showAccountDetail) || this.showAccountDetail ||
      this.showBillDetails || this.showRecurrenceManage || this.showRecurrenceEdit ||
      this.showInstallmentManage || this.showInstallmentDetail || this.showInstallmentEdit;
  }

  /** 覆盖关系发生变化后的一段时长内底层保持渲染，让滑入页面压着真实内容移动；结束后隐藏被覆盖层。 */
  private syncTransitionSettled(): void {
    const signature = [
      this.subpageOpen(), this.showDetail, this.showSearchPage, this.showRecurrenceEdit,
      this.showInstallmentDetail, this.showInstallmentEdit, this.showAccountEditor,
      this.showDetailPrepaid, this.showDetailAdjustments, this.searchCovered()
    ].join('|');
    if (signature === this.transitionSignature) { return; }
    this.transitionSignature = signature;
    this.transitionSettled = false;
    if (this.transitionSettleTimer) { clearTimeout(this.transitionSettleTimer); }
    const timer = setTimeout(() => {
      if (this.transitionSettleTimer === timer) {
        this.transitionSettleTimer = 0;
        this.transitionSettled = true;
      }
    }, PAGE_SLIDE_MS);
    this.transitionSettleTimer = timer;
  }

  /** 覆盖层的可见性：转场收尾完成前不隐藏底层页面，避免动画前半段露出空白背景。 */
  private coveredVisibility(covered: boolean): Visibility {
    return covered && this.transitionSettled ? Visibility.Hidden : Visibility.Visible;
  }

  /** 横向滑入页覆盖底层时的联动位移：底层轻微向左退，返回时回到原位，只做事位移动画。 */
  private parallaxX(covered: boolean): string {
    return covered ? '-25%' : '0%';
  }

  /** 是否有横向滑入的子页面压在首页之上（记账纵向滑入、账户卡片展开除外）。 */
  private horizontalCoverActive(): boolean {
    if (!this.subpageOpen()) { return false; }
    if (this.showAccountDetail) { return false; }
    if (this.showExpense && this.expenseSlidesVertically &&
      !(this.showCategories || this.showTags || this.showSpendingNatures || this.showAccountEditor)) {
      return false;
    }
    return true;
  }

  private expensePageTransition(): TransitionEffect {
    if (this.expenseSlidesVertically) {
      return TransitionEffect.asymmetric(
        TransitionEffect.translate({ y: '100%' }).animation({ duration: NEW_EXPENSE_ENTER_MS, curve: Curve.EaseOut }),
        TransitionEffect.translate({ y: '100%' }).animation({ duration: NEW_EXPENSE_EXIT_MS, curve: Curve.EaseIn }));
    }
    return TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
      .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut });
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
          if (this.tagBatchActive && this.selectedTab === 0) {
            TagBatchBar({ countText: this.tagBatchCountText(), allSelected: this.tagBatchAllSelected,
              busy: false, actionEnabled: this.tagBatchCount > 0,
              bottomOffset: HOME_TAB_BAR_HEIGHT_VP + HOME_TAB_BAR_BOTTOM_MARGIN_VP + 12,
              onToggleAll: () => { this.toggleTagBatchAll(); },
              onOpenTags: () => { this.openBatchTagSheet(); },
              onExit: () => { this.exitTagBatch(); } }).zIndex(9)
          }
        }.width('100%').height('100%')
          .visibility(this.coveredVisibility(this.entrySourceCovered() && !this.showSearchPage))
        if (this.showDetail && this.detailOriginIs('home-receipt-')) {
          this.detailLayer('home-receipt-')
        }
      }.width('100%').height('100%')
        .visibility(this.coveredVisibility(this.subpageOpen() &&
          !(this.showAccountDetail && this.accountRevealProgress < 1)))
        .translate({ x: this.parallaxX(this.horizontalCoverActive()) })
        .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
      if (this.showAccountSort) {
        Column() {
          AccountSortPage({ workspace: this.workspace, accounts: this.accountOverview?.accounts || [],
            onRegisterBack: (handler: () => boolean) => { this.accountSortBackHandler = handler; },
            onClose: () => { this.showAccountSort = false; },
            onSaved: () => { this.showAccountSort = false; this.loadLedger(); this.notify(I18nText.get($r('app.string.idx_135'))); } })
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showPrivacyPage) {
        Column() {
          PrivacyPage({ onClose: () => { this.showPrivacyPage = false; },
            onRegisterBack: (handler: () => boolean) => { this.privacyBackHandler = handler; } })
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.supportPage !== '') {
        Column() {
          SupportPage({ kind: this.supportPage, onClose: () => { this.supportPage = ''; },
            onOpenPrivacy: () => { this.showPrivacyPage = true; },
            onRegisterBack: (handler: () => boolean) => { this.supportBackHandler = handler; } })
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showExpense) {
        Column() { this.expenseWithManagement() }.width('100%').height('100%')
          .transition(this.expensePageTransition())
      }
      else if (this.showBookManagement) {
        Column() { this.bookManagementPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showBudgetPage) {
        Column() { this.budgetPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showCategories) {
        Column() { this.categoryManagementPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showTags) {
        Column() { this.tagManagementPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showShareManage) {
        Stack() {
          Column() { this.shareManagePage() }.width('100%').height('100%')
            .visibility(this.coveredVisibility(this.showDetail && !this.showSearchPage))
          if (this.showDetail && !this.showSearchPage) {
            this.detailLayer()
          }
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showRecurrenceManage) {
        Stack() {
          Stack() {
            Column() { this.recurrenceManagePage() }.width('100%').height('100%')
              .visibility(this.coveredVisibility((this.showDetail && !this.showSearchPage) || this.showRecurrenceEdit))
            if (this.showDetail && !this.showSearchPage) {
              this.detailLayer()
            }
          }.width('100%').height('100%')
            .visibility(this.coveredVisibility(this.showRecurrenceEdit))
            .translate({ x: this.parallaxX(this.showRecurrenceEdit) })
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
          if (this.showRecurrenceEdit) {
            Column() { this.recurrenceEditPage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showRecurrenceEdit) {
        Column() { this.recurrenceEditPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showInstallmentManage) {
        Stack() {
          Stack() {
            Column() { this.installmentManagePage() }.width('100%').height('100%')
              .visibility(this.coveredVisibility(this.showInstallmentDetail || this.showInstallmentEdit ||
                (this.showDetail && this.installmentEntryDetailOpen)))
              .translate({ x: this.parallaxX(this.showInstallmentDetail) })
              .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
            if (this.showInstallmentDetail) {
              Stack() {
                Column() { this.installmentDetailPage() }.width('100%').height('100%')
                  .visibility(this.coveredVisibility((this.showDetail && this.installmentEntryDetailOpen) || this.showInstallmentEdit))
                  .translate({ x: this.parallaxX(this.showInstallmentEdit) })
                  .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
                if (this.showDetail && !this.showSearchPage && this.installmentEntryDetailOpen) {
                  this.detailLayer()
                }
              }.width('100%').height('100%')
                .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                  .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
            }
          }.width('100%').height('100%')
            .visibility(this.coveredVisibility(this.showInstallmentEdit))
            .translate({ x: this.parallaxX(this.showInstallmentEdit) })
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
          if (this.showInstallmentEdit) {
            Column() { this.installmentEditPage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showInstallmentDetail) {
        Stack() {
          Stack() {
            Column() { this.installmentDetailPage() }.width('100%').height('100%')
              .visibility(this.coveredVisibility((this.showDetail && this.installmentEntryDetailOpen) || this.showInstallmentEdit))
              .translate({ x: this.parallaxX(this.showInstallmentEdit) })
              .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
            if (this.showDetail && !this.showSearchPage && this.installmentEntryDetailOpen) {
              this.detailLayer()
            }
          }.width('100%').height('100%')
            .visibility(this.coveredVisibility(this.showInstallmentEdit))
            .translate({ x: this.parallaxX(this.showInstallmentEdit) })
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
          if (this.showInstallmentEdit) {
            Column() { this.installmentEditPage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showInstallmentEdit) {
        Column() { this.installmentEditPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showLedgerImport) {
        Column() {
          this.ledgerImportPage()
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showLedgerExport) {
        Column() { this.ledgerExportPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showMemberCenter) {
        Column() { this.memberCenterPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showPrepaid) {
        Column() { this.prepaidPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showExchangeRates) {
        Column() {
          ExchangeRatesPage({ workspace: this.workspace, onClose: () => { this.showExchangeRates = false; this.loadLedger(); },
            actionMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.action : undefined,
            searchMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.searchControl : undefined,
            sheetMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined })
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if ((this.showHuaweiCloud || this.showWebDavBackup || this.showLocalBackupRestore) && !this.showBackupRestore && !this.showSettings) {
        // 直达入口（我的页/设置页）打开的备份子页面：没有父级备份页时独立滑入滑出。
        Stack() {
            if (this.showHuaweiCloud) {
              Column() { this.huaweiCloudPage() }.width('100%').height('100%')
                .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                  .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
            }
            if (this.showWebDavBackup) {
              Column() { this.webDavBackupPage() }.width('100%').height('100%')
                .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                  .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
            }
            if (this.showLocalBackupRestore) {
              Column() { this.localBackupRestorePage() }.width('100%').height('100%')
                .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                  .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
            }
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showBackupRestore) {
        Stack() {
          Column() { this.backupRestorePage() }.width('100%').height('100%')
            .visibility(this.coveredVisibility(this.showHuaweiCloud || this.showWebDavBackup || this.showLocalBackupRestore))
            .translate({ x: this.parallaxX(this.showHuaweiCloud || this.showWebDavBackup || this.showLocalBackupRestore) })
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
          if (this.showHuaweiCloud) {
            Column() { this.huaweiCloudPage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
          if (this.showWebDavBackup) {
            Column() { this.webDavBackupPage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
          if (this.showLocalBackupRestore) {
            Column() { this.localBackupRestorePage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showSettings) {
        Stack() {
          Column() {
            SettingsPage({ workspace: this.workspace, onRegisterBack: (handler: () => boolean) => { this.settingsBackHandler = handler; }, onClose: () => { this.showSettings = false; },
              onOpenLocalBackup: () => { this.showLocalBackupRestore = true; },
              onWeekStartChanged: (day: number) => { this.weekStartDay = day; },
              onInstallmentBudgetChanged: () => { this.loadLedger(); },
              menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined })
          }.width('100%').height('100%')
            .visibility(this.coveredVisibility(this.showLocalBackupRestore))
            .translate({ x: this.parallaxX(this.showLocalBackupRestore) })
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
          if (this.showLocalBackupRestore) {
            Column() { this.localBackupRestorePage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showSpendingNatures) {
        Column() { this.spendingNaturePage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showAccountEditor && !this.showAccountDetail) {
        Column() { this.accountEditorPage() }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
      else if (this.showAccountDetail) {
        Stack() {
          Column() { this.accountDetailPage(this.detailAccount()) }.width('100%').height('100%')
            .translate({ x: (this.accountCardReveal?.dx || 0) * (1 - this.accountRevealProgress),
              y: (this.accountCardReveal?.dy || 0) * (1 - this.accountRevealProgress) })
            .visibility(this.coveredVisibility(this.entrySourceCovered() || this.showAccountEditor || this.showDetailPrepaid || this.showDetailAdjustments))
          if (this.showDetail && this.detailOriginIs('account-receipt-')) {
            this.detailLayer('account-receipt-')
          }
          if (this.showAccountEditor) {
            Column() { this.accountEditorPage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
          if (this.showDetailAdjustments) {
            Column() { this.detailAdjustmentHistoryPage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
          if (this.showDetailPrepaid) {
            Column() { this.detailPrepaidPage() }.width('100%').height('100%')
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
          }
        }.width('100%').height('100%')
          .clipShape(this.cardRevealClip(this.accountCardReveal, this.accountRevealProgress))
          .transition(TransitionEffect.IDENTITY)
      }
      else if (this.showBillDetails) {
        Stack() {
          Column() {
            BillDetailsPage({ workspace: this.workspace, refreshToken: this.ledgerVersion,
              rangeMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.segment : undefined,
              onSearch: () => { this.openLedgerSearch(); },
              onClose: () => { this.showBillDetails = false; }, onOpenEntry: (entry: LedgerEntry) => {
                if (entry.prepaidId) { this.prepaidProjectId = entry.prepaidId; this.showPrepaid = true; }
                else { this.openDetail(entry.id, false, 'bill-receipt-' + entry.id, { title: entry.title, accountName: entry.account }); }
              },
              onEditEntry: (entry: LedgerEntry) => { this.openDetail(entry.id, true); },
              onDeleteEntry: (entry: LedgerEntry) => { this.confirmDeleteLedgerEntry(entry); },
              onPrepaidAction: (entry: LedgerEntry, action: string) => { this.openPrepaidAction(entry, action); },
              onEntryTagsSaved: () => { this.loadLedger(); this.notify(I18nText.get($r('app.string.entrytag_updated'))); },
              onBatchTagsApplied: (result: TransactionTagBatchResult) => { this.loadLedger(); this.notifyTagBatch(result); },
              onRegisterTagBack: (handler: () => boolean) => { this.billTagBackHandler = handler; },
              editable: !this.preview, busy: this.deleting,
              chipMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.searchControl : undefined,
              menuMaterial: this.materialReady && !this.forceLegacyMaterials ? this.filterMaterials?.menu : undefined })
          }.width('100%').height('100%').visibility(this.coveredVisibility(this.entrySourceCovered() && !this.showSearchPage))
          if (this.showDetail && this.detailOriginIs('bill-receipt-')) {
            this.detailLayer('bill-receipt-')
          }
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
    }.width('100%').height('100%').id('index-routed-page')
  }

  build() {
    Stack() {
      Column() { this.routedPage() }.width('100%').height('100%')
        .visibility(this.coveredVisibility(this.showSearchPage && !this.searchCovered()))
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
                else { this.openDetail(entry.id, false, 'search-receipt-' + entry.id, { title: entry.title, accountName: entry.account }); }
              },
              onEditEntry: (entry: LedgerEntry) => { this.openDetail(entry.id, true); },
              onDeleteEntry: (entry: LedgerEntry) => { this.confirmDeleteLedgerEntry(entry); },
              onPrepaidAction: (entry: LedgerEntry, action: string) => { this.openPrepaidAction(entry, action); },
              onEntryTagsSaved: () => { this.loadLedger(); this.notify(I18nText.get($r('app.string.entrytag_updated'))); },
              onBatchTagsApplied: (result: TransactionTagBatchResult) => { this.loadLedger(); this.notifyTagBatch(result); },
              onRegisterTagBack: (handler: () => boolean) => { this.searchTagBackHandler = handler; },
              editable: !this.preview, busy: this.deleting })
          }.width('100%').height('100%').visibility(this.coveredVisibility(this.entrySourceCovered()))
          .translate({ x: this.parallaxX(this.searchCovered() && !(this.showExpense && this.expenseSlidesVertically)) })
          .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut })
          if (this.showDetail && this.detailOriginIs('search-receipt-')) {
            this.detailLayer('search-receipt-')
          }
        }.width('100%').height('100%').visibility(this.coveredVisibility(this.searchCovered()))
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: PAGE_SLIDE_MS, curve: Curve.EaseInOut }))
      }
    }.width('100%').height('100%').id('index-detail-viewport')
      .bindSheet($$this.showEntryTagSheet, this.entryTagSheet(), this.entryTagSheetOptions())
  }

  onDidBuild(): void {
    this.syncTransitionSettled();
  }

}
