import { hdsMaterial, DividerShowType, HdsNavigation, HdsNavigationTitleMode, ScrollEffectType } from '@kit.UIDesignKit';
import { ItemRestriction, SegmentButton, SegmentButtonOptions, SegmentButtonTextItem } from '@kit.ArkUI';
import { ApiInfo } from '../utils/ApiInfo';
import { AccountProfile } from '../domain/model/AccountProfile';
import { accountTypeName } from '../domain/model/AccountTypes';
import { AccountStatementCursor, AccountStatementItem, AccountStatementPage, AccountStatementTotals } from '../domain/model/AccountStatement';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { currencyDefinition, currencyUnit } from '../core/money/Currencies';
import { Money } from '../core/money/Money';
import { currentRange, localDate, parseLocalDate, rangeTitle, StatisticsDateRange, StatisticsRange } from '../presentation/statistics/StatisticsPeriod';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { categoryIcon } from '../presentation/ledger/CategoryIcons';
import { CategoryIconBadge } from './CategoryIconBadge';
import { AccountAvatar } from './AccountAvatar';
import { LedgerSwipeActions } from './LedgerSwipeActions';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';

interface CalendarDayCell { key: string; day: number; inMonth: boolean; }

interface CalendarWeekRow { key: string; startKey: string; selected: boolean; cells: CalendarDayCell[]; }

@Component
export struct AccountDetailPage {
  workspace: LedgerWorkspace | undefined = undefined;
  @Require @Prop account: AccountProfile;
  @Prop @Watch('refresh') refreshToken: number = 0;
  onClose: () => void = () => {};
  onEdit: (account: AccountProfile) => void = () => {};
  onDelete: (account: AccountProfile) => void = () => {};
  onOpenEntry: (transactionId: string) => void = () => {};
  onEditEntry: (transactionId: string) => void = () => {};
  onDeleteEntry: (item: AccountStatementItem, label: string) => void = () => {};
  onOpenPrepaid: (projectId: string, action: string) => void = () => {};
  onOpenAdjustments: () => void = () => {};
  editable: boolean = true;
  @Prop busy: boolean = false;
  menuMaterial: SystemUiMaterial | undefined = undefined;
  @State private activeSwipeId: string = '';
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  segmentMaterial: SystemUiMaterial | undefined = undefined;
  weekStartDay: number = 1;

  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  @State private rangeMode: StatisticsRange = 'month';
  @State private range: StatisticsDateRange = currentRange('month');
  @State private items: AccountStatementItem[] = [];
  @State private totals: AccountStatementTotals = { inflowMinor: '0', outflowMinor: '0' };
  @State private loading: boolean = true;
  @State private loadingMore: boolean = false;
  @State private error: string = '';
  @State private hasMore: boolean = false;
  @State private showRangeSheet: boolean = false;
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
  @State private yearPageStart: number = new Date().getFullYear() - 4;
  @State private draftStart: string = '';
  @State private draftEnd: string = '';
  private cursor: AccountStatementCursor | undefined = undefined;
  private request: number = 0;
  private active: boolean = false;
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.active = true;
    const options: SegmentButtonOptions = SegmentButtonOptions.tab({
      buttons: [{ text: $r('app.string.bill_26') }, { text: $r('app.string.bill_9') },
        { text: $r('app.string.bill_8') }, { text: $r('app.string.bill_27') }] as ItemRestriction<SegmentButtonTextItem>,
      fontSize: '13fp', selectedFontSize: '13fp',
      fontColor: $r('app.color.xq_font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
      backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
    });
    if (ApiInfo.isLightSenseApiAvailable() && this.segmentMaterial !== undefined) {
      options.backgroundSystemMaterial = this.segmentMaterial;
    }
    this.pickerOptions = options;
    this.reload();
  }

  aboutToDisappear(): void {
    this.active = false;
    this.request++;
  }

  private refresh(): void {
    if (this.active) { this.reload(); }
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
        endDateExclusive: this.range.endDateExclusive
      }, append ? this.cursor : undefined);
      if (!this.active || request !== this.request) { return; }
      if (append) { this.items = this.items.concat(page.items); }
      else { this.items = page.items; this.totals = page.totals; }
      this.hasMore = page.hasMore;
      this.cursor = page.nextCursor;
    } catch (_) {
      if (request === this.request) { this.error = I18nText.get($r('app.string.acctdetail_17')); }
    } finally {
      if (request === this.request) { this.loading = false; this.loadingMore = false; }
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
    this.yearPageStart = this.pickerYear - 4;
    this.draftStart = this.range.startDate;
    this.draftEnd = localDate(end);
    this.showRangeSheet = true;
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
    this.pickerMode = this.modeOf(this.pickerSelection[0]);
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
    this.yearPageStart = this.pickerYear - 4;
  }

  private sheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 420, showClose: false };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) {
      options.systemMaterial = this.sheetMaterial;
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

  private yearSelected(year: number): boolean {
    return this.anchorDate().getFullYear() === year;
  }

  private pickerTitle(): string {
    return this.pickerMode === 'week' ? I18nText.monthTitle(this.pickerYear, this.pickerMonth + 1) :
      I18nText.yearTitle(this.pickerYear);
  }

  private shiftPicker(step: number): void {
    if (this.pickerMode === 'week') {
      const next = new Date(this.pickerYear, this.pickerMonth + step, 1);
      this.pickerYear = next.getFullYear();
      this.pickerMonth = next.getMonth();
      return;
    }
    this.pickerYear += step;
    if (this.pickerMode === 'year') { this.yearPageStart = this.pickerYear - 4; }
  }

  private selectWeek(startKey: string): void {
    this.rangeMode = 'week';
    this.range = currentRange('week', parseLocalDate(startKey), '', '', this.monthStartDay(), this.weekStartDay);
    this.showRangeSheet = false;
    this.load(false);
  }

  private selectMonth(month: number): void {
    this.rangeMode = 'month';
    this.range = currentRange('month', new Date(this.pickerYear, month, 1), '', '', this.monthStartDay(), this.weekStartDay);
    this.showRangeSheet = false;
    this.load(false);
  }

  private selectYear(year: number): void {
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
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_secondary') },
      onDateAccept: (date: Date) => {
        if (!this.active || !this.showRangeSheet) { return; }
        if (start) { this.draftStart = localDate(date); } else { this.draftEnd = localDate(date); }
      }
    });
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
    const parts = Money.fromMinorText(minor, currencyUnit(this.account.currencyId)).toDecimalString().split('.');
    return parts[0].replace(/\B(?=(\d{3})+(?!\d))/g, ',') + (parts.length > 1 ? '.' + parts[1] : '');
  }

  private symbol(): string { return currencyDefinition(this.account.currencyId).symbol; }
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
    if (item.kind === 'income' || item.kind === 'recovery_refund' || item.kind === 'recovery_reimbursement' || item.kind === 'prepaid_refund') {
      return 'income';
    }
    if (item.kind === 'expense' || item.kind === 'prepaid_fund') { return 'expense'; }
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
      default: return category || item.note || I18nText.get($r('app.string.seed_cat_other'));
    }
  }

  private displayIcon(item: AccountStatementItem): Resource {
    if (item.kind === 'transfer_out' || item.kind === 'transfer_in') { return $r('app.media.colorful_icon00372'); }
    if (item.kind === 'prepaid_fund' || item.kind === 'prepaid_refund') { return $r('app.media.colorful_icon00350'); }
    if (item.kind === 'adjustment_opening' || item.kind === 'adjustment_calibration') { return categoryIcon('other'); }
    return categoryIcon(item.iconKey, item.kind === 'income' || item.kind === 'recovery_refund' || item.kind === 'recovery_reimbursement');
  }

  private timeText(item: AccountStatementItem): string {
    const offset = item.kind.startsWith('adjustment_') ? -new Date(item.occurredAtMs).getTimezoneOffset() : item.offsetMinutes;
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
    return this.account.kind === 'liability' ? I18nText.get($r('app.string.acctdetail_20')) : I18nText.get($r('app.string.acctdetail_19'));
  }

  private typeText(): string {
    const type = this.account.accountType || (this.account.kind === 'liability' ? 'other_credit' : 'other_asset');
    return accountTypeName(type);
  }

  private glowColor(alpha: string = '33'): string {
    const color = this.account.brandColor;
    return /^#[0-9a-fA-F]{6}$/.test(color) ? '#' + alpha + color.substring(1) : color;
  }

  @Builder
  private bankCard() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Image($r('app.media.cards')).width(148).height(148).objectFit(ImageFit.Contain).draggable(false)
        .fillColor(this.account.brandColor).opacity(0.16).rotate({ angle: -12 })
        .margin({ top: 6 }).hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
      Column() {
        Row({ space: 12 }) {
          AccountAvatar({ iconKey: this.account.iconKey, brandColor: this.account.brandColor, iconVariant: this.account.iconVariant, diameter: 40 })
          Column({ space: 3 }) {
            Text(this.account.name).fontSize('17fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(this.typeText()).fontSize('12fp')
              .fontColor($r('app.color.xq_font_secondary')).maxLines(1)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Text(this.account.currencyId).fontSize('12fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_secondary'))
            .padding({ left: 10, right: 10, top: 4, bottom: 4 }).borderRadius(12)
            .border({ width: 1, color: $r('app.color.xq_app_divider_subtle') })
        }.width('100%')
        Column({ space: 6 }) {
          Text($r('app.string.acctdetail_4')).fontSize('12fp').letterSpacing(0.6)
            .fontColor($r('app.color.xq_font_secondary'))
          Text(this.amountText(this.account.balanceMinor)).fontSize('36fp').fontWeight(FontWeight.Bold)
            .fontFamily('XiaoQiaoDINBold').fontColor($r('app.color.xq_font_primary'))
            .maxLines(1).minFontSize('22fp').maxFontSize('36fp')
        }.width('100%').alignItems(HorizontalAlign.Start).margin({ top: 22 })
        if (this.account.note) {
          Text(this.account.note).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%').margin({ top: 8 })
        }
        Divider().color($r('app.color.xq_app_divider_subtle')).margin({ top: 18, bottom: 12 })
        Row() {
          Text(this.account.cardTail ? '•••• •••• •••• ' + this.account.cardTail : this.typeText())
            .fontSize('14fp').letterSpacing(1.2).fontColor($r('app.color.xq_font_primary'))
          Blank()
          Text(this.accountKindText()).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
        }.width('100%')
      }.width('100%').padding({ left: 20, right: 20, top: 20, bottom: 16 }).alignItems(HorizontalAlign.Start)
    }.width('100%').borderRadius(24).clip(true).backgroundColor($r('app.color.xq_app_surface_card'))
      .radialGradient({ center: ['100%', '0%'], radius: 300,
        colors: [[this.glowColor('2E'), 0], [this.glowColor('0A'), 0.6], [this.glowColor('00'), 1]] })
      .border({ width: 1, color: this.glowColor('26') })
      .shadow({ radius: 18, color: this.glowColor('1F'), offsetX: 0, offsetY: 6 })
      .margin({ bottom: 16 })
      .accessibilityText(this.account.name + ' ' + this.accountKindText() + ' ' +
        this.symbol() + this.amountText(this.account.balanceMinor))
  }

  @Builder
  private statementHeader() {
    Row({ space: 12 }) {
      Text($r('app.string.acctdetail_7')).fontSize('18fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1)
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
        .constraintSize({ maxWidth: '64%' })
        .accessibilityText(I18nText.get($r('app.string.acctdetail_22')) + ' ' + this.periodLabel())
        .onClick(() => { this.openRangeSheet(); })
    }.width('100%').padding({ left: 8, top: 4, bottom: 4 })
  }

  @Builder
  private pickerHeader() {
    Row() {
      Button({ type: ButtonType.Normal }) {
        Image($r('app.media.lucide_arrow_left1')).width(18).height(18).draggable(false)
          .fillColor($r('app.color.xq_icon_secondary'))
      }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
        .backgroundColor(Color.Transparent)
        .accessibilityText($r('app.string.bill_23'))
        .onClick(() => { this.shiftPicker(-1); })
      Text(this.pickerTitle()).fontSize('14fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Center).maxLines(1)
      Button({ type: ButtonType.Normal }) {
        Image($r('app.media.lucide_arrow_right1')).width(18).height(18).draggable(false)
          .fillColor($r('app.color.xq_icon_secondary'))
      }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
        .backgroundColor(Color.Transparent)
        .accessibilityText($r('app.string.bill_24'))
        .onClick(() => { this.shiftPicker(1); })
    }.width('100%').height(40)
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
                $r('app.color.xq_font_primary'))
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
                $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_primary'))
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
          Circle().width(6).height(6).fill(this.transactionColor('income'))
          Text($r('app.string.acctdetail_5')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        }
        Text(this.symbol() + this.amountText(this.totals.inflowMinor)).fontSize('20fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor(this.transactionColor('income')).maxLines(1).minFontSize('14fp').maxFontSize('20fp')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Divider().vertical(true).height(40).color($r('app.color.xq_app_divider_subtle'))
      Column({ space: 6 }) {
        Row({ space: 6 }) {
          Circle().width(6).height(6).fill(this.transactionColor('expense'))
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
      Column({ space: 4 }) {
        Text(this.displayTitle(item)).fontSize('15fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.subtitle(item)).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
          .width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: 4 }) {
        Text(this.signedAmount(item)).fontSize('16fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor(this.transactionColor(this.itemColor(item))).maxLines(1)
        Text(I18nText.get($r('app.string.acctdetail_21')) + ' ' + this.balanceText(item.balanceAfterMinor))
          .fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).maxLines(1)
      }.alignItems(HorizontalAlign.End).constraintSize({ maxWidth: '46%' })
    }.width('100%').padding(16).borderRadius(16)
      .backgroundColor($r('app.color.xq_comp_common_contrary'))
      .onClick(() => {
        if (item.transactionId) { this.onOpenEntry(item.transactionId); return; }
        if (item.kind === 'prepaid_fund' || item.kind === 'prepaid_refund') { this.onOpenPrepaid(item.projectId, 'view'); return; }
        if (item.kind === 'adjustment_opening' || item.kind === 'adjustment_calibration') { this.onOpenAdjustments(); }
      })
  }

  @Builder
  private dayHeader(date: string) {
    Row({ space: 8 }) {
      Text(date.replace(/-/g, '/')).fontSize('13fp').fontWeight(FontWeight.Medium)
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
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        SegmentButton({ options: this.pickerOptions, selectedIndexes: $pickerSelection })
          .layoutWeight(1)
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.lucide_x1')).width(16).height(16).draggable(false)
            .fillColor($r('app.color.xq_icon_primary'))
        }.width(34).height(34).padding(0)
          .backgroundColor($r('app.color.xq_app_surface_card'))
          .accessibilityText($r('app.string.editor_96'))
          .onClick(() => { this.showRangeSheet = false; })
      }.width('100%').height(44)
      if (this.pickerMode === 'custom') {
        Column({ space: 16 }) {
          Column({ space: 8 }) {
            Text($r('app.string.bill_4')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            Button({ type: ButtonType.Normal }) {
              Row() {
                Text(this.draftStart).fontSize('15fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
                  .textAlign(TextAlign.Start)
                Image($r('app.media.lucide_chevron_right1')).width(16).height(16).draggable(false)
                  .fillColor($r('app.color.xq_icon_secondary'))
              }.width('100%').padding({ left: 14, right: 14 })
            }.width('100%').height(48).borderRadius(12)
              .backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
              .onClick(() => { this.pickRangeDate(true); })
          }.width('100%').alignItems(HorizontalAlign.Start)
          Column({ space: 8 }) {
            Text($r('app.string.bill_5')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            Button({ type: ButtonType.Normal }) {
              Row() {
                Text(this.draftEnd).fontSize('15fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
                  .textAlign(TextAlign.Start)
                Image($r('app.media.lucide_chevron_right1')).width(16).height(16).draggable(false)
                  .fillColor($r('app.color.xq_icon_secondary'))
              }.width('100%').padding({ left: 14, right: 14 })
            }.width('100%').height(48).borderRadius(12)
              .backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
              .onClick(() => { this.pickRangeDate(false); })
          }.width('100%').alignItems(HorizontalAlign.Start)
        }.width('100%').padding(12).borderRadius(20).backgroundColor($r('app.color.xq_exchange_form_panel_background'))
        Button($r('app.string.bill_6'), { type: ButtonType.Capsule }).width('100%').height(44)
          .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
          .onClick(() => { this.applyCustom(); })
      } else {
        this.pickerHeader()
        if (this.pickerMode === 'week') {
          this.weekdayRow()
          this.weekGrid()
        } else if (this.pickerMode === 'month') {
          this.monthGrid()
        } else {
          this.yearGrid()
        }
      }
    }.width('100%').padding({ left: 16, right: 16, top: 12 }).alignItems(HorizontalAlign.Start)
  }

  build() {
    HdsNavigation() {
      List({ scroller: this.scroller }) {
        ListItem() { this.bankCard() }
        ListItem() {
          Column({ space: 12 }) {
            this.statementHeader()
            this.totalsCard()
          }.width('100%').margin({ bottom: 16 })
        }
        if (this.loading) {
          ListItem() {
            Row({ space: 8 }) {
              LoadingProgress().width(20).height(20).color($r('app.color.xq_brand'))
              Text($r('app.string.bill_38')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
            }.width('100%').justifyContent(FlexAlign.Center).padding(32)
          }
        } else if (this.error && this.items.length === 0) {
          ListItem() {
            Column({ space: 12 }) {
              Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              Button($r('app.string.acctdetail_18'), { type: ButtonType.Capsule }).height(40).padding({ left: 20, right: 20 })
                .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
                .onClick(() => { this.load(false); })
            }.width('100%').alignItems(HorizontalAlign.Center).padding(32)
          }
        } else if (this.items.length === 0) {
          ListItem() {
            Column({ space: 10 }) {
              Image($r('app.media.lucide_clipboard_list1')).width(36).height(36).draggable(false)
                .fillColor($r('app.color.xq_icon_tertiary'))
              Text($r('app.string.acctdetail_8')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            }.width('100%').alignItems(HorizontalAlign.Center).padding({ top: 36, bottom: 36 })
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
                        onPrepaidAction: (action: string) => { this.onOpenPrepaid(item.projectId, action); },
                        content: () => { this.entryRow(item); } }).width('100%')
                    } else if (item.transactionId.length > 0) {
                      LedgerSwipeActions({ entryId: item.id, activeId: $activeSwipeId, busy: this.busy,
                        editable: this.editable, menuMaterial: this.menuMaterial,
                        onEdit: () => { this.onEditEntry(item.transactionId); },
                        onDelete: () => { this.onDeleteEntry(item, this.displayTitle(item)); },
                        content: () => { this.entryRow(item); } }).width('100%')
                    } else {
                      LedgerSwipeActions({ entryId: item.id, activeId: $activeSwipeId, busy: this.busy,
                        viewOnly: true, menuMaterial: this.menuMaterial,
                        onView: () => { this.onOpenAdjustments(); },
                        content: () => { this.entryRow(item); } }).width('100%')
                    }
                  }, (item: AccountStatementItem) => item.id)
                }.width('100%')
              }
            }
          }, (date: string) => date)
          if (this.loadingMore) {
            ListItem() {
              Row({ space: 8 }) {
                LoadingProgress().width(16).height(16).color($r('app.color.xq_brand'))
                Text($r('app.string.bill_38')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
              }.width('100%').justifyContent(FlexAlign.Center).padding(24)
            }
          } else if (this.error) {
            ListItem() {
              Button($r('app.string.acctdetail_18'), { type: ButtonType.Capsule }).height(40).padding({ left: 20, right: 20 })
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
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).contentEndOffset(24).sticky(StickyStyle.Header)
        .onReachEnd(() => { if (this.hasMore && !this.loading && !this.loadingMore) { this.load(true); } })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .dynamicHideTitleBar({ hideTitleArea: false, hideBottomBuilder: false, hideStatusBar: false })
      .titleBar({ enableComponentSafeArea: true,
        content: { title: { mainTitle: $r('app.string.acctdetail_1') },
          divider: { showType: DividerShowType.OFF },
          backIcon: { action: () => { this.onClose(); } },
          menu: { maxCount: 2, value: [
            { content: { icon: $r('app.media.lucide_pencil1'), label: $r('app.string.acctdetail_2'),
              componentId: 'account-detail-edit', action: () => { this.onEdit(this.account); } } },
            { content: { icon: $r('app.media.lucide_trash1'), label: $r('app.string.acctdetail_3'),
              componentId: 'account-detail-delete', action: () => { this.onDelete(this.account); } } }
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
      .bindSheet($$this.showRangeSheet, this.periodSheet(), this.sheetOptions())
      .id('account-detail-page')
  }
}
