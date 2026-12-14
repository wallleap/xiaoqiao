import { applyPopupMaterial, applySegmentMaterial } from '../presentation/materials/MaterialOptions';
import { LedgerLoadingSkeleton } from './LedgerLoadingSkeleton';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { currencyDefinition, currencyUnit } from '../core/money/Currencies';
import { CategoryIconBadge } from './CategoryIconBadge';
import { MascotIllustration } from './MascotIllustration';
import { ItemRestriction, SegmentButton, SegmentButtonOptions, SegmentButtonTextItem } from '@kit.ArkUI';
import { DividerShowType, HdsNavigation, HdsNavigationTitleMode, hdsMaterial, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { LedgerStatistics, StatisticsBucket, StatisticsBudgetCategory, StatisticsCategory,
  StatisticsEntry, StatisticsKind, StatisticsTagCategory } from '../domain/model/LedgerStatistics';
import { categoryIcon } from '../presentation/ledger/CategoryIcons';
import { transferPurposeIcon } from '../presentation/ledger/TransferPurposeIcons';
import { displayAmount } from '../presentation/ledger/LedgerOverview';
import { spendingNatureBackground, spendingNatureText } from '../presentation/ledger/SpendingNatureStyles';
import { tagTextColor } from '../presentation/ledger/TagStyles';
import { currentRange, localDate, parseLocalDate, rangeTitle, shiftedRange,
  StatisticsDateRange, StatisticsRange } from '../presentation/statistics/StatisticsPeriod';
import { Diag } from '../data/Diag';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { I18nText } from '../utils/I18nText';
import { DateRangeFields } from './FormFieldContainer';

const RING_SIZE = 144;
const RING_CENTER = RING_SIZE / 2;
const RING_RADIUS = 60;
const RING_SELECTED_RADIUS = 66;
const RING_INNER_RADIUS = 42;
const RING_CHART_HEIGHT = 192;
const STATISTICS_PERIOD_SLIDE_MS = 200;
const STATISTICS_PERIOD_FLING_SPEED = 400;
const RING_COLORS: CategoryRingColor[] = [
  { fill: $r('app.color.xq_statistics_ring_fill_blue'), label: $r('app.color.xq_statistics_ring_blue') },
  { fill: $r('app.color.xq_statistics_ring_fill_teal'), label: $r('app.color.xq_statistics_ring_teal') },
  { fill: $r('app.color.xq_statistics_ring_fill_amber'), label: $r('app.color.xq_statistics_ring_amber') },
  { fill: $r('app.color.xq_statistics_ring_fill_violet'), label: $r('app.color.xq_statistics_ring_violet') },
  { fill: $r('app.color.xq_statistics_ring_fill_rose'), label: $r('app.color.xq_statistics_ring_rose') },
  { fill: $r('app.color.xq_statistics_ring_fill_olive'), label: $r('app.color.xq_statistics_ring_olive') },
  { fill: $r('app.color.xq_statistics_ring_fill_cyan'), label: $r('app.color.xq_statistics_ring_cyan') },
  { fill: $r('app.color.xq_statistics_ring_fill_terracotta'), label: $r('app.color.xq_statistics_ring_terracotta') },
];

interface CategoryRingColor {
  fill: Resource;
  label: Resource;
}

interface CategoryRingSlice {
  key: string;
  name: string;
  amountMinor: string;
  share: number;
  startAngle: number;
  sweepAngle: number;
  color: CategoryRingColor;
}

interface CategoryRingLabel {
  slice: CategoryRingSlice;
  anchor: TrendPoint;
  right: boolean;
  x: number;
  y: number;
  width: number;
}

interface TrendPoint {
  x: number;
  y: number;
}

interface TagRankingItem {
  tag: StatisticsTagCategory;
  kind: StatisticsKind;
}

@Component
export struct StatisticsPage {
  @StorageProp('transactionColorSelection') @Watch('redrawLineCharts') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  @Prop @Watch('pageContextChanged') monthStartDay: number = 1;
  @Prop @Watch('pageContextChanged') weekStartDay: number = 1;
  @Prop currencyId: string = 'CNY';
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop @Watch('pageContextChanged') active: boolean = false;
  @Prop @Watch('pageContextChanged') bookId: string = '';
  @Prop @Watch('pageContextChanged') refreshToken: number = 0;
  @Prop bookName: string = '';
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  @Prop @Watch('applyRangeMaterial') rangeMaterial: SystemUiMaterial | undefined = undefined;
  onOpenEntry: (id: string) => void = () => {};
  @State private kind: number = 0;
  @State private range: number = 1;
  @State @Watch('rangeSelectionChanged') private rangeSelection: number[] = [1];
  @State private rangeOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: $r('app.string.bill_26') }, { text: $r('app.string.bill_9') }, { text: $r('app.string.bill_8') }, { text: $r('app.string.bill_27') }] as ItemRestriction<SegmentButtonTextItem>,
    fontSize: '13fp', selectedFontSize: '13fp',
    fontColor: $r('sys.color.font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
    backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
  });
  @State private dateRange: StatisticsDateRange = currentRange('month');
  @State private periodOffset: number = 0;
  @State private periodDirection: number = 0;
  private draggingPeriod: boolean = false;
  private settlingPeriod: boolean = false;
  private periodNavigatorWidth: number = 0;
  private periodAnimationVersion: number = 0;
  @State @Watch('redrawLineCharts') private statistics: LedgerStatistics | undefined = undefined;
  @State @Watch('redrawLineCharts') private incomeStatistics: LedgerStatistics | undefined = undefined;
  @State private loading: boolean = false;
  @State private error: string = '';
  @State private customStart: string = currentRange('month').startDate;
  @State private customEnd: string = '';
  @State private customError: string = '';
  @State private showSheet: boolean = false;
  @State private bottomInset: number = 0;
  @State private sheetMode: number = 0;
  @State private selectedCategory: StatisticsCategory | undefined = undefined;
  @State private selectedTagId: string = '';
  @State private selectedSheetTitle: string = '';
  @State private selectedSheetAmount: string = '0';
  @State private entries: StatisticsEntry[] = [];
  @State private entriesLoading: boolean = false;
  @State private entriesError: string = '';
  @State private showAllCategories: boolean = false;
  @State private showAllIncomeCategories: boolean = false;
  @State @Watch('redrawLineCharts') private lineChartWidth: number = 280;
  @State private expenseTrendIndex: number = -1;
  @State private incomeTrendIndex: number = -1;
  @State private selectedExpenseSlice: string = '';
  @State private selectedIncomeSlice: string = '';
  @State private ringChartWidth: number = 280;
  @State private selectedBarKey: string = '';
  @State private selectedBarIncome: boolean = false;
  @State private barChartWidth: number = 280;
  private requestId: number = 0;
  private entriesRequest: number = 0;
  private rangeBookId: string = '';
  private rangeStartDay: number = 1;
  private rangeWeekStartDay: number = 1;
  private readonly scroller: Scroller = new Scroller();
  private readonly customSheetScroller: Scroller = new Scroller();
  private readonly entriesSheetScroller: Scroller = new Scroller();
  private readonly expenseLineContext: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private readonly incomeLineContext: CanvasRenderingContext2D = new CanvasRenderingContext2D(new RenderingContextSettings(true));
  private expenseLineReady: boolean = false;
  private incomeLineReady: boolean = false;

  aboutToAppear(): void {
    this.applyRangeMaterial();
    const range = currentRange('month', new Date(), '', '', this.monthStartDay, this.weekStartDay);
    this.customStart = range.startDate;
    this.customEnd = this.lastInclusive(range.endDateExclusive);
    this.dateRange = range;
    if (this.active) { this.load(); }
  }

  aboutToDisappear(): void { this.resetPeriodMotion(); this.entriesRequest++; }

  private applyRangeMaterial(): void {
    const options = SegmentButtonOptions.tab({
      buttons: [{ text: $r('app.string.bill_26') }, { text: $r('app.string.bill_9') }, { text: $r('app.string.bill_8') }, { text: $r('app.string.bill_27') }] as ItemRestriction<SegmentButtonTextItem>,
      fontSize: '13fp', selectedFontSize: '13fp',
      fontColor: $r('sys.color.font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
      backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
    });
    // Material instances are supplied only by the existing API 26 capability-gated factory.
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.rangeMaterial !== undefined) { applySegmentMaterial(options, this.rangeMaterial); }
    }
    this.rangeOptions = options;
  }

  private pageContextChanged(): void {
    if (!this.active) { this.resetPeriodMotion(); }
    if (this.rangeBookId !== this.bookId || this.rangeStartDay !== this.monthStartDay ||
      this.rangeWeekStartDay !== this.weekStartDay) {
      this.resetPeriodMotion();
      this.requestId++;
      this.loading = false;
      this.dateRange = currentRange(this.rangeValue(), new Date(), this.customStart, this.customEnd, this.monthStartDay, this.weekStartDay);
      this.statistics = undefined; this.incomeStatistics = undefined; this.error = '';
      this.rangeBookId = this.bookId; this.rangeStartDay = this.monthStartDay;
      this.rangeWeekStartDay = this.weekStartDay;
    }
    if (this.active && this.workspace !== undefined && this.bookId.length > 0) { this.load(); }
  }

  private lastInclusive(value: string): string {
    const end = parseLocalDate(value);
    end.setDate(end.getDate() - 1);
    return localDate(end);
  }

  private kindValue(): StatisticsKind {
    return this.kind === 1 ? 'income' : 'expense';
  }

  private periodTitle(dateRange: StatisticsDateRange = this.dateRange): string {
    if (this.rangeValue() !== 'custom' && this.rangeValue() !== 'week' && !(this.rangeValue() === 'month' && this.monthStartDay !== 1)) {
      return rangeTitle(this.rangeValue(), dateRange);
    }
    return dateRange.startDate.replace(/-/g, '/') + ' — ' +
      this.lastInclusive(dateRange.endDateExclusive).replace(/-/g, '/');
  }

  private rangeValue(): StatisticsRange {
    return this.range === 0 ? 'week' : this.range === 2 ? 'year' : this.range === 3 ? 'custom' : 'month';
  }

  private amount(minor: string): string {
    return displayAmount(minor, currencyUnit(this.currencyId));
  }

  private percent(value: number): string {
    return value.toFixed(value < 0.1 && value > 0 ? 2 : 1) + '%';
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
    const workspace = this.workspace;
    if (!this.active || workspace === undefined || this.bookId.length === 0) { return; }
    const request = ++this.requestId;
    this.loading = true;
    this.expenseTrendIndex = -1; this.incomeTrendIndex = -1; this.selectedBarKey = '';
    this.selectedExpenseSlice = ''; this.selectedIncomeSlice = '';
    try {
      const range = this.dateRange;
      const results = await Promise.all([
        workspace.statistics(range.startDate, range.endDateExclusive, 'expense', range.bucketUnit),
        workspace.statistics(range.startDate, range.endDateExclusive, 'income', range.bucketUnit)
      ]);
      if (request === this.requestId) {
        this.statistics = results[0]; this.incomeStatistics = results[1]; this.error = '';
        this.refreshOpenEntries();
      }
    } catch (error) {
      Diag.error('StatisticsPage.load', error);
      if (request === this.requestId) { this.error = I18nText.get($r('app.string.stat_1')); }
    } finally {
      if (request === this.requestId) { this.loading = false; this.playSwitchReveal(); }
    }
  }

  private rangeSelectionChanged(): void {
    if (this.rangeSelection.length === 1 && this.rangeSelection[0] !== this.range) {
      this.selectRange(this.rangeSelection);
    }
  }

  private selectRange(selected: number[]): void {
    if (selected.length !== 1) { return; }
    const next = selected[0];
    if (next === 3) {
      this.resetPeriodMotion();
      this.customError = '';
      this.sheetMode = 0;
      this.showSheet = true;
      return;
    }
    if (next === this.range) { return; }
    this.resetPeriodMotion();
    this.beginSwitch(next - this.range);
    this.range = next;
    this.dateRange = currentRange(this.rangeValue(), new Date(), '', '', this.monthStartDay, this.weekStartDay);
    this.statistics = undefined; this.incomeStatistics = undefined; this.error = '';
    this.showAllCategories = false; this.showAllIncomeCategories = false;
    this.load();
  }

  /** 平级切换动效：内容淡入并沿切换方向位移归位（同首页全部/收入/支出）。 */
  @State private switchReveal: number = 1;
  @State private switchDirection: number = 1;

  private beginSwitch(direction: number): void {
    this.switchDirection = direction >= 0 ? 1 : -1;
    this.switchReveal = 0;
    // 统计数据异步到达，淡入归位在数据就绪后再播放，避免动画在空内容上跑完。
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

  private shiftPeriod(direction: number): void {
    if (!this.canMovePeriod() || this.draggingPeriod) { return; }
    this.periodDirection = direction;
    this.settlePeriod(direction);
  }

  private canMovePeriod(): boolean {
    return this.rangeValue() !== 'custom' && !this.showSheet && !this.settlingPeriod;
  }

  private updatePeriodDrag(offsetX: number): void {
    if (!this.draggingPeriod || this.periodNavigatorWidth <= 0) { return; }
    this.periodDirection = offsetX < 0 ? 1 : -1;
    this.periodOffset = Math.max(-1, Math.min(1, offsetX / this.periodNavigatorWidth));
  }

  private endPeriodDrag(offsetX: number, velocityX: number, cancelled: boolean = false): void {
    if (!this.draggingPeriod) { return; }
    if (!cancelled) { this.updatePeriodDrag(offsetX); }
    this.draggingPeriod = false;
    const enoughTravel = Math.abs(this.periodOffset) >= 0.25;
    const fling = Math.abs(velocityX) >= STATISTICS_PERIOD_FLING_SPEED && velocityX * offsetX > 0;
    this.settlePeriod(!cancelled && (enoughTravel || fling) ? this.periodDirection : 0);
  }

  private settlePeriod(direction: number): void {
    if (direction === 0 && this.periodOffset === 0) {
      this.resetPeriodMotion();
      return;
    }
    this.settlingPeriod = true;
    const version = ++this.periodAnimationVersion;
    this.getUIContext().animateTo({
      duration: STATISTICS_PERIOD_SLIDE_MS, curve: Curve.EaseOut, onFinish: () => {
        if (version !== this.periodAnimationVersion) { return; }
        if (direction !== 0) { this.applyShiftedPeriod(direction); }
        this.resetPeriodMotion();
      }
    }, () => { this.periodOffset = -direction; });
  }

  private resetPeriodMotion(): void {
    this.periodAnimationVersion++;
    this.draggingPeriod = false;
    this.settlingPeriod = false;
    this.periodOffset = 0;
    this.periodDirection = 0;
  }

  private shiftedPeriod(direction: number): StatisticsDateRange {
    return shiftedRange(this.rangeValue(), this.dateRange, direction, this.monthStartDay);
  }

  private periodPageX(step: number): string {
    return ((step + this.periodOffset) * 100).toString() + '%';
  }

  private applyShiftedPeriod(direction: number): void {
    this.dateRange = this.shiftedPeriod(direction);
    this.statistics = undefined; this.incomeStatistics = undefined; this.error = '';
    this.showAllCategories = false; this.showAllIncomeCategories = false;
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
    this.load();
  }

  private pickCustomDate(start: boolean): void {
    const selected = parseLocalDate(start ? this.customStart : this.customEnd);
    this.getUIContext().showDatePickerDialog({
      selected: selected,
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        const value = localDate(date);
        if (start) { this.customStart = value; } else { this.customEnd = value; }
        this.customError = '';
      }
    });
  }

  private applyCustomRange(): void {
    if (this.customStart > this.customEnd) {
      this.customError = I18nText.get($r('app.string.stat_2'));
      return;
    }
    if (this.range !== 3) { this.beginSwitch(3 - this.range); }
    this.range = 3;
    this.dateRange = currentRange('custom', new Date(), this.customStart, this.customEnd);
    this.customError = '';
    this.showSheet = false;
    this.statistics = undefined; this.incomeStatistics = undefined; this.error = '';
    this.showAllCategories = false; this.showAllIncomeCategories = false;
    this.load();
  }

  private openEntries(category: StatisticsCategory, kind: StatisticsKind): void {
    this.kind = kind === 'income' ? 1 : 0;
    this.selectedCategory = category;
    this.selectedTagId = '';
    this.selectedSheetTitle = category.name;
    this.selectedSheetAmount = category.amountMinor;
    this.sheetMode = 1;
    this.entries = [];
    this.entriesError = '';
    this.showSheet = true;
    this.loadEntries();
  }

  private openTagEntries(tag: StatisticsTagCategory, kind: StatisticsKind): void {
    this.kind = kind === 'income' ? 1 : 0;
    this.selectedCategory = undefined;
    this.selectedTagId = tag.key;
    this.selectedSheetTitle = '#' + tag.name;
    this.selectedSheetAmount = tag.amountMinor;
    this.sheetMode = 1;
    this.entries = [];
    this.entriesError = '';
    this.showSheet = true;
    this.loadEntries();
  }

  private async loadEntries(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || (this.selectedCategory === undefined && this.selectedTagId.length === 0)) { return; }
    const request = ++this.entriesRequest;
    this.entriesLoading = true;
    this.entriesError = '';
    try {
      const entries = await workspace.statisticsEntries(this.dateRange.startDate, this.dateRange.endDateExclusive,
        this.kindValue(), this.selectedCategory?.key || '', this.selectedTagId);
      if (request === this.entriesRequest) { this.entries = entries; }
    } catch (_) {
      if (request === this.entriesRequest) { this.entriesError = I18nText.get($r('app.string.stat_3')); }
    }
    finally { if (request === this.entriesRequest) { this.entriesLoading = false; } }
  }

  /** Keep an already-open category/tag sheet in sync with the refreshed statistics. */
  private refreshOpenEntries(): void {
    if (!this.showSheet || this.sheetMode !== 1) { return; }
    const statistics = this.kind === 1 ? this.incomeStatistics : this.statistics;
    if (this.selectedCategory !== undefined) {
      const current = (statistics?.categories || []).find((category: StatisticsCategory): boolean =>
        category.key === this.selectedCategory?.key);
      if (current !== undefined) {
        this.selectedCategory = current;
        this.selectedSheetTitle = current.name;
        this.selectedSheetAmount = current.amountMinor;
      } else {
        this.selectedSheetAmount = '0';
      }
    } else {
      const current = (statistics?.tagCategories || []).find((tag: StatisticsTagCategory): boolean =>
        tag.key === this.selectedTagId);
      if (current !== undefined) {
        this.selectedSheetTitle = '#' + current.name;
        this.selectedSheetAmount = current.amountMinor;
      } else {
        this.selectedSheetAmount = '0';
      }
    }
    this.loadEntries();
  }

  private axisStartLabel(): string {
    return this.statistics?.buckets[0]?.label || '';
  }

  private axisMiddleLabel(): string {
    const buckets = this.statistics?.buckets || [];
    return buckets.length === 0 ? '' : buckets[Math.floor((buckets.length - 1) / 2)].label;
  }

  private axisEndLabel(): string {
    const buckets = this.statistics?.buckets || [];
    return buckets.length === 0 ? '' : buckets[buckets.length - 1].label;
  }

  private bucketMinor(key: string, income: boolean): string {
    return (income ? this.incomeStatistics : this.statistics)?.buckets.find((item: StatisticsBucket) => item.key === key)?.amountMinor || '0';
  }

  private positiveMinor(value: string): string {
    return BigInt(value) > BigInt(0) ? value : '0';
  }

  /** Bars are scaled against the largest bucket in either direction, so a change
   * in any bucket also changes every other bar's height. */
  private barMaximum(): bigint {
    let maximum = BigInt(0);
    for (const item of [...(this.statistics?.buckets || []), ...(this.incomeStatistics?.buckets || [])]) {
      const amount = BigInt(item.amountMinor);
      if (amount > maximum) { maximum = amount; }
    }
    return maximum;
  }

  private barHeight(value: string): number {
    const maximum = this.barMaximum();
    const amount = BigInt(this.positiveMinor(value));
    if (amount <= BigInt(0) || maximum <= BigInt(0)) { return 0; }
    return Math.max(4, Number(amount * BigInt(52) / maximum));
  }

  private balanceText(): string {
    const balance = BigInt(this.incomeStatistics?.totalMinor || '0') - BigInt(this.statistics?.totalMinor || '0');
    const negative = balance < BigInt(0);
    return (negative ? '-' : '') + currencyDefinition(this.currencyId).symbol +
      this.amount((negative ? -balance : balance).toString());
  }

  private rankedCategories(income: boolean): StatisticsCategory[] {
    return ((income ? this.incomeStatistics : this.statistics)?.categories || []).slice()
      .sort((left: StatisticsCategory, right: StatisticsCategory): number => {
        const a = BigInt(left.amountMinor); const b = BigInt(right.amountMinor);
        return a === b ? 0 : a > b ? -1 : 1;
      });
  }

  private rankedTags(): TagRankingItem[] {
    const values: TagRankingItem[] = [];
    for (const tag of this.statistics?.tagCategories || []) { values.push({ tag: tag, kind: 'expense' }); }
    for (const tag of this.incomeStatistics?.tagCategories || []) { values.push({ tag: tag, kind: 'income' }); }
    return values.sort((left: TagRankingItem, right: TagRankingItem): number => {
      const a = BigInt(left.tag.amountMinor); const b = BigInt(right.tag.amountMinor);
      return a === b ? 0 : a > b ? -1 : 1;
    });
  }

  @Builder
  private rangeChips() {
    SegmentButton({ options: this.rangeOptions, selectedIndexes: $rangeSelection,
      onItemClicked: (index: number) => { if (index === 3 && this.range === 3) { this.selectRange([3]); } }
    }).width(272).constraintSize({ maxWidth: '100%' }).id('statistics-range')
  }

  @Builder
  private rangeAction() {
    Row() { this.rangeChips() }.width('100%').justifyContent(FlexAlign.End)
      .padding({ left: 64, right: 16 }).hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  private periodButton(direction: number) {
    Button({ type: ButtonType.Normal }) {
      Image(direction < 0 ? $r('app.media.lucide_arrow_left1') : $r('app.media.lucide_arrow_right1')).draggable(false)
        .width(18).height(18).fillColor($r('app.color.xq_icon_secondary'))
    }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
      .fontColor($r('app.color.xq_font_secondary')).backgroundColor(Color.Transparent)
      .enabled(this.range !== 3).opacity(this.range === 3 ? 0.35 : 1)
      .accessibilityText(direction < 0 ? $r('app.string.bill_23') : $r('app.string.bill_24'))
      .onClick(() => { this.shiftPeriod(direction); })
  }

  @Builder
  private periodNavigator() {
    Row({ space: 12 }) {
      this.periodButton(-1)
      Stack() {
        Text(this.periodTitle()).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.Center)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
          .id('statistics-period-title').accessibilityDescription(this.range === 3 ? I18nText.get($r('app.string.stat_4')) : '')
          .onClick(() => { if (this.range === 3) { this.selectRange([3]); } })
          .translate({ x: this.periodPageX(0) })
        if (this.periodDirection !== 0) {
          Text(this.periodTitle(this.shiftedPeriod(this.periodDirection))).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.Center)
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
            .accessibilityLevel('no').hitTestBehavior(HitTestMode.None)
            .translate({ x: this.periodPageX(this.periodDirection) })
        }
      }.height(40).layoutWeight(1).clip(true)
      this.periodButton(1)
    }.width('100%').constraintSize({ maxWidth: 320 }).alignItems(VerticalAlign.Center)
      .onAreaChange((_oldArea: Area, area: Area) => { this.periodNavigatorWidth = Number(area.width); })
      .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
        .onActionStart(() => {
          if (this.canMovePeriod() && this.periodNavigatorWidth > 0) { this.draggingPeriod = true; }
        })
        .onActionUpdate((event: GestureEvent) => { this.updatePeriodDrag(event.offsetX); })
        .onActionEnd((event: GestureEvent) => { this.endPeriodDrag(event.offsetX, event.velocityX); })
        .onActionCancel(() => { this.endPeriodDrag(0, 0, true); }))
  }

  @Builder
  private fixedPeriodNavigator() {
    Column() { this.periodNavigator() }.width('100%').height(56)
      .padding({ left: 32, right: 32, top: 8, bottom: 8 })
      .alignItems(HorizontalAlign.Center).backgroundColor(Color.Transparent)
  }

  @Builder
  private summaryAmount(label: string, minor: string, income: boolean, componentId: string) {
    Column({ space: 4 }) {
      Text(label).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      Text(currencyDefinition(this.currencyId).symbol + this.amount(minor)).fontSize('22fp').fontFamily('XiaoQiaoDINMedium')
        .fontWeight(FontWeight.Medium).fontColor(this.transactionColor(income ? 'income' : 'expense'))
        .maxLines(1).minFontSize('14fp').maxFontSize('22fp').id(componentId)
    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
  }

  @Builder
  private trendBar(value: string, income: boolean) {
    Column() {
      if (BigInt(value) > BigInt(0)) {
        Row().width('88%').height(this.barHeight(value)).borderRadius(2)
          .backgroundColor(this.transactionColor(income ? 'income' : 'expense'))
      }
    }.height(60).width('100%').justifyContent(income ? FlexAlign.End : FlexAlign.Start)
  }

  private selectBar(x: number, y: number, toggle: boolean = true): void {
    const buckets = this.statistics?.buckets || [];
    if (buckets.length === 0 || (toggle && y < 44)) { return; }
    const index = Math.max(0, Math.min(buckets.length - 1, Math.floor(x / Math.max(1, this.barChartWidth) * buckets.length)));
    const income = y < 105;
    if (toggle && this.selectedBarKey === buckets[index].key && this.selectedBarIncome === income) {
      this.selectedBarKey = '';
    } else {
      this.selectedBarKey = buckets[index].key; this.selectedBarIncome = income;
    }
  }

  private dragBar(event: GestureEvent): void {
    const finger = event.fingerList[0];
    if (finger !== undefined) { this.selectBar(finger.localX, finger.localY, false); }
  }

  private barTooltipX(): number {
    const buckets = this.statistics?.buckets || [];
    const index = buckets.findIndex((bucket: StatisticsBucket) => bucket.key === this.selectedBarKey);
    return Math.max(0, Math.min(this.barChartWidth - 132, (index + 0.5) * this.barChartWidth / Math.max(1, buckets.length) - 66));
  }

  @Builder
  private trendCard() {
    Column({ space: 16 }) {
      Row() {
        this.summaryAmount(I18nText.get($r('app.string.stat_5')), this.statistics?.totalMinor || '0', false, 'statistics-total')
        this.summaryAmount(I18nText.get($r('app.string.stat_6')), this.incomeStatistics?.totalMinor || '0', true, 'statistics-income-total')
      }.width('100%')
      Row() {
        Text(I18nText.get($r('app.string.stat_7')) + this.balanceText()).fontSize('14fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).id('statistics-balance')
        Text(this.bookName.length > 0 ? this.bookName : $r('app.string.stat_8')).fontSize('12fp')
          .fontColor($r('app.color.xq_font_tertiary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .constraintSize({ maxWidth: '35%' })
      }.width('100%')
      Row({ space: 6 }) {
        // @SuppressWarnings compatibility
        Circle().width(6).height(6).fill(this.transactionColor('expense'))
        Text($r('app.string.bill_29')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).margin({ right: 8 })
        // @SuppressWarnings compatibility
        Circle().width(6).height(6).fill(this.transactionColor('income'))
        Text($r('app.string.bill_30')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
      }.width('100%')
      if (this.rankedCategories(false).length === 0 && this.rankedCategories(true).length === 0 &&
        ![...(this.statistics?.buckets || []), ...(this.incomeStatistics?.buckets || [])].some((item: StatisticsBucket) => BigInt(item.amountMinor) !== BigInt(0))) {
        Column({ space: 8 }) {
          MascotIllustration({ artwork: $r('app.media.mascot_statistics_empty'), displayWidth: 128 })
          Text($r('app.string.stat_9')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            .textAlign(TextAlign.Center).id('statistics-empty')
        }.width('100%').padding({ top: 18, bottom: 18 })
      } else {
        Stack({ alignContent: Alignment.TopStart }) {
          Row({ space: 2 }) {
            ForEach(this.statistics?.buckets || [], (bucket: StatisticsBucket) => {
              Column() {
                this.trendBar(this.bucketMinor(bucket.key, true), true)
                Divider().strokeWidth(1).color($r('app.color.xq_app_divider_subtle'))
                this.trendBar(bucket.amountMinor, false)
              }.layoutWeight(1).borderRadius(4)
                .backgroundColor(this.selectedBarKey === bucket.key ? $r('app.color.xq_app_filter_unselected') : Color.Transparent)
                .accessibilityText(bucket.label + I18nText.get($r('app.string.stat_10')) + this.amount(this.positiveMinor(bucket.amountMinor)) +
                I18nText.get($r('app.string.stat_11')) + this.amount(this.positiveMinor(this.bucketMinor(bucket.key, true)))).id('statistics-bucket-' + bucket.key)
            }, (bucket: StatisticsBucket) => bucket.key + ':' + bucket.label + ':' + bucket.amountMinor + ':' +
              this.bucketMinor(bucket.key, true) + ':' + this.barMaximum().toString() + ':' + this.transactionColorSelection)
          }.width('100%').height(124).position({ x: 0, y: 44 }).hitTestBehavior(HitTestMode.None)
          if (this.selectedBarKey.length > 0) {
            Column({ space: 2 }) {
              Text(this.selectedBarKey + I18nText.get(this.selectedBarIncome ? $r('app.string.stat_12') : $r('app.string.stat_13')))
                .fontSize('10fp').fontColor(Color.White).maxLines(1)
              Text(currencyDefinition(this.currencyId).symbol + this.amount(this.positiveMinor(this.bucketMinor(this.selectedBarKey, this.selectedBarIncome))))
                .fontSize('12fp').fontFamily('XiaoQiaoDINMedium').fontColor(Color.White)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width(132).height(40).justifyContent(FlexAlign.Center).borderRadius(8)
              .backgroundColor(this.transactionColor(this.selectedBarIncome ? 'income' : 'expense'))
              .position({ x: this.barTooltipX(), y: 0 }).hitTestBehavior(HitTestMode.None)
              .id('statistics-bar-tooltip')
          }
        }.width('100%').height(168)
          .onAreaChange((_oldArea: Area, area: Area) => { this.barChartWidth = Math.max(1, Number(area.width)); })
          .onClick((event: ClickEvent) => { this.selectBar(event.x, event.y); })
          .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 4 })
            .onActionStart((event: GestureEvent) => { this.dragBar(event); })
            .onActionUpdate((event: GestureEvent) => { this.dragBar(event); })
            .onActionEnd((event: GestureEvent) => { this.dragBar(event); }))
          .accessibilityText($r('app.string.stat_14'))
        Row() {
          Text(this.axisStartLabel()).fontSize('10fp').fontColor($r('app.color.xq_font_tertiary')).layoutWeight(1).textAlign(TextAlign.Start)
          Text(this.axisMiddleLabel()).fontSize('10fp').fontColor($r('app.color.xq_font_tertiary')).layoutWeight(1).textAlign(TextAlign.Center)
          Text(this.axisEndLabel()).fontSize('10fp').fontColor($r('app.color.xq_font_tertiary')).layoutWeight(1).textAlign(TextAlign.End)
        }.width('100%').height(16)
      }
      Text($r('app.string.stat_15')).fontSize('11fp')
        .fontColor($r('app.color.xq_font_tertiary')).width('100%')
    }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).id('statistics-trend')
  }

  private lineBuckets(income: boolean): StatisticsBucket[] {
    return ((income ? this.incomeStatistics : this.statistics)?.buckets || []).map((bucket: StatisticsBucket): StatisticsBucket => ({
      key: bucket.key, label: bucket.label, amountMinor: this.positiveMinor(bucket.amountMinor)
    }));
  }

  private linePoints(income: boolean): TrendPoint[] {
    const buckets = this.lineBuckets(income);
    let minimum = BigInt(0); let maximum = BigInt(0);
    for (const bucket of buckets) {
      const value = BigInt(bucket.amountMinor);
      if (value < minimum) { minimum = value; }
      if (value > maximum) { maximum = value; }
    }
    const span = maximum - minimum;
    return buckets.map((bucket: StatisticsBucket, index: number): TrendPoint => ({
      x: buckets.length <= 1 ? this.lineChartWidth / 2 : 8 + index * Math.max(0, this.lineChartWidth - 16) / (buckets.length - 1),
      y: span === BigInt(0) ? 140 : 36 + Number((maximum - BigInt(bucket.amountMinor)) * BigInt(10000) / span) / 10000 * 104
    }));
  }

  private lineBaseline(): number { return 140; }

  private redrawLineCharts(): void {
    if (this.expenseLineReady) { this.drawLineChart(false); }
    if (this.incomeLineReady) { this.drawLineChart(true); }
  }

  private traceLine(context: CanvasRenderingContext2D, points: TrendPoint[]): void {
    context.beginPath();
    context.moveTo(points[0].x, points[0].y);
    for (let index = 1; index < points.length; index++) {
      const previous = points[index - 1]; const current = points[index];
      const middle = (previous.x + current.x) / 2;
      context.bezierCurveTo(middle, previous.y, middle, current.y, current.x, current.y);
    }
  }

  private drawLineChart(income: boolean): void {
    const context = income ? this.incomeLineContext : this.expenseLineContext;
    context.clearRect(0, 0, this.lineChartWidth, 156);
    const points = this.linePoints(income);
    if (points.length === 0) { return; }
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return; }
    let color = 0;
    try { color = host.resourceManager.getColorSync(this.transactionColor(income ? 'income' : 'expense').id); }
    catch (error) { Diag.error('StatisticsPage.drawLineChart', error); return; }
    const rgb = ((color >>> 16) & 255) + ',' + ((color >>> 8) & 255) + ',' + (color & 255);
    const baseline = this.lineBaseline();
    const zeroStop = Math.max(0, Math.min(1, (baseline - 36) / 104));
    const gradient = context.createLinearGradient(0, 36, 0, 140);
    if (zeroStop > 0) { gradient.addColorStop(0, 'rgba(' + rgb + ',0.28)'); }
    gradient.addColorStop(zeroStop, 'rgba(' + rgb + ',0)');
    if (zeroStop < 1) { gradient.addColorStop(1, 'rgba(' + rgb + ',0.28)'); }
    this.traceLine(context, points);
    context.lineTo(points[points.length - 1].x, baseline);
    context.lineTo(points[0].x, baseline);
    context.closePath();
    context.fillStyle = gradient;
    context.fill();
    context.beginPath();
    context.moveTo(8, baseline); context.lineTo(this.lineChartWidth - 8, baseline);
    context.strokeStyle = 'rgba(' + rgb + ',0.12)'; context.lineWidth = 1;
    context.stroke();
    this.traceLine(context, points);
    context.strokeStyle = 'rgb(' + rgb + ')'; context.lineWidth = 2;
    context.lineJoin = 'round'; context.lineCap = 'round';
    context.stroke();
  }

  private selectedTrendIndex(income: boolean): number {
    return income ? this.incomeTrendIndex : this.expenseTrendIndex;
  }

  private selectedTrendPoint(income: boolean): TrendPoint {
    return this.linePoints(income)[this.selectedTrendIndex(income)] || { x: 8, y: 140 };
  }

  private selectedTrendBucket(income: boolean): StatisticsBucket | undefined {
    return this.lineBuckets(income)[this.selectedTrendIndex(income)];
  }

  private selectTrendPoint(income: boolean, x: number): void {
    const count = this.lineBuckets(income).length;
    if (count === 0) { return; }
    const index = Math.max(0, Math.min(count - 1, Math.round((x - 8) / Math.max(1, this.lineChartWidth - 16) * (count - 1))));
    if (income) { this.incomeTrendIndex = index; } else { this.expenseTrendIndex = index; }
  }

  private dragTrend(income: boolean, event: GestureEvent): void {
    const finger = event.fingerList[0];
    if (finger !== undefined) { this.selectTrendPoint(income, finger.localX); }
  }

  @Builder
  private lineTrendCard(income: boolean) {
    Column({ space: 8 }) {
      Row() {
        Text(income ? $r('app.string.stat_16') : $r('app.string.stat_17')).fontSize('18fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
        Text(currencyDefinition(this.currencyId).symbol + this.amount((income ? this.incomeStatistics : this.statistics)?.totalMinor || '0'))
          .fontSize('16fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor(this.transactionColor(income ? 'income' : 'expense'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '50%' })
      }.width('100%')
      if (!this.lineBuckets(income).some((bucket: StatisticsBucket) => BigInt(bucket.amountMinor) !== BigInt(0))) {
        Text(income ? $r('app.string.stat_18') : $r('app.string.stat_19')).fontSize('14fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ top: 36, bottom: 36 }).textAlign(TextAlign.Center)
      } else {
        Stack({ alignContent: Alignment.TopStart }) {
          Canvas(income ? this.incomeLineContext : this.expenseLineContext).width('100%').height(156)
            .onReady(() => {
              if (income) { this.incomeLineReady = true; } else { this.expenseLineReady = true; }
              this.drawLineChart(income);
            }).hitTestBehavior(HitTestMode.None)
          if (this.lineBuckets(income).length === 1 && this.selectedTrendBucket(income) === undefined) {
            // @SuppressWarnings compatibility
            Circle().width(8).height(8).fill(this.transactionColor(income ? 'income' : 'expense'))
              .position({ x: this.linePoints(income)[0].x - 4, y: this.linePoints(income)[0].y - 4 }).hitTestBehavior(HitTestMode.None)
          }
          if (this.selectedTrendBucket(income) !== undefined) {
            // @SuppressWarnings compatibility
            Circle().width(8).height(8).fill(this.transactionColor(income ? 'income' : 'expense'))
              .stroke($r('app.color.xq_app_surface_card')).strokeWidth(2)
              .position({ x: this.selectedTrendPoint(income).x - 4, y: this.selectedTrendPoint(income).y - 4 }).hitTestBehavior(HitTestMode.None)
            Column({ space: 2 }) {
              Text(this.selectedTrendBucket(income)?.key || '').fontSize('10fp').fontColor(Color.White).maxLines(1)
              Text(currencyDefinition(this.currencyId).symbol + this.amount(this.selectedTrendBucket(income)?.amountMinor || '0')).fontSize('12fp')
                .fontColor(Color.White).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            }.width(104).height(44).justifyContent(FlexAlign.Center).borderRadius(8)
              .backgroundColor(this.transactionColor(income ? 'income' : 'expense'))
              .position({ x: Math.max(0, Math.min(this.lineChartWidth - 104, this.selectedTrendPoint(income).x - 52)),
                y: Math.max(0, this.selectedTrendPoint(income).y - 52) }).hitTestBehavior(HitTestMode.None)
          }
        }.width('100%').height(156)
          .onAreaChange((_oldArea: Area, area: Area) => {
            const width = Math.max(1, Number(area.width));
            if (width !== this.lineChartWidth) { this.lineChartWidth = width; }
          })
          .onClick((event: ClickEvent) => { this.selectTrendPoint(income, event.x); })
          .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 4 })
            .onActionStart((event: GestureEvent) => { this.dragTrend(income, event); })
            .onActionUpdate((event: GestureEvent) => { this.dragTrend(income, event); })
            .onActionEnd((event: GestureEvent) => { this.dragTrend(income, event); }))
          .accessibilityText(I18nText.get(income ? $r('app.string.stat_16') : $r('app.string.stat_17')) +
            I18nText.get($r('app.string.stat_20')))
        Row() {
          Text(this.lineBuckets(income)[0]?.label || '').fontSize('10fp').fontColor($r('app.color.xq_font_tertiary')).layoutWeight(1)
          Text(this.lineBuckets(income)[Math.floor((this.lineBuckets(income).length - 1) / 2)]?.label || '')
            .fontSize('10fp').fontColor($r('app.color.xq_font_tertiary')).layoutWeight(1).textAlign(TextAlign.Center)
          Text(this.lineBuckets(income)[this.lineBuckets(income).length - 1]?.label || '')
            .fontSize('10fp').fontColor($r('app.color.xq_font_tertiary')).layoutWeight(1).textAlign(TextAlign.End)
        }.width('100%')
      }
    }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
      .id(income ? 'statistics-income-trend' : 'statistics-expense-trend')
  }

  @Builder
  private categoryRow(category: StatisticsCategory, kind: StatisticsKind) {
    Row({ space: 12 }) {
      Stack() {
        if (category.key === 'transfer_fee') {
          CategoryIconBadge({ icon: $r('app.media.colorful_icon00372'), badgeSize: 44, glyphSize: 28 })
        } else {
          CategoryIconBadge({ icon: categoryIcon(category.iconKey, kind === 'income'), badgeSize: 44, glyphSize: 28 })
        }
      }.width(44).height(44)
      Column({ space: 8 }) {
        Row({ space: 8 }) {
          Text(category.name).fontSize('16fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(currencyDefinition(this.currencyId).symbol + this.amount(category.amountMinor)).fontSize('16fp').fontFamily('XiaoQiaoDINMedium')
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).maxLines(1)
            .minFontSize('12fp').maxFontSize('16fp').constraintSize({ maxWidth: '45%' })
          Image($r('app.media.lucide_chevron_right1')).width(16).height(16).draggable(false)
            .fillColor($r('app.color.xq_icon_tertiary'))
        }.width('100%')
        Progress({ value: Math.max(0, Math.min(100, category.share)), total: 100, type: ProgressType.Linear })
          .width('100%').height(4).color(this.transactionColor(kind === 'income' ? 'income' : 'expense'))
          .backgroundColor($r('app.color.xq_comp_background_tertiary'))
      }.layoutWeight(1)
    }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('statistics-category-' + category.key).onClick(() => { this.openEntries(category, kind); })
  }

  private ringTotal(income: boolean): bigint {
    let total = BigInt(0);
    for (const category of this.rankedCategories(income)) {
      const amount = BigInt(category.amountMinor);
      if (amount > BigInt(0)) { total += amount; }
    }
    return total;
  }

  private ringSlices(income: boolean): CategoryRingSlice[] {
    const categories = this.rankedCategories(income).filter((category: StatisticsCategory) => BigInt(category.amountMinor) > BigInt(0));
    const total = categories.reduce((sum: bigint, category: StatisticsCategory) => sum + BigInt(category.amountMinor), BigInt(0));
    if (total <= BigInt(0)) { return []; }
    const shares = categories.map((category: StatisticsCategory) => Number(BigInt(category.amountMinor)) / Number(total) * 100);
    // Widen very narrow slices for selection, with a bounded visual adjustment. Labels still use the true shares.
    const minimumSweep = Math.min(3, 30 / categories.length);
    const weights = shares.map((share: number) => Math.max(share * 3.6, minimumSweep));
    const fullSweep = weights.reduce((sum: number, weight: number) => sum + weight, 0);
    let start = -90;
    return categories.map((category: StatisticsCategory, index: number): CategoryRingSlice => {
      const sweep = index === categories.length - 1 ? 270 - start : weights[index] * 360 / fullSweep;
      const colorIndex = index % RING_COLORS.length;
      const repeatsAtSeam = index > 0 && index === categories.length - 1 && colorIndex === 0;
      const slice: CategoryRingSlice = { key: category.key, name: category.name, amountMinor: category.amountMinor,
        share: shares[index], startAngle: start, sweepAngle: sweep, color: RING_COLORS[repeatsAtSeam ? 1 : colorIndex] };
      start += sweep;
      return slice;
    });
  }

  private ringPoint(radius: number, angle: number): TrendPoint {
    const radians = angle * Math.PI / 180;
    return { x: this.getUIContext().vp2px(RING_CENTER + radius * Math.cos(radians)),
      y: this.getUIContext().vp2px(RING_CENTER + radius * Math.sin(radians)) };
  }

  private ringPath(slice: CategoryRingSlice, income: boolean): string {
    const radius = this.selectedRingKey(income) === slice.key ? RING_SELECTED_RADIUS : RING_RADIUS;
    const start = this.ringPoint(radius, slice.startAngle);
    const middle = this.ringPoint(radius, slice.startAngle + slice.sweepAngle / 2);
    const end = this.ringPoint(radius, slice.startAngle + slice.sweepAngle);
    const innerEnd = this.ringPoint(RING_INNER_RADIUS, slice.startAngle + slice.sweepAngle);
    const innerMiddle = this.ringPoint(RING_INNER_RADIUS, slice.startAngle + slice.sweepAngle / 2);
    const innerStart = this.ringPoint(RING_INNER_RADIUS, slice.startAngle);
    const outer = this.getUIContext().vp2px(radius); const inner = this.getUIContext().vp2px(RING_INNER_RADIUS);
    return 'M ' + start.x + ' ' + start.y + ' A ' + outer + ' ' + outer + ' 0 0 1 ' + middle.x + ' ' + middle.y +
      ' A ' + outer + ' ' + outer + ' 0 0 1 ' + end.x + ' ' + end.y + ' L ' + innerEnd.x + ' ' + innerEnd.y +
      ' A ' + inner + ' ' + inner + ' 0 0 0 ' + innerMiddle.x + ' ' + innerMiddle.y +
      ' A ' + inner + ' ' + inner + ' 0 0 0 ' + innerStart.x + ' ' + innerStart.y + ' Z';
  }

  private selectedRingKey(income: boolean): string {
    return income ? this.selectedIncomeSlice : this.selectedExpenseSlice;
  }

  private selectedRingSlice(income: boolean): CategoryRingSlice | undefined {
    return this.ringSlices(income).find((slice: CategoryRingSlice) => slice.key === this.selectedRingKey(income));
  }

  private selectRingSlice(income: boolean, slice: CategoryRingSlice, toggle: boolean = true): void {
    const next = toggle && this.selectedRingKey(income) === slice.key ? '' : slice.key;
    if (income) { this.selectedIncomeSlice = next; } else { this.selectedExpenseSlice = next; }
  }

  private clickRing(income: boolean, x: number, y: number, dragging: boolean = false): void {
    const dx = x - RING_CENTER; const dy = y - RING_CENTER;
    const radius = Math.sqrt(dx * dx + dy * dy);
    if (dragging ? radius < 16 : radius < RING_INNER_RADIUS || radius > RING_SELECTED_RADIUS) { return; }
    const angle = (Math.atan2(dy, dx) * 180 / Math.PI + 450) % 360;
    const slice = this.ringSlices(income).find((item: CategoryRingSlice) =>
      angle >= item.startAngle + 90 && angle < item.startAngle + 90 + item.sweepAngle);
    if (slice !== undefined && (dragging || radius <= RING_RADIUS || this.selectedRingKey(income) === slice.key)) {
      this.selectRingSlice(income, slice, !dragging);
    }
  }

  private dragRing(income: boolean, event: GestureEvent): void {
    const finger = event.fingerList[0];
    if (finger !== undefined) { this.clickRing(income, finger.localX, finger.localY, true); }
  }

  private ringLabels(income: boolean): CategoryRingLabel[] {
    const centerX = this.ringChartWidth / 2;
    const centerY = RING_CHART_HEIGHT / 2;
    const labelOffset = RING_CENTER + 6;
    const labelWidth = Math.min(112, centerX - labelOffset);
    if (labelWidth < 24) { return []; }

    const slices = this.ringSlices(income);
    const visible = slices.filter((slice: CategoryRingSlice) => slice.share >= 5).slice(0, 3);
    const selectedKey = this.selectedRingKey(income);
    const selected = slices.find((slice: CategoryRingSlice) => slice.key === selectedKey);
    if (selected !== undefined && !visible.some((slice: CategoryRingSlice) => slice.key === selectedKey)) {
      visible.push(selected);
    }
    const labels = visible.map((slice: CategoryRingSlice): CategoryRingLabel => {
      const angle = (slice.startAngle + slice.sweepAngle / 2) * Math.PI / 180;
      const radius = (slice.key === selectedKey ? RING_SELECTED_RADIUS : RING_RADIUS) + 2;
      const right = Math.cos(angle) >= 0;
      return { slice: slice, right: right, width: labelWidth,
        anchor: { x: centerX + radius * Math.cos(angle), y: centerY + radius * Math.sin(angle) },
        x: right ? centerX + labelOffset : centerX - labelOffset - labelWidth, y: 0 };
    });
    // Keep label order aligned with the anchors and reserve space for the remaining rows.
    for (const right of [false, true]) {
      const side = labels.filter((label: CategoryRingLabel) => label.right === right)
        .sort((a: CategoryRingLabel, b: CategoryRingLabel) => a.anchor.y - b.anchor.y);
      let previous = -2;
      side.forEach((label: CategoryRingLabel, index: number) => {
        const lastY = RING_CHART_HEIGHT - 6 - (side.length - 1 - index) * 40;
        label.y = Math.max(previous + 40, Math.min(label.anchor.y + 10, lastY));
        previous = label.y;
      });
    }
    return labels;
  }

  @Builder
  private ringLabel(income: boolean, label: CategoryRingLabel) {
    Polyline({ width: this.ringChartWidth, height: RING_CHART_HEIGHT })
      .points([[label.anchor.x, label.anchor.y],
        [label.right ? label.x - 6 : label.x + label.width + 6, label.anchor.y],
        [label.right ? label.x : label.x + label.width, label.y],
        [label.right ? label.x + label.width : label.x, label.y]])
      .fill(Color.Transparent).stroke(label.slice.color.label).strokeWidth(1)
      .position({ x: 0, y: 0 }).hitTestBehavior(HitTestMode.None)
    // @SuppressWarnings compatibility
    Circle().width(4).height(4).fill(label.slice.color.label)
      .position({ x: label.anchor.x - 2, y: label.anchor.y - 2 }).hitTestBehavior(HitTestMode.None)
    Column({ space: 1 }) {
      Text(label.slice.name).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
        .width('100%').maxLines(1).minFontSize('9fp').maxFontSize('11fp')
        .textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(label.right ? TextAlign.End : TextAlign.Start)
      Text(this.percent(label.slice.share)).fontSize('13fp').fontFamily('XiaoQiaoDINMedium')
        .fontColor(label.slice.color.label)
        .width('100%').maxLines(1).minFontSize('9fp').maxFontSize('13fp')
        .textAlign(label.right ? TextAlign.End : TextAlign.Start)
    }.width(label.width).height(34).justifyContent(FlexAlign.End)
      .position({ x: label.x, y: label.y - 36 })
      .accessibilityText(label.slice.name + ' ' + this.percent(label.slice.share) + I18nText.get($r('app.string.stat_25')))
      .onClick(() => { this.selectRingSlice(income, label.slice); })
  }

  @Builder
  private categoryRing(income: boolean) {
    Column({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        Stack() {
          // @SuppressWarnings compatibility
          Circle().width(102).height(102).fill(Color.Transparent)
            .stroke($r('app.color.xq_comp_background_tertiary')).strokeWidth(18).hitTestBehavior(HitTestMode.None)
          ForEach(this.ringSlices(income), (slice: CategoryRingSlice) => {
            Path().commands(this.ringPath(slice, income)).width(RING_SIZE).height(RING_SIZE)
              .fill(slice.color.fill).strokeWidth(0).hitTestBehavior(HitTestMode.None)
              .accessibilityText(slice.name + ' ' + this.percent(slice.share))
          }, (slice: CategoryRingSlice) => `${slice.key}:${slice.amountMinor}:${slice.startAngle}:${slice.sweepAngle}:` +
            `${slice.color.fill.id}:${this.selectedRingKey(income) === slice.key}`)
          Column({ space: 4 }) {
            if (this.selectedRingKey(income).length > 0) {
              Text(this.selectedRingSlice(income)?.name || '').fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Center)
            } else {
              Text(this.rankedCategories(income).some((category: StatisticsCategory) => BigInt(category.amountMinor) < BigInt(0)) ?
                $r('app.string.stat_22') : income ? $r('app.string.stat_23') : $r('app.string.stat_24'))
                .fontSize('10fp').fontColor($r('app.color.xq_font_secondary')).textAlign(TextAlign.Center)
            }
            Text(this.selectedRingKey(income).length > 0 ?
              currencyDefinition(this.currencyId).symbol + this.amount(this.selectedRingSlice(income)?.amountMinor || '0') :
              this.amount(this.ringTotal(income).toString())).fontSize('14fp').fontFamily('XiaoQiaoDINMedium')
              .fontColor($r('app.color.xq_font_primary')).maxLines(1).minFontSize('10fp').maxFontSize('14fp')
              .textAlign(TextAlign.Center)
          }.width(76).hitTestBehavior(HitTestMode.None)
        }.width(RING_SIZE).height(RING_SIZE).flexShrink(0)
          .onClick((event: ClickEvent) => { this.clickRing(income, event.x, event.y); })
          .priorityGesture(PanGesture({ direction: PanDirection.All, distance: 4 })
            .onActionStart((event: GestureEvent) => { this.dragRing(income, event); })
            .onActionUpdate((event: GestureEvent) => { this.dragRing(income, event); })
            .onActionEnd((event: GestureEvent) => { this.dragRing(income, event); }))
        ForEach(this.ringLabels(income), (label: CategoryRingLabel) => {
          this.ringLabel(income, label)
        }, (label: CategoryRingLabel) => `${label.slice.key}:${label.slice.name}:${label.slice.amountMinor}:` +
          `${label.slice.share}:${label.slice.color.label.id}:${label.anchor.x}:${label.anchor.y}:` +
          `${label.x}:${label.y}:${label.width}`)
      }.width('100%').height(RING_CHART_HEIGHT)
        .onAreaChange((_oldArea: Area, area: Area) => {
          const width = Number(area.width);
          if (width > 0 && width !== this.ringChartWidth) { this.ringChartWidth = width; }
        })
      if (this.ringTotal(income) <= BigInt(0)) {
        Text($r('app.string.stat_26')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      }
      if (this.rankedCategories(income).some((category: StatisticsCategory) => BigInt(category.amountMinor) < BigInt(0))) {
        Text($r('app.string.stat_27')).fontSize('11fp')
          .fontColor($r('app.color.xq_font_tertiary')).width('100%')
      }
    }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id(income ? 'statistics-income-category-ring' : 'statistics-expense-category-ring')
  }

  @Builder
  private categoryRanking(income: boolean) {
    Column({ space: 10 }) {
      Row() {
        Text(income ? $r('app.string.stat_28') : $r('app.string.stat_29')).fontSize('18fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary'))
        Blank()
        Text($r('app.string.stat_30')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        if (this.rankedCategories(income).length > 5) {
          Button((income ? this.showAllIncomeCategories : this.showAllCategories) ? $r('app.string.stat_31') : $r('app.string.stat_32'), { type: ButtonType.Capsule })
            .height(28).padding({ left: 8, right: 8 }).fontSize('12fp')
            .fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent)
            .id(income ? 'statistics-income-category-toggle' : 'statistics-category-toggle')
            .onClick(() => {
              if (income) { this.showAllIncomeCategories = !this.showAllIncomeCategories; }
              else { this.showAllCategories = !this.showAllCategories; }
            })
        }
      }.width('100%').padding({ left: 8, right: 8 })
      if (this.rankedCategories(income).length === 0) {
        Text(income ? $r('app.string.stat_33') : $r('app.string.stat_34')).fontSize('14fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8, top: 20, bottom: 20 })
      } else {
        this.categoryRing(income)
        ForEach((income ? this.showAllIncomeCategories : this.showAllCategories) ? this.rankedCategories(income) :
          this.rankedCategories(income).slice(0, 5), (category: StatisticsCategory) => {
          this.categoryRow(category, income ? 'income' : 'expense')
        }, (category: StatisticsCategory) => category.key + ':' + category.name + ':' + category.iconKey + ':' +
          category.amountMinor + ':' + category.share + ':' + this.transactionColorSelection)
      }
    }.width('100%').id(income ? 'statistics-income-category-ranking' : 'statistics-category-ranking')
  }

  @Builder
  private budgetRow(category: StatisticsBudgetCategory) {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Row() {
          Text(category.name).fontSize('14fp').fontWeight(FontWeight.Regular).height(32)
            .fontColor(spendingNatureText(category.colorKey)).backgroundColor(spendingNatureBackground(category.colorKey))
            .padding({ left: 12, right: 12 }).borderRadius(16).maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '100%' })
        }.layoutWeight(1)
        Text(currencyDefinition(this.currencyId).symbol + this.amount(category.amountMinor)).fontSize('16fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor($r('app.color.xq_font_primary')).maxLines(1).minFontSize('12fp').maxFontSize('16fp')
          .constraintSize({ maxWidth: '45%' })
      }.width('100%').alignItems(VerticalAlign.Center)
      Row({ space: 12 }) {
        Progress({ value: Math.max(0, Math.min(100, category.share)), total: 100, type: ProgressType.Linear })
          .layoutWeight(1).height(4).color(spendingNatureText(category.colorKey))
          .backgroundColor($r('app.color.xq_comp_background_tertiary'))
        Text(this.percent(category.share)).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      }.width('100%').alignItems(VerticalAlign.Center)
    }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('statistics-budget-' + category.key)
  }

  @Builder
  private budgetRanking() {
    if ((this.statistics?.budgetCategories || []).length > 0) {
      Column({ space: 10 }) {
        Row() {
          Text($r('app.string.stat_35')).fontSize('18fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary'))
          Blank()
          Text($r('app.string.stat_36')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        }.width('100%').padding({ left: 8, right: 8 })
        ForEach((this.statistics?.budgetCategories || []).slice(0, 5), (category: StatisticsBudgetCategory) => {
          this.budgetRow(category)
        }, (category: StatisticsBudgetCategory) => category.key + ':' + category.name + ':' + category.colorKey + ':' +
          category.amountMinor + ':' + category.share + ':' + this.transactionColorSelection)
      }.width('100%').id('statistics-budget-ranking')
    }
  }

  @Builder
  private tagRow(tag: StatisticsTagCategory, kind: StatisticsKind) {
    Row({ space: 12 }) {
      // @SuppressWarnings compatibility
      Circle().width(8).height(8).fill(tagTextColor(tag.colorKey)).flexShrink(0)
      Column({ space: 4 }) {
        Text('#' + tag.name).fontSize('16fp')
          .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(I18nText.get(kind === 'income' ? $r('app.string.stat_37') : $r('app.string.stat_38')) + I18nText.format($r('app.string.stat_entry_count'), tag.entryCount)).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Text(currencyDefinition(this.currencyId).symbol + this.amount(tag.amountMinor)).fontSize('16fp').fontFamily('XiaoQiaoDINMedium')
        .fontColor($r('app.color.xq_font_primary')).maxLines(1).minFontSize('12fp').maxFontSize('16fp').constraintSize({ maxWidth: '40%' })
      Image($r('app.media.lucide_chevron_right1')).width(16).height(16).draggable(false)
        .fillColor($r('app.color.xq_icon_tertiary'))
    }.padding({ left: 16, right: 16, top: 12, bottom: 12 }).constraintSize({ minHeight: 64 })
      .width('100%').alignItems(VerticalAlign.Center)
      .id('statistics-tag-' + (kind === 'income' ? 'income-' : '') + tag.key).onClick(() => { this.openTagEntries(tag, kind); })
  }

  @Builder
  private tagRanking() {
    if (this.rankedTags().length > 0) {
      Column({ space: 10 }) {
        Row() {
          Text($r('app.string.stat_39')).fontSize('18fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary'))
          Blank()
          Text($r('app.string.stat_40')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        }.width('100%').padding({ left: 8, right: 8 })
        Column() {
          ForEach(this.rankedTags().slice(0, 5), (item: TagRankingItem, index: number) => {
            this.tagRow(item.tag, item.kind)
            if (index < Math.min(5, this.rankedTags().length) - 1) {
              Divider().color($r('app.color.xq_comp_divider')).margin({ left: 36, right: 16 })
            }
          }, (item: TagRankingItem) => JSON.stringify([item.kind, item.tag.key, item.tag.name, item.tag.colorKey,
            item.tag.amountMinor, item.tag.entryCount, this.transactionColorSelection]))
        }.width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
      }.width('100%').id('statistics-tag-ranking')
    }
  }

  @Builder
  private customSheet() {
    HdsNavigation() {
      Scroll(this.customSheetScroller) {
        Column({ space: 18 }) {
          Text($r('app.string.stat_42')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          DateRangeFields({
            startLabel: I18nText.get($r('app.string.bill_4')),
            endLabel: I18nText.get($r('app.string.bill_5')),
            startText: this.customStart,
            endText: this.customEnd,
            startFieldId: 'statistics-custom-start',
            endFieldId: 'statistics-custom-end',
            onPickStart: () => { this.pickCustomDate(true); },
            onPickEnd: () => { this.pickCustomDate(false); }
          })
          if (this.customError.length > 0) {
            Text(this.customError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          }
          Row({ space: 12 }) {
            Button($r('app.string.calib_9'), { type: ButtonType.Capsule }).layoutWeight(1).height(48)
              .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
              .onClick(() => { this.showSheet = false; })
            Button($r('app.string.stat_43'), { type: ButtonType.Capsule }).layoutWeight(1).height(48)
              .fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).id('statistics-custom-apply')
              .onClick(() => { this.applyCustomRange(); })
          }.width('100%')
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.stat_41') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showSheet = false; }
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
      .bindToScrollable([this.customSheetScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .onSizeChange(() => { this.measureBottomInset(); })
  }

  @Builder
  private entryRow(entry: StatisticsEntry) {
    Row({ space: 12 }) {
      Stack() {
        if (entry.categoryKey === 'transfer_fee') {
          CategoryIconBadge({ icon: transferPurposeIcon(entry.iconKey), badgeSize: 40, glyphSize: 26 })
        } else {
          CategoryIconBadge({ icon: categoryIcon(entry.iconKey, this.kind === 1), badgeSize: 40, glyphSize: 26 })
        }
      }.width(40).height(40)
      Column({ space: 4 }) {
        Text(entry.title).fontSize('16fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(entry.date + ' · ' + entry.categoryName).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).maxLines(1)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Text(currencyDefinition(this.currencyId).symbol + this.amount(entry.amountMinor)).fontSize('16fp').fontFamily('XiaoQiaoDINMedium')
        .fontColor(this.transactionColor(this.kind === 1 ? 'income' : 'expense'))
        .maxLines(1).minFontSize('12fp').maxFontSize('16fp')
      Image($r('app.media.lucide_chevron_right1')).width(16).height(16).draggable(false)
        .fillColor($r('app.color.xq_icon_tertiary'))
    }.padding({ top: 12, bottom: 12, left: 4, right: 4 }).width('100%')
      .id('statistics-entry-' + entry.id).onClick(() => {
        this.showSheet = false;
        this.onOpenEntry(entry.transactionId || entry.id);
      })
  }

  @Builder
  private entriesSheetSummary() {
    Column({ space: 8 }) {
      Row() {
        Text(this.periodTitle() + ' · ' + I18nText.get(this.kind === 1 ? $r('app.string.bill_30') : $r('app.string.bill_29')))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).id('statistics-entries-subtitle').layoutWeight(1)
        Text(currencyDefinition(this.currencyId).symbol + this.amount(this.selectedSheetAmount)).fontSize('18fp')
          .fontFamily('XiaoQiaoDINMedium').fontColor(this.transactionColor(this.kind === 1 ? 'income' : 'expense'))
      }.width('100%')
      Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
    }.width('100%').height(44).padding({ left: 16, right: 16 }).justifyContent(FlexAlign.Center)
  }

  @Builder
  private entriesSheet() {
    HdsNavigation() {
      List({ scroller: this.entriesSheetScroller }) {
        if (this.entriesLoading) {
          ListItem() {
            LedgerLoadingSkeleton({ label: $r('app.string.stat_45') })
          }
        } else if (this.entriesError.length > 0) {
          ListItem() {
            Column({ space: 8 }) {
              Text(this.entriesError).fontSize('14fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 })
              Button($r('app.string.map_4'), { type: ButtonType.Capsule }).height(40).fontSize('14fp').fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
                .onClick(() => { this.loadEntries(); })
            }.width('100%')
          }
        } else if (this.entries.length === 0) {
          ListItem() {
            Text($r('app.string.stat_46')).fontSize('14fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%').textAlign(TextAlign.Center).padding(24)
          }
        } else {
          ForEach(this.entries, (entry: StatisticsEntry) => {
            ListItem() { this.entryRow(entry) }
          }, (entry: StatisticsEntry) => entry.id + ':' + (entry.transactionId || '') + ':' + entry.title + ':' +
            entry.categoryKey + ':' + entry.categoryName + ':' + entry.iconKey + ':' + entry.date + ':' +
            entry.amountMinor + ':' + this.transactionColorSelection)
        }
      }.width('100%').height('100%').padding({ left: 16, right: 16 })
        .clip(false).cachedCount(3, true).contentStartOffset(12).contentEndOffset(this.bottomInset)
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).id('statistics-entries-sheet')
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: this.selectedSheetTitle || $r('app.string.stat_44') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showSheet = false; }
              }
            }]
          },
          bottomBuilder: { builder: (): void => { this.entriesSheetSummary(); }, height: 44 },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.entriesSheetScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  @Builder
  private sheetContent() {
    if (this.sheetMode === 0) { this.customSheet() } else { this.entriesSheet() }
  }

  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('StatisticsPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }

  private sheetOptions(): SheetOptions {
    const options: SheetOptions = { height: this.sheetMode === 0 ? 360 : 620, showClose: false,
      onAppear: () => { this.measureBottomInset(); },
      onDisappear: () => {
        if (this.rangeSelection[0] !== this.range) { this.rangeSelection = [this.range]; }
      } };
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  @Builder
  private content() {
    Scroll(this.scroller) {
      Column({ space: 16 }) {
        if (this.error.length > 0) {
          Column({ space: 12 }) {
            Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_warning'))
            Button($r('app.string.adjhist_8'), { type: ButtonType.Capsule })
              .height(40).fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
              .enabled(!this.loading).onClick(() => { this.load(); }).id('statistics-retry')
          }.width('100%').padding(24)
        }
        if (this.statistics !== undefined) {
          this.trendCard()
          this.lineTrendCard(false)
          this.lineTrendCard(true)
          this.categoryRanking(false)
          this.categoryRanking(true)
          this.tagRanking()
          this.budgetRanking()
          Text($r('app.string.stat_48'))
            .fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).lineHeight('18fp')
            .width('100%').padding({ left: 8, right: 8 })
        }
      }.width('100%').constraintSize({ maxWidth: 720 })
        .padding({ left: 16, right: 16, top: 8, bottom: 128 })
    }.id('statistics-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  build() {
    HdsNavigation() {
      Stack({ alignContent: Alignment.Top }) {
        Column() {
          Column() { this.content() }.width('100%').height('100%')
            .opacity(this.switchReveal)
            .translate({ x: (1 - this.switchReveal) * 28 * this.switchDirection })
        }.width('100%').height('100%')
          .translate({ x: this.periodPageX(0) })
        if (this.periodDirection !== 0) {
          Column() {
            Column() { LedgerLoadingSkeleton({ variant: 'charts', label: $r('app.string.stat_47') }) }
              .width('100%').constraintSize({ maxWidth: 720 }).padding({ left: 16, right: 16, top: 8 })
          }.width('100%').accessibilityLevel('no-hide-descendants').hitTestBehavior(HitTestMode.None)
            .translate({ x: this.periodPageX(this.periodDirection) })
        }
      }.width('100%').height('100%').clip(this.periodDirection !== 0)
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI).hideBackButton(true)
      .dynamicHideTitleBar({ hideTitleArea: false, hideBottomBuilder: false, hideStatusBar: false })
      .titleBar({ enableComponentSafeArea: true, avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.stat_49') }, stackBuilder: (): void => { this.rangeAction(); },
          bottomBuilder: { builder: (): void => { this.fixedPeriodNavigator(); }, height: 56 },
          divider: { showType: DividerShowType.OFF } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(),
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() },
        { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showSheet, this.sheetContent(), this.sheetOptions())
      .id('statistics-page')
  }
}
