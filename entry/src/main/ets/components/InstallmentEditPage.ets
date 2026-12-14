import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { Money } from '../core/money/Money';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { AmountKeyboard } from './AmountKeyboard';
import { EntryDetail } from '../domain/model/EntryDetail';
import { InstallmentFeeMode, InstallmentPeriodSlice, buildInstallmentPeriods,
  installmentDueDateAt, installmentErrorText } from '../domain/model/InstallmentPlan';

const PERIOD_CHOICES: number[] = [3, 6, 12, 24];

/** 添加分期：由已保存的信用卡支出生成分期还款计划（不改动原账目与负债）。 */
@Component
export struct InstallmentEditPage {
  workspace: LedgerWorkspace | undefined = undefined;
  sourceEntry: EntryDetail | undefined = undefined;
  onClose: () => void = () => {};
  onSaved: () => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private principalText: string = '';
  @State private customPeriods: boolean = false;
  @State private periodsChoice: number = 12;
  @State private periodsText: string = '';
  @State private firstDueLocalDate: string = '';
  @State private feeMode: InstallmentFeeMode = 'none';
  @State private feeText: string = '';
  @State private manualFeeTexts: string[] = [];
  @State private showAllPeriods: boolean = false;
  @State private principalError: string = '';
  @State private periodsError: string = '';
  @State private feeError: string = '';
  @State private saveError: string = '';
  @State private saving: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  @State private bottomInset: number = 0;
  private readonly principalController: TextInputController = new TextInputController();
  private readonly feeController: TextInputController = new TextInputController();
  private manualFeeControllers: TextInputController[] = [];

  private manualFeeControllerAt(index: number): TextInputController {
    while (this.manualFeeControllers.length <= index) { this.manualFeeControllers.push(new TextInputController()); }
    return this.manualFeeControllers[index];
  }

  private amountReady(text: string): boolean {
    try { Money.parse(text.trim(), this.currency()); return true; } catch (_) { return false; }
  }

  private pressPrincipal(key: string): void {
    if (key === '保存') { this.principalController.stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.principalText, key, this.currency().scale);
    if (next !== this.principalText) { this.principalText = next; this.principalError = ''; }
  }

  private pressFee(key: string): void {
    if (key === '保存') { this.feeController.stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.feeText, key, this.currency().scale);
    if (next !== this.feeText) { this.feeText = next; this.feeError = ''; }
  }

  private pressManualFee(index: number, key: string): void {
    if (key === '保存') { this.manualFeeControllerAt(index).stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.manualFeeAt(index), key, this.currency().scale);
    if (next !== this.manualFeeAt(index)) {
      const texts: string[] = this.manualFeeTexts.slice();
      while (texts.length <= index) { texts.push(''); }
      texts[index] = next;
      this.manualFeeTexts = texts;
    }
  }

  @Builder
  private principalKeypad() {
    AmountKeyboard({ prefix: 'installment-principal-input', disabled: this.saving,
      canSubmit: this.amountReady(this.principalText),
      onDismiss: () => { this.principalController.stopEditing(); },
      onKey: (key: string) => { this.pressPrincipal(key); } })
  }

  @Builder
  private feeKeypad() {
    AmountKeyboard({ prefix: 'installment-fee-input', disabled: this.saving,
      canSubmit: this.amountReady(this.feeText),
      onDismiss: () => { this.feeController.stopEditing(); },
      onKey: (key: string) => { this.pressFee(key); } })
  }

  @Builder
  private manualFeeKeypad(index: number) {
    AmountKeyboard({ prefix: 'installment-manual-fee-' + index, disabled: this.saving,
      canSubmit: this.manualFeeAt(index).trim().length === 0 || this.amountReady(this.manualFeeAt(index)),
      onDismiss: () => { this.manualFeeControllerAt(index).stopEditing(); },
      onKey: (key: string) => { this.pressManualFee(index, key); } })
  }

  aboutToAppear(): void {
    this.measureBottomInset(); this.initState(); this.onRegisterBack((): boolean => this.attemptClose()); }

  /** 保存中拦截系统返回；正常时关闭页面并告知已消费。 */
  private attemptClose(): boolean {
    if (this.saving) { return true; }
    this.onClose();
    return true;
  }
  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('InstallmentEditPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }


  private initState(): void {
    const entry = this.sourceEntry;
    if (entry === undefined) { return; }
    const unit: CurrencyUnit = new CurrencyUnit(entry.currencyId, entry.currencyCode, entry.currencyScale);
    this.principalText = Money.fromMinorText(entry.paidMinor, unit).toDecimalString();
    this.firstDueLocalDate = installmentDueDateAt(entry.localDate, 2);
    this.syncManualFees(this.periodsChoice);
  }

  private currency(): CurrencyUnit {
    const entry = this.sourceEntry;
    if (entry === undefined) { return new CurrencyUnit('CNY', 'CNY', 2); }
    return new CurrencyUnit(entry.currencyId, entry.currencyCode, entry.currencyScale);
  }

  private amountText(minor: string): string {
    return Money.fromMinorText(minor, this.currency()).toDecimalString();
  }

  private selectedPeriods(): number {
    if (this.customPeriods) {
      const value = Number(this.periodsText);
      return Number.isInteger(value) && value >= 1 && value <= 120 ? value : 0;
    }
    return this.periodsChoice;
  }

  private parseMinor(text: string): bigint {
    return Money.parse(text, this.currency()).minor;
  }

  private principalMinor(): bigint {
    return this.parseMinor(this.principalText);
  }

  private feeMinor(): bigint {
    return this.parseMinor(this.feeText);
  }

  private sourceMinor(): bigint {
    const entry = this.sourceEntry;
    if (entry === undefined) { return BigInt(0); }
    return BigInt(entry.paidMinor);
  }

  private syncManualFees(periods: number): void {
    const next: string[] = [];
    for (let index = 0; index < periods; index++) {
      next.push(index < this.manualFeeTexts.length ? this.manualFeeTexts[index] : '');
    }
    this.manualFeeTexts = next;
  }

  private applyPeriodsChoice(choice: number): void {
    if (this.saving) { return; }
    this.customPeriods = false;
    this.periodsChoice = choice;
    this.periodsText = '';
    this.periodsError = '';
    this.syncManualFees(choice);
  }

  private applyCustomPeriods(): void {
    if (this.saving || this.customPeriods) { return; }
    const current = this.periodsText.trim();
    this.customPeriods = true;
    if (current.length === 0) { this.periodsText = String(this.periodsChoice); }
    this.periodsError = '';
  }

  private syncCustomPeriods(): void {
    if (this.customPeriods) { this.syncManualFees(this.selectedPeriods()); }
  }

  private applyFeeMode(mode: InstallmentFeeMode): void {
    if (this.saving) { return; }
    this.feeMode = mode;
    this.feeText = mode === 'none' || mode === 'manual' ? '' : this.feeText;
    this.feeError = '';
  }

  private pickFirstDue(): void {
    if (this.saving) { return; }
    this.getUIContext().showDatePickerDialog({ selected: this.isoToDate(this.firstDueLocalDate),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        this.firstDueLocalDate = this.dateToIso(date);
      }
    });
  }

  private isoToDate(text: string): Date {
    return new Date(Number(text.substring(0, 4)), Number(text.substring(5, 7)) - 1, Number(text.substring(8, 10)));
  }

  private dateToIso(date: Date): string {
    const year = date.getFullYear();
    const month = date.getMonth() + 1;
    const day = date.getDate();
    return (year < 10 ? '000' : year < 100 ? '00' : year < 1000 ? '0' : '') + year +
      '-' + (month < 10 ? '0' : '') + month + '-' + (day < 10 ? '0' : '') + day;
  }

  /** 预览与提交共用的期次输入；manual 模式手续费不在表单阶段落库（创建后逐期填写）。 */
  private buildSlices(): InstallmentPeriodSlice[] {
    const entry = this.sourceEntry;
    if (entry === undefined) { return []; }
    const periods = this.selectedPeriods();
    if (periods < 1) { return []; }
    try {
      return buildInstallmentPeriods({ sourceTransactionId: entry.id, accountId: entry.accountId,
        currencyId: entry.currencyId, principalMinor: this.principalMinor().toString(),
        totalPeriods: periods, firstDueLocalDate: this.firstDueLocalDate, feeMode: this.feeMode,
        feeMinor: this.feeMode === 'none' || this.feeMode === 'manual' ? '' : this.feeMinor().toString(),
        adjustmentNote: '' });
    } catch (_) {
      return [];
    }
  }

  private remainderCount(): number {
    const principal = this.principalMinor();
    const periods = this.selectedPeriods();
    if (periods < 1) { return 0; }
    return Number(principal % BigInt(periods));
  }

  private baseMinor(): string {
    const principal = this.principalMinor();
    const periods = this.selectedPeriods();
    if (periods < 1) { return '0'; }
    return (principal / BigInt(periods)).toString();
  }

  private manualFeeAt(index: number): string {
    return index < this.manualFeeTexts.length ? this.manualFeeTexts[index] : '';
  }

  private manualFeeMinorAt(index: number): bigint {
    const text = this.manualFeeAt(index).trim();
    if (text.length === 0) { return BigInt(0); }
    try {
      const value = this.parseMinor(text);
      return value < BigInt(0) ? BigInt(0) : value;
    } catch (_) {
      return BigInt(0);
    }
  }

  private feePreviewTotalMinor(): bigint {
    if (this.feeMode === 'per_period') {
      return this.feeMinor() * BigInt(this.selectedPeriods());
    }
    if (this.feeMode === 'one_time') { return this.feeMinor(); }
    if (this.feeMode === 'manual') {
      let total = BigInt(0);
      for (let index = 0; index < this.selectedPeriods(); index++) { total += this.manualFeeMinorAt(index); }
      return total;
    }
    return BigInt(0);
  }

  private validateForm(): boolean {
    let valid = true;
    const principal = this.principalText.trim();
    try {
      const value = this.principalMinor();
      const periods = this.selectedPeriods();
      if (value <= BigInt(0) || value > this.sourceMinor() || periods >= 1 && value < BigInt(periods)) {
        this.principalError = I18nText.get($r('app.string.installment_principal_error')); valid = false;
      } else { this.principalError = ''; }
    } catch (_) {
      this.principalError = I18nText.get($r('app.string.installment_principal_error')); valid = false;
    }
    const periods = this.selectedPeriods();
    if (this.customPeriods && periods < 1) {
      this.periodsError = I18nText.get($r('app.string.installment_periods_error')); valid = false;
    } else { this.periodsError = ''; }
    if (this.feeMode === 'per_period' || this.feeMode === 'one_time') {
      try {
        const fee = this.feeMinor();
        if (fee <= BigInt(0)) { this.feeError = I18nText.get($r('app.string.installment_fee_error')); valid = false; }
        else { this.feeError = ''; }
      } catch (_) {
        this.feeError = I18nText.get($r('app.string.installment_fee_error')); valid = false;
      }
    } else { this.feeError = ''; }
    return valid;
  }

  private async save(): Promise<void> {
    const workspace = this.workspace;
    const entry = this.sourceEntry;
    if (workspace === undefined || entry === undefined || this.saving) { return; }
    if (!this.validateForm()) { return; }
    this.saving = true;
    this.saveError = '';
    try {
      const periods = this.selectedPeriods();
      const planId = await workspace.createInstallmentPlan({
        sourceTransactionId: entry.id, accountId: entry.accountId, currencyId: entry.currencyId,
        principalMinor: this.principalMinor().toString(), totalPeriods: periods,
        firstDueLocalDate: this.firstDueLocalDate, feeMode: this.feeMode,
        feeMinor: this.feeMode === 'none' || this.feeMode === 'manual' ? '' : this.feeMinor().toString(),
        adjustmentNote: '' });
      if (this.feeMode === 'manual') {
        const periodsView = await workspace.installmentPeriods(planId);
        for (let index = 0; index < periodsView.length; index++) {
          const fee = this.manualFeeMinorAt(index);
          if (fee > BigInt(0)) {
            await workspace.setInstallmentPeriodFee(periodsView[index].periodId, fee.toString());
          }
        }
      }
      this.onSaved();
    } catch (error) {
      Diag.error('InstallmentEditPage.save', error as Error);
      this.saveError = installmentErrorText((error as Error).message);
    } finally {
      this.saving = false;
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
  private sectionTitle(label: Resource, titleId: string) {
    Row() {
      Text(label).fontSize('14fp').fontWeight(FontWeight.Regular).fontColor($r('app.color.xq_font_secondary'))
    }.width('100%').constraintSize({ minHeight: 32 }).alignItems(VerticalAlign.Center).id(titleId)
  }

  @Builder
  private sourceCard() {
    Column({ space: 4 }) {
      this.sectionTitle($r('app.string.installment_source_label'), 'installment-source-title')
      Row() {
        Text($r('app.string.installment_account_label')).fontSize('14fp')
          .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
        Text(this.sourceEntry?.accountName || '').fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.width('100%').padding({ top: 9, bottom: 9 }).alignItems(VerticalAlign.Center)
        .id('installment-source-account')
      Row() {
        Text($r('app.string.installment_principal_hint')).fontSize('14fp')
          .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
        Text(this.sourceEntry?.currencyId || '').fontSize('11fp')
          .fontColor($r('app.color.xq_font_secondary')).margin({ bottom: 1 })
        Text(this.amountText(this.sourceEntry?.paidMinor || '0')).fontSize('14fp')
          .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
      }.width('100%').padding({ top: 9, bottom: 9 }).alignItems(VerticalAlign.Bottom)
        .id('installment-source-amount')
      Text($r('app.string.installment_create_scope_hint')).fontSize('12fp')
        .fontColor($r('app.color.xq_font_secondary')).width('100%')
        .id('installment-source-hint')
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('installment-source-card')
  }

  @Builder
  private principalCard() {
    Column({ space: 8 }) {
      this.sectionTitle($r('app.string.installment_principal_label'), 'installment-principal-title')
      Row({ space: 8 }) {
        TextInput({ text: this.principalText, controller: this.principalController }).layoutWeight(1).height(48).fontSize('16fp')
          .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
          .caretColor($r('app.color.xq_brand'))
          .padding({ left: 14, right: 14 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
          .border({ width: 1, color: this.principalError.length > 0 ? $r('app.color.xq_warning') : $r('app.color.xq_app_divider_subtle') })
          .enabled(!this.saving).maxLength(16).id('installment-principal-input')
          .copyOption(CopyOptions.None).selectionMenuHidden(true)
          .customKeyboard(this.principalKeypad(), { supportAvoidance: true })
          .onWillInsert((value: InsertValue): boolean => {
            for (const character of value.insertValue) { this.pressPrincipal(character); }
            return false;
          })
          .onWillDelete((): boolean => { this.pressPrincipal('⌫'); return false; })
        Text(this.sourceEntry?.currencyId || '').fontSize('13fp')
          .fontColor($r('app.color.xq_font_secondary')).margin({ bottom: 2 })
      }.width('100%').alignItems(VerticalAlign.Bottom).id('installment-principal-row')
      if (this.principalError.length > 0) {
        Text(this.principalError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          .id('installment-principal-error')
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('installment-principal-card')
  }

  @Builder
  private periodChip(choice: number) {
    Text(String(choice)).fontSize('14fp').fontWeight(this.selectedPeriods() === choice && !this.customPeriods ?
      FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.selectedPeriods() === choice && !this.customPeriods ? $r('app.color.xq_brand') : $r('app.color.xq_font_primary'))
      .padding({ left: 16, right: 16, top: 10, bottom: 10 }).borderRadius(20)
      .backgroundColor(this.selectedPeriods() === choice && !this.customPeriods ?
        $r('app.color.xq_comp_background_tertiary') : $r('app.color.xq_app_surface_page'))
      .border({ width: 1, color: this.selectedPeriods() === choice && !this.customPeriods ?
        $r('app.color.xq_brand') : $r('app.color.xq_app_divider_subtle') })
      .id('installment-period-chip-' + choice)
      .onClick(() => { this.applyPeriodsChoice(choice); })
  }

  @Builder
  private periodsCard() {
    Column({ space: 8 }) {
      this.sectionTitle($r('app.string.installment_periods_label'), 'installment-periods-title')
      Row({ space: 8 }) {
        ForEach(PERIOD_CHOICES, (choice: number) => { this.periodChip(choice); },
          (choice: number) => 'choice' + choice)
        TextInput({ text: this.periodsText, placeholder: '·' }).width(64).height(40).fontSize('14fp').placeholderFont({ size: '14fp' })
          .fontColor($r('app.color.xq_font_primary')).caretColor($r('app.color.xq_brand'))
          .padding({ left: 10, right: 10 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
          .border({ width: 1, color: this.periodsError.length > 0 ? $r('app.color.xq_warning') :
            (this.customPeriods ? $r('app.color.xq_brand') : $r('app.color.xq_app_divider_subtle')) })
          .enabled(!this.saving).maxLength(3).id('installment-periods-input').type(InputType.Number)
          .onChange((value: string) => {
            this.customPeriods = true;
            this.periodsText = value;
            this.periodsError = '';
            this.syncCustomPeriods();
          })
        Text($r('app.string.installment_periods_unit')).fontSize('13fp')
          .fontColor($r('app.color.xq_font_secondary')).margin({ bottom: 2 })
      }.width('100%').alignItems(VerticalAlign.Center).id('installment-periods-row')
      if (this.periodsError.length > 0) {
        Text(this.periodsError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          .id('installment-periods-error')
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('installment-periods-card')
  }

  @Builder
  private dueCard() {
    Column({ space: 4 }) {
      this.sectionTitle($r('app.string.installment_first_due_label'), 'installment-due-title')
      Row() {
        Text(this.firstDueLocalDate).fontSize('15fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
        Image($r('app.media.lucide_chevron_down1')).width(14).height(14)
          .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
      }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
        .id('installment-due-row').onClick(() => { this.pickFirstDue(); })
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('installment-due-card')
  }

  @Builder
  private feeOptionRow(label: string, mode: InstallmentFeeMode, rowId: string) {
    Row() {
      Text(label).fontSize('14fp').fontWeight(this.feeMode === mode ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.feeMode === mode ? $r('app.color.xq_brand') : $r('app.color.xq_font_primary')).layoutWeight(1)
      if (this.feeMode === mode) {
        Image($r('app.media.lucide_check1')).width(20).height(20)
          .fillColor($r('app.color.xq_brand')).draggable(false)
      }
    }.width('100%').constraintSize({ minHeight: 48 }).padding({ top: 6, bottom: 6 })
      .alignItems(VerticalAlign.Center).id(rowId).onClick(() => { this.applyFeeMode(mode); })
  }

  @Builder
  private feeCard() {
    Column({ space: 4 }) {
      this.sectionTitle($r('app.string.installment_fee_label'), 'installment-fee-title')
      this.feeOptionRow(I18nText.get($r('app.string.installment_fee_mode_none')), 'none', 'installment-fee-none')
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      this.feeOptionRow(I18nText.get($r('app.string.installment_fee_mode_per_period')), 'per_period',
        'installment-fee-per-period')
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      this.feeOptionRow(I18nText.get($r('app.string.installment_fee_mode_one_time')), 'one_time',
        'installment-fee-one-time')
      Divider().color($r('app.color.xq_comp_background_tertiary'))
      this.feeOptionRow(I18nText.get($r('app.string.installment_fee_mode_manual')), 'manual',
        'installment-fee-manual')
      if (this.feeMode === 'per_period' || this.feeMode === 'one_time') {
        Row({ space: 8 }) {
          Text($r('app.string.installment_fee_amount_label')).fontSize('14fp')
            .fontColor($r('app.color.xq_font_secondary'))
          TextInput({ text: this.feeText, controller: this.feeController }).layoutWeight(1).height(44).fontSize('15fp')
            .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
            .caretColor($r('app.color.xq_brand'))
            .padding({ left: 14, right: 14 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
            .border({ width: 1, color: this.feeError.length > 0 ? $r('app.color.xq_warning') : $r('app.color.xq_app_divider_subtle') })
            .enabled(!this.saving).maxLength(16).id('installment-fee-input')
            .copyOption(CopyOptions.None).selectionMenuHidden(true)
            .customKeyboard(this.feeKeypad(), { supportAvoidance: true })
            .onWillInsert((value: InsertValue): boolean => {
              for (const character of value.insertValue) { this.pressFee(character); }
              return false;
            })
            .onWillDelete((): boolean => { this.pressFee('⌫'); return false; })
          Text(this.sourceEntry?.currencyId || '').fontSize('13fp')
            .fontColor($r('app.color.xq_font_secondary')).margin({ bottom: 2 })
        }.width('100%').alignItems(VerticalAlign.Bottom).padding({ top: 8, bottom: 4 })
          .id('installment-fee-amount-row')
      }
      if (this.feeError.length > 0) {
        Text(this.feeError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          .id('installment-fee-error')
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('installment-fee-card')
  }

  @Builder
  private previewSummary() {
    Column({ space: 4 }) {
      Text(I18nText.format($r('app.string.installment_preview_summary'), this.selectedPeriods(),
        this.amountText(this.baseMinor())))
        .fontSize('13fp').fontFamily('XiaoQiaoDINMedium')
        .fontColor($r('app.color.xq_font_primary')).width('100%')
        .id('installment-preview-summary')
      if (this.remainderCount() > 0) {
        Text(I18nText.format($r('app.string.installment_preview_remainder'), this.remainderCount(),
          this.amountText((this.principalMinor() / BigInt(this.selectedPeriods()) + BigInt(1)).toString())))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
          .id('installment-preview-remainder')
      }
      Text(I18nText.format($r('app.string.installment_fee_total_label'),
        this.amountText(this.feePreviewTotalMinor().toString())) + ' · ' +
        this.amountText((this.principalMinor() + this.feePreviewTotalMinor()).toString()))
        .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        .id('installment-preview-fee-total')
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ top: 8, bottom: 4 })
      .id('installment-preview-summary-block')
  }

  @Builder
  private manualFeeRow(slice: InstallmentPeriodSlice, index: number) {
    Row({ space: 8 }) {
      Column({ space: 2 }) {
        Text(I18nText.format($r('app.string.installment_period_due'), slice.periodIndex, slice.dueLocalDate))
          .fontSize('13fp').fontColor($r('app.color.xq_font_primary'))
        Text(this.amountText(slice.principalMinor)).fontSize('12fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor($r('app.color.xq_font_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: 2 }) {
        Text($r('app.string.installment_fee_label')).fontSize('10fp')
          .fontColor($r('app.color.xq_font_tertiary')).width('100%').textAlign(TextAlign.End)
        TextInput({ text: this.manualFeeAt(index), placeholder: '0', controller: this.manualFeeControllerAt(index) }).width(96).height(36).fontSize('13fp')
          .fontFamily('XiaoQiaoDINMedium').placeholderFont({ size: '13fp', family: 'XiaoQiaoDINMedium' }).fontColor($r('app.color.xq_font_primary'))
          .caretColor($r('app.color.xq_brand'))
          .padding({ left: 10, right: 10 }).backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(10)
          .border({ width: 1, color: $r('app.color.xq_app_divider_subtle') })
          .enabled(!this.saving).maxLength(12).id('installment-manual-fee-' + index)
          .copyOption(CopyOptions.None).selectionMenuHidden(true)
          .customKeyboard(this.manualFeeKeypad(index), { supportAvoidance: true })
          .onWillInsert((value: InsertValue): boolean => {
            for (const character of value.insertValue) { this.pressManualFee(index, character); }
            return false;
          })
          .onWillDelete((): boolean => { this.pressManualFee(index, '⌫'); return false; })
      }.alignItems(HorizontalAlign.End)
    }.width('100%').constraintSize({ minHeight: 44 }).alignItems(VerticalAlign.Center)
      .id('installment-manual-fee-row-' + index)
  }

  @Builder
  private periodRow(slice: InstallmentPeriodSlice) {
    Row() {
      Text(I18nText.format($r('app.string.installment_period_due'), slice.periodIndex, slice.dueLocalDate))
        .fontSize('13fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
      Text(this.amountText(slice.principalMinor)).fontSize('13fp').fontFamily('XiaoQiaoDINMedium')
        .fontColor($r('app.color.xq_font_primary'))
      if (this.feeMode !== 'none' && this.feeMode !== 'manual' && slice.plannedFeeMinor !== '0') {
        Text('+' + this.amountText(slice.plannedFeeMinor)).fontSize('12fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor($r('app.color.xq_font_secondary')).margin({ left: 6 })
      }
    }.width('100%').padding({ top: 7, bottom: 7 }).alignItems(VerticalAlign.Center)
      .id('installment-period-row-' + slice.periodIndex)
  }

  @Builder
  private previewCard() {
    Column({ space: 4 }) {
      this.sectionTitle($r('app.string.installment_preview_title'), 'installment-preview-title')
      if (this.buildSlices().length === 0) {
        Text($r('app.string.installment_periods_error')).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
          .id('installment-preview-empty')
      } else {
        this.previewSummary()
        if (this.feeMode === 'manual') {
          ForEach(this.buildSlices(), (slice: InstallmentPeriodSlice, index: number) => {
            this.manualFeeRow(slice, index)
          }, (slice: InstallmentPeriodSlice) => ['manual', slice.periodIndex, slice.dueLocalDate,
            slice.principalMinor].join(':'))
        } else if (this.showAllPeriods) {
          ForEach(this.buildSlices(), (slice: InstallmentPeriodSlice) => { this.periodRow(slice); },
            (slice: InstallmentPeriodSlice) => ['view', slice.periodIndex, slice.dueLocalDate,
              slice.principalMinor, slice.plannedFeeMinor].join(':'))
        }
        if (this.feeMode !== 'manual') {
          Row() {
            Text(this.showAllPeriods ? $r('app.string.installment_hide_periods') : $r('app.string.installment_view_periods'))
              .fontSize('13fp').fontColor($r('app.color.xq_font_emphasize')).layoutWeight(1)
            if (this.showAllPeriods) {
              Image($r('app.media.lucide_chevron_up1')).width(14).height(14)
                .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
            } else {
              Image($r('app.media.lucide_chevron_down1')).width(14).height(14)
                .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
            }
          }.width('100%').constraintSize({ minHeight: 40 }).alignItems(VerticalAlign.Center)
            .id('installment-preview-toggle')
            .onClick(() => { if (!this.saving) { this.showAllPeriods = !this.showAllPeriods; } })
        }
      }
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('installment-preview-card')
  }

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            this.sourceCard()
            this.principalCard()
            this.periodsCard()
            this.dueCard()
            this.feeCard()
            this.previewCard()
            if (this.saveError.length > 0) {
              Text(this.saveError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 })
                .id('installment-save-error')
            }
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 88 })
        }.id('installment-edit-scroll').width('100%').layoutWeight(1).align(Alignment.Top)
          .scrollBar(BarState.Off).clip(false).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        Column() {
          Button($r('app.string.installment_save'), { type: ButtonType.Capsule })
            .width('100%').constraintSize({ minHeight: 44 }).fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(!this.saving).id('installment-save-button').onClick(() => { this.save(); })
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.installment_create_title') },
          divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'installment-edit-close', action: (): void => { if (!this.saving) { this.onClose(); } } } },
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
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('installment-edit-page')
  }
}
