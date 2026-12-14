import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { MoneyAmountField } from './MoneyAmountField';
import { AmountKeyboard } from './AmountKeyboard';
import { currencyUnit } from '../core/money/Currencies';
import { validManualRate } from '../core/money/CurrencySettings';
import { ExchangeRate } from '../core/money/ExchangeRate';
import { OfficialExchangeRates } from '../data/exchange/OfficialExchangeRates';
import { util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { EntryDetail } from '../domain/model/EntryDetail';
import { LedgerAccount } from '../domain/model/LedgerSnapshot';
import { ExpenseRecovery, RecoveryCommand, RecoveryKind, recoveryError } from '../domain/model/ExpenseRecovery';
import { ExpenseShareMemberView, ShareRefundAllocationInput, ShareRefundAllocationView } from '../domain/model/ExpenseShare';
import { allocateRecoveryBookParts, recoveryAllocationRange } from '../domain/model/RecoveryAllocation';
import { ExpenseLineView, RecoveryLineAllocationInput, RecoveryLineAllocationView } from '../domain/model/ExpenseLine';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { Money } from '../core/money/Money';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { InlineFieldLabel } from './FormFieldContainer';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';

export type RecoveryMenuAction = RecoveryKind | 'togglePending';

/** Connects the title-bar menu to the existing receipt panel without recreating the form. */
export class ExpenseRecoveryController {
  private handler: ((action: RecoveryMenuAction) => void) | undefined = undefined;
  attach(handler: (action: RecoveryMenuAction) => void): void { this.handler = handler; }
  detach(handler: (action: RecoveryMenuAction) => void): void {
    if (this.handler === handler) { this.handler = undefined; }
  }
  request(action: RecoveryMenuAction): void { this.handler?.(action); }
}

@Component
export struct ExpenseRecoveryPanel {
  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  @Require @Prop entry: EntryDetail;
  @Prop sheetMaterial: SystemUiMaterial | undefined = undefined;
  @Prop accounts: LedgerAccount[] = [];
  workspace: LedgerWorkspace | undefined = undefined;
  onChanged: () => Promise<void> = async () => {};
  controller: ExpenseRecoveryController | undefined = undefined;
  onBusyChange: (busy: boolean) => void = () => {};
  @State private showForm: boolean = false;
  @State private formBottomInset: number = 0;
  @State @Watch('workingChanged') private working: boolean = false;
  @State private kind: RecoveryKind = 'refund';
  @State private amountText: string = '';
  @State private dateText: string = '';
  @State private timeText: string = '';
  @State private noteText: string = '';
  @State private accountRate: string = '';
  @State private actualAccount: string = '';
  @State private rateDate: string = '';
  @State private rateSource: string = 'manual';
  @State private accountId: string = '';
  @State private formError: string = '';
  @State private amountError: string = '';
  @State private lineAmountTexts: string[] = [];
  @State private lineError: string = '';
  @State private memberRefundTexts: string[] = [];
  @State private memberRefundError: string = '';
  @State private lineRowsVersion: number = 0;
  @State private memberRowsVersion: number = 0;
  private lineAllocationsEdited: boolean = false;
  private memberRefundsEdited: boolean = false;
  private active: boolean = false;
  private formInsetRequest: number = 0;
  private readonly formScroller: Scroller = new Scroller();
  private readonly amountController: TextInputController = new TextInputController();
  private readonly noteController: TextInputController = new TextInputController();
  private readonly accountRateController: TextInputController = new TextInputController();
  private lineInputControllers: TextInputController[] = [];
  private memberInputControllers: TextInputController[] = [];
  private editing: ExpenseRecovery | undefined = undefined;
  private draftId: string = '';

  private readonly menuHandler = (action: RecoveryMenuAction): void => {
    if (!this.active || this.working || this.showForm || this.remaining() <= BigInt(0)) { return; }
    if (action === 'togglePending') { this.togglePending(); }
    else { this.open(action); }
  };

  aboutToAppear(): void { this.active = true; this.controller?.attach(this.menuHandler); }
  aboutToDisappear(): void {
    this.active = false; this.stopInputs(); this.controller?.detach(this.menuHandler); this.onBusyChange(false);
  }
  private workingChanged(): void { this.onBusyChange(this.working); }

  private stopInputs(): void {
    this.amountController.stopEditing(); this.noteController.stopEditing(); this.accountRateController.stopEditing();
    for (const controller of this.lineInputControllers) { controller.stopEditing(); }
    for (const controller of this.memberInputControllers) { controller.stopEditing(); }
  }

  private lineControllerAt(index: number): TextInputController {
    while (this.lineInputControllers.length <= index) { this.lineInputControllers.push(new TextInputController()); }
    return this.lineInputControllers[index];
  }

  private memberControllerAt(index: number): TextInputController {
    while (this.memberInputControllers.length <= index) { this.memberInputControllers.push(new TextInputController()); }
    return this.memberInputControllers[index];
  }

  private decimalReady(text: string, unit: CurrencyUnit): boolean {
    try { ExpenseAmountInput.nonnegative(text.length > 0 ? text : '0', unit); return true; } catch (_) { return false; }
  }

  private pressAccountRate(key: string): void {
    if (key === '保存') { this.accountRateController.stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.accountRate, key, 12);
    if (next !== this.accountRate) { this.accountRate = next; this.rateSource = 'manual'; this.rateDate = this.dateText; }
  }

  private pressLineAmount(index: number, key: string): void {
    if (key === '保存') { this.lineControllerAt(index).stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.lineAmountTexts[index], key, currencyUnit(this.entry.currencyId).scale);
    if (next !== this.lineAmountTexts[index]) {
      const texts = this.lineAmountTexts.slice();
      texts[index] = next;
      this.lineAmountTexts = texts;
      this.lineAllocationsEdited = true;
      this.lineError = '';
    }
  }

  private pressMemberRefund(index: number, key: string): void {
    if (key === '保存') { this.memberControllerAt(index).stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.memberRefundTexts[index], key, currencyUnit(this.entry.currencyId).scale);
    if (next !== this.memberRefundTexts[index]) {
      const texts = this.memberRefundTexts.slice();
      texts[index] = next;
      this.memberRefundTexts = texts;
      this.memberRefundsEdited = true;
      this.memberRefundError = '';
    }
  }

  @Builder
  private accountRateKeypad() {
    AmountKeyboard({ prefix: 'recovery-account-rate', disabled: this.working,
      canSubmit: this.accountRate.length === 0 || validManualRate(this.accountRate),
      onDismiss: () => { this.accountRateController.stopEditing(); },
      onKey: (key: string) => { this.pressAccountRate(key); } })
  }

  @Builder
  private lineAmountKeypad(index: number) {
    AmountKeyboard({ prefix: 'recovery-line-allocation-' + index, disabled: this.working,
      canSubmit: this.decimalReady(this.lineAmountTexts[index], currencyUnit(this.entry.currencyId)),
      onDismiss: () => { this.lineControllerAt(index).stopEditing(); },
      onKey: (key: string) => { this.pressLineAmount(index, key); } })
  }

  @Builder
  private memberRefundKeypad(index: number) {
    AmountKeyboard({ prefix: 'recovery-member-refund-' + index, disabled: this.working,
      canSubmit: this.decimalReady(this.memberRefundTexts[index], currencyUnit(this.entry.currencyId)),
      onDismiss: () => { this.memberControllerAt(index).stopEditing(); },
      onKey: (key: string) => { this.pressMemberRefund(index, key); } })
  }

  private decimal(minor: string): string {
    return Money.fromMinorText(minor, currencyUnit(this.entry.currencyId)).toDecimalString();
  }

  private total(kind: string = ''): bigint {
    let value = BigInt(0);
    for (const item of this.entry.recoveries || []) {
      if (kind.length === 0 || item.kind === kind) { value += BigInt(item.amountMinor); }
    }
    return value;
  }

  private remaining(): bigint { return BigInt(this.entry.paidMinor) - this.total(); }
  private available(): bigint { return this.remaining() + BigInt(this.editing?.amountMinor || '0'); }

  private explicitLines(): ExpenseLineView[] {
    return (this.entry.expenseLines || []).filter((line: ExpenseLineView) => line.id.length > 0);
  }

  /** 该明细行当前可退的原币金额：总额扣除存活分配；编辑时排除本回款自身的旧分配。 */
  private lineRemaining(index: number): bigint {
    const lines = this.explicitLines();
    const line = lines[index];
    let refunded = BigInt(line.refundedMinor);
    if (this.editing !== undefined) {
      const own = (this.editing.lineAllocations || []).find((item: RecoveryLineAllocationView) => item.lineId === line.id);
      if (own !== undefined) { refunded -= BigInt(own.amountMinor); }
    }
    return BigInt(line.amountMinor) - refunded;
  }

  private lineAllocationKey(line: ExpenseLineView, index: number): string {
    return [line.id, line.categoryName, line.amountMinor, line.refundedMinor,
      this.decimal(this.lineRemaining(index).toString()), String(this.lineRowsVersion)].join(':');
  }

  /** 按可退上限取整并从末尾向前补足尾差，已退完的行不会分到金额。 */
  private refundDraftParts(amountMinor: bigint, capacities: bigint[]): bigint[] {
    const zero = BigInt(0);
    let remainingTotal = BigInt(0);
    for (const capacity of capacities) { remainingTotal += capacity > zero ? capacity : zero; }
    const target = amountMinor < remainingTotal ? amountMinor : remainingTotal;
    let remainder = target;
    const parts: bigint[] = [];
    for (const capacity of capacities) {
      const part = target > zero && capacity > zero ? target * capacity / remainingTotal : zero;
      parts.push(part);
      remainder -= part;
    }
    for (let i = parts.length - 1; i >= 0 && remainder > zero; i--) {
      const available = capacities[i] - parts[i];
      if (available <= zero) { continue; }
      const extra = available < remainder ? available : remainder;
      parts[i] += extra;
      remainder -= extra;
    }
    return parts;
  }

  /** 金额草稿变化时按剩余可退比例预填各行分配；用户手动改过任一行后停止联动。 */
  private reflowLineAllocations(amountMinor: bigint): void {
    if (this.lineAllocationsEdited) { return; }
    const lines = this.explicitLines();
    if (lines.length <= 1) { return; }
    const parts = this.refundDraftParts(amountMinor, lines.map(
      (_: ExpenseLineView, index: number): bigint => this.lineRemaining(index)));
    this.lineAmountTexts = parts.map((part: bigint): string =>
      Money.fromMinorText(part.toString(), currencyUnit(this.entry.currencyId)).toDecimalString());
    this.lineRowsVersion++;
  }

  private onAmountDraftChanged(): void {
    this.amountError = '';
    this.formError = '';
    try {
      const amount = ExpenseAmountInput.nonnegative(this.amountText, currencyUnit(this.entry.currencyId));
      this.reflowLineAllocations(amount.minor);
      this.reflowMemberRefunds(amount.minor);
    } catch (_) { // 无效草稿保留上一次预填
    }
  }

  private shareMembers(): ExpenseShareMemberView[] {
    return this.entry.shareMembers || [];
  }

  /** 该成员当前可被退款映射冲减的原币金额：份额扣除已冲减；编辑时排除本回款自身的旧映射。 */
  private memberRefundRemaining(member: ExpenseShareMemberView): bigint {
    let refunded = BigInt(member.refundedMinor);
    if (this.editing !== undefined) {
      const own = (this.editing.shareRefunds || []).find((item: ShareRefundAllocationView) => item.memberId === member.id);
      if (own !== undefined) { refunded -= BigInt(own.amountMinor); }
    }
    return BigInt(member.shareMinor) - refunded;
  }

  private memberRefundKey(member: ExpenseShareMemberView): string {
    return [member.id, member.name, String(member.isSelf), member.shareMinor, member.refundedMinor,
      this.decimal(this.memberRefundRemaining(member).toString()), String(this.memberRowsVersion)].join(':');
  }

  /** 金额草稿变化时按剩余可退比例预填各成员映射；用户手动改过任一行后停止联动。 */
  private reflowMemberRefunds(amountMinor: bigint): void {
    if (this.memberRefundsEdited) { return; }
    const members = this.shareMembers();
    if (members.length === 0) { return; }
    const parts = this.refundDraftParts(amountMinor, members.map(
      (member: ExpenseShareMemberView): bigint => this.memberRefundRemaining(member)));
    this.memberRefundTexts = parts.map((part: bigint): string =>
      Money.fromMinorText(part.toString(), currencyUnit(this.entry.currencyId)).toDecimalString());
    this.memberRowsVersion++;
  }

  /** 编辑回款时，旧分配随本次保存替换，不占用本次可退余额。 */
  private refundedBookByItem(byMember: boolean): Map<string, bigint> {
    const totals: Map<string, bigint> = new Map();
    for (const recovery of this.entry.recoveries || []) {
      if (recovery.id === this.editing?.id) { continue; }
      if (byMember) {
        for (const item of recovery.shareRefunds || []) {
          totals.set(item.memberId, (totals.get(item.memberId) || BigInt(0)) + BigInt(item.bookMinor));
        }
      } else {
        for (const item of recovery.lineAllocations || []) {
          totals.set(item.lineId, (totals.get(item.lineId) || BigInt(0)) + BigInt(item.bookMinor));
        }
      }
    }
    return totals;
  }

  /** 与仓库同式的本位币占比公式；显式分配时锚定回款本位币，保证 seal 合计精确。 */
  private recoveryBookAmount(amountMinor: bigint): bigint {
    const paid = BigInt(this.entry.paidMinor);
    const bookPaid = BigInt(this.entry.bookMinor);
    let otherOriginal = BigInt(0);
    let otherBook = BigInt(0);
    for (const item of this.entry.recoveries || []) {
      if (this.editing !== undefined && item.id === this.editing.id) { continue; }
      otherOriginal += BigInt(item.amountMinor);
      otherBook += BigInt(item.bookMinor || item.amountMinor);
    }
    const numerator = bookPaid * (otherOriginal + amountMinor);
    const cumulative = numerator / paid + (numerator % paid * BigInt(2) >= paid ? BigInt(1) : BigInt(0));
    return cumulative - otherBook;
  }

  /** 待报销 = max(0, min(预计 − 已报销, 剩余可回款))；预计留空借用剩余可回款口径。 */
  private pendingReimbursement(): bigint {
    const remaining = this.remaining();
    const expected = this.entry.expectedReimbursementMinor;
    if (expected === undefined) { return remaining > BigInt(0) ? remaining : BigInt(0); }
    let pending = BigInt(expected) - this.total('reimbursement');
    if (pending > remaining) { pending = remaining; }
    if (pending < BigInt(0)) { pending = BigInt(0); }
    return pending;
  }

  /** 报销与退款摘要：有待报销标记、预计金额或任何回款记录时展示。 */
  private summaryVisible(): boolean {
    return this.entry.reimbursementPending === true || this.entry.expectedReimbursementMinor !== undefined ||
      (this.entry.recoveries || []).length > 0;
  }

  @Builder
  private summaryRow(label: Resource, value: string, emphasize: boolean = false) {
    Row({ space: 10 }) {
      Text(label).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      Row({ space: 4 }) {
        Text(this.entry.currencySymbol).fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).margin({ bottom: 1 })
        Text(value).fontFamily('XiaoQiaoDINMedium').fontSize('15fp').maxLines(1).minFontSize('11fp').maxFontSize('15fp')
          .fontColor(emphasize ? this.transactionColor('income') : $r('app.color.xq_font_primary'))
      }.alignItems(VerticalAlign.Bottom)
    }.width('100%').padding({ top: 7, bottom: 7 }).alignItems(VerticalAlign.Center)
  }

  @Builder
  private summaryCard() {
    if (this.summaryVisible()) {
      Column({ space: 0 }) {
        Row({ space: 6 }) {
          Image($r('app.media.lucide_hand_coins1')).width(14).height(14).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
          Text($r('app.string.recovery_31')).fontSize('13fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_secondary'))
        }.width('100%').padding({ top: 9, bottom: 3 })
        if (this.entry.expectedReimbursementMinor !== undefined) {
          this.summaryRow($r('app.string.recovery_26'), this.decimal(this.entry.expectedReimbursementMinor))
        }
        if (this.total('reimbursement') > BigInt(0)) {
          this.summaryRow($r('app.string.recovery_27'), this.decimal(this.total('reimbursement').toString()))
        }
        if (this.total('refund') > BigInt(0)) {
          this.summaryRow($r('app.string.recovery_28'), this.decimal(this.total('refund').toString()))
        }
        this.summaryRow($r('app.string.recovery_29'), this.decimal(this.pendingReimbursement().toString()), true)
        this.summaryRow($r('app.string.recovery_30'), this.decimal(this.remaining() > BigInt(0) ? this.remaining().toString() : '0'))
      }.width('100%').padding(14).borderRadius(14).backgroundColor($r('app.color.xq_app_surface_page'))
        .id('expense-recovery-summary')
    }
  }

  private options(): SelectOption[] {
    const values: SelectOption[] = [{ value: I18nText.get($r('app.string.detail_8')) }];
    for (const account of this.accounts) {
      values.push({ value: account.name + ' · ' + account.currencyId });
    }
    if (this.editing !== undefined && this.editing.accountId.length > 0 &&
      !this.accounts.some((item: LedgerAccount) => item.id === this.editing?.accountId)) {
      values.push({ value: this.editing.accountName + I18nText.get($r('app.string.recovery_1')) });
    }
    return values;
  }

  private accountIds(): string[] {
    const ids = [''];
    for (const account of this.accounts) { ids.push(account.id); }
    if (this.editing !== undefined && this.editing.accountId.length > 0 && !ids.includes(this.editing.accountId)) {
      ids.push(this.editing.accountId);
    }
    return ids;
  }

  private open(kind: RecoveryKind, item?: ExpenseRecovery): void {
    if (this.working) { return; }
    this.editing = item; this.draftId = item?.id || util.generateRandomUUID();
    this.kind = kind; this.amountText = item === undefined ? '' : this.decimal(item.amountMinor);
    const date = item === undefined ? new Date() : new Date(item.occurredAtMs + item.offsetMinutes * 60000);
    const local = item === undefined ? new Date(date.getTime() - date.getTimezoneOffset() * 60000) : date;
    this.dateText = local.toISOString().substring(0, 10); this.timeText = local.toISOString().substring(11, 16);
    this.accountId = item === undefined ? this.entry.accountId || '' : item.accountId;
    if (!this.accountIds().includes(this.accountId)) { this.accountId = ''; }
    this.accountRate = item?.accountFx?.rate || ''; this.rateDate = item?.accountFx?.date || ''; this.rateSource = item?.accountFx?.source || 'manual';
    this.actualAccount = item?.accountMinor !== undefined && item.accountCurrencyId !== undefined && item.accountCurrencyId !== this.entry.currencyId ? Money.fromMinorText(item.accountMinor, currencyUnit(item.accountCurrencyId)).toDecimalString() : '';
    this.noteText = item?.note || ''; this.formError = ''; this.amountError = ''; this.lineError = '';
    const lines = this.explicitLines();
    if (lines.length > 1 && item !== undefined && (item.lineAllocations || []).length > 0) {
      this.lineAmountTexts = lines.map((line: ExpenseLineView) => {
        const own = (item.lineAllocations || []).find((alloc: RecoveryLineAllocationView) => alloc.lineId === line.id);
        return own === undefined ? '0' : this.decimal(own.amountMinor);
      });
      this.lineAllocationsEdited = true;
    } else {
      this.lineAmountTexts = lines.map((_line: ExpenseLineView) => '0');
      this.lineAllocationsEdited = false;
      if (item !== undefined) { this.reflowLineAllocations(BigInt(item.amountMinor)); }
    }
    const members = this.shareMembers();
    if (members.length > 0) {
      if (item !== undefined && (item.shareRefunds || []).length > 0) {
        this.memberRefundTexts = members.map((member: ExpenseShareMemberView) => {
          const own = (item.shareRefunds || []).find((alloc: ShareRefundAllocationView) => alloc.memberId === member.id);
          return own === undefined ? '0' : this.decimal(own.amountMinor);
        });
        this.memberRefundsEdited = true;
      } else {
        this.memberRefundTexts = members.map((_member: ExpenseShareMemberView) => '0');
        this.memberRefundsEdited = false;
        if (item !== undefined) { this.reflowMemberRefunds(BigInt(item.amountMinor)); }
      }
    }
    this.memberRefundError = '';
    this.formBottomInset = 0;
    this.formInsetRequest++;
    this.showForm = true;
  }

  private toast(message: string): void {
    try { this.getUIContext().getPromptAction().showToast({ message: message }); }
    catch (error) { Diag.error('ExpenseRecoveryPanel.toast', error); }
  }

  private async refresh(): Promise<void> {
    try { await this.onChanged(); }
    catch (_) { this.toast(I18nText.get($r('app.string.recovery_2'))); }
  }

  private accountLabel(): string {
    const index = Math.max(0, this.accountIds().indexOf(this.accountId));
    const value = this.options()[index].value;
    return typeof value === 'string' ? value : I18nText.get($r('app.string.recovery_3'));
  }

  private kindLabel(): string { return this.kind === 'refund' ? I18nText.get($r('app.string.recovery_4')) : I18nText.get($r('app.string.recovery_5')); }

  private pickAccount(): void {
    if (this.working) { return; }
    this.stopInputs();
    const ids = this.accountIds();
    const names = this.options().map((option: SelectOption) => typeof option.value === 'string' ? option.value : I18nText.get($r('app.string.recovery_3')));
    this.getUIContext().showTextPickerDialog({ range: names, selected: Math.max(0, ids.indexOf(this.accountId)),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onAccept: (result: TextPickerResult) => {
        if (!this.active || !this.showForm) { return; }
        const index = typeof result.index === 'number' ? result.index : result.index[0];
        this.accountId = ids[index] || ''; this.accountRate = ''; this.actualAccount = '';
      }
    });
  }

  private pickDateTime(): void {
    if (this.working) { return; }
    this.stopInputs();
    let accepted: Date | undefined = undefined;
    this.getUIContext().showDatePickerDialog({ selected: new Date(this.dateText + 'T' + this.timeText + ':00'),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => { accepted = date; },
      onDidDisappear: () => {
        if (!this.active || !this.showForm || accepted === undefined) { return; }
        this.pickTime(accepted);
      }
    });
  }

  private pickTime(selectedDate: Date): void {
    const dateText = `${selectedDate.getFullYear()}-${String(selectedDate.getMonth() + 1).padStart(2, '0')}-${String(selectedDate.getDate()).padStart(2, '0')}`;
    this.getUIContext().showTimePickerDialog({ selected: new Date(dateText + 'T' + this.timeText + ':00'), useMilitaryTime: true,
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onAccept: (result: TimePickerResult) => {
        if (!this.active || !this.showForm) { return; }
        this.dateText = dateText;
        this.timeText = String(result.hour ?? 0).padStart(2, '0') + ':' + String(result.minute ?? 0).padStart(2, '0');
      }
    });
  }

  private validateAmount(): Money | undefined {
    this.amountError = '';
    try {
      const amount = ExpenseAmountInput.nonnegative(this.amountText, currencyUnit(this.entry.currencyId));
      amount.toSafeMinorNumber();
      if (amount.minor <= BigInt(0)) { this.amountError = I18nText.get($r('app.string.recovery_6')); return undefined; }
      if (amount.minor > this.available()) {
        this.amountError = I18nText.format(this.kind === 'refund' ? $r('app.string.recovery_max_refund') : $r('app.string.recovery_max_reimburse'),
          this.entry.currencyCode, this.decimal(this.available().toString()));
        return undefined;
      }
      return amount;
    } catch (_) { this.amountError = I18nText.get($r('app.string.recovery_7')); return undefined; }
  }

  private async loadAccountRate(): Promise<void> {
    if (this.working) { return; }
    const target = this.accounts.find((item: LedgerAccount) => item.id === this.accountId)?.currencyId;
    if (target === undefined) { return; }
    this.working = true;
    try {
      const quote = await OfficialExchangeRates.quote(this.entry.currencyId, target, this.dateText);
      if (this.active) { this.accountRate = quote.rate; this.rateDate = quote.date; this.rateSource = quote.source; }
    } catch (_) { if (this.active) { this.formError = I18nText.get($r('app.string.recovery_8')); } }
    finally { if (this.active) { this.working = false; } }
  }

  private async save(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.working) { return; }
    const amount = this.validateAmount();
    if (amount === undefined) { this.formScroller.scrollTo({ xOffset: 0, yOffset: 0 }); return; }
    this.stopInputs();
    this.working = true; this.formError = '';
    try {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(this.dateText) || !/^([01][0-9]|2[0-3]):[0-5][0-9]$/.test(this.timeText)) {
        throw new Error('INVALID_RECOVERY');
      }
      const date = new Date(this.dateText + 'T' + this.timeText + ':00');
      const lines = this.explicitLines();
      const members = this.shareMembers();
      const lineParts: bigint[] = [];
      const memberParts: bigint[] = [];
      const lineOriginal = lines.map((_: ExpenseLineView, index: number): bigint => this.lineRemaining(index));
      const memberOriginal = members.map((member: ExpenseShareMemberView): bigint => this.memberRefundRemaining(member));
      if (lines.length > 0) {
        let allocated = BigInt(0);
        for (let i = 0; i < lines.length; i++) {
          let part = amount.minor;
          if (lines.length > 1) {
            try { part = ExpenseAmountInput.nonnegative(this.lineAmountTexts[i] || '0', currencyUnit(this.entry.currencyId)).minor; }
            catch (_) { part = BigInt(-1); }
          }
          if (part < BigInt(0)) { this.lineError = I18nText.get($r('app.string.recovery_7')); return; }
          if (part > lineOriginal[i]) { this.lineError = I18nText.get($r('app.string.split_err_allocation_exceeds')); return; }
          lineParts.push(part);
          allocated += part;
        }
        if (allocated !== amount.minor) { this.lineError = I18nText.get($r('app.string.split_err_allocation_incomplete')); return; }
      }
      if (members.length > 0) {
        let allocated = BigInt(0);
        for (let i = 0; i < members.length; i++) {
          let part = BigInt(0);
          try { part = ExpenseAmountInput.nonnegative(this.memberRefundTexts[i] || '0', currencyUnit(this.entry.currencyId)).minor; }
          catch (_) { part = BigInt(-1); }
          if (part < BigInt(0)) { this.memberRefundError = I18nText.get($r('app.string.recovery_7')); return; }
          if (part > memberOriginal[i]) { this.memberRefundError = I18nText.get($r('app.string.share_err_allocation_exceeds')); return; }
          memberParts.push(part);
          allocated += part;
        }
        if (allocated !== amount.minor) { this.memberRefundError = I18nText.get($r('app.string.split_err_allocation_incomplete')); return; }
      }

      let lineAllocations: RecoveryLineAllocationInput[] | undefined = undefined;
      let memberRefunds: ShareRefundAllocationInput[] | undefined = undefined;
      let bookMinorPin: string | undefined = undefined;
      if (lineParts.length > 0 || memberParts.length > 0) {
        const lineRefunded = this.refundedBookByItem(false);
        const memberRefunded = this.refundedBookByItem(true);
        const lineBook = lines.map((line: ExpenseLineView): bigint =>
          BigInt(line.bookMinor) - (lineRefunded.get(line.id) || BigInt(0)));
        const memberBook = members.map((member: ExpenseShareMemberView): bigint =>
          BigInt(member.bookShareMinor) - (memberRefunded.get(member.id) || BigInt(0)));
        const lineRange = recoveryAllocationRange(lineParts, lineOriginal, lineBook);
        const memberRange = recoveryAllocationRange(memberParts, memberOriginal, memberBook);
        let bookAmount = this.recoveryBookAmount(amount.minor);
        if (this.entry.currencyId !== this.entry.bookCurrencyId) {
          const minimum = lineRange.minimum > memberRange.minimum ? lineRange.minimum : memberRange.minimum;
          let maximum = lineParts.length > 0 ? lineRange.maximum : memberRange.maximum;
          if (memberParts.length > 0 && memberRange.maximum < maximum) { maximum = memberRange.maximum; }
          if (minimum > maximum) { throw new Error('RECOVERY_ALLOCATION_CONFLICT'); }
          bookAmount = bookAmount < minimum ? minimum : bookAmount > maximum ? maximum : bookAmount;
        }
        if (lineParts.length > 0) {
          const bookParts = allocateRecoveryBookParts(lineParts, lineOriginal, lineBook, amount.minor, bookAmount);
          if (bookParts === undefined) { this.lineError = I18nText.get($r('app.string.split_err_allocation_exceeds')); return; }
          lineAllocations = [];
          for (let i = 0; i < lines.length; i++) {
            if (lineParts[i] > BigInt(0)) {
              lineAllocations.push({ lineId: lines[i].id, amountMinor: lineParts[i].toString(), bookMinor: bookParts[i].toString() });
            }
          }
        }
        if (memberParts.length > 0) {
          const bookParts = allocateRecoveryBookParts(memberParts, memberOriginal, memberBook, amount.minor, bookAmount);
          if (bookParts === undefined) { this.memberRefundError = I18nText.get($r('app.string.share_err_allocation_exceeds')); return; }
          memberRefunds = [];
          for (let i = 0; i < members.length; i++) {
            if (memberParts[i] > BigInt(0)) {
              memberRefunds.push({ memberId: members[i].id, amountMinor: memberParts[i].toString(), bookMinor: bookParts[i].toString() });
            }
          }
        }
        bookMinorPin = bookAmount.toString();
      }
      const command: RecoveryCommand = { id: this.draftId, transactionId: this.entry.id, bookId: this.entry.bookId,
        kind: this.kind, amountMinor: amount.minor.toString(), accountId: this.accountId,
        occurredAtMs: date.getTime(), localDate: this.dateText, offsetMinutes: -date.getTimezoneOffset(), note: this.noteText,
        bookMinor: bookMinorPin, lineAllocations: lineAllocations, shareMemberRefunds: memberRefunds,
        expectedRevision: this.editing?.revision };
      const target = this.accounts.find((item: LedgerAccount) => item.id === this.accountId)?.currencyId || this.editing?.accountCurrencyId || this.entry.currencyId;
      if (target !== this.entry.currencyId) {
        command.accountMinor = (this.actualAccount ? ExpenseAmountInput.nonnegative(this.actualAccount, currencyUnit(target)) :
          new ExchangeRate(currencyUnit(this.entry.currencyId), currencyUnit(target), this.accountRate).convert(amount)).minor.toString();
        command.accountFx = { rate: this.accountRate, source: this.rateSource, date: this.rateDate || this.dateText, actual: this.actualAccount.length > 0 };
      }
      await workspace.saveRecovery(command);
      // 实际报销超过预计但仍在可回款上限内：允许记录，仅提示「高于预计」。
      if (this.kind === 'reimbursement' && this.entry.expectedReimbursementMinor !== undefined &&
        this.total('reimbursement') + amount.minor > BigInt(this.entry.expectedReimbursementMinor)) {
        this.toast(I18nText.get($r('app.string.recovery_32')));
      }
      this.showForm = false;
      await this.refresh();
    } catch (error) {
      if ((error as Error).message.includes('RECOVERY_EXCEEDS_PAID')) {
        this.amountError = recoveryError(error as Error);
        this.formScroller.scrollTo({ xOffset: 0, yOffset: 0 });
      }
      else { this.formError = recoveryError(error as Error); }
    }
    finally { this.working = false; }
  }

  private async remove(item: ExpenseRecovery): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.working) { return; }
    let confirmed = false;
    try {
      const choice = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.recovery_9'),
        message: item.kind === 'refund' ? $r('app.string.recovery_delete_refund', this.entry.currencyCode, this.decimal(item.amountMinor)) :
          $r('app.string.recovery_delete_reimburse', this.entry.currencyCode, this.decimal(item.amountMinor)),
        buttons: [{ text: $r('app.string.calib_9'), color: '#666666' }, { text: $r('app.string.catmgmt_13'), color: '#E84026' }] });
      confirmed = choice.index === 1;
    } catch (_) { return; }
    if (!confirmed) { return; }
    this.working = true;
    try {
      await workspace.deleteRecovery(item.id, item.revision);
      this.stopInputs(); this.showForm = false;
      await this.refresh();
    } catch (error) { this.toast(recoveryError(error as Error)); }
    finally { this.working = false; }
  }

  private receiptTime(item: ExpenseRecovery): string {
    const date = new Date(item.occurredAtMs + item.offsetMinutes * 60000);
    return item.localDate + ' ' + String(date.getUTCHours()).padStart(2, '0') + ':' + String(date.getUTCMinutes()).padStart(2, '0');
  }

  private async togglePending(): Promise<void> {
    if (this.workspace === undefined || this.working) { return; }
    this.working = true;
    try {
      await this.workspace.setReimbursementPending(this.entry.id, this.entry.revision, !this.entry.reimbursementPending);
      await this.refresh();
    } catch (error) { this.toast(recoveryError(error as Error)); }
    finally { this.working = false; }
  }

  private async measureFormBottomInset(): Promise<void> {
    if (!this.active || !this.showForm) { return; }
    const request = ++this.formInsetRequest;
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) {
      Diag.error('ExpenseRecoveryPanel.measureFormBottomInset', error);
    }
    if (request === this.formInsetRequest && this.active && this.showForm) {
      this.formBottomInset = inset;
    }
  }

  private formSheetOptions(): SheetOptions {
    const options: SheetOptions = {
      height: '85%', showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      onAppear: () => { this.measureFormBottomInset(); },
      shouldDismiss: (action: SheetDismiss) => {
        if (!this.working) { this.stopInputs(); action.dismiss(); }
      }
    };
    if (this.sheetMaterial !== undefined) {
      applyPopupMaterial(options, this.sheetMaterial);
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  @Builder
  private typeOption(kind: RecoveryKind, label: string) {
    Button(label, { type: ButtonType.Capsule }).layoutWeight(1).height(36).fontSize('14fp')
      .fontColor(this.kind === kind ? $r('app.color.xq_font_primary') : $r('app.color.xq_font_secondary'))
      .backgroundColor(this.kind === kind ? $r('app.color.xq_app_surface_card') : Color.Transparent)
      .accessibilityText(label + (this.kind === kind ? I18nText.get($r('app.string.recovery_10')) : ''))
      .onClick(() => { this.kind = kind; this.amountError = ''; this.formError = ''; })
  }

  @Builder
  private chevron() {
    Image($r('app.media.lucide_chevron_right1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
  }

  @Builder
  private form() {
    HdsNavigation() {
      Column({ space: 0 }) {
        Scroll(this.formScroller) {
        Column({ space: 20 }) {
          Row({ space: 4 }) {
            this.typeOption('refund', I18nText.get($r('app.string.recovery_4')))
            this.typeOption('reimbursement', I18nText.get($r('app.string.recovery_5')))
          }.padding(4).width('100%').borderRadius(24).backgroundColor($r('app.color.xq_app_surface_page'))
          Column({ space: 8 }) {
            Text(I18nText.get($r('app.string.recovery_12')) + this.entry.currencyCode).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              .padding({ left: 8, right: 8 })
            MoneyAmountField({ value: this.amountText, fieldId: 'recovery-amount', currency: currencyUnit(this.entry.currencyId),
              currencySymbol: this.entry.currencySymbol, symbolSize: 22,
              controller: this.amountController, fontSize: '36fp', fontFamily: 'XiaoQiaoDINBold', fieldHeight: 60,
              placeholder: '0.00', disabled: this.working,
              onChange: () => { this.onAmountDraftChanged(); } })
              .padding({ left: 8, right: 8 })
            Row({ space: 8 }) {
              Text(this.kind === 'refund' ? $r('app.string.recovery_hint_refund', this.entry.currencyCode, this.decimal(this.available().toString())) :
                $r('app.string.recovery_hint_reimburse', this.entry.currencyCode, this.decimal(this.available().toString())))
                .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
                .padding({ left: 8 })
              Button($r('app.string.recovery_13'), { type: ButtonType.Capsule }).height(32).padding({ left: 10, right: 10 }).fontSize('12fp')
                .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
                .onClick(() => { this.amountText = this.decimal(this.available().toString()); this.onAmountDraftChanged(); })
            }.width('100%')
            if (this.accountId && (this.accounts.find((item: LedgerAccount) => item.id === this.accountId)?.currencyId || this.editing?.accountCurrencyId) !== this.entry.currencyId) {
              TextInput({ text: this.accountRate, placeholder: $r('app.string.recovery_14'), controller: this.accountRateController })
                .fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).padding({ left: 14, right: 14 }).caretColor($r('app.color.xq_brand'))
                .backgroundColor($r('app.color.xq_exchange_form_field_background'))
                .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
                .enabled(!this.working).copyOption(CopyOptions.None).selectionMenuHidden(true)
                .customKeyboard(this.accountRateKeypad(), { supportAvoidance: true })
                .onWillInsert((value: InsertValue): boolean => {
                  for (const character of value.insertValue) { this.pressAccountRate(character); }
                  return false;
                })
                .onWillDelete((): boolean => { this.pressAccountRate('⌫'); return false; })
              MoneyAmountField({ value: this.actualAccount, fieldId: 'recovery-actual-account',
                currency: currencyUnit(this.accounts.find((item: LedgerAccount) => item.id === this.accountId)?.currencyId || this.editing?.accountCurrencyId || this.entry.currencyId),
                fontSize: '14fp', allowEmpty: true, placeholder: I18nText.get($r('app.string.recovery_15')), disabled: this.working })
              Button($r('app.string.recovery_16')).fontSize('13fp').backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_emphasize'))
                .enabled(!this.working).onClick(() => { this.loadAccountRate(); })
            }
            if (this.amountError.length > 0) {
              Text(this.amountError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').id('recovery-amount-error')
                .padding({ left: 8, right: 8 })
            }
          }.width('100%').padding({ top: 4, bottom: 4 })
          if (this.explicitLines().length > 1) {
            Column({ space: 10 }) {
              Text($r('app.string.refund_line_sources')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              ForEach(this.explicitLines(), (line: ExpenseLineView, index: number) => {
                Column({ space: 4 }) {
                  Row({ space: 10 }) {
                    Text(line.categoryName).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                      .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    TextInput({ text: this.lineAmountTexts[index], controller: this.lineControllerAt(index) }).fontSize('14fp')
                      .height(44).width(124).padding({ left: 12, right: 12 }).textAlign(TextAlign.End)
                      .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
                      .backgroundColor($r('app.color.xq_exchange_form_field_background'))
                      .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
                      .enabled(!this.working).copyOption(CopyOptions.None).selectionMenuHidden(true)
                      .customKeyboard(this.lineAmountKeypad(index), { supportAvoidance: true })
                      .onWillInsert((value: InsertValue): boolean => {
                        for (const character of value.insertValue) { this.pressLineAmount(index, character); }
                        return false;
                      })
                      .onWillDelete((): boolean => { this.pressLineAmount(index, '⌫'); return false; })
                      .id('recovery-line-allocation-' + index)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Text(I18nText.format($r('app.string.recovery_line_remaining'),
                    this.decimal(this.lineRemaining(index).toString())))
                    .fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                }.width('100%')
              }, (line: ExpenseLineView, index: number) => this.lineAllocationKey(line, index))
              if (this.lineError.length > 0) {
                Text(this.lineError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
                  .id('recovery-line-allocation-error')
              }
            }.width('100%').padding(12).borderRadius(14)
              .backgroundColor($r('app.color.xq_exchange_form_panel_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
              .id('recovery-line-allocations')
          }
          if (this.shareMembers().length > 0) {
            Column({ space: 10 }) {
              Text($r('app.string.share_refund_members_title')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              ForEach(this.shareMembers(), (member: ExpenseShareMemberView, index: number) => {
                Column({ space: 4 }) {
                  Row({ space: 10 }) {
                    Text(member.name + (member.isSelf ? '（' + I18nText.get($r('app.string.share_self_name')) + '）' : '')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                      .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    TextInput({ text: this.memberRefundTexts[index], controller: this.memberControllerAt(index) }).fontSize('14fp')
                      .height(44).width(124).padding({ left: 12, right: 12 }).textAlign(TextAlign.End)
                      .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
                      .backgroundColor($r('app.color.xq_exchange_form_field_background'))
                      .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
                      .enabled(!this.working).copyOption(CopyOptions.None).selectionMenuHidden(true)
                      .customKeyboard(this.memberRefundKeypad(index), { supportAvoidance: true })
                      .onWillInsert((value: InsertValue): boolean => {
                        for (const character of value.insertValue) { this.pressMemberRefund(index, character); }
                        return false;
                      })
                      .onWillDelete((): boolean => { this.pressMemberRefund(index, '⌫'); return false; })
                      .id('recovery-member-refund-' + index)
                  }.width('100%').alignItems(VerticalAlign.Center)
                  Text(I18nText.format($r('app.string.share_refund_member_remaining'),
                    this.decimal(this.memberRefundRemaining(member).toString())))
                    .fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                }.width('100%')
              }, (member: ExpenseShareMemberView) => this.memberRefundKey(member))
              if (this.memberRefundError.length > 0) {
                Text(this.memberRefundError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
                  .id('recovery-member-refund-error')
              }
            }.width('100%').padding(12).borderRadius(14)
              .backgroundColor($r('app.color.xq_exchange_form_panel_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
              .id('recovery-member-refunds')
          }
          Column({ space: 0 }) {
            Row({ space: 10 }) {
              Image($r('app.media.lucide_wallet_cards1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
              Text(I18nText.get($r('app.string.recovery_3'))).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              Blank()
              Text(this.accountLabel()).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                .textAlign(TextAlign.End).maxLines(2).constraintSize({ maxWidth: '50%' })
              this.chevron()
            }.width('100%').constraintSize({ minHeight: 56 }).onClick(() => { this.pickAccount(); })
              .accessibilityText(I18nText.get($r('app.string.recovery_17')) + this.accountLabel()).id('recovery-account')
            Divider().color($r('app.color.xq_comp_divider'))
            Row({ space: 10 }) {
              Image($r('app.media.lucide_calendar_check1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
              Text($r('app.string.recovery_18')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              Blank()
              Text(this.dateText + ' ' + this.timeText).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                .textAlign(TextAlign.End).maxLines(2).constraintSize({ maxWidth: '56%' })
              this.chevron()
            }.width('100%').constraintSize({ minHeight: 56 }).onClick(() => { this.pickDateTime(); })
              .accessibilityText($r('app.string.recovery_19')).id('recovery-date')
          }.padding({ left: 12, right: 12 }).width('100%').borderRadius(14)
            .backgroundColor($r('app.color.xq_exchange_form_panel_background'))
            .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
          Row({ space: 12 }) {
            InlineFieldLabel({ label: I18nText.get($r('app.string.detail_39')) })
              .margin({ left: 8 })
            TextInput({ text: this.noteText, placeholder: $r('app.string.recovery_20'), controller: this.noteController })
              .layoutWeight(1).height(48).fontSize('14fp').placeholderFont({ size: '14fp' }).maxLength(500).fontColor($r('app.color.xq_font_primary'))
              .padding({ left: 14, right: 14 }).caretColor($r('app.color.xq_brand'))
              .backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
              .onChange((value: string) => { this.noteText = value; }).onSubmit(() => { this.noteController.stopEditing(); })
          }.width('100%').alignItems(VerticalAlign.Center)
          Text(this.editing?.balanceMode === 'preserve' ? $r('app.string.recovery_21') :
            $r('app.string.recovery_22'))
            .fontSize('12fp').lineHeight('18fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
            .padding({ left: 8, right: 8 })
        }.width('100%').padding({ bottom: 16 }).enabled(!this.working)
        }.layoutWeight(1).width('100%').align(Alignment.Top)
          .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
          .onAppear(() => { this.formScroller.scrollTo({ xOffset: 0, yOffset: 0 }); })
        Column({ space: 8 }) {
          if (this.formError.length > 0) {
            Text(this.formError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 })
          }
          Button(this.working ? $r('app.string.accksort_9') : this.editing === undefined ? I18nText.get($r('app.string.recovery_23')) + this.kindLabel() : $r('app.string.editor_109'), { type: ButtonType.Capsule })
            .height(48).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.working)
            .onClick(() => { this.save(); }).id('recovery-save')
          if (this.editing !== undefined) {
            Button(I18nText.get($r('app.string.recovery_24')) + this.kindLabel(), { type: ButtonType.Capsule }).height(36).width('100%').fontSize('13fp')
              .fontColor($r('app.color.xq_warning')).backgroundColor(Color.Transparent).enabled(!this.working)
              .onClick(() => { const item = this.editing; if (item !== undefined) { this.remove(item); } }).id('recovery-delete')
          }
        }.width('100%').padding({ top: 12 }).margin({ bottom: this.formBottomInset })
      }.padding({ left: 16, right: 16, top: 12 }).width('100%').height('100%')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .onAreaChange((previous: Area, current: Area) => {
          if (previous.width !== current.width || previous.height !== current.height) { this.measureFormBottomInset(); }
        })
        .onDisAppear(() => { this.stopInputs(); })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: I18nText.get(this.editing === undefined ? $r('app.string.recovery_11') : $r('app.string.catmgmt_33')) + this.kindLabel() },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.stopInputs(); this.showForm = false; }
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
      .bindToScrollable([this.formScroller])
  }

  build() {
    Column({ space: 10 }) {
      this.summaryCard()
      ForEach(this.entry.recoveries || [], (item: ExpenseRecovery) => {
        Column({ space: 8 }) {
          Row({ space: 10 }) {
            Column({ space: 5 }) {
              Text(item.kind === 'refund' ? $r('app.string.recovery_4') : $r('app.string.recovery_25')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
              Text(this.receiptTime(item)).fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).maxLines(2)
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            Column({ space: 5 }) {
              Row({ space: 4 }) {
                Text('+ ' + this.entry.currencySymbol).fontSize('12fp').fontColor(this.transactionColor('income')).margin({ bottom: 1 }).flexShrink(0)
                Text(this.decimal(item.amountMinor)).fontFamily('XiaoQiaoDINMedium').fontSize('17fp')
                  .fontColor(this.transactionColor('income')).maxLines(1).minFontSize('12fp').maxFontSize('17fp').flexShrink(1)
              }.alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.End)
              Text(item.accountName).fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.End)
            }.constraintSize({ maxWidth: '44%' }).alignItems(HorizontalAlign.End)
            this.chevron()
          }.width('100%')
          if (item.note.length > 0) {
            Text(item.note).fontSize('12fp').lineHeight('18fp').fontColor($r('app.color.xq_font_secondary'))
              .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
          }
        }.width('100%').padding(14).borderRadius(14).backgroundColor($r('app.color.xq_app_surface_page'))
          .accessibilityText(item.kind === 'refund' ? $r('app.string.recovery_edit_refund', this.decimal(item.amountMinor), this.receiptTime(item), item.accountName) :
            $r('app.string.recovery_edit_reimburse', this.decimal(item.amountMinor), this.receiptTime(item), item.accountName))
          .onClick(() => { this.open(item.kind, item); }).id('recovery-item-' + item.id)
      }, (item: ExpenseRecovery) => JSON.stringify([item.id, item.revision, item.transactionId, item.kind,
        item.amountMinor, item.bookMinor || '', item.accountId, item.accountName, item.localDate, item.occurredAtMs,
        item.offsetMinutes, item.note, item.balanceMode]))
    }.width('100%').padding({ top: this.summaryVisible() || (this.entry.recoveries || []).length > 0 ? 16 : 0,
      bottom: (this.entry.recoveries || []).length > 0 ? 12 : 0 }).enabled(!this.working && this.workspace !== undefined)
      .id('expense-recovery-panel')
      .bindSheet($$this.showForm, this.form(), this.formSheetOptions())
  }
}
