import { applyPopupMaterial, applySegmentMaterial } from '../presentation/materials/MaterialOptions';
import { LedgerLoadingIndicator, LedgerLoadingSkeleton } from './LedgerLoadingSkeleton';
import { hdsMaterial, DividerShowType, HdsNavigation, HdsNavigationTitleMode, ScrollEffectType, IconStyleMode,
  TextStyleMode, HdsNavigationMenuItemOptions } from '@kit.UIDesignKit';
import { ItemRestriction, SegmentButton, SegmentButtonOptions, SegmentButtonTextItem } from '@kit.ArkUI';
import { ApiInfo } from '../utils/ApiInfo';
import { AccountProfile } from '../domain/model/AccountProfile';
import { accountTypeName } from '../domain/model/AccountTypes';
import { MascotIllustration } from './MascotIllustration';
import { AccountReconcileFilter, AccountReconcileStatus, AccountStatementCursor, AccountStatementDateKind,
  AccountStatementItem, AccountStatementPage, AccountStatementTotals } from '../domain/model/AccountStatement';
import { ReconcileContext, ReconcileSourceRef } from '../data/rdb/RdbReconciliationRepository';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { currencyDefinition, currencyUnit } from '../core/money/Currencies';
import { Money } from '../core/money/Money';
import { currentRange, localDate, parseLocalDate, rangeTitle, StatisticsDateRange, StatisticsRange } from '../presentation/statistics/StatisticsPeriod';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { categoryIcon } from '../presentation/ledger/CategoryIcons';
import { accountCardWatermark } from '../presentation/ledger/AccountIcons';
import { transferPurposeIcon } from '../presentation/ledger/TransferPurposeIcons';
import { CategoryIconBadge } from './CategoryIconBadge';
import { AccountAvatar } from './AccountAvatar';
import { LedgerSwipeActions } from './LedgerSwipeActions';
import { DateRangeFields, FormFieldContainer, InlineFieldLabel } from './FormFieldContainer';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';
import { TransactionTagSheet } from './TransactionTagSheet';
import { TagBatchBar } from './TagBatchBar';
import { TagBatchSelection } from '../presentation/ledger/TagBatchSelection';
import { TransactionTagBatchResult } from '../domain/model/EntryTagging';
import { Diag } from '../data/Diag';
import { AppearanceMode, AppearanceSettings } from '../data/settings/AppearanceSettings';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';

Environment.envProp('colorMode', ColorMode.LIGHT);

interface CalendarDayCell { key: string; day: number; inMonth: boolean; }

interface CalendarWeekRow { key: string; startKey: string; selected: boolean; cells: CalendarDayCell[]; }

@Component
export struct AccountDetailPage {
  workspace: LedgerWorkspace | undefined = undefined;
  @Require @Prop @Watch('accountChanged') account: AccountProfile;
  @Prop @Watch('refresh') refreshToken: number = 0;
  @StorageProp('colorMode') private colorMode: ColorMode = ColorMode.LIGHT;
  onClose: () => void = () => {};
  onSummaryLayout: () => void = () => {};
  onEdit: (account: AccountProfile) => void = () => {};
  onDelete: (account: AccountProfile) => void = () => {};
  onOpenEntry: (transactionId: string, sourceCardId?: string, title?: string) => void = () => {};
  onEditEntry: (transactionId: string) => void = () => {};
  onDeleteEntry: (item: AccountStatementItem, label: string) => void = () => {};
  onOpenPrepaid: (projectId: string, action: string) => void = () => {};
  onOpenAdjustments: () => void = () => {};
  onOpenInstallments: () => void = () => {};
  onEntryTagsSaved: () => void = () => {};
  onBatchTagsApplied: (result: TransactionTagBatchResult) => void = () => {};
  onRegisterTagBack: (handler: () => boolean) => void = () => {};
  editable: boolean = true;
  @Prop busy: boolean = false;
  menuMaterial: SystemUiMaterial | undefined = undefined;
  @State private activeSwipeId: string = '';
  @State private tagBatchActive: boolean = false;
  @State private tagBatchVersion: number = 0;
  @State private tagBatchCount: number = 0;
  @State private tagBatchAllSelected: boolean = false;
  @State private tagBatchResolving: boolean = false;
  @State private showEntryTagSheet: boolean = false;
  @State private entryTagMode: 'single' | 'batch' = 'single';
  @State private entryTagTransactionId: string = '';
  @State private entryTagRequestToken: number = 0;
  private readonly tagSelection: TagBatchSelection = new TagBatchSelection();
  private tagCountRequest: number = 0;
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  segmentMaterial: SystemUiMaterial | undefined = undefined;
  weekStartDay: number = 1;

  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  @State private rangeMode: StatisticsRange = 'month';
  @State private range: StatisticsDateRange = currentRange('month');
  @State private reconcileFilter: AccountReconcileFilter = 'all';
  @State private dateKind: AccountStatementDateKind = 'transaction';
  @State private reconcileFilterSelection: number[] = [0];
  @State private dateKindSelection: number[] = [0];
  @State private reconcileFilterOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: $r('app.string.acctdetail_40') }, { text: $r('app.string.acctdetail_41') },
      { text: $r('app.string.acctdetail_42') }] as ItemRestriction<SegmentButtonTextItem>,
    fontSize: '13fp', selectedFontSize: '13fp',
    fontColor: $r('app.color.xq_font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
    backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
  });
  @State private dateKindOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: $r('app.string.acctdetail_45') }, { text: $r('app.string.acctdetail_46') }] as ItemRestriction<SegmentButtonTextItem>,
    fontSize: '13fp', selectedFontSize: '13fp',
    fontColor: $r('app.color.xq_font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
    backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
  });
  @State private showReconcileSheet: boolean = false;
  @State private reconcileBusy: boolean = false;
  @State private reconcileError: string = '';
  @State private draftBankDate: string = '';
  @State private reconcileContext: ReconcileContext | undefined = undefined;
  private reconcileTarget: AccountStatementItem | undefined = undefined;
  private reconcileLoaded: boolean = false;
  @State private items: AccountStatementItem[] = [];
  @State private liveAccount: AccountProfile | undefined = undefined;
  @State private totals: AccountStatementTotals = { inflowMinor: '0', outflowMinor: '0' };
  @State private loading: boolean = true;
  @State private loadingMore: boolean = false;
  @State private error: string = '';
  @State private hasMore: boolean = false;
  @State private showRangeSheet: boolean = false;
  @State private bottomInset: number = 0;
  @State @Watch('pickerChanged') private pickerSelection: number[] = [1];
  @State private pickerOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: $r('app.string.bill_26') }, { text: $r('app.string.bill_9') },
      { text: $r('app.string.bill_8') }, { text: $r('app.string.bill_27') }] as ItemRestriction<SegmentButtonTextItem>,
    fontSize: '13fp', selectedFontSize: '13fp',
    fontColor: $r('app.color.xq_font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
    backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
  });
  @State private pickerMode: StatisticsRange = 'month';
  @State private pickerYear: number = new Date().getFullYear();
  @State private pickerMonth: number = new Date().getMonth();
  @State private pickerReveal: number = 1;
  @State private pickerSlideDirection: number = 1;

  /** 平级内容切换动效：日期网格淡入并沿切换方向位移归位（同统计与首页收支切换）。 */
  private beginPickerSwitch(direction: number): void {
    if (direction === 0) { return; }
    this.pickerSlideDirection = direction > 0 ? 1 : -1;
    this.pickerReveal = 0;
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.pickerReveal = 1;
    });
  }
  @State private yearPageStart: number = new Date().getFullYear() - 8;
  @State private draftStart: string = '';
  @State private draftEnd: string = '';
  private cursor: AccountStatementCursor | undefined = undefined;
  private request: number = 0;
  private accountRequest: number = 0;
  private active: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  private readonly periodSheetScroller: Scroller = new Scroller();
  private readonly reconcileSheetScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.active = true;
    this.liveAccount = this.account;
    this.onRegisterTagBack(() => this.tagBackHandler());
    const options: SegmentButtonOptions = SegmentButtonOptions.tab({
      buttons: [{ text: $r('app.string.bill_26') }, { text: $r('app.string.bill_9') },
        { text: $r('app.string.bill_8') }, { text: $r('app.string.bill_27') }] as ItemRestriction<SegmentButtonTextItem>,
      fontSize: '13fp', selectedFontSize: '13fp',
      fontColor: $r('app.color.xq_font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
      backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
    });
    if (ApiInfo.isLightSenseApiAvailable() && this.segmentMaterial !== undefined) {
      applySegmentMaterial(options, this.segmentMaterial);
    }
    this.pickerOptions = options;
    const reconcileOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
      buttons: [{ text: $r('app.string.acctdetail_40') }, { text: $r('app.string.acctdetail_41') },
        { text: $r('app.string.acctdetail_42') }] as ItemRestriction<SegmentButtonTextItem>,
      fontSize: '13fp', selectedFontSize: '13fp',
      fontColor: $r('app.color.xq_font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
      backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
    });
    if (ApiInfo.isLightSenseApiAvailable() && this.segmentMaterial !== undefined) {
      applySegmentMaterial(reconcileOptions, this.segmentMaterial);
    }
    this.reconcileFilterOptions = reconcileOptions;
    const dateKindOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
      buttons: [{ text: $r('app.string.acctdetail_45') }, { text: $r('app.string.acctdetail_46') }] as ItemRestriction<SegmentButtonTextItem>,
      fontSize: '13fp', selectedFontSize: '13fp',
      fontColor: $r('app.color.xq_font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
      backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
    });
    if (ApiInfo.isLightSenseApiAvailable() && this.segmentMaterial !== undefined) {
      applySegmentMaterial(dateKindOptions, this.segmentMaterial);
    }
    this.dateKindOptions = dateKindOptions;
    this.reload();
  }

  aboutToDisappear(): void {
    this.active = false;
    this.request++;
    this.accountRequest++;
  }

  private refresh(): void {
    if (!this.active) { return; }
    this.refreshAccountSnapshot();
    this.reload();
  }

  private accountChanged(): void {
    this.accountRequest++;
    this.liveAccount = this.account;
  }

  private accountProfile(): AccountProfile { return this.liveAccount ?? this.account; }

  private async refreshAccountSnapshot(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined) { return; }
    const request = ++this.accountRequest;
    const accountId = this.account.id;
    try {
      const overview = await workspace.accountOverview();
      if (!this.active || request !== this.accountRequest) { return; }
      const current = overview.accounts.find((item: AccountProfile) => item.id === accountId);
      if (current !== undefined) { this.liveAccount = current; }
    } catch (error) {
      Diag.error('AccountDetailPage.refreshAccountSnapshot', error as Error);
    }
  }

  private tagBackHandler(): boolean {
    if (this.showEntryTagSheet) { this.showEntryTagSheet = false; return true; }
    if (this.tagBatchActive) { this.exitTagBatch(); return true; }
    return false;
  }

  private monthStartDay(): number { return this.workspace?.monthStartDay || 1; }

  private reload(): void {
    this.activeSwipeId = '';
    this.range = currentRange(this.rangeMode, new Date(), this.draftStart, this.draftEnd, this.monthStartDay(), this.weekStartDay);
    this.load(false);
  }

  private async load(append: boolean): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined) { return; }
    if (append) {
      if (this.loadingMore || this.loading || !this.hasMore) { return; }
      this.loadingMore = true;
    } else {
      this.loading = true; this.loadingMore = false; this.items = []; this.cursor = undefined;
    }
    const request = ++this.request;
    this.error = '';
    try {
      const page: AccountStatementPage = await workspace.accountStatement({
        accountId: this.account.id,
        startDate: this.range.startDate,
        endDateExclusive: this.range.endDateExclusive,
        reconcileStatus: this.reconcileFilter,
        dateKind: this.dateKind
      }, append ? this.cursor : undefined);
      if (!this.active || request !== this.request) { return; }
      if (append) { this.items = this.items.concat(page.items); }
      else { this.items = page.items; this.totals = page.totals; }
      this.hasMore = page.hasMore;
      this.cursor = page.nextCursor;
    } catch (_) {
      if (request === this.request) { this.error = I18nText.get($r('app.string.acctdetail_17')); }
    } finally {
      if (request === this.request) { this.loading = false; this.loadingMore = false; this.refreshTagBatchCount(); }
    }
  }

  private taggableItem(item: AccountStatementItem): boolean {
    return item.transactionId.length > 0 && item.transactionBookId === (this.workspace?.bookId() || '') &&
      (item.kind === 'expense' || item.kind === 'income' || item.kind === 'transfer_out' || item.kind === 'transfer_in');
  }

  private async resolveTagFilterIds(): Promise<string[]> {
    if (!this.workspace) { return []; }
    return this.workspace.accountTaggableTransactionIds({
      accountId: this.account.id,
      startDate: this.range.startDate,
      endDateExclusive: this.range.endDateExclusive,
      reconcileStatus: this.reconcileFilter,
      dateKind: this.dateKind
    });
  }

  private async resolveTagTargets(): Promise<string[]> {
    return this.tagSelection.resolve(await this.resolveTagFilterIds());
  }

  private refreshTagBatchCount(): void {
    if (!this.tagBatchActive) {
      this.tagBatchCount = 0; this.tagBatchResolving = false; this.tagBatchAllSelected = false;
      return;
    }
    const request = ++this.tagCountRequest;
    this.tagBatchResolving = true;
    this.resolveTagFilterIds().then((filterIds: string[]) => {
      if (this.active && request === this.tagCountRequest) {
        this.tagBatchCount = this.tagSelection.resolve(filterIds).length;
        this.tagBatchAllSelected = filterIds.length > 0 &&
          filterIds.every((id: string) => this.tagSelection.isSelected(id, true));
        this.tagBatchResolving = false;
      }
    }).catch((error: Error) => {
      Diag.error('AccountDetailPage.tagBatchCount', error);
      if (this.active && request === this.tagCountRequest) { this.tagBatchResolving = false; }
    });
  }

  private tagBatchCountText(): string {
    if (this.tagSelection.allFilter) {
      return this.tagBatchResolving ? I18nText.get($r('app.string.entrytag_filter_pending')) :
        I18nText.format($r('app.string.entrytag_filter_count'), this.tagBatchCount);
    }
    return I18nText.format($r('app.string.entrytag_selected_count'), this.tagBatchCount);
  }

  private startTagBatch(id: string): void {
    if (!this.editable || this.workspace === undefined) { return; }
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
    this.tagSelection.toggle(id, true);
    this.refreshTagBatchCount();
    this.tagBatchVersion++;
  }

  private openEntryTags(id: string): void {
    if (!this.editable || this.workspace === undefined) { return; }
    this.entryTagMode = 'single';
    this.entryTagTransactionId = id;
    this.entryTagRequestToken++;
    this.showEntryTagSheet = true;
  }

  private openBatchTagSheet(): void {
    if (this.tagBatchCount === 0 || this.workspace === undefined) { return; }
    this.entryTagMode = 'batch';
    this.entryTagTransactionId = '';
    this.entryTagRequestToken++;
    this.showEntryTagSheet = true;
  }

  private entryTagSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 480, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
    else { options.backgroundColor = $r('app.color.xq_app_surface_page'); }
    return options;
  }

  @Builder
  private entryTagSheet() {
    TransactionTagSheet({ workspace: this.workspace, mode: this.entryTagMode, transactionId: this.entryTagTransactionId,
      requestToken: this.entryTagRequestToken, chipMaterial: this.sheetMaterial,
      resolveTargets: (): Promise<string[]> => this.resolveTagTargets(),
      onClose: () => { this.showEntryTagSheet = false; },
      onSingleSaved: () => { this.onEntryTagsSaved(); },
      onBatchApplied: (result: TransactionTagBatchResult) => {
        this.exitTagBatch();
        this.onBatchTagsApplied(result);
      } })
  }

  @Builder
  private tagBatchOverlay() {
    if (this.tagBatchActive) {
      TagBatchBar({ countText: this.tagBatchCountText(), allSelected: this.tagBatchAllSelected,
        busy: this.tagBatchResolving, actionEnabled: this.tagBatchCount > 0, bottomOffset: 12, includeSystemInset: true,
        onToggleAll: () => { this.toggleTagBatchAll(); },
        onOpenTags: () => { this.openBatchTagSheet(); },
        onExit: () => { this.exitTagBatch(); } })
    }
  }

  private openRangeSheet(): void {
    const start = parseLocalDate(this.range.startDate);
    const end = parseLocalDate(this.range.endDateExclusive);
    end.setDate(end.getDate() - 1);
    const anchor = this.rangeMode === 'week' ? start : end;
    this.pickerSelection = [this.modeIndex(this.rangeMode)];
    this.pickerMode = this.rangeMode;
    this.pickerYear = anchor.getFullYear();
    this.pickerMonth = anchor.getMonth();
    this.yearPageStart = this.yearPageStartFor(this.pickerYear);
    this.draftStart = this.range.startDate;
    this.draftEnd = localDate(end);
    this.reconcileFilterSelection = [this.reconcileFilter === 'unreconciled' ? 1 :
      this.reconcileFilter === 'reconciled' ? 2 : 0];
    this.dateKindSelection = [this.dateKind === 'bank' ? 1 : 0];
    this.showRangeSheet = true;
  }

  /** 对账状态筛选变化：立即生效并回到列表首条。 */
  private applyReconcileFilter(index: number): void {
    this.reconcileFilter = index === 1 ? 'unreconciled' : index === 2 ? 'reconciled' : 'all';
    this.showRangeSheet = false;
    this.load(false);
  }

  /** 筛选日期口径切换：银行入账日口径下缺少入账日的记录仅在不限入账日时显示。 */
  private applyDateKind(index: number): void {
    this.dateKind = index === 1 ? 'bank' : 'transaction';
    this.showRangeSheet = false;
    this.load(false);
  }

  private reconcileFilterChipLabel(): string {
    switch (this.reconcileFilter) {
      case 'unreconciled': return I18nText.get($r('app.string.acctdetail_41'));
      case 'reconciled': return I18nText.get($r('app.string.acctdetail_42'));
      default: return I18nText.get($r('app.string.acctdetail_40'));
    }
  }

  private modeIndex(mode: StatisticsRange): number {
    switch (mode) {
      case 'week': return 0;
      case 'month': return 1;
      case 'year': return 2;
      default: return 3;
    }
  }

  private modeOf(index: number): StatisticsRange {
    switch (index) {
      case 0: return 'week';
      case 1: return 'month';
      case 2: return 'year';
      default: return 'custom';
    }
  }

  private pickerChanged(): void {
    const next = this.modeOf(this.pickerSelection[0]);
    this.beginPickerSwitch(this.modeIndex(next) - this.modeIndex(this.pickerMode));
    this.pickerMode = next;
    if (this.pickerMode === 'custom') { return; }
    if (this.pickerMode === 'week') {
      const start = parseLocalDate(this.range.startDate);
      this.pickerYear = start.getFullYear();
      this.pickerMonth = start.getMonth();
      return;
    }
    const end = parseLocalDate(this.range.endDateExclusive);
    end.setDate(end.getDate() - 1);
    this.pickerYear = end.getFullYear();
    this.pickerMonth = end.getMonth();
    this.yearPageStart = this.yearPageStartFor(this.pickerYear);
  }

  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('AccountDetailPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }

  private sheetOptions(height: number = 420): SheetOptions {
    const options: SheetOptions = { height: height, showClose: false,
      onAppear: () => { this.measureBottomInset(); } };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) {
      applyPopupMaterial(options, this.sheetMaterial);
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }

  private pad2(value: number): string { return value < 10 ? '0' + value : '' + value; }

  private weekdayLabel(index: number): Resource {
    switch ((this.weekStartDay % 7 + index) % 7) {
      case 1: return $r('app.string.bill_15');
      case 2: return $r('app.string.bill_16');
      case 3: return $r('app.string.bill_17');
      case 4: return $r('app.string.bill_18');
      case 5: return $r('app.string.bill_19');
      case 6: return $r('app.string.bill_20');
      default: return $r('app.string.bill_21');
    }
  }

  private monthLabel(index: number): Resource {
    switch (index) {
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

  private dateKey(date: Date): string {
    return date.getFullYear() + '-' + this.pad2(date.getMonth() + 1) + '-' + this.pad2(date.getDate());
  }

  private weekStartOf(date: Date): Date {
    const day = new Date(date.getFullYear(), date.getMonth(), date.getDate());
    day.setDate(day.getDate() - (day.getDay() + 7 - this.weekStartDay % 7) % 7);
    return day;
  }

  private anchorDate(): Date {
    if (this.rangeMode === 'week') { return parseLocalDate(this.range.startDate); }
    const end = parseLocalDate(this.range.endDateExclusive);
    end.setDate(end.getDate() - 1);
    return end;
  }

  private weeks(): CalendarWeekRow[] {
    const cursor = this.weekStartOf(new Date(this.pickerYear, this.pickerMonth, 1));
    const selectedStart = this.dateKey(this.weekStartOf(this.anchorDate()));
    const rows: CalendarWeekRow[] = [];
    for (let i = 0; i < 6; i++) {
      const startKey = this.dateKey(cursor);
      const cells: CalendarDayCell[] = [];
      for (let j = 0; j < 7; j++) {
        const cellDate = new Date(cursor.getFullYear(), cursor.getMonth(), cursor.getDate());
        cells.push({ key: this.dateKey(cellDate), day: cellDate.getDate(), inMonth: cellDate.getMonth() === this.pickerMonth });
        cursor.setDate(cursor.getDate() + 1);
      }
      rows.push({ key: startKey, startKey: startKey, selected: startKey === selectedStart, cells: cells });
    }
    return rows;
  }

  private monthSelected(month: number): boolean {
    const anchor = this.anchorDate();
    return anchor.getFullYear() === this.pickerYear && anchor.getMonth() === month;
  }

  /** 本年不得选择本月之后的月份。 */
  private monthSelectable(month: number): boolean {
    const now = new Date();
    return this.pickerYear < now.getFullYear() ||
      (this.pickerYear === now.getFullYear() && month <= now.getMonth());
  }

  private yearSelectable(year: number): boolean {
    return year <= new Date().getFullYear();
  }

  /** 年份页保持 9 格，且整页不越过当前年份。 */
  private yearPageStartFor(year: number): number {
    return Math.max(1900, Math.min(year - 4, new Date().getFullYear() - 8));
  }

  private canShiftPicker(step: number): boolean {
    const now = new Date();
    if (this.pickerMode === 'year') {
      return step < 0 ? this.yearPageStart > 1900 : this.yearPageStart < now.getFullYear() - 8;
    }
    if (this.pickerMode === 'month') {
      return step < 0 ? this.pickerYear > 1900 : this.pickerYear < now.getFullYear();
    }
    return true;
  }

  private yearSelected(year: number): boolean {
    return this.anchorDate().getFullYear() === year;
  }

  /** 当前展示的就是本月范围时不需要「回到本月」。 */
  private onCurrentMonthRange(): boolean {
    if (this.rangeMode !== 'month') { return false; }
    const current = currentRange('month', new Date(), '', '', this.monthStartDay(), this.weekStartDay);
    return this.range.startDate === current.startDate;
  }

  private pickerTitle(): string {
    if (this.pickerMode === 'week') { return I18nText.monthTitle(this.pickerYear, this.pickerMonth + 1); }
    if (this.pickerMode === 'year') {
      const last = Math.min(this.yearPageStart + 8, new Date().getFullYear());
      return this.yearPageStart + ' – ' + last;
    }
    return I18nText.yearTitle(this.pickerYear);
  }

  /** 月模式下在标题右侧提供「回到本月」文字菜单，关闭入口始终最右。 */
  private rangeSheetMenu(): HdsNavigationMenuItemOptions[] {
    const items: HdsNavigationMenuItemOptions[] = [];
    if (this.pickerMode === 'month' && !this.onCurrentMonthRange()) {
      items.push({
        content: {
          label: $r('app.string.acctdetail_24'), type: TextStyleMode.NORMAL,
          action: (): void => { this.selectCurrentMonth(); }
        }
      });
    }
    items.push({
      content: {
        icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
        action: (): void => { this.showRangeSheet = false; }
      }
    });
    return items;
  }

  private shiftPicker(step: number): void {
    this.beginPickerSwitch(step);
    if (this.pickerMode === 'week') {
      const next = new Date(this.pickerYear, this.pickerMonth + step, 1);
      this.pickerYear = next.getFullYear();
      this.pickerMonth = next.getMonth();
      return;
    }
    const now = new Date();
    if (this.pickerMode === 'year') {
      this.yearPageStart = Math.max(1900, Math.min(this.yearPageStart + step * 9, now.getFullYear() - 8));
      return;
    }
    const next = this.pickerYear + step;
    if (next < 1900 || next > now.getFullYear()) { return; }
    this.pickerYear = next;
  }

  private selectWeek(startKey: string): void {
    this.rangeMode = 'week';
    this.range = currentRange('week', parseLocalDate(startKey), '', '', this.monthStartDay(), this.weekStartDay);
    this.showRangeSheet = false;
    this.load(false);
  }

  private selectMonth(month: number): void {
    if (!this.monthSelectable(month)) { return; }
    this.rangeMode = 'month';
    this.range = currentRange('month', new Date(this.pickerYear, month, 1), '', '', this.monthStartDay(), this.weekStartDay);
    this.showRangeSheet = false;
    this.load(false);
  }

  private selectCurrentMonth(): void {
    const today = new Date();
    this.pickerYear = today.getFullYear();
    this.pickerMonth = today.getMonth();
    this.selectMonth(today.getMonth());
  }

  private selectYear(year: number): void {
    if (!this.yearSelectable(year)) { return; }
    this.rangeMode = 'year';
    this.range = currentRange('year', new Date(year, 0, 1), '', '', this.monthStartDay(), this.weekStartDay);
    this.showRangeSheet = false;
    this.load(false);
  }

  private applyCustom(): void {
    let start = this.draftStart;
    let end = this.draftEnd;
    if (!start || !end) { return; }
    if (start > end) { const temp = start; start = end; end = temp; }
    this.rangeMode = 'custom';
    this.range = currentRange('custom', new Date(), start, end, this.monthStartDay(), this.weekStartDay);
    this.showRangeSheet = false;
    this.load(false);
  }

  private pickRangeDate(start: boolean): void {
    this.getUIContext().showDatePickerDialog({
      selected: parseLocalDate(start ? this.draftStart : this.draftEnd),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        if (!this.active || !this.showRangeSheet) { return; }
        if (start) { this.draftStart = localDate(date); } else { this.draftEnd = localDate(date); }
      }
    });
  }

  /** 余额校准、期初余额与分摊结算只读，其余资金流均可核对。 */
  private reconcilable(item: AccountStatementItem): boolean {
    return !item.kind.startsWith('adjustment_') && !item.kind.startsWith('share_');
  }

  /** 业务来源 + 资金侧稳定键；编辑替换资金腿后核对记录仍关联原账户。 */
  private sourceRefOf(item: AccountStatementItem): ReconcileSourceRef {
    switch (item.kind) {
      case 'recovery_refund':
      case 'recovery_reimbursement':
        return { sourceKind: 'recovery', sourceId: item.id, side: 'income' };
      case 'prepaid_fund':
        return { sourceKind: 'prepaid', sourceId: item.id, side: 'expense' };
      case 'prepaid_refund':
        return { sourceKind: 'prepaid', sourceId: item.id, side: 'income' };
      default:
        return { sourceKind: 'transaction', sourceId: item.transactionId, side: item.kind };
    }
  }

  private async openReconcileSheet(item: AccountStatementItem): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || !this.reconcilable(item) || this.reconcileBusy) { return; }
    this.reconcileTarget = item;
    this.reconcileContext = undefined;
    this.reconcileError = '';
    this.reconcileLoaded = false;
    this.draftBankDate = item.bankPostedDate;
    this.showReconcileSheet = true;
    try {
      const context = await workspace.reconciliationContext(this.account.id, this.sourceRefOf(item));
      if (this.reconcileTarget !== item) { return; }
      this.reconcileContext = context;
      this.draftBankDate = context.bankPostedDate;
    } catch (_) {
      if (this.reconcileTarget === item) {
        this.reconcileError = I18nText.get($r('app.string.acctdetail_60'));
      }
    } finally {
      if (this.reconcileTarget === item) { this.reconcileLoaded = true; }
    }
  }

  private pickBankDate(): void {
    const today = new Date();
    this.getUIContext().showDatePickerDialog({
      selected: this.draftBankDate === '' ? today : parseLocalDate(this.draftBankDate),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        if (!this.showReconcileSheet) { return; }
        this.draftBankDate = localDate(date);
      }
    });
  }

  /** 入账日早于交易日：非阻断提示，由用户核实。 */
  private bankDateEarly(): boolean {
    const context = this.reconcileContext;
    return this.draftBankDate !== '' && context !== undefined && context.available && this.draftBankDate < context.localDate;
  }

  /** 未来入账日：实际入账后再标记核对，保存按钮不可用。 */
  private bankDateFuture(): boolean {
    return this.draftBankDate !== '' && this.draftBankDate > localDate(new Date());
  }

  private reconcileStatusText(status: AccountReconcileStatus): string {
    switch (status) {
      case 'reconciled': return I18nText.get($r('app.string.acctdetail_42'));
      case 'needs_recheck': return I18nText.get($r('app.string.acctdetail_43'));
      default: return I18nText.get($r('app.string.acctdetail_41'));
    }
  }

  private reconcileErrorText(message: string): string {
    if (message === 'RECONCILIATION_CONFLICT') { return I18nText.get($r('app.string.acctdetail_58')); }
    if (message === 'RECONCILIATION_SOURCE_NOT_FOUND' || message === 'RECONCILIATION_SOURCE_MISMATCH') {
      return I18nText.get($r('app.string.acctdetail_59'));
    }
    return I18nText.get($r('app.string.acctdetail_60'));
  }

  private async saveReconcile(): Promise<void> {
    const workspace = this.workspace;
    const target = this.reconcileTarget;
    const context = this.reconcileContext;
    if (workspace === undefined || target === undefined || context === undefined || !context.available) { return; }
    if (this.reconcileBusy || this.bankDateFuture()) { return; }
    if (this.draftBankDate !== '' && !/^\d{4}-\d{2}-\d{2}$/.test(this.draftBankDate)) {
      this.reconcileError = I18nText.get($r('app.string.acctdetail_60'));
      return;
    }
    this.reconcileBusy = true;
    this.reconcileError = '';
    try {
      const ref = this.sourceRefOf(target);
      await workspace.markReconciled({
        accountId: this.account.id, sourceKind: ref.sourceKind, sourceId: ref.sourceId, side: ref.side,
        bankPostedDate: this.draftBankDate, expectedRevision: context.revision
      });
      this.showReconcileSheet = false;
      this.load(false);
    } catch (error) {
      this.reconcileError = this.reconcileErrorText(error instanceof Error ? error.message : '');
    } finally {
      this.reconcileBusy = false;
    }
  }

  /** 撤销核对：删除记录后流水回到未核对，重新核对再插入。 */
  private async unmarkCurrent(): Promise<void> {
    const workspace = this.workspace;
    const context = this.reconcileContext;
    if (workspace === undefined || context === undefined || !context.available) { return; }
    if (this.reconcileBusy || context.reconciliationId === '') { return; }
    this.reconcileBusy = true;
    this.reconcileError = '';
    try {
      await workspace.unmarkReconciled(context.reconciliationId, context.revision);
      this.showReconcileSheet = false;
      this.load(false);
    } catch (error) {
      this.reconcileError = this.reconcileErrorText(error instanceof Error ? error.message : '');
    } finally {
      this.reconcileBusy = false;
    }
  }

  private periodLabel(): string {
    if (this.rangeMode === 'custom') {
      const end = parseLocalDate(this.range.endDateExclusive);
      end.setDate(end.getDate() - 1);
      return this.range.startDate.replace(/-/g, '/') + ' — ' + localDate(end).replace(/-/g, '/');
    }
    return rangeTitle(this.rangeMode, this.range);
  }

  private format(minor: string): string {
    const parts = Money.fromMinorText(minor, currencyUnit(this.accountProfile().currencyId)).toDecimalString().split('.');
    return parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ',') + (parts.length > 1 ? '.' + parts[1] : '');
  }

  private symbol(): string { return currencyDefinition(this.accountProfile().currencyId).symbol; }
  private amountText(minor: string): string { return this.format(minor); }

  private signedAmount(item: AccountStatementItem): string {
    let value = BigInt(item.deltaMinor);
    if (value === BigInt(0)) { return this.symbol() + this.amountText('0'); }
    const sign = value > BigInt(0) ? '+' : '−';
    if (value < BigInt(0)) { value = -value; }
    return sign + this.symbol() + this.amountText(value.toString());
  }

  private balanceText(minor: string): string {
    try {
      const value = BigInt(minor);
      return value < BigInt(0) ? '−' + this.symbol() + this.amountText((-value).toString()) :
        this.symbol() + this.amountText(value.toString());
    } catch (_) {
      return '—';
    }
  }

  private transactionColor(kind: TransactionColorKind): Resource {
    return TransactionColors.color(kind, this.transactionColorSelection);
  }

  private itemColor(item: AccountStatementItem): TransactionColorKind {
    if (item.kind === 'income' || item.kind === 'recovery_refund' || item.kind === 'recovery_reimbursement' ||
      item.kind === 'prepaid_refund' || item.kind === 'share_received') {
      return 'income';
    }
    if (item.kind === 'expense' || item.kind === 'prepaid_fund' || item.kind === 'share_returned') { return 'expense'; }
    return 'transfer';
  }

  private displayTitle(item: AccountStatementItem): string {
    const category = SeedNames.category(item.title);
    // 历史默认调整原因仅用于匹配后本地化，不直接作为界面文案。
    switch (item.kind) {
      case 'transfer_out': return category + (item.counterparty ? ' → ' + SeedNames.account(item.counterparty) : '');
      case 'transfer_in': return category + (item.counterparty ? ' ← ' + SeedNames.account(item.counterparty) : '');
      case 'recovery_refund': return I18nText.get($r('app.string.acctdetail_10')) + (category ? ' · ' + category : '');
      case 'recovery_reimbursement': return I18nText.get($r('app.string.acctdetail_9')) + (category ? ' · ' + category : '');
      case 'prepaid_fund': return item.title ? item.title + ' · ' + I18nText.get($r('app.string.acctdetail_11')) : I18nText.get($r('app.string.acctdetail_11'));
      case 'prepaid_refund': return item.title ? item.title + ' · ' + I18nText.get($r('app.string.acctdetail_12')) : I18nText.get($r('app.string.acctdetail_12'));
      case 'adjustment_opening':
        return item.title === '设置期初余额' ? I18nText.get($r('app.string.acctdetail_13')) : (item.title || I18nText.get($r('app.string.acctdetail_13')));
      case 'adjustment_calibration':
        return item.title === '手动校准余额' ? I18nText.get($r('app.string.acctdetail_14')) : (item.title || I18nText.get($r('app.string.acctdetail_14')));
      case 'share_received':
        return I18nText.get($r('app.string.share_settle_received')) + (item.title ? ' · ' + item.title : '');
      case 'share_returned':
        return I18nText.get($r('app.string.share_settle_returned')) + (item.title ? ' · ' + item.title : '');
      default: return category || item.note || I18nText.get($r('app.string.seed_cat_other'));
    }
  }

  private displayIcon(item: AccountStatementItem): Resource {
    if (item.kind === 'transfer_out' || item.kind === 'transfer_in') { return transferPurposeIcon(item.iconKey); }
    if (item.kind === 'prepaid_fund' || item.kind === 'prepaid_refund') { return $r('app.media.colorful_icon00350'); }
    if (item.kind === 'adjustment_opening' || item.kind === 'adjustment_calibration') { return categoryIcon('other'); }
    if (item.kind === 'share_received' || item.kind === 'share_returned') { return $r('app.media.colorful_icon00372'); }
    return categoryIcon(item.iconKey, item.kind === 'income' || item.kind === 'recovery_refund' || item.kind === 'recovery_reimbursement');
  }

  private timeText(item: AccountStatementItem): string {
    const local = item.kind.startsWith('adjustment_') || item.kind.startsWith('share_');
    const offset = local ? -new Date(item.occurredAtMs).getTimezoneOffset() : item.offsetMinutes;
    const date = new Date(item.occurredAtMs + offset * 60000);
    return String(date.getUTCHours()).padStart(2, '0') + ':' + String(date.getUTCMinutes()).padStart(2, '0');
  }

  private subtitle(item: AccountStatementItem): string {
    return this.timeText(item) + (item.note ? ' · ' + item.note : '');
  }

  private dates(): string[] {
    return Array.from(new Set(this.items.map((item: AccountStatementItem) => item.date))).sort().reverse();
  }

  private itemsFor(date: string): AccountStatementItem[] {
    return this.items.filter((item: AccountStatementItem) => item.date === date);
  }

  private dayTotals(date: string): AccountStatementTotals {
    let inflow = BigInt(0);
    let outflow = BigInt(0);
    for (const item of this.itemsFor(date)) {
      if (item.balancePreserved) { continue; }
      const value = BigInt(item.deltaMinor);
      if (value > BigInt(0)) { inflow = inflow + value; }
      else if (value < BigInt(0)) { outflow = outflow - value; }
    }
    return { inflowMinor: inflow.toString(), outflowMinor: outflow.toString() };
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

  private accountKindText(): string {
    return this.accountProfile().kind === 'liability' ? I18nText.get($r('app.string.acctdetail_20')) : I18nText.get($r('app.string.acctdetail_19'));
  }

  private typeText(): string {
    const account = this.accountProfile();
    const type = account.accountType || (account.kind === 'liability' ? 'other_credit' : 'other_asset');
    return accountTypeName(type);
  }

  private glowColor(alpha: string = '33'): string {
    const color = this.accountProfile().brandColor;
    return /^#[0-9a-fA-F]{6}$/.test(color) ? '#' + alpha + color.substring(1) : color;
  }

  private bankCardShadow(colorMode: ColorMode): ShadowOptions | undefined {
    const appearance = AppearanceSettings.mode();
    const dark = appearance === AppearanceMode.DARK ||
      (appearance === AppearanceMode.SYSTEM && colorMode === ColorMode.DARK);
    return dark ? { radius: 18, color: this.glowColor('1F'), offsetX: 0, offsetY: 6 } : undefined;
  }

  @Builder
  private bankCard() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Image(accountCardWatermark(this.accountProfile().iconKey, this.accountProfile().iconVariant))
        .width(148).height(148).objectFit(ImageFit.Contain).draggable(false)
        .fillColor(this.accountProfile().brandColor).opacity(0.16).rotate({ angle: -12 })
        .margin({ top: 6 }).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      Column() {
        Row({ space: 12 }) {
          AccountAvatar({ iconKey: this.accountProfile().iconKey, brandColor: this.accountProfile().brandColor,
            iconVariant: this.accountProfile().iconVariant, diameter: 40 })
          Column({ space: 3 }) {
            Text(this.accountProfile().name).fontSize('17fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.typeText()).fontSize('12fp')
              .fontColor($r('app.color.xq_font_secondary')).maxLines(1)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text(this.accountProfile().currencyId).fontSize('12fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_secondary'))
            .padding({ left: 10, right: 10, top: 4, bottom: 4 }).borderRadius(12)
            .border({ width: 1, color: $r('app.color.xq_app_divider_subtle') })
        }.width('100%')
        Column({ space: 6 }) {
          Text($r('app.string.acctdetail_4')).fontSize('12fp').letterSpacing(0.6)
            .fontColor($r('app.color.xq_font_secondary'))
          Text(this.amountText(this.accountProfile().balanceMinor)).fontSize('36fp').fontWeight(FontWeight.Bold)
            .fontFamily('XiaoQiaoDINBold').fontColor($r('app.color.xq_font_primary'))
            .maxLines(1).minFontSize('22fp').maxFontSize('36fp')
        }.width('100%').alignItems(HorizontalAlign.Start).margin({ top: 22 })
        if (this.accountProfile().note) {
          Text(this.accountProfile().note).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').margin({ top: 8 })
        }
        Divider().color($r('app.color.xq_app_divider_subtle')).margin({ top: 18, bottom: 12 })
        Row() {
          Text(this.accountProfile().cardTail ? '•••• •••• •••• ' + this.accountProfile().cardTail : this.typeText())
            .fontSize('14fp').letterSpacing(1.2).fontColor($r('app.color.xq_font_primary'))
          Blank()
          Text(this.accountKindText()).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
        }.width('100%')
      }.width('100%').padding({ left: 20, right: 20, top: 20, bottom: 16 }).alignItems(HorizontalAlign.Start)
    }.width('100%').borderRadius(24).clip(true).backgroundColor($r('app.color.xq_app_surface_card'))
      .radialGradient({ center: ['100%', '0%'], radius: 300,
        colors: [[this.glowColor('2E'), 0], [this.glowColor('0A'), 0.6], [this.glowColor('00'), 1]] })
      .border({ width: 1, color: this.glowColor('26') })
      .shadow(this.bankCardShadow(this.colorMode))
      .margin({ bottom: 16 })
      .id('account-detail-summary-card')
      .onAreaChange(() => { this.onSummaryLayout(); })
      .accessibilityText(this.accountProfile().name + ' ' + this.accountKindText() + ' ' +
        this.symbol() + this.amountText(this.accountProfile().balanceMinor))
  }

  /** 信用账户的分期计划入口：跨账本列出该账户的全部计划。 */
  @Builder
  private installmentEntry() {
    Row({ space: 12 }) {
      Image($r('app.media.lucide_credit_card1')).width(18).height(18).draggable(false)
        .fillColor($r('app.color.xq_icon_secondary'))
      Text($r('app.string.installment_title')).fontSize('15fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
      Image($r('app.media.lucide_chevron_right1')).width(16).height(16).draggable(false)
        .fillColor($r('app.color.xq_icon_tertiary'))
    }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 }).borderRadius(16)
      .backgroundColor($r('app.color.xq_app_surface_card')).margin({ bottom: 16 })
      .accessibilityText(I18nText.get($r('app.string.installment_title')))
      .onClick(() => { this.onOpenInstallments(); })
  }

  @Builder
  private statementHeader() {    Row({ space: 12 }) {
      Text($r('app.string.acctdetail_7')).fontSize('18fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1)
      if (this.reconcileFilter !== 'all') {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 6 }) {
            Image($r('app.media.lucide_badge_check1')).width(14).height(14).draggable(false)
              .fillColor($r('app.color.xq_brand'))
            Text(this.reconcileFilterChipLabel()).fontSize('13fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_primary')).maxLines(1)
          }.height(32).padding({ left: 10, right: 10 })
        }.padding(0).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
          .accessibilityText(I18nText.get($r('app.string.acctdetail_39')) + ' ' + this.reconcileFilterChipLabel())
          .onClick(() => { this.openRangeSheet(); })
      }
      Button({ type: ButtonType.Normal }) {
        Row({ space: 6 }) {
          Image($r('app.media.lucide_calendar1')).width(14).height(14).draggable(false)
            .fillColor($r('app.color.xq_brand'))
          Text(this.periodLabel()).fontSize('13fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Image($r('app.media.lucide_chevron_down1')).width(14).height(14).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
        }.height(32).padding({ left: 10, right: 8 })
      }.padding(0).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
        .constraintSize({ maxWidth: '56%' })
        .accessibilityText(I18nText.get($r('app.string.acctdetail_22')) + ' ' + this.periodLabel())
        .onClick(() => { this.openRangeSheet(); })
    }.width('100%').padding({ left: 8, top: 4, bottom: 4 })
  }

  @Builder
  private pickerHeader() {
    Row() {
      Row({ space: 12 }) {
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.lucide_arrow_left1')).width(18).height(18).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
        }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
          .backgroundColor(Color.Transparent)
          .enabled(this.canShiftPicker(-1)).opacity(this.canShiftPicker(-1) ? 1 : 0.35)
          .accessibilityText($r('app.string.bill_23'))
          .onClick(() => { this.shiftPicker(-1); })
        Text(this.pickerTitle()).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).flexShrink(1).textAlign(TextAlign.Center)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.lucide_arrow_right1')).width(18).height(18).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
        }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
          .backgroundColor(Color.Transparent)
          .enabled(this.canShiftPicker(1)).opacity(this.canShiftPicker(1) ? 1 : 0.35)
          .accessibilityText($r('app.string.bill_24'))
          .onClick(() => { this.shiftPicker(1); })
      }.constraintSize({ maxWidth: 320 }).alignItems(VerticalAlign.Center)
    }.width('100%').height(40).justifyContent(FlexAlign.Center)
  }

  @Builder
  private weekdayRow() {
    Row() {
      ForEach([0, 1, 2, 3, 4, 5, 6], (index: number) => {
        Text(this.weekdayLabel(index)).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1).textAlign(TextAlign.Center)
      }, (index: number) => '' + index)
    }.width('100%').height(24)
  }

  @Builder
  private weekGrid() {
    Column({ space: 4 }) {
      ForEach(this.weeks(), (row: CalendarWeekRow) => {
        Row() {
          ForEach(row.cells, (cell: CalendarDayCell) => {
            Text('' + cell.day).fontSize('14fp').layoutWeight(1).textAlign(TextAlign.Center).height(34)
              .fontColor(row.selected ? $r('app.color.xq_font_on_primary') :
                (cell.inMonth ? $r('app.color.xq_font_primary') : $r('app.color.xq_font_tertiary')))
          }, (cell: CalendarDayCell) => cell.key)
        }.width('100%').height(38).borderRadius(19)
          .backgroundColor(row.selected ? $r('app.color.xq_brand') : Color.Transparent)
          .onClick(() => { this.selectWeek(row.startKey); })
      }, (row: CalendarWeekRow) => row.key)
    }.width('100%')
  }

  @Builder
  private monthGrid() {
    Column({ space: 4 }) {
      ForEach([0, 1, 2, 3], (rowIndex: number) => {
        Row() {
          ForEach([0, 1, 2], (colIndex: number) => {
            Text(this.monthLabel(rowIndex * 3 + colIndex)).fontSize('14fp').layoutWeight(1)
              .textAlign(TextAlign.Center).height(40).borderRadius(12)
              .backgroundColor(this.monthSelected(rowIndex * 3 + colIndex) ? $r('app.color.xq_brand') : Color.Transparent)
              .fontColor(this.monthSelected(rowIndex * 3 + colIndex) ? $r('app.color.xq_font_on_primary') :
                this.monthSelectable(rowIndex * 3 + colIndex) ? $r('app.color.xq_font_primary') :
                  $r('app.color.xq_font_tertiary'))
              .enabled(this.monthSelectable(rowIndex * 3 + colIndex))
              .onClick(() => { this.selectMonth(rowIndex * 3 + colIndex); })
          }, (colIndex: number) => '' + colIndex)
        }.width('100%').height(44)
      }, (rowIndex: number) => '' + rowIndex)
    }.width('100%')
  }

  @Builder
  private yearGrid() {
    Column({ space: 4 }) {
      ForEach([0, 1, 2], (rowIndex: number) => {
        Row() {
          ForEach([0, 1, 2], (colIndex: number) => {
            Text('' + (this.yearPageStart + rowIndex * 3 + colIndex)).fontSize('14fp').layoutWeight(1)
              .textAlign(TextAlign.Center).height(40).borderRadius(12)
              .backgroundColor(this.yearSelected(this.yearPageStart + rowIndex * 3 + colIndex) ?
                $r('app.color.xq_brand') : Color.Transparent)
              .fontColor(this.yearSelected(this.yearPageStart + rowIndex * 3 + colIndex) ?
                $r('app.color.xq_font_on_primary') :
                this.yearSelectable(this.yearPageStart + rowIndex * 3 + colIndex) ? $r('app.color.xq_font_primary') :
                  $r('app.color.xq_font_tertiary'))
              .enabled(this.yearSelectable(this.yearPageStart + rowIndex * 3 + colIndex))
              .onClick(() => { this.selectYear(this.yearPageStart + rowIndex * 3 + colIndex); })
          }, (colIndex: number) => '' + colIndex)
        }.width('100%').height(44)
      }, (rowIndex: number) => '' + rowIndex)
    }.width('100%')
  }

  @Builder
  private totalsCard() {
    Row({ space: 16 }) {
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Row() {}.width(6).height(6).borderRadius(3).backgroundColor(this.transactionColor('income'))
          Text($r('app.string.acctdetail_5')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        }
        Text(this.symbol() + this.amountText(this.totals.inflowMinor)).fontSize('20fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor(this.transactionColor('income')).maxLines(1).minFontSize('14fp').maxFontSize('20fp')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Divider().vertical(true).height(40).color($r('app.color.xq_app_divider_subtle'))
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Row() {}.width(6).height(6).borderRadius(3).backgroundColor(this.transactionColor('expense'))
          Text($r('app.string.acctdetail_6')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        }
        Text(this.symbol() + this.amountText(this.totals.outflowMinor)).fontSize('20fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor(this.transactionColor('expense')).maxLines(1).minFontSize('14fp').maxFontSize('20fp')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
  }

  @Builder
  private entryRow(item: AccountStatementItem) {
    Row({ space: 12 }) {
      CategoryIconBadge({ icon: this.displayIcon(item), badgeSize: 44, glyphSize: 28 })
        .id('account-receipt-' + item.id + '-icon')
      Column({ space: 4 }) {
        Text(this.displayTitle(item)).fontSize('15fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).constraintSize({ maxWidth: '100%' })
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).id('account-receipt-' + item.id + '-title')
        Text(this.subtitle(item)).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
          .width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: 4 }) {
        Text(this.signedAmount(item)).fontSize('16fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor(this.transactionColor(this.itemColor(item))).maxLines(1)
          .id('account-receipt-' + item.id + '-amount')
        Text(item.balancePreserved ? I18nText.get($r('app.string.acctdetail_23')) :
          I18nText.get($r('app.string.acctdetail_21')) + ' ' + this.balanceText(item.balanceAfterMinor))
          .fontSize('11fp').fontColor(item.balancePreserved ? $r('app.color.xq_font_tertiary') : $r('app.color.xq_font_secondary')).maxLines(1)
          .onClick(() => { if (this.reconcilable(item)) { this.openReconcileSheet(item); } })
        if (this.reconcilable(item) && item.reconcileStatus === 'reconciled') {
          Row({ space: 4 }) {
            Image($r('app.media.lucide_badge_check1')).width(14).height(14).draggable(false)
              .fillColor($r('app.color.xq_confirm'))
            if (item.bankPostedDate !== '') {
              Text(item.bankPostedDate).fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).maxLines(1)
            }
          }
          .accessibilityText(I18nText.get($r('app.string.acctdetail_42')) +
            (item.bankPostedDate !== '' ? ' ' + item.bankPostedDate : ''))
          .onClick(() => { this.openReconcileSheet(item); })
        } else if (this.reconcilable(item) && item.reconcileStatus === 'needs_recheck') {
          Row({ space: 4 }) {
            Image($r('app.media.lucide_triangle_alert1')).width(13).height(13).draggable(false)
              .fillColor($r('app.color.xq_warning'))
            Text($r('app.string.acctdetail_43')).fontSize('11fp').fontColor($r('app.color.xq_warning')).maxLines(1)
          }.onClick(() => { this.openReconcileSheet(item); })
        }
      }.alignItems(HorizontalAlign.End).constraintSize({ maxWidth: '46%' })
    }.width('100%').padding(16).borderRadius(16)
      .backgroundColor($r('app.color.xq_comp_common_contrary'))
      .id('account-receipt-' + item.id)
      .onClick(() => {
        if (item.transactionId) { this.onOpenEntry(item.transactionId, 'account-receipt-' + item.id, this.displayTitle(item)); return; }
        if (item.kind === 'prepaid_fund' || item.kind === 'prepaid_refund') { this.onOpenPrepaid(item.projectId, 'view'); return; }
        if (item.kind === 'adjustment_opening' || item.kind === 'adjustment_calibration') { this.onOpenAdjustments(); }
      })
  }

  @Builder
  private dayHeader(date: string) {
    Row({ space: 8 }) {
      Text(I18nText.ledgerDayTitle(date)).fontSize('13fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1)
      Text(I18nText.get($r('app.string.bill_36')).trim() + ' ' + this.symbol() + this.amountText(this.dayTotals(date).inflowMinor))
        .fontSize('11fp').fontColor(this.transactionColor('income')).maxLines(1)
        .constraintSize({ maxWidth: '34%' }).textOverflow({ overflow: TextOverflow.Ellipsis })
      Text(I18nText.get($r('app.string.bill_37')).trim() + ' ' + this.symbol() + this.amountText(this.dayTotals(date).outflowMinor))
        .fontSize('11fp').fontColor(this.transactionColor('expense')).maxLines(1)
        .constraintSize({ maxWidth: '34%' }).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.width('100%').padding({ left: 8, right: 8, top: 20, bottom: 8 })
      .backgroundColor($r('app.color.xq_app_surface_page'))
  }

  @Builder
  private periodSheet() {
    HdsNavigation() {
      Scroll(this.periodSheetScroller) {
        Column({ space: 12 }) {
          Row({ space: 8 }) {
            Text($r('app.string.acctdetail_39')).fontSize('13fp')
              .fontColor($r('app.color.xq_font_secondary')).width(72)
            SegmentButton({ options: this.reconcileFilterOptions, selectedIndexes: $reconcileFilterSelection,
              onItemClicked: (index: number) => { this.applyReconcileFilter(index); } })
              .layoutWeight(1).id('account-detail-reconcile-filter')
          }.width('100%')
          Row({ space: 8 }) {
            Text($r('app.string.acctdetail_44')).fontSize('13fp')
              .fontColor($r('app.color.xq_font_secondary')).width(72)
            SegmentButton({ options: this.dateKindOptions, selectedIndexes: $dateKindSelection,
              onItemClicked: (index: number) => { this.applyDateKind(index); } })
              .layoutWeight(1).id('account-detail-date-kind')
          }.width('100%')
          Divider().color($r('app.color.xq_app_divider_subtle'))
          Row({ space: 8 }) {
            SegmentButton({ options: this.pickerOptions, selectedIndexes: $pickerSelection })
              .layoutWeight(1)
          }.width('100%').height(44)
          if (this.pickerMode === 'custom') {
            DateRangeFields({
              startLabel: I18nText.get($r('app.string.bill_4')),
              endLabel: I18nText.get($r('app.string.bill_5')),
              startText: this.draftStart,
              endText: this.draftEnd,
              onPickStart: () => { this.pickRangeDate(true); },
              onPickEnd: () => { this.pickRangeDate(false); }
            })
            Button($r('app.string.bill_6'), { type: ButtonType.Capsule }).width('100%').height(48)
              .fontSize('14fp').fontWeight(FontWeight.Medium)
              .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
              .onClick(() => { this.applyCustom(); })
          } else {
            Column() {
              this.pickerHeader()
              if (this.pickerMode === 'week') {
                this.weekdayRow()
                this.weekGrid()
              } else if (this.pickerMode === 'month') {
                this.monthGrid()
              } else {
                this.yearGrid()
              }
            }.width('100%').alignItems(HorizontalAlign.Start)
              .opacity(this.pickerReveal)
              .translate({ x: (1 - this.pickerReveal) * 28 * this.pickerSlideDirection })
              .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
                .onActionEnd((event: GestureEvent) => {
                  if (event.offsetX <= -28) { this.shiftPicker(1); }
                  else if (event.offsetX >= 28) { this.shiftPicker(-1); }
                }))
          }
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset }).alignItems(HorizontalAlign.Start)
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: '' },
          menu: {
            value: this.rangeSheetMenu()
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
      .bindToScrollable([this.periodSheetScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .onSizeChange(() => { this.measureBottomInset(); })
  }

  @Builder
  private reconcileInfoRow(label: Resource, value: string) {
    FormFieldContainer({ variant: 'sheet', mode: 'readonly', fieldHeight: 44 }) {
      Row() {
        InlineFieldLabel({ label: I18nText.get(label), labelWidth: 84 })
        Blank()
        Text(value).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '62%' })
      }.width('100%')
    }
  }

  @Builder
  private reconcileHintRow(text: Resource) {
    Row({ space: 6 }) {
      Image($r('app.media.lucide_triangle_alert1')).width(13).height(13).draggable(false)
        .fillColor($r('app.color.xq_warning'))
      Text(text).fontSize('12fp').fontColor($r('app.color.xq_warning')).layoutWeight(1)
    }.width('100%')
  }

  @Builder
  private reconcileSheet() {
    HdsNavigation() {
      Scroll(this.reconcileSheetScroller) {
        Column({ space: 12 }) {
          if (this.reconcileContext === undefined) {
            if (this.reconcileError !== '') {
              Text(this.reconcileError).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').textAlign(TextAlign.Center).padding({ top: 24, bottom: 16 })
            } else {
              LedgerLoadingSkeleton({ variant: 'totals' })
            }
          } else if (!this.reconcileContext.available) {
            Text($r('app.string.acctdetail_59')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              .width('100%').textAlign(TextAlign.Center).padding({ top: 24, bottom: 16 })
          } else {
            Column({ space: 8 }) {
              this.reconcileInfoRow($r('app.string.acctdetail_47'), this.accountProfile().name)
              this.reconcileInfoRow($r('app.string.acctdetail_48'), this.reconcileContext.bookName)
              this.reconcileInfoRow($r('app.string.acctdetail_49'),
                this.symbol() + this.amountText(this.reconcileContext.amountMinor))
              this.reconcileInfoRow($r('app.string.acctdetail_50'),
                this.reconcileContext.localDate.replace(/-/g, '/'))
              this.reconcileInfoRow($r('app.string.acctdetail_51'),
                this.reconcileStatusText(this.reconcileContext.status))
            }.width('100%')
            Button({ type: ButtonType.Normal, stateEffect: false }) {
              FormFieldContainer({ variant: 'sheet', mode: 'edit', fieldHeight: 48 }) {
                Row({ space: 8 }) {
                  InlineFieldLabel({ label: I18nText.get($r('app.string.acctdetail_46')), labelWidth: 84 })
                  Blank()
                  Text(this.draftBankDate === '' ? I18nText.get($r('app.string.acctdetail_54')) :
                    this.draftBankDate.replace(/-/g, '/'))
                    .fontSize('14fp')
                    .fontColor(this.draftBankDate === '' ? $r('app.color.xq_font_tertiary') : $r('app.color.xq_font_emphasize'))
                    .maxLines(1)
                  if (this.draftBankDate !== '') {
                    Text($r('app.string.acctdetail_55')).fontSize('13fp')
                      .fontColor($r('app.color.xq_font_emphasize'))
                      .padding({ left: 8, top: 4, bottom: 4 })
                      .onClick(() => { this.draftBankDate = ''; })
                  } else {
                    Image($r('app.media.lucide_calendar_days1')).width(16).height(16).draggable(false)
                      .fillColor($r('app.color.xq_icon_secondary'))
                  }
                }.width('100%')
              }
            }
            .width('100%').padding(0).borderRadius(0)
            .backgroundColor(Color.Transparent).border({ width: 0 })
            .onClick(() => { this.pickBankDate(); })
            if (this.bankDateEarly()) {
              this.reconcileHintRow($r('app.string.acctdetail_56'))
            }
            if (this.bankDateFuture()) {
              this.reconcileHintRow($r('app.string.acctdetail_57'))
            }
            if (this.reconcileError !== '') {
              Text(this.reconcileError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
            }
            Button($r('app.string.acctdetail_52'), { type: ButtonType.Capsule }).width('100%').height(48)
              .fontSize('14fp').fontWeight(FontWeight.Medium)
              .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
              .enabled(!this.reconcileBusy && !this.bankDateFuture())
              .opacity(!this.reconcileBusy && !this.bankDateFuture() ? 1 : 0.5)
              .onClick(() => { this.saveReconcile(); })
            if (this.reconcileContext.status !== 'none') {
              Button($r('app.string.acctdetail_53'), { type: ButtonType.Capsule }).width('100%').height(44)
                .backgroundColor(Color.Transparent).fontColor($r('app.color.xq_warning'))
                .border({ width: 1, color: $r('app.color.xq_warning') })
                .enabled(!this.reconcileBusy)
                .onClick(() => { this.unmarkCurrent(); })
            }
          }
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset }).alignItems(HorizontalAlign.Start)
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.acctdetail_38') },
          menu: {
            value: [{
              content: { icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showReconcileSheet = false; } }
            }]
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
      .bindToScrollable([this.reconcileSheetScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .onSizeChange(() => { this.measureBottomInset(); })
  }

  build() {
    HdsNavigation() {
      List({ scroller: this.scroller }) {
        ListItem() { this.bankCard() }
        if (this.accountProfile().kind === 'liability') {
          ListItem() { this.installmentEntry() }
        }
        ListItem() {
          Column({ space: 12 }) {
            this.statementHeader()
            if (this.loading) {
              LedgerLoadingSkeleton({ variant: 'totals' })
            } else {
              this.totalsCard()
            }
          }.width('100%').margin({ bottom: 16 })
        }
        if (this.loading) {
          ListItem() {
            LedgerLoadingSkeleton({ label: $r('app.string.bill_38') })
          }
        } else if (this.error && this.items.length === 0) {
          ListItem() {
            Column({ space: 12 }) {
              Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              Button($r('app.string.acctdetail_18'), { type: ButtonType.Capsule }).height(40).padding({ left: 20, right: 20 })
                .fontSize('14fp').fontWeight(FontWeight.Medium)
                .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
                .onClick(() => { this.load(false); })
            }.width('100%').alignItems(HorizontalAlign.Center).padding(32)
          }
        } else if (this.items.length === 0) {
          ListItem() {
            Column({ space: 8 }) {
              MascotIllustration({ artwork: $r('app.media.mascot_account_statement_empty'), displayWidth: 128 })
              Text($r('app.string.acctdetail_8')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').textAlign(TextAlign.Center)
            }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
          }
        } else {
          ForEach(this.dates(), (date: string) => {
            ListItemGroup({ header: this.dayHeader(date) }) {
              ListItem() {
                Column({ space: 8 }) {
                   ForEach(this.itemsFor(date), (item: AccountStatementItem) => {
                     if (item.kind === 'prepaid_fund' || item.kind === 'prepaid_refund') {
                       LedgerSwipeActions({ entryId: item.id, activeId: $activeSwipeId, busy: this.busy,
                         editable: this.editable, prepaid: true, menuMaterial: this.menuMaterial,
                         selectionMode: this.tagBatchActive,
                         onPrepaidAction: (action: string) => { this.onOpenPrepaid(item.projectId, action); },
                         reconcileEnabled: true,
                         onReconcile: () => { this.openReconcileSheet(item); },
                         content: () => { this.entryRow(item); } }).width('100%')
                     } else if (item.kind === 'share_received' || item.kind === 'share_returned') {
                       LedgerSwipeActions({ entryId: item.id, activeId: $activeSwipeId, busy: this.busy,
                         viewOnly: true, menuMaterial: this.menuMaterial,
                         selectionMode: this.tagBatchActive,
                         onView: () => { this.onOpenEntry(item.transactionId); },
                         content: () => { this.entryRow(item); } }).width('100%')
                     } else if (item.transactionId.length > 0) {
                       LedgerSwipeActions({ entryId: item.id, activeId: $activeSwipeId, busy: this.busy,
                         editable: this.editable, menuMaterial: this.menuMaterial,
                         taggable: this.taggableItem(item),
                         selectionMode: this.tagBatchActive,
                         selected: this.tagBatchActive && this.tagBatchVersion >= 0 && this.tagSelection.isSelected(item.transactionId, true),
                         onTags: () => { this.openEntryTags(item.transactionId); },
                         onBatchSelect: () => { this.startTagBatch(item.transactionId); },
                         onToggleSelection: () => { this.toggleTagBatchSelection(item.transactionId); },
                         onEdit: () => { this.onEditEntry(item.transactionId); },
                         onDelete: () => { this.onDeleteEntry(item, this.displayTitle(item)); },
                         reconcileEnabled: this.reconcilable(item),
                         onReconcile: () => { this.openReconcileSheet(item); },
                         content: () => { this.entryRow(item); } }).width('100%')
                     } else {
                      LedgerSwipeActions({ entryId: item.id, activeId: $activeSwipeId, busy: this.busy,
                        viewOnly: true, menuMaterial: this.menuMaterial,
                        selectionMode: this.tagBatchActive,
                        onView: () => { this.onOpenAdjustments(); },
                        content: () => { this.entryRow(item); } }).width('100%')
                    }
                  }, (item: AccountStatementItem) => JSON.stringify([item.id, item.occurredAtMs, item.date,
                    item.offsetMinutes, item.kind, item.deltaMinor, item.balanceAfterMinor, item.balancePreserved,
                    item.transactionId, item.transactionBookId, item.title, item.note, item.counterparty, item.iconKey,
                    item.projectId, item.reconcileStatus, item.bankPostedDate, item.reconciliationId,
                    this.transactionColorSelection]))
                }.width('100%')
              }
            }
          }, (date: string) => date + ':' + this.dayTotals(date).inflowMinor + ':' + this.dayTotals(date).outflowMinor +
            ':' + this.transactionColorSelection)
          if (this.loadingMore) {
            ListItem() {
              LedgerLoadingIndicator()
            }
          } else if (this.error) {
            ListItem() {
              Button($r('app.string.acctdetail_18'), { type: ButtonType.Capsule }).height(40).padding({ left: 20, right: 20 })
                .fontSize('14fp').fontWeight(FontWeight.Medium)
                .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
                .onClick(() => { this.load(true); })
            }
          } else if (!this.hasMore) {
            ListItem() {
              Text($r('app.string.bill_40')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
                .width('100%').textAlign(TextAlign.Center).padding({ top: 24, bottom: 16 })
            }
          }
        }
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 8 }).align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).contentEndOffset(this.tagBatchActive ? 112 : 24).sticky(StickyStyle.Header)
        .onReachEnd(() => { if (this.hasMore && !this.loading && !this.loadingMore) { this.load(true); } })
      Column().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.showReconcileSheet, this.reconcileSheet(), this.sheetOptions(520))
      Column().width(0).height(0).hitTestBehavior(HitTestMode.None)
        .bindSheet($$this.showEntryTagSheet, this.entryTagSheet(), this.entryTagSheetOptions())
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .dynamicHideTitleBar({ hideTitleArea: false, hideBottomBuilder: false, hideStatusBar: false })
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.acctdetail_1') },
          divider: { showType: DividerShowType.OFF },
          backIcon: { action: () => { if (this.tagBatchActive) { this.exitTagBatch(); } else { this.onClose(); } } },
          menu: { maxCount: 2, value: [
            { content: { icon: $r('app.media.lucide_pencil1'), label: $r('app.string.acctdetail_2'),
              componentId: 'account-detail-edit', action: () => { this.onEdit(this.accountProfile()); } } },
            { content: { icon: $r('app.media.lucide_trash1'), label: $r('app.string.acctdetail_3'),
              componentId: 'account-detail-delete', action: () => { this.onDelete(this.accountProfile()); } } }
          ] } },
        style: { originalStyle: { contentStyle: {
            titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') },
            menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: {
            titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') },
            menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .overlay(this.tagBatchOverlay(), { align: Alignment.Bottom })
      .bindSheet($$this.showRangeSheet, this.periodSheet(), this.sheetOptions())
      .id('account-detail-page')
  }
}
