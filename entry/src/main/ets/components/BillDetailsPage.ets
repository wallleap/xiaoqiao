import { deviceInfo } from '@kit.BasicServicesKit';
import { applyPopupMaterial, applySegmentMaterial } from '../presentation/materials/MaterialOptions';
import { LedgerLoadingIndicator, LedgerLoadingSkeleton } from './LedgerLoadingSkeleton';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { MonthlyBudget } from '../domain/model/MonthlyBudget';
import { CategoryIconBadge } from './CategoryIconBadge';
import { MascotIllustration } from './MascotIllustration';
import { LedgerSwipeActions } from './LedgerSwipeActions';
import { BillCalendarDay, billCalendarDays, billDateKey, billMonthShiftOutcome, shiftBillMonthKey, trimBillDecimal, compactBillAmount } from '../presentation/ledger/BillCalendar';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { LedgerEntry, LedgerKind, DailyTotals, presentEntry, filterEntries, dailyTotals, displayAmount, ledgerEntryRenderKey } from '../presentation/ledger/LedgerOverview';
import { currencyUnit, currencyDefinition } from '../core/money/Currencies';
import { LedgerFlowQuery, LedgerFlowDay, LedgerSearchCursor } from '../domain/model/LedgerSearch';
import { WeekStartSettings } from '../data/settings/WeekStartSettings';
import { currentRange, shiftedRange, rangeTitle, StatisticsDateRange, StatisticsRange, localDate, parseLocalDate } from '../presentation/statistics/StatisticsPeriod';
import { Money } from '../core/money/Money';
import { ItemRestriction, SegmentButton, SegmentButtonOptions, SegmentButtonTextItem, window } from '@kit.ArkUI';
import { I18nText } from '../utils/I18nText';
import { DateRangeFields } from './FormFieldContainer';
import { TransactionTagSheet } from './TransactionTagSheet';
import { TagBatchBar } from './TagBatchBar';
import { TagBatchSelection } from '../presentation/ledger/TagBatchSelection';
import { TransactionTagBatchResult } from '../domain/model/EntryTagging';
import { Diag } from '../data/Diag';
import { common } from '@kit.AbilityKit';

const TITLE_SEARCH_ID = 'bill-details-title-search';

interface BillCalendarCell {
  day: BillCalendarDay;
  incomeMinor: string;
  expenseMinor: string;
}

const MONTH_SLIDE_MS = 200;
const FLOW_PERIOD_SLIDE_MS = 200;
const FLOW_PERIOD_FLING_SPEED = 400;

@Component
export struct BillDetailsPage {
  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  workspace: LedgerWorkspace | undefined = undefined;
  rangeMaterial: SystemUiMaterial | undefined = undefined;
  @Prop @Watch('reload') refreshToken: number = 0;
  onClose: () => void = () => {};
  onSearch: () => void = () => {};
  onOpenEntry: (entry: LedgerEntry) => void = () => {};
  onEditEntry: (entry: LedgerEntry) => void = () => {};
  onDeleteEntry: (entry: LedgerEntry) => void = () => {};
  onPrepaidAction: (entry: LedgerEntry, action: string) => void = () => {};
  onEntryTagsSaved: () => void = () => {};
  onBatchTagsApplied: (result: TransactionTagBatchResult) => void = () => {};
  onRegisterTagBack: (handler: () => boolean) => void = () => {};
  editable: boolean = true;
  @Prop busy: boolean = false;
  menuMaterial: SystemUiMaterial | undefined = undefined;
  chipMaterial: SystemUiMaterial | undefined = undefined;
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
  @State private month: string = '';
  @State @Watch('viewChanged') private viewSelection: number[] = [1];
  @State private showTitleSearch: boolean = false;
  private searchBottom: number = 0;
  @State private viewOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: $r('app.string.bill_1') }, { text: $r('app.string.bill_2') }] as ItemRestriction<SegmentButtonTextItem>,
    fontSize: '13fp', selectedFontSize: '13fp',
    fontColor: $r('sys.color.font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
    backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
  });
  @State private entries: LedgerEntry[] = [];
  @State private flowRange: number = 0;
  @State private showRangeSheet: boolean = false;
  @State private draftStart: string = '';
  @State private bottomInset: number = 0;
  @State private draftEnd: string = '';
  @State private flowPeriod: StatisticsDateRange = currentRange('month');
  @State private flowPeriodOffset: number = 0;
  @State private flowPeriodDirection: number = 0;
  private flowNavigatorWidth: number = 0;
  private draggingFlowPeriod: boolean = false;
  private settlingFlowPeriod: boolean = false;
  private flowAnimationVersion: number = 0;
  @State private flowDays: LedgerFlowDay[] = [];
  @State private flowTotalCount: number | undefined = undefined;
  @State private hasMore: boolean = false;
  @State private loadingMore: boolean = false;
  private flowCursor: LedgerSearchCursor | undefined = undefined;
  private active: boolean = false;
  @State private calendar: BillCalendarCell[] = [];
  @State private selectedDate: string = '';
  @State private calendarWidth: number = 320;
  /** 月历翻月：拖动跟手偏移与翻页动画状态。targetMonth 非空表示正在翻向该账期。 */
  @State private calendarDragX: number = 0;
  @State private targetMonth: string = '';
  @State private targetCells: BillCalendarCell[] = [];
  private monthAnimating: boolean = false;
  private pendingSelectedDate: string = '';
  @State private kind: number = LedgerKind.All;
  @State private loading: boolean = false;
  @State private error: string = '';
  private request: number = 0;
  private readonly scroller: Scroller = new Scroller();
  private readonly rangeSheetScroller: Scroller = new Scroller();

  private updateTitleSearch(): void {
    // Search is inside the first ListItem; use its measured end, not a fixed calendar height.
    this.showTitleSearch = this.searchBottom > 0 && this.scroller.currentOffset().yOffset >= this.searchBottom;
  }

  aboutToAppear(): void {
    this.active = true;
    this.onRegisterTagBack(() => this.tagBackHandler());
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.rangeMaterial !== undefined) { applySegmentMaterial(this.viewOptions, this.rangeMaterial); }
    }
    const now = new Date();
    this.month = MonthlyBudget.monthForDate(localDate(now), this.workspace?.monthStartDay || 1);
    this.selectedDate = '';
    this.rebuildCalendar(); this.reload();
  }
  aboutToDisappear(): void { this.active = false; this.request++; this.resetFlowPeriodMotion(); }
  private tagBackHandler(): boolean {
    if (this.showEntryTagSheet) { this.showEntryTagSheet = false; return true; }
    if (this.showRangeSheet) { this.showRangeSheet = false; return true; }
    if (this.tagBatchActive) { this.exitTagBatch(); return true; }
    return false;
  }

  private isFlow(): boolean { return this.viewSelection[0] === 0; }
  private viewChanged(): void {
    this.resetFlowPeriodMotion();
    this.beginSwitch(this.viewSelection[0] === 1 ? 1 : -1);
    this.selectedDate = ''; this.entries = []; this.searchBottom = 0; this.showTitleSearch = false;
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); this.reload();
  }

  private flowRangeName(): StatisticsRange {
    return this.flowRange === 1 ? 'year' : this.flowRange === 2 ? 'month' : this.flowRange === 3 ? 'week' : 'custom';
  }
  private selectFlowRange(index: number): void {
    this.resetFlowPeriodMotion();
    if (index === 4) { this.pickCustomStart(); return; }
    if (index !== this.flowRange) { this.beginSwitch(index - this.flowRange); }
    this.flowRange = index;
    if (index !== 0) { this.flowPeriod = currentRange(this.flowRangeName(), new Date(), '', '', this.workspace?.monthStartDay || 1, WeekStartSettings.day()); }
    this.resetFlow();
  }
  private pickCustomStart(): void {
    this.draftStart = this.flowPeriod.startDate;
    const end = parseLocalDate(this.flowPeriod.endDateExclusive); end.setDate(end.getDate() - 1);
    this.draftEnd = localDate(end); this.showRangeSheet = true;
  }
  private pickRangeDate(start: boolean): void {
    this.getUIContext().showDatePickerDialog({ selected: parseLocalDate(start ? this.draftStart : this.draftEnd),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        if (!this.active || !this.isFlow() || !this.showRangeSheet) { return; }
        if (start) { this.draftStart = localDate(date); } else { this.draftEnd = localDate(date); }
      } });
  }
  @Builder
  private customRangeSheet() {
    HdsNavigation() {
      Scroll(this.rangeSheetScroller) {
        Column({ space: 20 }) {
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
            .onClick(() => {
              this.flowPeriod = currentRange('custom', new Date(), this.draftStart, this.draftEnd);
              if (this.flowRange !== 4) { this.beginSwitch(4 - this.flowRange); }
              this.flowRange = 4; this.showRangeSheet = false; this.resetFlow();
            })
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset }).alignItems(HorizontalAlign.Start)
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.bill_3') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showRangeSheet = false; }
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
      .bindToScrollable([this.rangeSheetScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .onSizeChange(() => { this.measureBottomInset(); })
  }
  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('BillDetailsPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }

  private resetFlow(): void {
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); this.showTitleSearch = false; this.reload();
  }
  private async fetchFlow(append: boolean): Promise<void> {
    if (!this.workspace || !this.active || !this.isFlow() || (append && (this.loading || this.loadingMore || !this.hasMore || !!this.error))) { return; }
    const request = append ? this.request : ++this.request;
    if (append) { this.loadingMore = true; } else {
      this.entries = []; this.flowDays = []; this.flowCursor = undefined; this.hasMore = false;
      this.flowTotalCount = undefined;
      this.loadingMore = false; this.loading = true;
    }
    this.error = '';
    const query: LedgerFlowQuery = { startDate: this.flowRange === 0 ? '' : this.flowPeriod.startDate,
      endDateExclusive: this.flowRange === 0 ? '' : this.flowPeriod.endDateExclusive, kind: this.kind };
    try {
      const page = await this.workspace.flowEntries(query, append ? this.flowCursor : undefined);
      if (!this.active || request !== this.request) { return; }
      if (!append) { this.flowTotalCount = page.totalCount; }
      this.entries = append ? this.entries.concat(page.entries.map(presentEntry)) : page.entries.map(presentEntry);
      const days: LedgerFlowDay[] = append ? this.flowDays.filter((day: LedgerFlowDay) => !page.days.some((next: LedgerFlowDay) => next.date === day.date)) : [];
      this.flowDays = days.concat(page.days); this.hasMore = page.hasMore; this.flowCursor = page.nextCursor;
    } catch (_) { if (this.active && request === this.request) { this.error = I18nText.get($r('app.string.bill_7')); } }
    finally { if (this.active && request === this.request) { this.loading = false; this.loadingMore = false; if (!append) { this.playSwitchReveal(); } this.refreshTagBatchCount(); } }
  }
  private totals(date: string): DailyTotals {
    if (!this.isFlow()) { return dailyTotals(this.visible(), date); }
    const day = this.flowDays.find((item: LedgerFlowDay) => item.date === date);
    return { incomeMinor: day?.incomeMinor || '0', expenseMinor: day?.expenseMinor || '0' };
  }
  private periodLabel(flowPeriod: StatisticsDateRange = this.flowPeriod): string {
    if (!this.isFlow()) { const period = MonthlyBudget.period(this.month, this.workspace?.monthStartDay || 1); const monthParts = this.month.split('-'); return I18nText.monthTitle(Number(monthParts[0]), Number(monthParts[1])) + ((this.workspace?.monthStartDay || 1) === 1 ? '' : ' · ' + period.start + I18nText.get($r('app.string.bill_10'))); }
    if (this.flowRange === 0) { return I18nText.get($r('app.string.bill_11')); }
    if (this.flowRange === 1 || this.flowRange === 2) { return rangeTitle(this.flowRangeName(), flowPeriod); }
    const end = parseLocalDate(flowPeriod.endDateExclusive); end.setDate(end.getDate() - 1);
    return flowPeriod.startDate.replace(/-/g, '/') + ' — ' + localDate(end).replace(/-/g, '/');
  }
  private selectKind(index: number): void {
    if (this.kind === index) { return; }
    this.beginSwitch(index - this.kind);
    this.kind = index;
    if (this.isFlow()) { this.resetFlow(); }
    else { this.playSwitchReveal(); } // 日历视图是本地同步过滤，数据立刻就绪。
    this.refreshTagBatchCount();
  }

  /** 平级切换动效：内容淡入并沿切换方向位移归位（同首页全部/收入/支出）。 */
  @State private switchReveal: number = 1;
  @State private switchDirection: number = 1;

  private beginSwitch(direction: number): void {
    this.switchDirection = direction >= 0 ? 1 : -1;
    this.switchReveal = 0;
    // 列表数据异步到达，淡入归位在数据就绪后再播放，避免动画在空内容上跑完。
    this.revealPending = true;
  }

  private revealPending: boolean = false;

  private playSwitchReveal(): void {
    if (!this.revealPending) { return; }
    this.revealPending = false;
    this.switchReveal = 0;
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.switchReveal = 1;
    });
  }

  private async reload(): Promise<void> {
    this.activeSwipeId = '';
    if (this.isFlow()) { await this.fetchFlow(false); return; }
    this.hasMore = false; this.loadingMore = false;
    if (!this.workspace || !this.month) { return; }
    const request = ++this.request;
    this.loading = true; this.error = '';
    try {
      const snapshot = await this.workspace.snapshot(this.month);
      if (request === this.request) { this.entries = snapshot.entries.map(presentEntry); this.rebuildCalendar(); }
    } catch (_) { if (request === this.request) { this.error = I18nText.get($r('app.string.bill_12')); } }
    finally { if (request === this.request) { this.loading = false; this.playSwitchReveal(); this.refreshTagBatchCount(); } }
  }
  private visible(): LedgerEntry[] { return filterEntries(this.entries, this.kind, '', '').filter((entry: LedgerEntry) => !this.selectedDate || entry.date === this.selectedDate); }

  private taggableEntry(entry: LedgerEntry): boolean { return !entry.prepaidId && !entry.recoveryKind; }

  private currentFlowQuery(): LedgerFlowQuery {
    return { startDate: this.flowRange === 0 ? '' : this.flowPeriod.startDate,
      endDateExclusive: this.flowRange === 0 ? '' : this.flowPeriod.endDateExclusive, kind: this.kind };
  }

  private async resolveTagFilterIds(): Promise<string[]> {
    if (!this.workspace) { return []; }
    if (!this.isFlow()) {
      return this.visible().filter((entry: LedgerEntry) => this.taggableEntry(entry)).map((entry: LedgerEntry) => entry.id);
    }
    return this.workspace.flowTaggableTransactionIds(this.currentFlowQuery());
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
      Diag.error('BillDetailsPage.tagBatchCount', error);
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
    if (deviceInfo.apiAvailable('26.0.0') && this.menuMaterial !== undefined) { applyPopupMaterial(options, this.menuMaterial); }
    else { options.backgroundColor = $r('app.color.xq_app_surface_page'); }
    return options;
  }

  @Builder
  private entryTagSheet() {
    TransactionTagSheet({ workspace: this.workspace, mode: this.entryTagMode, transactionId: this.entryTagTransactionId,
      requestToken: this.entryTagRequestToken, chipMaterial: this.chipMaterial,
      resolveTargets: (): Promise<string[]> => this.resolveTagTargets(),
      onClose: () => { this.showEntryTagSheet = false; },
      onSingleSaved: () => { this.onEntryTagsSaved(); },
      onBatchApplied: (result: TransactionTagBatchResult) => {
        this.exitTagBatch();
        this.onBatchTagsApplied(result);
      } })
  }

  private dates(): string[] { return Array.from(new Set(this.visible().map((entry: LedgerEntry) => entry.date))).sort().reverse(); }
  private shift(offset: number): void {
    if (this.isFlow()) {
      if (this.canMoveFlowPeriod() && !this.draggingFlowPeriod) {
        this.flowPeriodDirection = offset;
        this.settleFlowPeriod(offset);
      }
      return;
    }
    this.beginMonthShift(shiftBillMonthKey(this.month, offset), offset);
  }

  private canMoveFlowPeriod(): boolean {
    return this.isFlow() && this.flowRange !== 0 && this.flowRange !== 4 &&
      !this.showRangeSheet && !this.showEntryTagSheet && !this.settlingFlowPeriod;
  }

  private shiftedFlowPeriod(direction: number): StatisticsDateRange {
    return shiftedRange(this.flowRangeName(), this.flowPeriod, direction, this.workspace?.monthStartDay || 1);
  }

  private flowPeriodPageX(step: number): string {
    return ((step + this.flowPeriodOffset) * 100).toString() + '%';
  }

  private updateFlowPeriodDrag(offsetX: number): void {
    if (!this.draggingFlowPeriod || this.flowNavigatorWidth <= 0) { return; }
    this.flowPeriodDirection = offsetX < 0 ? 1 : -1;
    this.flowPeriodOffset = Math.max(-1, Math.min(1, offsetX / this.flowNavigatorWidth));
  }

  private endFlowPeriodDrag(offsetX: number, velocityX: number, cancelled: boolean = false): void {
    if (!this.draggingFlowPeriod) { return; }
    if (!cancelled) { this.updateFlowPeriodDrag(offsetX); }
    this.draggingFlowPeriod = false;
    const enoughTravel = Math.abs(this.flowPeriodOffset) >= 0.25;
    const fling = Math.abs(velocityX) >= FLOW_PERIOD_FLING_SPEED && velocityX * offsetX > 0;
    this.settleFlowPeriod(!cancelled && (enoughTravel || fling) ? this.flowPeriodDirection : 0);
  }

  private settleFlowPeriod(direction: number): void {
    if (direction === 0 && this.flowPeriodOffset === 0) {
      this.resetFlowPeriodMotion();
      return;
    }
    this.settlingFlowPeriod = true;
    const version = ++this.flowAnimationVersion;
    this.getUIContext().animateTo({
      duration: FLOW_PERIOD_SLIDE_MS, curve: Curve.EaseOut, onFinish: () => {
        if (version !== this.flowAnimationVersion) { return; }
        if (direction !== 0) {
          this.flowPeriod = this.shiftedFlowPeriod(direction);
          this.resetFlow();
        }
        this.resetFlowPeriodMotion();
      }
    }, () => { this.flowPeriodOffset = -direction; });
  }

  private resetFlowPeriodMotion(): void {
    this.flowAnimationVersion++;
    this.draggingFlowPeriod = false;
    this.settlingFlowPeriod = false;
    this.flowPeriodOffset = 0;
    this.flowPeriodDirection = 0;
  }

  /** 目标账期的空白日期网格：金额在翻页落定、读取完成后才出现，不闪现上一月数据。 */
  private emptyCalendarCells(monthKey: string): BillCalendarCell[] {
    const emptyTotals: DailyTotals = { incomeMinor: '0', expenseMinor: '0' };
    return billCalendarDays(monthKey, this.workspace?.monthStartDay || 1).map((day: BillCalendarDay): BillCalendarCell => {
      return { day: day, incomeMinor: emptyTotals.incomeMinor, expenseMinor: emptyTotals.expenseMinor };
    });
  }

  /** 按月滑动翻月：direction 为正表示下一月从右侧进入。忽略动画进行中的重复输入。 */
  private beginMonthShift(monthKey: string, direction: number): void {
    if (this.monthAnimating || monthKey === this.month || !monthKey) { return; }
    this.monthAnimating = true;
    this.targetMonth = monthKey;
    this.targetCells = this.emptyCalendarCells(monthKey);
    this.calendarDragX = 0;
    this.getUIContext().animateTo({ duration: MONTH_SLIDE_MS, curve: Curve.EaseInOut, onFinish: () => { this.finishMonthShift(); } },
      () => { this.calendarDragX = direction > 0 ? -this.calendarWidth : this.calendarWidth; });
  }

  private finishMonthShift(): void {
    const target = this.targetMonth;
    this.monthAnimating = false;
    this.targetMonth = '';
    this.targetCells = [];
    this.calendarDragX = 0;
    if (!target) { return; }
    this.applyMonthShift(target);
  }

  /** 翻页落定后切换账期并重新读取账目。 */
  private applyMonthShift(monthKey: string): void {
    this.month = monthKey;
    this.selectedDate = this.pendingSelectedDate; this.pendingSelectedDate = '';
    this.entries = []; this.rebuildCalendar();
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); this.reload();
    this.refreshTagBatchCount();
  }

  /** 拖动取消或未达阈值：回弹归位，不换月。 */
  private cancelMonthDrag(): void {
    if (!this.targetMonth) { this.calendarDragX = 0; return; }
    this.getUIContext().animateTo({ duration: MONTH_SLIDE_MS, curve: Curve.EaseOut, onFinish: () => {
      this.targetMonth = ''; this.targetCells = []; this.calendarDragX = 0;
    } }, () => { this.calendarDragX = 0; });
  }
  private rebuildCalendar(): void {
    this.calendar = billCalendarDays(this.month, this.workspace?.monthStartDay || 1).map((day: BillCalendarDay): BillCalendarCell => {
      const emptyTotals: DailyTotals = { incomeMinor: '0', expenseMinor: '0' };
      const totals: DailyTotals = day.inMonth ? dailyTotals(this.entries, day.date) : emptyTotals;
      return { day: day, incomeMinor: totals.incomeMinor, expenseMinor: totals.expenseMinor };
    });
  }
  private calendarRows(): number[] {
    const rows: number[] = [];
    for (let index = 0; index < this.calendar.length / 7; index++) { rows.push(index); }
    return rows;
  }
  private rowsOf(cells: BillCalendarCell[]): number[] {
    const rows: number[] = [];
    for (let index = 0; index < cells.length / 7; index++) { rows.push(index); }
    return rows;
  }
  private calendarAmount(minor: string): string {
    const full = trimBillDecimal(minor, this.bookCode());
    const available = Math.max(1, this.calendarWidth / 7 - 6);
    const width = this.getUIContext().getMeasureUtils().measureTextSize({ textContent: full, fontSize: '9fp', fontFamily: 'XiaoQiaoDINMedium' }).width;
    if (this.getUIContext().px2vp(Number(width)) <= available) { return full; }
    for (let digits = 2; digits >= 0; digits--) {
      const compact = compactBillAmount(minor, digits, this.bookCode());
      const measured = this.getUIContext().getMeasureUtils().measureTextSize({ textContent: compact, fontSize: '9fp', fontFamily: 'XiaoQiaoDINMedium' }).width;
      if (this.getUIContext().px2vp(Number(measured)) <= available) { return compact; }
    }
    return compactBillAmount(minor, 0, this.bookCode());
  }
  private selectDay(day: BillCalendarDay): void {
    if (!day.inMonth && !this.monthAnimating) {
      const monthKey = MonthlyBudget.monthForDate(day.date, this.workspace?.monthStartDay || 1);
      const direction = monthKey > this.month ? 1 : -1;
      this.pendingSelectedDate = day.date;
      this.beginMonthShift(monthKey, direction);
      return;
    }
    this.selectedDate = this.selectedDate === day.date ? '' : day.date;
    this.refreshTagBatchCount();
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }
  @Builder
  private calendarMoney(minor: string, income: boolean) {
    Text(this.calendarAmount(minor)).fontSize('11fp').minFontSize('9fp').maxFontSize('11fp')
      .heightAdaptivePolicy(TextHeightAdaptivePolicy.MIN_FONT_SIZE_FIRST).fontFamily('XiaoQiaoDINMedium')
      .fontColor(this.transactionColor(income ? 'income' : 'expense'))
      .width('100%').height(14).maxLines(1).textAlign(TextAlign.Center)
  }
  @Builder
  private calendarCell(cell: BillCalendarCell) {
    Column({ space: 2 }) {
      Text(cell.day.day.toString()).fontSize('14fp').fontWeight(cell.day.date === billDateKey(new Date()) ? FontWeight.Bold : FontWeight.Regular)
        .fontColor(!cell.day.inMonth ? $r('app.color.xq_font_tertiary') : cell.day.date === billDateKey(new Date()) ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .height(20)
      if (cell.day.inMonth) {
        if (!this.loading && !this.error && (cell.incomeMinor !== '0' || cell.expenseMinor !== '0')) {
          if (cell.incomeMinor !== '0') { this.calendarMoney(cell.incomeMinor, true) }
          if (cell.expenseMinor !== '0') { this.calendarMoney(cell.expenseMinor, false) }
        } else {
          Text(cell.day.secondary).fontSize('10fp').fontColor(cell.day.festival ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_tertiary'))
            .width('100%').height(16).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Center)
        }
      }
    }.padding({ top: 5, left: 3, right: 3 }).height(62).layoutWeight(1).justifyContent(FlexAlign.Start)
      .backgroundColor(this.selectedDate === cell.day.date ? $r('app.color.xq_app_surface_page') : Color.Transparent)
      .borderRadius(12).border({ width: 1, color: this.selectedDate === cell.day.date ? $r('app.color.xq_brand') : Color.Transparent })
      .opacity(cell.day.inMonth ? 1 : 0.4)
      .accessibilityText(cell.day.date + (cell.day.inMonth && !this.loading && !this.error ? I18nText.get($r('app.string.bill_13')) + trimBillDecimal(cell.incomeMinor) + I18nText.get($r('app.string.bill_14')) + trimBillDecimal(cell.expenseMinor) : ''))
      .onClick(() => { this.selectDay(cell.day); })
  }
  @Builder
  private monthCalendar() {
    Column({ space: 3 }) {
      Row() {
        ForEach([I18nText.get($r('app.string.bill_15')), I18nText.get($r('app.string.bill_16')), I18nText.get($r('app.string.bill_17')), I18nText.get($r('app.string.bill_18')), I18nText.get($r('app.string.bill_19')), I18nText.get($r('app.string.bill_20')), I18nText.get($r('app.string.bill_21'))], (label: string) => {
          Text(label).fontSize('11fp').fontColor($r('app.color.xq_font_tertiary')).layoutWeight(1).textAlign(TextAlign.Center).height(24)
        }, (label: string) => label)
      }.width('100%')
      Stack() {
        if (this.targetCells.length > 0) {
          Column() { this.calendarGrid(this.targetCells, this.targetMonth) }.width('100%')
            .translate({ x: this.calendarDragX >= 0 ? -this.calendarWidth + this.calendarDragX : this.calendarWidth + this.calendarDragX })
        }
        Column() { this.calendarGrid(this.calendar, this.month) }.width('100%')
          .translate({ x: this.calendarDragX })
      }.width('100%').clip(true)
        .height(this.rowsOf(this.targetCells.length > 0 ? this.targetCells : this.calendar).length * 65 + 3)
        .animation({ duration: MONTH_SLIDE_MS, curve: Curve.EaseInOut })
    }.padding(10).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
      .onAreaChange((_oldArea: Area, area: Area) => { this.calendarWidth = Math.max(1, Number(area.width) - 20); })
      .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
        .onActionStart(() => {
          if (!this.isFlow() && !this.monthAnimating) {
            this.targetMonth = shiftBillMonthKey(this.month, 1);
            this.targetCells = [];
          }
        })
        .onActionUpdate((event: GestureEvent) => {
          if (this.isFlow() || this.monthAnimating) { return; }
          const direction = event.offsetX < 0 ? 1 : -1;
          const target = shiftBillMonthKey(this.month, direction);
          if (target !== this.targetMonth || this.targetCells.length === 0) {
            this.targetMonth = target;
            this.targetCells = this.emptyCalendarCells(target);
          }
          this.calendarDragX = Math.max(-this.calendarWidth, Math.min(this.calendarWidth, event.offsetX));
        })
        .onActionEnd((event: GestureEvent) => {
          if (this.isFlow() || this.monthAnimating) { this.calendarDragX = 0; return; }
          const outcome = billMonthShiftOutcome(event.offsetX, event.velocityX, this.calendarWidth);
          if (outcome !== 0 && this.targetCells.length > 0) {
            this.monthAnimating = true;
            this.getUIContext().animateTo({ duration: MONTH_SLIDE_MS, curve: Curve.EaseInOut, onFinish: () => { this.finishMonthShift(); } },
              () => { this.calendarDragX = outcome > 0 ? -this.calendarWidth : this.calendarWidth; });
          } else {
            this.cancelMonthDrag();
          }
        })
        .onActionCancel(() => {
          if (!this.isFlow() && !this.monthAnimating) { this.cancelMonthDrag(); }
        }))
  }
  @Builder
  private calendarGrid(cells: BillCalendarCell[], monthKey: string) {
    Column({ space: 3 }) {
      ForEach(this.rowsOf(cells), (row: number) => {
        Row() {
          ForEach(cells.slice(row * 7, row * 7 + 7), (cell: BillCalendarCell) => { this.calendarCell(cell) },
            (cell: BillCalendarCell) => cell.day.date + ':' + cell.incomeMinor + ':' + cell.expenseMinor + ':' +
              this.transactionColorSelection)
        }.width('100%')
      }, (row: number) => monthKey + ':' + row.toString())
    }.width('100%')
  }
  private bookCode(): string { return this.workspace?.bookCurrency.id || 'CNY'; }
  private bookAmount(minor: string): string { return displayAmount(minor, currencyUnit(this.bookCode())); }
  private amount(entry: LedgerEntry): string {
    if (entry.fx && !entry.transfer) {
      return currencyDefinition(entry.fx.currencyId).symbol + Money.fromMinorText(entry.fx.paidMinor, currencyUnit(entry.fx.currencyId)).toDecimalString();
    }
    return currencyDefinition(this.bookCode()).symbol + this.bookAmount(entry.recoveryKind ? (-BigInt(entry.minor)).toString() : entry.transfer && this.kind === LedgerKind.Expense ? entry.expenseMinor || '0' : entry.minor);
  }
  private sign(entry: LedgerEntry): string {
    if (entry.prepaidId) { return entry.prepaidKind === 'refund' ? '+' : '−'; }
    return entry.recoveryKind || entry.income ? '+' : entry.transfer && this.kind !== LedgerKind.Expense ? '' : '−';
  }
  @Builder
  private entryRow(entry: LedgerEntry) {
    Row({ space: 12 }) {
      CategoryIconBadge({ icon: entry.icon, badgeSize: 44, glyphSize: 28 })
        .id('bill-receipt-' + entry.id + '-icon')
      Column({ space: 5 }) {
        Text(entry.title).fontSize('15fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
          .constraintSize({ maxWidth: '100%' }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .id('bill-receipt-' + entry.id + '-title')
        Row() {
          Text(entry.time + (entry.account && entry.account !== '不使用账户' ? ' · ' : ''))
            .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).maxLines(1)
          if (entry.account && entry.account !== '不使用账户') {
            Text(entry.account).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).flexShrink(1)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).id('bill-receipt-' + entry.id + '-account-name')
          }
        }.width('100%')
        if ((entry.recoveryBadges || []).length > 0) {
          Text((entry.recoveryBadges || []).join(' · ')).fontSize('10fp').fontColor($r('app.color.xq_font_emphasize'))
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Text(this.sign(entry) + this.amount(entry)).fontSize('16fp').fontFamily('XiaoQiaoDINMedium')
        .fontColor(this.transactionColor(entry.prepaidId ? (entry.prepaidKind === 'refund' ? 'income' : 'transfer') : entry.transfer ? 'transfer' : entry.income || entry.recoveryKind ? 'income' : 'expense'))
        .maxLines(1).constraintSize({ maxWidth: '42%' })
        .id('bill-receipt-' + entry.id + '-amount')
    }.width('100%').padding(16).borderRadius(16)
      .backgroundColor($r('app.color.xq_comp_common_contrary'))
      .id('bill-receipt-' + entry.id)
      .onClick(() => { this.onOpenEntry(entry); })
  }
  @Builder
  private viewAction() {
    Row() {
      if (this.showTitleSearch) {
        if (deviceInfo.apiAvailable('26.0.0')) {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.lucide_search1')).width(20).height(20).fillColor($r('app.color.xq_icon_primary')).draggable(false)
          }.width(40).height(40).padding(0)
            .backgroundColor(this.rangeMaterial !== undefined ? Color.Transparent : $r('app.color.xq_app_surface_card'))
            .systemMaterial(this.rangeMaterial).accessibilityText($r('app.string.bill_22'))
            .onClick(() => { this.onSearch(); }).id(TITLE_SEARCH_ID)
        } else {
          Button({ type: ButtonType.Circle }) {
            Image($r('app.media.lucide_search1')).width(20).height(20).fillColor($r('app.color.xq_icon_primary')).draggable(false)
          }.width(40).height(40).padding(0)
            .backgroundColor($r('app.color.xq_app_surface_card'))
            .accessibilityText($r('app.string.bill_22'))
            .onClick(() => { this.onSearch(); }).id(TITLE_SEARCH_ID)
        }
      } else {
        SegmentButton({ options: this.viewOptions, selectedIndexes: $viewSelection })
          .width(148).constraintSize({ maxWidth: '100%' }).id('bill-details-view')
      }
    }.width('100%').justifyContent(FlexAlign.End).padding({ left: 176, right: 16 })
      .hitTestBehavior(HitTestMode.Transparent)
  }
  @Builder
  private monthButton(direction: number) {
    Button({ type: ButtonType.Normal }) {
      Image(direction < 0 ? $r('app.media.lucide_arrow_left1') : $r('app.media.lucide_arrow_right1')).draggable(false)
        .width(18).height(18).fillColor($r('app.color.xq_icon_secondary'))
    }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
      .fontColor($r('app.color.xq_font_secondary')).backgroundColor(Color.Transparent)
      .enabled(!this.isFlow() || (this.flowRange !== 0 && this.flowRange !== 4))
      .opacity(this.isFlow() && (this.flowRange === 0 || this.flowRange === 4) ? 0.35 : 1)
      .accessibilityText(direction < 0 ? $r('app.string.bill_23') : $r('app.string.bill_24'))
      .onClick(() => { this.shift(direction); })
  }
  @Builder
  private monthNavigator() {
    Column() {
      if (this.isFlow()) {
        this.flowPeriodNavigator()
      } else {
        Row({ space: 12 }) {
          this.monthButton(-1)
          Text(this.periodLabel()).fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).flexShrink(1).textAlign(TextAlign.Center)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          this.monthButton(1)
        }.constraintSize({ maxWidth: 320 }).alignItems(VerticalAlign.Center)
      }
    }.width('100%').height(56).padding({ left: 32, right: 32, top: 8, bottom: 8 })
      .alignItems(HorizontalAlign.Center).backgroundColor(Color.Transparent)
  }

  @Builder
  private flowPeriodNavigator() {
    Row({ space: 12 }) {
      this.monthButton(-1)
      Stack() {
        Text(this.periodLabel()).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.Center)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .onClick(() => { if (this.flowRange === 4) { this.pickCustomStart(); } })
          .translate({ x: this.flowPeriodPageX(0) })
        if (this.flowPeriodDirection !== 0) {
          Text(this.periodLabel(this.shiftedFlowPeriod(this.flowPeriodDirection))).width('100%')
            .fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.Center)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .accessibilityLevel('no').hitTestBehavior(HitTestMode.None)
            .translate({ x: this.flowPeriodPageX(this.flowPeriodDirection) })
        }
      }.height(40).layoutWeight(1).clip(true)
      this.monthButton(1)
    }.width('100%').constraintSize({ maxWidth: 320 }).alignItems(VerticalAlign.Center)
      .onAreaChange((_oldArea: Area, area: Area) => { this.flowNavigatorWidth = Number(area.width); })
      .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
        .onActionStart(() => {
          if (this.canMoveFlowPeriod() && this.flowNavigatorWidth > 0) { this.draggingFlowPeriod = true; }
        })
        .onActionUpdate((event: GestureEvent) => { this.updateFlowPeriodDrag(event.offsetX); })
        .onActionEnd((event: GestureEvent) => { this.endFlowPeriodDrag(event.offsetX, event.velocityX); })
        .onActionCancel(() => { this.endFlowPeriodDrag(0, 0, true); }))
  }
  @Builder
  private fixedPeriodControls() {
    Column() {
      if (this.isFlow()) { this.flowRangeControls() }
      this.monthNavigator()
    }.width('100%').height(this.isFlow() ? 104 : 56)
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
  @Builder
  private flowRangeControls() {
    Row({ space: 4 }) {
      ForEach([I18nText.get($r('app.string.bill_25')), I18nText.get($r('app.string.bill_8')), I18nText.get($r('app.string.bill_9')), I18nText.get($r('app.string.bill_26')), I18nText.get($r('app.string.bill_27'))], (label: string, index: number) => {
        if (this.flowRange === index) {
          Button(label, { type: ButtonType.Capsule }).layoutWeight(1).height(32).fontSize('12fp').padding({ left: 4, right: 4 })
            .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
            .onClick(() => { this.selectFlowRange(index); })
        } else {
          if (deviceInfo.apiAvailable('26.0.0')) {
            Button(label, { type: ButtonType.Capsule }).layoutWeight(1).height(32).fontSize('12fp').padding({ left: 4, right: 4 })
              .backgroundColor(this.rangeMaterial !== undefined ? Color.Transparent : $r('app.color.xq_app_surface_card'))
              .systemMaterial(this.rangeMaterial)
              .fontColor($r('app.color.xq_font_secondary'))
              .onClick(() => { this.selectFlowRange(index); })
          } else {
            Button(label, { type: ButtonType.Capsule }).layoutWeight(1).height(32).fontSize('12fp').padding({ left: 4, right: 4 })
              .backgroundColor($r('app.color.xq_app_surface_card'))
              .fontColor($r('app.color.xq_font_secondary'))
              .onClick(() => { this.selectFlowRange(index); })
          }
        }
      }, (label: string) => label)
    }.width('100%').height(48).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }
  @Builder
  private billList() {
      List({ scroller: this.scroller }) {
        ListItem() {
          Column({ space: 12 }) {
        if (!this.isFlow()) { this.monthCalendar() }
        Button({ type: ButtonType.Normal }) {
          Row({ space: 10 }) {
            Image($r('app.media.lucide_search1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
            Text($r('app.string.bill_28')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Start)
          }.width('100%')
        }.height(44).width('100%').padding({ left: 16, right: 16 }).borderRadius(22)
          .backgroundColor($r('app.color.xq_app_surface_card')).id('bill-details-search')
          .onAreaChange((_oldArea: Area, area: Area) => {
            this.searchBottom = Number(area.position.y) + Number(area.height);
            this.updateTitleSearch();
          })
          .accessibilityText($r('app.string.bill_22')).onClick(() => { this.onSearch(); })
        Row({ space: 8 }) {
          ForEach([I18nText.get($r('app.string.bill_25')), I18nText.get($r('app.string.bill_29')), I18nText.get($r('app.string.bill_30'))], (label: string, index: number) => {
            Button(label, { type: ButtonType.Capsule }).height(36).fontSize('14fp')
              .backgroundColor(this.kind === index ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_card'))
              .fontColor(this.kind === index ? Color.White : $r('app.color.xq_font_secondary')).onClick(() => { this.selectKind(index); })
          }, (label: string) => label)
          Blank()
          if (!this.isFlow() || this.flowTotalCount !== undefined) {
            Text((this.isFlow() ? this.flowTotalCount ?? 0 : this.visible().length).toString() +
              I18nText.get($r('app.string.bill_32')))
              .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).padding({ right: 8 })
          }
        }.width('100%')
          }.width('100%').padding({ top: 12, bottom: 12 })
        }
          if (this.loading) {
            ListItem() { LedgerLoadingSkeleton({ label: $r('app.string.bill_33') }) }
          }
          else if (this.error && this.entries.length === 0) {
            ListItem() { Button(this.error + I18nText.get($r('app.string.bill_34'))).fontSize('14fp').onClick(() => { this.reload(); }) }
          } else if (this.visible().length === 0) {
            ListItem() {
              Column({ space: 8 }) {
                MascotIllustration({ artwork: $r('app.media.mascot_bill_period_empty'), displayWidth: 128 })
                Text($r('app.string.bill_35')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                  .width('100%').textAlign(TextAlign.Center)
              }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
            }
          } else {
            ForEach(this.dates(), (date: string) => {
              ListItem() {
                Column({ space: 0 }) {
                  Row() {
                    Text(I18nText.ledgerDayTitle(date)).fontSize('13fp').fontWeight(FontWeight.Medium).layoutWeight(1)
                    Text(I18nText.get($r('app.string.bill_36')) + this.bookAmount(this.totals(date).incomeMinor) + I18nText.get($r('app.string.bill_37')) + this.bookAmount(this.totals(date).expenseMinor))
                      .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                  }.width('100%').padding({ left: 8, right: 8, top: 24, bottom: 12 })
                  Column({ space: 8 }) {
                    ForEach(this.visible().filter((entry: LedgerEntry) => entry.date === date), (entry: LedgerEntry) => {
                      LedgerSwipeActions({ entryId: entry.id, activeId: $activeSwipeId, busy: this.busy,
                        editable: this.editable, prepaid: !!entry.prepaidId,
                        taggable: this.taggableEntry(entry),
                        selectionMode: this.tagBatchActive,
                        selected: this.tagBatchActive && this.tagBatchVersion >= 0 && this.tagSelection.isSelected(entry.id, true),
                        onTags: () => { this.openEntryTags(entry.id); },
                        onBatchSelect: () => { this.startTagBatch(entry.id); },
                        onToggleSelection: () => { this.toggleTagBatchSelection(entry.id); },
                        onPrepaidAction: (action: string) => { this.onPrepaidAction(entry, action); },
                        onEdit: () => { this.onEditEntry(entry); },
                        onDelete: () => { this.onDeleteEntry(entry); },
                        menuMaterial: this.menuMaterial,
                        content: () => { this.entryRow(entry); } }).width('100%')
                    }, (entry: LedgerEntry) => ledgerEntryRenderKey(entry) + ':' + this.transactionColorSelection)
                  }.width('100%')
                }.width('100%')
              }
            }, (date: string) => date + ':' + this.totals(date).incomeMinor + ':' + this.totals(date).expenseMinor + ':' +
              this.transactionColorSelection)
            if (this.loadingMore) {
              ListItem() { LedgerLoadingIndicator() }
            } else if (this.error) {
              ListItem() { Button($r('app.string.bill_39')).onClick(() => { this.error = ''; this.fetchFlow(true); }) }
            } else if (!this.hasMore) {
            ListItem() {
              Text($r('app.string.bill_40')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
                .width('100%').textAlign(TextAlign.Center).padding({ top: 24, bottom: 16 })
            }
            }
          }
      }.padding({ left: 16, right: 16 }).width('100%').height('100%')
        .onDidScroll(() => { this.updateTitleSearch(); })
        .onReachEnd(() => { if (this.isFlow() && this.flowPeriodDirection === 0) { this.fetchFlow(true); } })
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .contentEndOffset(this.tagBatchActive ? 112 : 24).clip(false)
  }

  build() {
    HdsNavigation() {
      Stack({ alignContent: Alignment.Top }) {
        Column() {
          Column() { this.billList() }.width('100%').height('100%')
            .opacity(this.switchReveal)
            .translate({ x: (1 - this.switchReveal) * 28 * this.switchDirection })
        }.width('100%').height('100%')
          .translate({ x: this.flowPeriodPageX(0) })
        if (this.flowPeriodDirection !== 0) {
          Column() { LedgerLoadingSkeleton({ label: $r('app.string.bill_33') }) }
            .width('100%').padding({ left: 16, right: 16, top: 12 })
            .accessibilityLevel('no-hide-descendants').hitTestBehavior(HitTestMode.None)
            .translate({ x: this.flowPeriodPageX(this.flowPeriodDirection) })
        }
        // Each sheet needs its own host so the tag binding cannot replace the date range sheet.
        Column().width(0).height(0).hitTestBehavior(HitTestMode.None)
          .bindSheet($$this.showEntryTagSheet, this.entryTagSheet(), this.entryTagSheetOptions())
      }.width('100%').height('100%').clip(this.flowPeriodDirection !== 0)
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .dynamicHideTitleBar({ hideTitleArea: false, hideBottomBuilder: false, hideStatusBar: false })
      .titleBar({ avoidLayoutSafeArea: true, enableComponentSafeArea: true, content: { title: { mainTitle: $r('app.string.bill_41') },
        stackBuilder: (): void => { this.viewAction(); },
        bottomBuilder: { builder: (): void => { this.fixedPeriodControls(); }, height: this.isFlow() ? 104 : 56 },
        divider: { showType: DividerShowType.OFF }, backIcon: { action: () => { if (this.tagBatchActive) { this.exitTagBatch(); } else { this.onClose(); } } } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showRangeSheet, this.customRangeSheet(), { height: 320, showClose: false,
        onAppear: () => { this.measureBottomInset(); },
        backgroundColor: $r('app.color.xq_app_surface_page') })
      .overlay(this.tagBatchOverlay(), { align: Alignment.Bottom })
  }
}
