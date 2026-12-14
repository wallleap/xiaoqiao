import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { util } from '@kit.ArkTS';
import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { InstallmentAllocationEntry } from '../data/rdb/RdbInstallmentPlans';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { Money } from '../core/money/Money';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { currencyUnit } from '../core/money/Currencies';
import { MoneyAmountField } from './MoneyAmountField';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { InstallmentAllocationView, InstallmentPeriodView, InstallmentPlanView,
  InstallmentRepaymentCandidate, InstallmentSettlementPreview, installmentErrorText } from '../domain/model/InstallmentPlan';

/** 分期详情：期次与待还、关联信用卡还款、提前结清与分配历史。 */
@Component
export struct InstallmentDetailPage {
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop @Watch('refreshTokenChanged') refreshToken: number = 0;
  planId: string = '';
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  onClose: () => void = () => {};
  onOpenEntry: (id: string) => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private plan: InstallmentPlanView | undefined = undefined;
  @State private periods: InstallmentPeriodView[] = [];
  @State private allocations: InstallmentAllocationView[] = [];
  @State private loading: boolean = true;
  @State private loadError: string = '';
  @State private working: boolean = false;
  @State private showLinkSheet: boolean = false;
  @State private settling: boolean = false;
  @State private settlementPreview: InstallmentSettlementPreview | undefined = undefined;
  @State private candidates: InstallmentRepaymentCandidate[] = [];
  @State private candidatesLoading: boolean = false;
  @State private linkPeriodId: string = '';
  @State private linkRemainingMinor: string = '0';
  @State private selectedRepayment: InstallmentRepaymentCandidate | undefined = undefined;
  @State private linkAmountText: string = '';
  @State private linkError: string = '';
  @State private linking: boolean = false;
  @State private linkBottomInset: number = 0;
  private request: number = 0;
  private candidateRequest: number = 0;
  private refreshing: boolean = false;
  private refreshPending: boolean = false;
  private promptOpen: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  private readonly linkScroller: Scroller = new Scroller();
  private readonly linkAmountController: TextInputController = new TextInputController();

  aboutToAppear(): void { this.load(); this.onRegisterBack((): boolean => this.attemptClose()); }
  aboutToDisappear(): void { this.request++; this.candidateRequest++; }

  /** 操作中拦截系统返回；正常时关闭页面并告知已消费。 */
  private attemptClose(): boolean {
    if (this.working || this.linking) { return true; }
    if (this.showLinkSheet) { this.showLinkSheet = false; return true; }
    this.onClose();
    return true;
  }

  private async load(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.planId.length === 0) { this.loading = false; return; }
    const request = ++this.request;
    this.loading = true;
    this.loadError = '';
    try {
      const plan = await workspace.installmentPlanById(this.planId);
      if (plan === null) { throw new Error('INSTALLMENT_PLAN_NOT_FOUND'); }
      const periods = await workspace.installmentPeriods(this.planId);
      const allocations = await workspace.installmentPlanAllocations(this.planId);
      if (request === this.request) {
        this.plan = plan;
        this.periods = periods;
        this.allocations = allocations;
      }
    } catch (error) {
      Diag.error('InstallmentDetailPage.load', error as Error);
      if (request === this.request) {
        const code = (error as Error).message;
        this.loadError = code === 'LEDGER_BOOK_CHANGED' ?
          I18nText.get($r('app.string.installment_switch_book_hint')) : installmentErrorText(code);
      }
    } finally {
      if (request === this.request) { this.loading = false; }
    }
  }

  private planCurrency(): CurrencyUnit {
    const plan = this.plan;
    const id = plan !== undefined ? plan.currencyId : 'CNY';
    try {
      return currencyUnit(id);
    } catch (_) {
      return new CurrencyUnit(id, id, 2);
    }
  }

  private amountText(minor: string): string {
    try {
      return Money.fromMinorText(minor, this.planCurrency()).toDecimalString();
    } catch (_) {
      return minor;
    }
  }

  private stateText(): string {
    const state = this.plan?.planState || 'active';
    if (state === 'settled') { return I18nText.get($r('app.string.installment_section_settled')); }
    if (state === 'closed') { return I18nText.get($r('app.string.installment_section_closed')); }
    return I18nText.get($r('app.string.installment_section_active'));
  }

  private msToYmd(ms: number): string {
    const date = new Date(ms);
    const year = date.getFullYear();
    const month = date.getMonth() + 1;
    const day = date.getDate();
    return (year < 10 ? '000' : year < 100 ? '00' : year < 1000 ? '0' : '') + year +
      '-' + (month < 10 ? '0' : '') + month + '-' + (day < 10 ? '0' : '') + day;
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: message });
    } catch (error) {
      Diag.error('InstallmentDetailPage.toast', error);
    }
  }

  private openLinkSheet(period: InstallmentPeriodView): void {
    if (this.working) { return; }
    this.settling = false;
    this.settlementPreview = undefined;
    this.linkPeriodId = period.periodId;
    this.linkRemainingMinor = period.remainingMinor;
    this.selectedRepayment = undefined;
    this.linkAmountText = '';
    this.linkError = '';
    this.showLinkSheet = true;
    this.loadCandidates();
  }

  private async loadCandidates(): Promise<void> {
    const workspace = this.workspace;
    const plan = this.plan;
    if (workspace === undefined || plan === undefined) { return; }
    const request = ++this.candidateRequest;
    this.candidatesLoading = true;
    this.candidates = [];
    try {
      const candidates = await workspace.installmentRepaymentCandidates(plan.accountId);
      if (request === this.candidateRequest) {
        this.candidates = this.settling ? candidates.filter((candidate: InstallmentRepaymentCandidate): boolean =>
          BigInt(candidate.remainingMinor) >= BigInt(this.linkRemainingMinor)) : candidates;
      }
    } catch (error) {
      Diag.error('InstallmentDetailPage.loadCandidates', error as Error);
      if (request === this.candidateRequest) { this.linkError = installmentErrorText((error as Error).message); }
    } finally {
      if (request === this.candidateRequest) { this.candidatesLoading = false; }
    }
  }

  private refreshTokenChanged(): void {
    if (this.working || this.linking) { this.refreshPending = true; return; }
    this.refreshFromDataChange();
  }

  private finishWorking(): void {
    this.working = false;
    this.flushPendingRefresh();
  }

  private finishLinking(): void {
    this.linking = false;
    this.flushPendingRefresh();
  }

  private flushPendingRefresh(): void {
    if (!this.refreshPending || this.working || this.linking) { return; }
    this.refreshPending = false;
    this.refreshFromDataChange();
  }

  /**
   * Reload the plan first, then rebuild any open repayment sheet against the new
   * remaining amount. Running both reads concurrently would filter candidates with
   * the previous plan snapshot and could leave a selection that no longer fits.
   */
  private async refreshFromDataChange(): Promise<void> {
    if (this.refreshing) { this.refreshPending = true; return; }
    this.refreshing = true;
    try {
      await this.load();
      if (this.loadError.length > 0 || this.plan === undefined || !this.showLinkSheet) { return; }
      if (this.settling) {
        await this.refreshSettlementPreview();
        if (!this.showLinkSheet) { return; }
      } else {
        const period = this.periods.find((item: InstallmentPeriodView): boolean => item.periodId === this.linkPeriodId);
        if (period === undefined) { this.showLinkSheet = false; return; }
        this.linkRemainingMinor = period.remainingMinor;
      }
      await this.loadCandidates();
      this.reconcileSelectedCandidate();
    } finally {
      this.refreshing = false;
      this.flushPendingRefresh();
    }
  }

  private async refreshSettlementPreview(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined) { return; }
    try {
      const preview = await workspace.installmentSettlementPreview(this.planId);
      if (BigInt(preview.remainingMinor) <= BigInt(0)) {
        this.showLinkSheet = false; this.settling = false; this.settlementPreview = undefined;
        return;
      }
      this.settlementPreview = preview;
      this.linkRemainingMinor = preview.remainingMinor;
    } catch (error) {
      Diag.error('InstallmentDetailPage.refreshSettlementPreview', error as Error);
      this.showLinkSheet = false; this.settling = false; this.settlementPreview = undefined;
      this.toast(installmentErrorText((error as Error).message));
    }
  }

  private reconcileSelectedCandidate(): void {
    const selected = this.selectedRepayment;
    if (selected === undefined) { return; }
    const current = this.candidates.find((candidate: InstallmentRepaymentCandidate): boolean =>
      candidate.transactionId === selected.transactionId);
    if (current === undefined) {
      this.selectedRepayment = undefined;
      this.linkAmountText = '';
      this.linkError = '';
      return;
    }
    this.selectedRepayment = current;
    // Preserve the user's amount. The existing cap validation blocks an over-limit
    // value instead of silently rewriting a draft while the plan refreshes.
  }

  private selectCandidate(candidate: InstallmentRepaymentCandidate): void {
    if (this.linking) { return; }
    this.selectedRepayment = candidate;
    this.linkError = '';
    this.linkAmountText = this.amountText(this.linkCapMinor().toString());
  }

  /** 本次分配上限 = 期次待还与该笔还款可分配的较小值。 */
  private linkCapMinor(): bigint {
    const periodRemaining = BigInt(this.linkRemainingMinor);
    const candidate = this.selectedRepayment;
    const candidateRemaining = candidate !== undefined ? BigInt(candidate.remainingMinor) : periodRemaining;
    return periodRemaining < candidateRemaining ? periodRemaining : candidateRemaining;
  }

  private linkCapText(): string {
    return this.amountText(this.linkCapMinor().toString());
  }

  private linkAmountReady(): boolean {
    try {
      const amount = ExpenseAmountInput.nonnegative(this.linkAmountText, this.planCurrency()).minor;
      return amount > BigInt(0) && amount <= this.linkCapMinor();
    } catch (_) {
      return false;
    }
  }

  private linkAmountExceedsCap(): boolean {
    if (this.linkAmountText.trim().length === 0) { return false; }
    try {
      return ExpenseAmountInput.nonnegative(this.linkAmountText, this.planCurrency()).minor > this.linkCapMinor();
    } catch (_) {
      return false;
    }
  }

  private async measureLinkBottomInset(): Promise<void> {
    this.linkBottomInset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.linkBottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (_) { /* Keep the normal 16 vp clearance if the window is unavailable. */ }
  }

  private linkSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 480, dragBar: false, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      onAppear: () => { this.measureLinkBottomInset(); },
      onWillDismiss: (action: DismissSheetAction) => { if (!this.linking) { action.dismiss(); } } };
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_page'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }

  private async confirmLink(): Promise<void> {
    const workspace = this.workspace;
    const candidate = this.selectedRepayment;
    if (workspace === undefined || candidate === undefined || this.linking) { return; }
    if (this.settling) {
      await this.confirmSettlementLink(workspace, candidate);
      return;
    }
    let amount = BigInt(0);
    try {
      amount = ExpenseAmountInput.nonnegative(this.linkAmountText.trim(), this.planCurrency()).minor;
    } catch (_) {
      this.linkError = I18nText.get($r('app.string.installment_link_amount_error'));
      return;
    }
    if (amount <= BigInt(0) || amount > this.linkCapMinor()) {
      this.linkError = I18nText.format($r('app.string.installment_link_cap_error'), this.linkCapText());
      return;
    }
    this.linking = true;
    this.linkError = '';
    try {
      const entries: InstallmentAllocationEntry[] = [{ periodId: this.linkPeriodId,
        amountMinor: amount.toString(), note: '' }];
      await workspace.allocateInstallmentRepayment(candidate.transactionId, entries, util.generateRandomUUID());
      this.showLinkSheet = false;
      this.toast(I18nText.get($r('app.string.installment_toast_linked')));
      await this.load();
    } catch (error) {
      Diag.error('InstallmentDetailPage.confirmLink', error as Error);
      this.linkError = installmentErrorText((error as Error).message);
    } finally {
      this.finishLinking();
    }
  }

  private async confirmSettle(): Promise<void> {
    const plan = this.plan;
    const workspace = this.workspace;
    if (workspace === undefined || plan === undefined || plan.planState !== 'active' ||
      this.working || this.linking) { return; }
    this.working = true;
    try {
      const preview = await workspace.installmentSettlementPreview(this.planId);
      if (BigInt(preview.remainingMinor) <= BigInt(0)) { throw new Error('INSTALLMENT_PLAN_CHANGED'); }
      this.settling = true;
      this.settlementPreview = preview;
      this.linkRemainingMinor = preview.remainingMinor;
      this.selectedRepayment = undefined;
      this.linkError = '';
      this.showLinkSheet = true;
      this.loadCandidates();
    } catch (error) {
      Diag.error('InstallmentDetailPage.confirmSettle', error as Error);
      this.toast(installmentErrorText((error as Error).message));
    } finally {
      this.finishWorking();
    }
  }

  private async confirmSettlementLink(workspace: LedgerWorkspace, candidate: InstallmentRepaymentCandidate): Promise<void> {
    this.linking = true;
    this.linkError = '';
    try {
      await workspace.settleInstallmentPlan(this.planId, candidate.transactionId, this.linkRemainingMinor,
        util.generateRandomUUID());
      this.showLinkSheet = false;
      this.toast(I18nText.get($r('app.string.installment_toast_settled')));
      await this.load();
    } catch (error) {
      Diag.error('InstallmentDetailPage.confirmSettlementLink', error as Error);
      this.linkError = installmentErrorText((error as Error).message);
    } finally {
      this.finishLinking();
    }
  }

  /** 撤销一条还款关联前弹原生确认框；实际还款保留、计划待还恢复。 */
  private async confirmUnbind(allocation: InstallmentAllocationView): Promise<void> {
    if (this.working || this.promptOpen) { return; }
    this.promptOpen = true;
    try {
      const choice = await this.getUIContext().getPromptAction().showDialog({
        title: $r('app.string.installment_unbind'),
        message: $r('app.string.installment_unbind_message'),
        buttons: [{ text: $r('app.string.installment_cancel'), color: $r('app.color.xq_font_secondary') },
          { text: $r('app.string.installment_unbind'), color: $r('app.color.xq_warning') }]
      });
      if (choice.index === 1) { await this.unbindAllocation(allocation); }
    } catch (_) { /* Dismissing the native confirmation does not write any data. */ }
    finally { this.promptOpen = false; }
  }

  private async unbindAllocation(allocation: InstallmentAllocationView): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.working) { return; }
    this.working = true;
    try {
      await workspace.unbindInstallmentAllocation(allocation.allocationId);
      this.toast(I18nText.get($r('app.string.installment_toast_unbound')));
      await this.load();
    } catch (error) {
      Diag.error('InstallmentDetailPage.unbindAllocation', error as Error);
      this.toast(installmentErrorText((error as Error).message));
    } finally {
      this.finishWorking();
    }
  }

  /** 删除计划前弹原生确认框；有关联还款时由守卫拒绝并提示。 */
  private async confirmDelete(): Promise<void> {
    if (this.working || this.promptOpen) { return; }
    this.promptOpen = true;
    try {
      const choice = await this.getUIContext().getPromptAction().showDialog({
        title: $r('app.string.installment_delete_plan'),
        message: $r('app.string.installment_delete_message'),
        buttons: [{ text: $r('app.string.installment_cancel'), color: $r('app.color.xq_font_secondary') },
          { text: $r('app.string.catmgmt_13'), color: $r('app.color.xq_warning') }]
      });
      if (choice.index === 1) { await this.deletePlan(); }
    } catch (_) { /* Dismissing the native confirmation does not write any data. */ }
    finally { this.promptOpen = false; }
  }

  private async deletePlan(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.working) { return; }
    this.working = true;
    try {
      await workspace.deleteInstallmentPlan(this.planId);
      this.toast(I18nText.get($r('app.string.installment_toast_deleted')));
      this.onClose();
    } catch (error) {
      Diag.error('InstallmentDetailPage.deletePlan', error as Error);
      this.toast(installmentErrorText((error as Error).message));
    } finally {
      this.finishWorking();
    }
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
      .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 }).id(headerId)
  }

  @Builder
  private summaryRow(label: Resource, value: string, rowId: string) {
    Row() {
      Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      Text(value).fontSize('14fp').fontFamily('XiaoQiaoDINMedium')
        .fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.End)
    }.width('100%').padding({ top: 8, bottom: 8 }).alignItems(VerticalAlign.Center).id(rowId)
  }

  @Builder
  private summaryCard() {
    Column({ space: 4 }) {
      Row() {
        Text(this.stateText()).fontSize('12fp').fontWeight(FontWeight.Medium)
          .fontColor(this.plan !== undefined && this.plan.planState === 'active' ?
            $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_secondary'))
          .padding({ left: 10, right: 10, top: 3, bottom: 3 }).borderRadius(10)
          .backgroundColor($r('app.color.xq_comp_background_tertiary'))
          .id('installment-detail-state')
        Blank()
        Text(this.plan !== undefined ? this.plan.currencyId : '').fontSize('11fp')
          .fontColor($r('app.color.xq_font_secondary')).margin({ bottom: 2 })
        Text(this.plan !== undefined ? this.amountText(this.plan.remainingMinor) : '')
          .fontSize('20fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
          .id('installment-detail-remaining-title')
      }.width('100%').alignItems(VerticalAlign.Bottom)
      Text($r('app.string.installment_remaining_label')).fontSize('11fp')
        .fontColor($r('app.color.xq_font_secondary')).width('100%').textAlign(TextAlign.End)
        .id('installment-detail-remaining-label')
      Divider().color($r('app.color.xq_comp_divider')).margin({ top: 8, bottom: 4 })
      this.summaryRow($r('app.string.installment_principal_label'),
        this.plan !== undefined ? this.amountText(this.plan.principalMinor) : '', 'installment-detail-principal')
      this.summaryRow($r('app.string.installment_paid_label'),
        this.plan !== undefined ? this.amountText(this.plan.allocatedMinor) : '', 'installment-detail-paid')
      this.summaryRow($r('app.string.installment_fee_total_label'),
        this.plan !== undefined ? this.amountText(this.plan.plannedFeeTotalMinor) : '', 'installment-detail-fee-total')
      this.summaryRow($r('app.string.installment_periods_title'),
        this.plan !== undefined ? I18nText.format($r('app.string.installment_progress_fmt'),
          this.plan.paidPeriodCount, this.plan.periodCount) : '', 'installment-detail-progress')
      if (this.plan !== undefined) {
        this.summaryRow($r('app.string.installment_first_due_label'), this.plan.firstDueLocalDate,
          'installment-detail-first-due')
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('installment-detail-summary')
  }

  @Builder
  private periodRow(period: InstallmentPeriodView) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Text(I18nText.format($r('app.string.installment_period_due'), period.periodIndex, period.dueLocalDate))
          .fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
        Text(I18nText.get($r('app.string.installment_period_principal_label')) + ' ' +
          this.amountText(period.periodPrincipalMinor) +
          (period.plannedFeeMinor !== '0' ? ' · ' + I18nText.get($r('app.string.installment_period_fee_label')) +
            ' ' + this.amountText(period.plannedFeeMinor) : ''))
          .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
        if (period.allocatedMinor !== '0') {
          Text(I18nText.get($r('app.string.installment_period_allocated_label')) + ' ' +
            this.amountText(period.allocatedMinor)).fontSize('11fp')
            .fontColor($r('app.color.xq_font_secondary'))
        }
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (this.plan !== undefined && this.plan.status === 'active' && period.remainingMinor !== '0') {
        Button($r('app.string.installment_link_repayment'), { type: ButtonType.Capsule }).height(30)
          .fontSize('11fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
          .enabled(!this.working).id('installment-period-link-' + period.periodIndex)
          .onClick(() => { this.openLinkSheet(period); })
      } else if (period.remainingMinor === '0') {
        Row({ space: 4 }) {
          Image($r('app.media.lucide_check1')).width(14).height(14)
            .fillColor($r('app.color.xq_font_emphasize')).draggable(false)
          Text(I18nText.get($r('app.string.installment_period_allocated_label'))).fontSize('11fp')
            .fontColor($r('app.color.xq_font_emphasize'))
        }.alignItems(VerticalAlign.Center)
      } else {
        Text(I18nText.get($r('app.string.installment_period_remaining_label')) + ' ' +
          this.amountText(period.remainingMinor)).fontSize('11fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor($r('app.color.xq_font_secondary'))
      }
    }.padding({ left: 16, right: 16, top: 11, bottom: 11 }).width('100%').alignItems(VerticalAlign.Center)
      .id('installment-period-' + period.periodId)
  }

  @Builder
  private periodsCard() {
    Column() {
      ForEach(this.periods, (period: InstallmentPeriodView, index: number) => {
        this.periodRow(period)
        if (index < this.periods.length - 1) {
          Divider().color($r('app.color.xq_comp_divider')).margin({ left: 16, right: 16 })
        }
      }, (period: InstallmentPeriodView) => period.periodId + ':' + period.periodIndex + ':' + period.dueLocalDate + ':' +
        period.periodPrincipalMinor + ':' + period.plannedFeeMinor + ':' + period.allocatedMinor + ':' +
        period.remainingMinor + ':' + period.periodRevision + ':' + period.planStatus + ':' + period.planState)
    }.width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
      .id('installment-detail-periods')
  }

  @Builder
  private allocationRow(allocation: InstallmentAllocationView) {
    Row({ space: 10 }) {
      Column({ space: 3 }) {
        Text(I18nText.format($r('app.string.installment_period_due'), allocation.periodIndex, allocation.dueLocalDate))
          .fontSize('13fp').fontColor($r('app.color.xq_font_primary'))
        Text(this.msToYmd(allocation.repaymentOccurredAtMs) +
          (allocation.repaymentNote.length > 0 ? ' · ' + allocation.repaymentNote : ''))
          .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Text(this.amountText(allocation.allocatedPrincipalMinor)).fontSize('14fp')
        .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
      if (this.plan !== undefined && this.plan.status === 'active') {
        Text($r('app.string.installment_unbind')).fontSize('12fp')
          .fontColor($r('app.color.xq_warning')).padding({ top: 6, bottom: 6, left: 8, right: 8 })
          .id('installment-allocation-unbind-' + allocation.allocationId)
          .onClick(() => { this.confirmUnbind(allocation); })
      }
    }.padding({ left: 16, right: 16, top: 10, bottom: 10 }).width('100%').alignItems(VerticalAlign.Center)
      .id('installment-allocation-' + allocation.allocationId)
  }

  @Builder
  private allocationsCard() {
    Column() {
      ForEach(this.allocations, (allocation: InstallmentAllocationView, index: number) => {
        this.allocationRow(allocation)
        if (index < this.allocations.length - 1) {
          Divider().color($r('app.color.xq_comp_divider')).margin({ left: 16, right: 16 })
        }
      }, (allocation: InstallmentAllocationView) => allocation.allocationId + ':' + allocation.periodId + ':' +
        allocation.allocatedPrincipalMinor + ':' + allocation.repaymentTransactionId + ':' + allocation.note + ':' +
        allocation.periodIndex + ':' + allocation.dueLocalDate + ':' + allocation.repaymentOccurredAtMs + ':' +
        allocation.repaymentNote)
    }.width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
      .id('installment-detail-allocations')
  }

  @Builder
  private actionsCard() {
    Column() {
      Row() {
        Text($r('app.string.installment_open_source')).fontSize('14fp')
          .fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
        Image($r('app.media.lucide_chevron_right1')).width(14).height(14)
          .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
      }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
        .id('installment-action-open-source')
        .onClick(() => {
          const plan = this.plan;
          if (plan !== undefined) { this.onOpenEntry(plan.sourceTransactionId); }
        })
      if (this.plan !== undefined && this.plan.status === 'active') {
        Divider().color($r('app.color.xq_comp_divider')).margin({ left: 16, right: 16 })
        Row() {
          Text($r('app.string.installment_settle_early')).fontSize('14fp')
            .fontColor($r('app.color.xq_warning')).layoutWeight(1)
          Image($r('app.media.lucide_chevron_right1')).width(14).height(14)
            .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
          .id('installment-action-settle')
          .onClick(() => { this.confirmSettle(); })
      }
      Divider().color($r('app.color.xq_comp_divider')).margin({ left: 16, right: 16 })
      Row() {
        Text($r('app.string.installment_delete_plan')).fontSize('14fp')
          .fontColor($r('app.color.xq_warning')).layoutWeight(1)
        Image($r('app.media.lucide_chevron_right1')).width(14).height(14)
          .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
      }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
        .id('installment-action-delete')
        .onClick(() => { this.confirmDelete(); })
    }.width('100%').padding({ left: 16, right: 16 }).borderRadius(16)
      .backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
      .id('installment-detail-actions')
  }

  /** 候选还款已分配金额 = 实际入卡 − 剩余可分配。 */
  private allocatedText(candidate: InstallmentRepaymentCandidate): string {
    return this.amountText((BigInt(candidate.inMinor) - BigInt(candidate.remainingMinor)).toString());
  }

  @Builder
  private candidateRow(candidate: InstallmentRepaymentCandidate) {
    Button({ type: ButtonType.Normal, stateEffect: true }) {
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Text(this.msToYmd(candidate.occurredAtMs)).fontSize('14fp')
            .fontColor($r('app.color.xq_font_primary'))
          if (candidate.note.length > 0) {
            Text(candidate.note).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          Text(I18nText.format($r('app.string.installment_repayment_actual'), this.amountText(candidate.inMinor)) +
            ' · ' + I18nText.format($r('app.string.installment_repayment_allocated'), this.allocatedText(candidate)))
            .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
          Text(I18nText.format($r('app.string.installment_repayment_available'), this.amountText(candidate.remainingMinor)))
            .fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Column({ space: 3 }) {
          Text(this.amountText(candidate.inMinor)).fontSize('14fp').fontFamily('XiaoQiaoDINMedium')
            .fontColor($r('app.color.xq_font_primary'))
          if (this.selectedRepayment !== undefined && this.selectedRepayment.transactionId === candidate.transactionId) {
            Image($r('app.media.lucide_check1')).width(18).height(18)
              .fillColor($r('app.color.xq_brand')).draggable(false)
          }
        }.alignItems(HorizontalAlign.End)
      }.width('100%').constraintSize({ minHeight: 52 }).alignItems(VerticalAlign.Center)
    }.width('100%').padding({ left: 14, right: 14, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.xq_exchange_form_field_background'))
      .border({ width: 1, color: this.selectedRepayment !== undefined &&
        this.selectedRepayment.transactionId === candidate.transactionId ?
        $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
      .borderRadius(12)
      .id('installment-candidate-' + candidate.transactionId)
      .onClick(() => { this.selectCandidate(candidate); })
  }

  @Builder
  private linkAmountSection() {
    Column({ space: 8 }) {
      Row() {
        Text($r('app.string.installment_link_amount_label')).fontSize('14fp')
          .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
        Text(I18nText.format($r('app.string.installment_link_cap_fmt'), this.linkCapText()))
          .fontSize('12fp')
          .fontColor(this.linkAmountExceedsCap() ? $r('app.color.xq_warning') : $r('app.color.xq_font_secondary'))
          .id('installment-link-cap')
      }.width('100%').alignItems(VerticalAlign.Center)
      Row({ space: 8 }) {
        MoneyAmountField({ value: $linkAmountText, fieldId: 'installment-link-amount',
          currency: this.planCurrency(), controller: this.linkAmountController,
          disabled: this.linking, canSubmit: this.linkAmountReady() && !this.linking,
          submitLabel: I18nText.get($r('app.string.installment_link_confirm')),
          onChange: () => { this.linkError = ''; },
          onSubmit: () => { this.confirmLink(); },
          fontSize: '18fp', fieldHeight: 44,
          placeholder: this.planCurrency().scale === 0 ? '0' : '0.00' }).layoutWeight(1)
        Text(this.plan !== undefined ? this.plan.currencyId : '').fontSize('13fp')
          .fontColor($r('app.color.xq_font_secondary')).margin({ bottom: 2 })
      }.width('100%').alignItems(VerticalAlign.Center)
        .padding({ left: 14, right: 12 })
        .backgroundColor($r('app.color.xq_exchange_form_field_background'))
        .border({ width: 1, color: this.linkError.length > 0 || this.linkAmountExceedsCap() ?
          $r('app.color.xq_warning') : $r('app.color.xq_exchange_form_border') })
        .borderRadius(12)
        .id('installment-link-amount-row')
    }.width('100%').alignItems(HorizontalAlign.Start).id('installment-link-amount-section')
  }

  @Builder
  private linkSheet() {
    HdsNavigation() {
      Column({ space: 12 }) {
        Scroll(this.linkScroller) {
          Column({ space: 12 }) {
            Text(this.settling ? $r('app.string.installment_settle_existing_hint') :
              $r('app.string.installment_repayment_hint')).fontSize('12fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
            if (this.candidatesLoading) {
              Text($r('app.string.installment_loading')).fontSize('13fp')
                .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8, top: 12, bottom: 12 })
                .id('installment-link-loading')
            } else if (this.candidates.length === 0) {
              Text(this.settling ? $r('app.string.installment_settle_no_repayment') :
                $r('app.string.installment_repayment_empty')).fontSize('13fp')
                .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8, top: 12, bottom: 12 })
                .id('installment-link-empty')
            } else {
              Column({ space: 8 }) {
                ForEach(this.candidates, (candidate: InstallmentRepaymentCandidate) => {
                  this.candidateRow(candidate)
                }, (candidate: InstallmentRepaymentCandidate) => candidate.transactionId + ':' + candidate.remainingMinor)
              }.width('100%').id('installment-link-candidates')
            }
            if (this.settling) {
              Text(I18nText.get($r('app.string.installment_settle_remaining')) + ' ' +
                this.amountText(this.linkRemainingMinor)).fontSize('14fp')
                .fontColor($r('app.color.xq_font_primary')).width('100%').padding({ left: 8, right: 8 })
              if (this.settlementPreview !== undefined) {
                Text(I18nText.get($r('app.string.installment_settle_open_periods')) + ' ' +
                  String(this.settlementPreview.openPeriodCount)).fontSize('12fp')
                  .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
                Text(I18nText.get($r('app.string.installment_settle_open_fee')) + ' ' +
                  this.amountText(this.settlementPreview.openPlannedFeeMinor)).fontSize('12fp')
                  .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
              }
            } else if (this.selectedRepayment !== undefined) {
              this.linkAmountSection()
            }
            if (this.linkError.length > 0) {
              Text(this.linkError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 })
                .id('installment-link-error')
            }
          }.width('100%')
        }.layoutWeight(1).width('100%').align(Alignment.Top)
          .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        Column() {
          Button(this.settling ? $r('app.string.installment_settle_confirm') :
            $r('app.string.installment_link_confirm'), { type: ButtonType.Capsule })
            .width('100%').height(44).fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(this.selectedRepayment !== undefined && !this.linking)
            .id('installment-link-confirm').onClick(() => { this.confirmLink(); })
        }.width('100%').padding({ bottom: this.linkBottomInset })
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12, bottom: 0 })
        .justifyContent(FlexAlign.Start).expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: this.settling ? $r('app.string.installment_settle_early') :
            $r('app.string.installment_repayment_title') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { if (!this.linking) { this.showLinkSheet = false; } }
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
      .bindToScrollable([this.linkScroller])
  }

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            if (this.loading) {
              Text($r('app.string.installment_loading')).fontSize('14fp')
                .fontColor($r('app.color.xq_font_secondary')).padding(24).id('installment-detail-loading')
            } else if (this.loadError.length > 0) {
              Column({ space: 12 }) {
                Text(this.loadError).fontSize('14fp').fontColor($r('app.color.xq_warning'))
                Button($r('app.string.installment_retry'), { type: ButtonType.Capsule })
                  .constraintSize({ minHeight: 40 }).fontSize('14fp').fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
                  .id('installment-detail-retry').onClick(() => { this.load(); })
              }.width('100%').padding(24)
            } else {
              this.summaryCard()
              if (this.periods.length > 0) {
                this.sectionHeader($r('app.string.installment_periods_title'), 'installment-detail-periods-title')
                this.periodsCard()
              }
              if (this.allocations.length > 0) {
                this.sectionHeader($r('app.string.installment_allocations_title'), 'installment-detail-allocations-title')
                this.allocationsCard()
              }
              this.actionsCard()
            }
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
        }.id('installment-detail-scroll').width('100%').layoutWeight(1).align(Alignment.Top)
          .scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .contentEndOffset(16)
          .bindSheet($$this.showLinkSheet, this.linkSheet(), this.linkSheetOptions())
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.installment_title') },
          divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'installment-detail-close', action: (): void => { if (!this.working) { this.onClose(); } } } },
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
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('installment-detail-page')
  }
}
