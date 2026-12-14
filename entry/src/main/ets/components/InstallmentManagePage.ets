import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { Money } from '../core/money/Money';
import { currencyUnit } from '../core/money/Currencies';
import { ManagementListAmount, ManagementListEmpty, ManagementListError, MANAGEMENT_ROW_INSET,
  MANAGEMENT_ROW_VERTICAL_INSET, MANAGEMENT_ROW_MIN_HEIGHT, MANAGEMENT_ROW_COLUMN_GAP, MANAGEMENT_ROW_LINE_GAP,
  MANAGEMENT_CARD_RADIUS, MANAGEMENT_CAPTION_INSET, MANAGEMENT_METADATA_SIZE } from './ManagementListStyle';
import { InstallmentAccountPlanView, InstallmentPlanState, InstallmentPlanView } from '../domain/model/InstallmentPlan';

interface InstallmentRowModel {
  planId: string;
  accountId: string;
  currencyId: string;
  principalMinor: string;
  remainingMinor: string;
  paidPeriodCount: number;
  periodCount: number;
  nextDueLocalDate: string;
  planState: InstallmentPlanState;
  bookName: string;
}

/** 分期计划列表：book 模式为「我的 → 分期计划」；account 模式为信用账户的跨账本计划。 */
@Component
export struct InstallmentManagePage {
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop @Watch('reload') refreshToken: number = 0;
  /** 'book' 当前账本全部计划；'account' 某信用账户跨账本计划。 */
  mode: string = 'book';
  accountId: string = '';
  accountName: string = '';
  bookName: string = '';
  onClose: () => void = () => {};
  onOpenPlan: (planId: string) => void = () => {};
  @State private plans: InstallmentRowModel[] = [];
  @State private loading: boolean = true;
  @State private error: string = '';
  private request: number = 0;
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.reload(); }
  aboutToDisappear(): void { this.request++; }

  private isAccountMode(): boolean { return this.mode === 'account'; }

  private async reload(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined) { this.loading = false; return; }
    const request = ++this.request;
    this.loading = true;
    this.error = '';
    try {
      let rows: InstallmentRowModel[] = [];
      if (this.isAccountMode()) {
        const plans = await workspace.installmentPlansForAccount(this.accountId);
        for (const plan of plans) {
          rows.push(this.rowFromAccountPlan(plan));
        }
      } else {
        const plans = await workspace.installmentPlans();
        for (const plan of plans) {
          rows.push(this.rowFromPlan(plan));
        }
      }
      if (request === this.request) { this.plans = rows; }
    } catch (error) {
      Diag.error('InstallmentManagePage.reload', error as Error);
      if (request === this.request) { this.error = I18nText.get($r('app.string.installment_load_error')); }
    } finally {
      if (request === this.request) { this.loading = false; }
    }
  }

  private rowFromPlan(plan: InstallmentPlanView): InstallmentRowModel {
    return { planId: plan.id, accountId: plan.accountId, currencyId: plan.currencyId,
      principalMinor: plan.principalMinor, remainingMinor: plan.remainingMinor,
      paidPeriodCount: plan.paidPeriodCount, periodCount: plan.periodCount,
      nextDueLocalDate: plan.nextDueLocalDate, planState: plan.planState, bookName: '' };
  }

  private rowFromAccountPlan(plan: InstallmentAccountPlanView): InstallmentRowModel {
    return { planId: plan.id, accountId: plan.accountId, currencyId: plan.currencyId,
      principalMinor: plan.principalMinor, remainingMinor: plan.remainingMinor,
      paidPeriodCount: plan.paidPeriodCount, periodCount: plan.periodCount,
      nextDueLocalDate: plan.nextDueLocalDate, planState: plan.planState, bookName: plan.bookName };
  }

  private plansOf(state: InstallmentPlanState): InstallmentRowModel[] {
    return this.plans.filter((row: InstallmentRowModel): boolean => row.planState === state);
  }

  private amountText(row: InstallmentRowModel, minor: string): string {
    try {
      return Money.fromMinorText(minor, currencyUnit(row.currencyId)).toDecimalString();
    } catch (_) {
      return minor;
    }
  }

  private stateText(state: InstallmentPlanState): string {
    if (state === 'settled') { return I18nText.get($r('app.string.installment_section_settled')); }
    if (state === 'closed') { return I18nText.get($r('app.string.installment_section_closed')); }
    return I18nText.get($r('app.string.installment_section_active'));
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

  @Builder
  private sectionHeader(label: Resource, headerId: string) {
    Text(label).fontSize('13fp').fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.xq_font_secondary')).width('100%')
      .padding({ left: MANAGEMENT_CAPTION_INSET, right: MANAGEMENT_CAPTION_INSET }).id(headerId)
  }

  @Builder
  private emptyState() {
    ManagementListEmpty({ artwork: $r('app.media.mascot_installments_empty'), title: $r('app.string.installment_empty'),
      hint: $r('app.string.installment_empty_hint'), componentId: 'installment-manage-empty' })
  }

  @Builder
  private planRow(row: InstallmentRowModel) {
    Row({ space: MANAGEMENT_ROW_COLUMN_GAP }) {
      Column({ space: MANAGEMENT_ROW_LINE_GAP }) {
        ManagementListAmount({ currency: row.currencyId, amount: this.amountText(row, row.principalMinor) })
        Text(I18nText.format($r('app.string.installment_progress_fmt'), row.paidPeriodCount, row.periodCount))
          .fontSize(MANAGEMENT_METADATA_SIZE).fontColor($r('app.color.xq_font_secondary'))
        if (row.planState === 'active' && row.nextDueLocalDate.length > 0) {
          Text(I18nText.format($r('app.string.installment_next_due_fmt'), row.nextDueLocalDate))
            .fontSize(MANAGEMENT_METADATA_SIZE).fontColor($r('app.color.xq_font_secondary'))
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: MANAGEMENT_ROW_LINE_GAP }) {
        if (this.isAccountMode() && row.bookName.length > 0) {
          Text(row.bookName).fontSize(MANAGEMENT_METADATA_SIZE).fontColor($r('app.color.xq_font_secondary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            .constraintSize({ maxWidth: 120 })
        }
        Text(this.stateText(row.planState)).fontSize(MANAGEMENT_METADATA_SIZE)
          .fontColor(row.planState === 'active' ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_secondary'))
      }.alignItems(HorizontalAlign.End)
    }.padding({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET,
      top: MANAGEMENT_ROW_VERTICAL_INSET, bottom: MANAGEMENT_ROW_VERTICAL_INSET })
      .constraintSize({ minHeight: MANAGEMENT_ROW_MIN_HEIGHT }).width('100%')
      .alignItems(VerticalAlign.Center)
      .id('installment-plan-' + row.planId)
      .onClick(() => { this.onOpenPlan(row.planId); })
  }

  @Builder
  private planCard(state: InstallmentPlanState, cardId: string) {
    Column() {
      ForEach(this.plansOf(state), (row: InstallmentRowModel, index: number) => {
        this.planRow(row)
        if (index < this.plansOf(state).length - 1) {
          Divider().color($r('app.color.xq_comp_divider')).margin({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET })
        }
      }, (row: InstallmentRowModel) => row.planId + ':' + row.accountId + ':' + row.currencyId + ':' +
        row.principalMinor + ':' + row.remainingMinor + ':' + row.paidPeriodCount + ':' + row.periodCount + ':' +
        row.nextDueLocalDate + ':' + row.planState + ':' + row.bookName)
    }.width('100%').borderRadius(MANAGEMENT_CARD_RADIUS).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
      .id(cardId)
  }

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            if (this.isAccountMode() && this.accountName.length > 0) {
              Text(this.accountName).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').padding({ left: MANAGEMENT_CAPTION_INSET, right: MANAGEMENT_CAPTION_INSET }).id('installment-manage-account')
            } else if (this.bookName.length > 0) {
              Text(this.bookName).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').padding({ left: MANAGEMENT_CAPTION_INSET, right: MANAGEMENT_CAPTION_INSET }).id('installment-manage-book')
            }
            if (this.loading) {
              Text($r('app.string.installment_loading')).fontSize('14fp')
                .fontColor($r('app.color.xq_font_secondary')).padding(24).id('installment-manage-loading')
            } else if (this.error.length > 0 && this.plans.length === 0) {
              ManagementListError({ message: this.error, label: $r('app.string.installment_retry'), retryId: 'installment-manage-retry',
                onRetry: () => { this.reload(); } })
            } else if (this.plans.length === 0) {
              this.emptyState()
            } else {
              if (this.plansOf('active').length > 0) {
                Column({ space: MANAGEMENT_CAPTION_INSET }) {
                  this.sectionHeader($r('app.string.installment_section_active'), 'installment-section-active')
                  this.planCard('active', 'installment-card-active')
                }.width('100%')
              }
              if (this.plansOf('settled').length > 0) {
                Column({ space: MANAGEMENT_CAPTION_INSET }) {
                  this.sectionHeader($r('app.string.installment_section_settled'), 'installment-section-settled')
                  this.planCard('settled', 'installment-card-settled')
                }.width('100%')
              }
              if (this.plansOf('closed').length > 0) {
                Column({ space: MANAGEMENT_CAPTION_INSET }) {
                  this.sectionHeader($r('app.string.installment_section_closed'), 'installment-section-closed')
                  this.planCard('closed', 'installment-card-closed')
                }.width('100%')
              }
            }
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
        }.id('installment-manage-scroll').width('100%').layoutWeight(1).align(Alignment.Top)
          .scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .contentEndOffset(16)
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.installment_title') }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'installment-manage-close', action: (): void => { this.onClose(); } } },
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
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('installment-manage-page')
  }
}
