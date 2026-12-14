import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { enabledCurrencies } from '../core/money/CurrencySettings';
import { CurrencyDefinition, currencyUnit } from '../core/money/Currencies';
import { AccountCalibrationPage } from './AccountCalibrationPage';
import { AccountAdjustmentHistoryPage } from './AccountAdjustmentHistoryPage';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode, BottomBuilderShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { ApiInfo } from '../utils/ApiInfo';
import { CurrencyFlagBadge } from './CurrencyFlagBadge';
import { SearchField } from './FormFieldContainer';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { AccountBankPicker } from './AccountBankPicker';
import { preferredBankStyle } from '../domain/model/BankAccountStyles';
import { ACCOUNT_TYPES, ACCOUNT_TYPE_GROUPS, AccountTypeDefinition, accountType, accountTypeGroupName, accountTypeName, isBankAccountType, isBillingCreditType, isLoanCreditType } from '../domain/model/AccountTypes';
import { util } from '@kit.ArkTS';
import { AccountProfile, AccountCommand, AccountDraft, ACCOUNT_STYLES, AccountStyle } from '../domain/model/AccountProfile';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { Money } from '../core/money/Money';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { AccountAvatar } from './AccountAvatar';
import { MoneyAmountField } from './MoneyAmountField';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';

interface AccountTypeSelectionSnapshot {
  typeKey: string;
  styleKey: string;
  issuerKey: string;
  cardTail: string;
  creditLimit: string;
  billDay: number;
  dueDay: number;
  nextDueDateMs: number;
  nextDueMinor: string;
}

@Component
export struct AccountEditor {
  @Prop operationBusy: boolean = false;
  @Prop refreshToken: number = 0;
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop original: AccountProfile | undefined = undefined;
  /** Current persisted row for balance and history; never used as the draft's edit baseline. */
  @Prop liveAccount: AccountProfile | undefined = undefined;
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  onClose: () => void = () => {};
  onCreated: (id: string) => void = () => {};
  onSaved: () => void = () => {};
  onArchive: () => void = () => {};
  onBusy: (busy: boolean) => void = () => {};
  @State private step: number = 0;
  @State private bankQuery: string = '';
  @State private typeKey: string = '';
  @State private issuerKey: string = '';
  @State private cardTail: string = '';
  @State private note: string = '';
  @State private creditLimit: string = '0';
  @State private billDay: number = 0;
  @State private dueDay: number = 0;
  @State private nextDueDateMs: number = 0;
  @State private nextDueMinor: string = '0';
  private readonly creditLimitController: TextInputController = new TextInputController();
  private readonly nextDueController: TextInputController = new TextInputController();
  private bankReturnStep: number = 0;
  private typeSelectionSnapshot: AccountTypeSelectionSnapshot | undefined = undefined;
  @State private balancePage: number = 0;
  @State private name: string = '';
  @State private kind: string = 'asset';
  @State private styleKey: string = 'cash';
  @State private opening: string = '0';
  @State private includeNet: boolean = true;
  @State private busy: boolean = false;
  @State private conflict: boolean = false;
  @State private error: string = '';
  private readonly draftId: string = util.generateRandomUUID();
  private readonly scroller: Scroller = new Scroller();
  private readonly typeScroller: Scroller = new Scroller();
  private readonly bankScroller: Scroller = new Scroller();
  @State private currencyCode: string = 'CNY';
  @State private showCurrencySheet: boolean = false;
  @State private currencySearch: string = '';
  @State private currencyBottomInset: number = 0;
  private readonly currencyScroller: Scroller = new Scroller();
  private amountCurrency(): CurrencyUnit { return currencyUnit(this.currencyCode); }
  private readonly openingController: TextInputController = new TextInputController();

  aboutToAppear(): void {
    if (this.original !== undefined) {
      this.step = 2;
      this.typeKey = this.original.accountType || (this.original.kind === 'liability' ? 'other_credit' : 'other_asset');
      this.issuerKey = this.original.issuerKey || ''; this.cardTail = this.original.cardTail || ''; this.note = this.original.note || '';
      this.currencyCode = this.original.currencyId;
      this.name = this.original.name; this.kind = this.original.kind; this.styleKey = this.original.iconKey;
      this.includeNet = this.original.includeInNetAssets;
      this.creditLimit = Money.fromMinorText(this.original.creditLimitMinor || '0', this.amountCurrency()).toDecimalString();
      this.billDay = this.original.billDay || 0;
      this.dueDay = this.original.dueDay || 0;
      this.nextDueDateMs = this.original.nextDueDateMs || 0;
      this.nextDueMinor = Money.fromMinorText(this.original.nextDueMinor || '0', this.amountCurrency()).toDecimalString();
    }
    this.measureCurrencyBottomInset();
  }

  private currentAccount(): AccountProfile | undefined {
    return this.liveAccount ?? this.original;
  }

  /**
   * A background balance change (or reorder) advances the row revision without
   * touching metadata. In that case the user's draft can reuse the live revision;
   * if any metadata changed, keep the original revision so the write conflicts
   * instead of silently overwriting another edit.
   */
  private metadataUnchanged(original: AccountProfile, live: AccountProfile): boolean {
    return live.kind === original.kind && live.currencyId === original.currencyId && live.name === original.name &&
      live.brand === original.brand && live.iconKey === original.iconKey &&
      (live.iconVariant || '') === (original.iconVariant || '') && live.brandColor === original.brandColor &&
      live.includeInNetAssets === original.includeInNetAssets && live.archived === original.archived &&
      (live.accountType || '') === (original.accountType || '') &&
      (live.issuerKey || '') === (original.issuerKey || '') &&
      (live.cardTail || '') === (original.cardTail || '') && (live.note || '') === (original.note || '') &&
      (live.creditLimitMinor || '0') === (original.creditLimitMinor || '0') &&
      (live.billDay || 0) === (original.billDay || 0) && (live.dueDay || 0) === (original.dueDay || 0) &&
      (live.nextDueDateMs || 0) === (original.nextDueDateMs || 0) &&
      (live.nextDueMinor || '0') === (original.nextDueMinor || '0');
  }

  private saveRevision(): number {
    const original = this.original;
    if (original === undefined) { return 0; }
    const live = this.liveAccount;
    return live !== undefined && this.metadataUnchanged(original, live) ? live.revision : original.revision;
  }
  private metadataDirty(): boolean {
    return this.original !== undefined && (this.name.trim() !== this.original.name || this.styleKey !== this.original.iconKey || this.includeNet !== this.original.includeInNetAssets || this.note.trim() !== (this.original.note || '') || this.cardTail !== (this.original.cardTail || '') || this.issuerKey !== (this.original.issuerKey || '') || this.typeKey !== (this.original.accountType || (this.original.kind === 'liability' ? 'other_credit' : 'other_asset')) || this.creditDirty());
  }
  private creditDirty(): boolean {
    if (this.original === undefined) { return false; }
    return this.creditLimit !== Money.fromMinorText(this.original.creditLimitMinor || '0', this.amountCurrency()).toDecimalString() ||
      this.nextDueMinor !== Money.fromMinorText(this.original.nextDueMinor || '0', this.amountCurrency()).toDecimalString() ||
      this.billDay !== (this.original.billDay || 0) || this.dueDay !== (this.original.dueDay || 0) ||
      this.nextDueDateMs !== (this.original.nextDueDateMs || 0);
  }
  private typeColor(type: AccountTypeDefinition): string { return ACCOUNT_STYLES.find((item: AccountStyle) => item.key === type.styleKey)?.color || type.color; }
  private typeName(): string { return accountTypeName(this.typeKey) || I18nText.get($r('app.string.acctedit_1')); }
  /** 金额标签按具体账户类型区分；资金账户沿用期初余额，其余按类型给出对应文案。 */
  private openingLabel(): Resource {
    const def = accountType(this.typeKey);
    if (this.typeKey === 'other_property') { return $r('app.string.acctedit_43'); }
    if (def?.group === 'other') { return $r('app.string.acctedit_42'); }
    if (def?.group === 'stored') { return $r('app.string.acctedit_39'); }
    if (def?.group === 'credit') {
      if (this.typeKey === 'jiebei' || this.typeKey === 'weilidai' ||
        this.typeKey === 'mybank_loan' || this.typeKey === 'jd_jintiao') {
        return $r('app.string.acctedit_41');
      }
      return $r('app.string.acctedit_40');
    }
    return $r('app.string.acctedit_26');
  }
  private dayText(day: number): string { return day === 0 ? I18nText.get($r('app.string.acctcredit_unset')) : day.toString(); }
  private dueDateText(): string {
    if (this.nextDueDateMs <= 0) { return I18nText.get($r('app.string.acctcredit_unset')); }
    const d = new Date(this.nextDueDateMs);
    return d.getFullYear() + '-' + (d.getMonth() + 1).toString().padStart(2, '0') + '-' + d.getDate().toString().padStart(2, '0');
  }
  private pickDay(current: number, apply: (day: number) => void): void {
    const days: string[] = [I18nText.get($r('app.string.acctcredit_unset'))];
    for (let i = 1; i <= 31; i++) { days.push(i.toString()); }
    this.getUIContext().showTextPickerDialog({ range: days, selected: Math.max(0, current),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_secondary') },
      onAccept: (result: TextPickerResult) => {
        const index = typeof result.index === 'number' ? result.index : result.index[0];
        apply(index);
      } });
  }
  private currencyChoices(): CurrencyDefinition[] {
    const keyword = this.currencySearch.trim().toLowerCase();
    return enabledCurrencies().filter((item: CurrencyDefinition) => !keyword || (item.code + ' ' + item.name).toLowerCase().includes(keyword));
  }
  private async openCurrencySheet(): Promise<void> {
    if (this.original !== undefined || this.busy || this.operationBusy || this.conflict) { return; }
    try { this.openingController.stopEditing(); } catch (_) {}
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_) {}
    await this.measureCurrencyBottomInset();
    this.currencySearch = ''; this.showCurrencySheet = true;
  }
  private async measureCurrencyBottomInset(): Promise<void> {
    this.currencyBottomInset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.currencyBottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (_) { /* Keep the normal 16 vp list clearance if the window is unavailable. */ }
  }
  private chooseCurrency(code: string): void {
    if (this.busy || this.operationBusy || this.conflict) { return; }
    if (this.currencyCode !== code) {
      this.currencyCode = code; this.opening = '0';
      this.creditLimit = '0'; this.nextDueMinor = '0';
    }
    this.showCurrencySheet = false;
  }
  private currencySheetOptions(): SheetOptions {
    const options: SheetOptions = { height: '75%', detents: ['75%'], dragBar: false, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
    else { options.backgroundColor = $r('app.color.xq_app_surface_page'); }
    return options;
  }
  @Builder
  private currencySheetSearchBar() {
    Row() {
      SearchField({ value: this.currencySearch, placeholder: I18nText.get($r('app.string.curr_17')),
        fieldId: 'account-currency-search', onChange: (value: string) => { this.currencySearch = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }
  @Builder
  private currencySheet() {
    HdsNavigation() {
      List({ space: 8, scroller: this.currencyScroller }) {
        if (this.currencyChoices().length === 0) {
          ListItem() {
            Text($r('app.string.fx_11')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          }
        }
        ForEach(this.currencyChoices(), (currency: CurrencyDefinition) => {
          ListItem() {
            Button({ type: ButtonType.Normal, stateEffect: true }) {
              Row({ space: 12 }) {
                CurrencyFlagBadge({ currencyCode: currency.code, flagWidth: 32 })
                Column({ space: 4 }) {
                  Row({ space: 6 }) {
                    Text(SeedNames.currency(currency.code, currency.name)).fontSize('15fp')
                      .fontWeight(this.currencyCode === currency.code ? FontWeight.Medium : FontWeight.Regular)
                      .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Text(currency.code).fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).flexShrink(0)
                  }.width('100%')
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                if (this.currencyCode === currency.code) {
                  Image($r('app.media.lucide_check1')).width(20).height(20).fillColor($r('app.color.xq_brand')).draggable(false)
                }
              }.width('100%').constraintSize({ minHeight: 40 })
            }.width('100%').padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .backgroundColor($r('app.color.xq_exchange_currency_card_background')).borderRadius(14)
              .accessibilityText(SeedNames.currency(currency.code, currency.name) + ' ' + currency.code +
                (this.currencyCode === currency.code ? I18nText.get($r('app.string.editor_26')) : ''))
              .id('account-currency-' + currency.code).onClick(() => { this.chooseCurrency(currency.code); })
          }
        }, (currency: CurrencyDefinition) => currency.code)
      }.width('100%').height('100%').padding({ left: 16, right: 16 })
        .clip(false).cachedCount(3, true)
        .contentStartOffset(12).contentEndOffset(this.currencyBottomInset)
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.editor_25') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showCurrencySheet = false; }
              }
            }]
          },
          bottomBuilder: { builder: (): void => { this.currencySheetSearchBar(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.currencyScroller])
  }
  private pickNextDueDate(): void {
    const selected = this.nextDueDateMs > 0 ? new Date(this.nextDueDateMs) : new Date();
    this.getUIContext().showDatePickerDialog({ selected: selected,
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_secondary') },
      onDateAccept: (date: Date) => { this.nextDueDateMs = new Date(date.getFullYear(), date.getMonth(), date.getDate(), 12, 0, 0, 0).getTime(); } });
  }
  private types(group: string): AccountTypeDefinition[] {
    return ACCOUNT_TYPES.filter((item: AccountTypeDefinition) => item.group === group &&
      (this.original === undefined || item.kind === this.original.kind));
  }
  private typeGroups(): string[] { return ACCOUNT_TYPE_GROUPS.filter((group: string) => this.types(group).length > 0); }
  private openTypeSelection(): void {
    if (this.busy || this.operationBusy || this.conflict) { return; }
    this.typeSelectionSnapshot = { typeKey: this.typeKey, styleKey: this.styleKey, issuerKey: this.issuerKey, cardTail: this.cardTail,
      creditLimit: this.creditLimit, billDay: this.billDay, dueDay: this.dueDay, nextDueDateMs: this.nextDueDateMs, nextDueMinor: this.nextDueMinor };
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_) {}
    this.step = 0;
  }
  private chooseType(type: AccountTypeDefinition): void {
    if (this.original !== undefined && type.kind !== this.original.kind) { return; }
    if (this.typeKey !== type.key) {
      if (this.original === undefined) { this.name = accountTypeName(type.key); this.opening = '0'; }
      this.issuerKey = ''; this.cardTail = '';
      this.creditLimit = '0'; this.billDay = 0; this.dueDay = 0; this.nextDueDateMs = 0; this.nextDueMinor = '0';
      this.styleKey = type.styleKey; this.kind = type.kind;
    }
    this.typeKey = type.key; this.error = '';
    this.bankQuery = ''; this.bankReturnStep = 0; this.step = isBankAccountType(type.key) ? 1 : 2;
    if (this.step === 2) { this.typeSelectionSnapshot = undefined; }
  }
  private chooseBank(key: string): void {
    const previousBank = ACCOUNT_STYLES.find((item: AccountStyle) => item.key === this.issuerKey)?.name || I18nText.get($r('app.string.bankpick_9'));
    const previousName = previousBank + (this.kind === 'liability' ? I18nText.get($r('app.string.acctedit_2')) : I18nText.get($r('app.string.acctedit_3')));
    const suggestedName = this.name === this.typeName() || this.name === previousName ||
      this.name === previousName + (this.cardTail.length === 4 ? '（' + this.cardTail + '）' : '') || !this.name.trim();
    if (this.issuerKey !== key) { this.cardTail = ''; }
    this.issuerKey = key;
    const bank = ACCOUNT_STYLES.find((item: AccountStyle) => item.key === key);
    this.styleKey = key === 'other_bank' ? (this.kind === 'liability' ? 'credit_card' : 'bank_card') : (preferredBankStyle(key)?.key || key);
    if (this.original === undefined && suggestedName) {
      this.name = (bank?.name || I18nText.get($r('app.string.bankpick_9'))) + (this.kind === 'liability' ? I18nText.get($r('app.string.acctedit_2')) : I18nText.get($r('app.string.acctedit_3'))) +
        (this.cardTail.length === 4 ? '（' + this.cardTail + '）' : '');
    }
    this.step = 2;
    this.typeSelectionSnapshot = undefined;
  }
  private changeTail(value: string): void {
    const bankName = ACCOUNT_STYLES.find((item: AccountStyle) => item.key === this.issuerKey)?.name || I18nText.get($r('app.string.bankpick_9'));
    const suggested = bankName + (this.kind === 'liability' ? I18nText.get($r('app.string.acctedit_2')) : I18nText.get($r('app.string.acctedit_3')));
    const previous = suggested + (this.cardTail.length === 4 ? '（' + this.cardTail + '）' : '');
    const tail = value.replace(/[^0-9]/g, '').slice(0, 4);
    if (this.original === undefined && (this.name === suggested || this.name === previous)) {
      this.name = suggested + (tail.length === 4 ? '（' + tail + '）' : '');
    }
    this.cardTail = tail;
  }
  private back(): void {
    if (this.busy || this.operationBusy) { return; }
    if (this.step === 0 && this.original !== undefined) {
      const snapshot = this.typeSelectionSnapshot;
      if (snapshot !== undefined) {
        this.typeKey = snapshot.typeKey; this.styleKey = snapshot.styleKey;
        this.issuerKey = snapshot.issuerKey; this.cardTail = snapshot.cardTail;
        this.creditLimit = snapshot.creditLimit; this.billDay = snapshot.billDay; this.dueDay = snapshot.dueDay;
        this.nextDueDateMs = snapshot.nextDueDateMs; this.nextDueMinor = snapshot.nextDueMinor;
      }
      this.typeSelectionSnapshot = undefined; this.step = 2;
    }
    else if (this.step === 1) { this.step = this.bankReturnStep; }
    else if (this.step === 2 && this.original === undefined) {
      this.bankReturnStep = 0; this.step = isBankAccountType(this.typeKey) ? 1 : 0;
    }
    else { this.onClose(); }
  }
  private pageTitle(): string { return this.step === 0 ? I18nText.get($r('app.string.acctedit_4')) : (this.step === 1 ? I18nText.get($r('app.string.bankpick_12')) : (this.original === undefined ? I18nText.get($r('app.string.acctedit_5')) + this.typeName() : I18nText.get($r('app.string.acctedit_6')))); }
  private statusBarColor(): string {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return '#E5000000'; }
    try {
      return '#' + (host.resourceManager.getColorSync($r('app.color.xq_font_primary').id) >>> 0).toString(16).padStart(8, '0');
    } catch (_) {
      return '#E5000000';
    }
  }
  private toast(message: string): void {
    try { this.getUIContext().getPromptAction().showToast({ message: message }); }
    catch (error) { Diag.error('AccountEditor.toast', error); }
  }
  private focusInput(id: string): void {
    try { this.getUIContext().getFocusController().requestFocus(id); }
    catch (error) { Diag.error('AccountEditor.focusInput', error); }
  }
  private style(): AccountStyle | undefined { return ACCOUNT_STYLES.find((item: AccountStyle) => item.key === this.styleKey); }
  private async save(): Promise<void> {
    if (this.busy || this.operationBusy || this.conflict) { return; }
    this.error = '';
    if (this.step !== 2) { return; }
    if (this.name.trim().length === 0) {
      this.error = I18nText.get($r('app.string.acctedit_7'));
      this.toast(this.error);
      this.focusInput('account-name');
      return;
    }
    if ((this.cardTail.length > 0 && !/^[0-9]{4}$/.test(this.cardTail)) || (isBankAccountType(this.typeKey) && !this.issuerKey && this.original === undefined)) {
      this.error = this.issuerKey ? I18nText.get($r('app.string.acctedit_8')) : I18nText.get($r('app.string.acctedit_9'));
      this.toast(this.error); return;
    }
    let opening: Money = Money.fromMinorText('0', this.amountCurrency());
    try {
      opening = ExpenseAmountInput.nonnegative(this.original === undefined ? this.opening : '0', this.amountCurrency());
    } catch (_) {
      this.error = I18nText.get($r('app.string.acctedit_10')) + this.currencyCode + I18nText.get($r('app.string.acctedit_11')) + this.amountCurrency().scale.toString() + I18nText.get($r('app.string.acctedit_12'));
      this.toast(this.error);
      if (this.original === undefined) { this.focusInput('account-opening'); }
      return;
    }
    if (this.kind === 'liability') { opening = Money.fromMinorText((-opening.minor).toString(), this.amountCurrency()); }
    const billingCredit = isBillingCreditType(this.typeKey);
    const loanCredit = isLoanCreditType(this.typeKey);
    let creditLimitMinor = '0';
    let nextDueMinor = '0';
    try {
      if (billingCredit) { creditLimitMinor = ExpenseAmountInput.nonnegative(this.creditLimit || '0', this.amountCurrency()).minor.toString(); }
      if (loanCredit) { nextDueMinor = ExpenseAmountInput.nonnegative(this.nextDueMinor || '0', this.amountCurrency()).minor.toString(); }
    } catch (_) {
      this.error = I18nText.get($r('app.string.acctcredit_error_amount'));
      this.toast(this.error);
      this.focusInput(loanCredit ? 'account-next-due-amount' : 'account-credit-limit');
      return;
    }
    let command: AccountCommand;
    try {
      command = { id: this.original?.id || this.draftId, name: this.name, kind: this.kind, styleKey: this.styleKey,
        includeInNetAssets: this.includeNet, opening: opening,
        accountType: this.typeKey, issuerKey: this.issuerKey, cardTail: this.cardTail, note: this.note,
        creditLimitMinor: billingCredit ? creditLimitMinor : '0', billDay: billingCredit ? this.billDay : 0,
        dueDay: billingCredit ? this.dueDay : 0, nextDueDateMs: loanCredit ? this.nextDueDateMs : 0,
        nextDueMinor: loanCredit ? nextDueMinor : '0' };
      new AccountDraft(command);
    } catch (_) {
      this.error = I18nText.get($r('app.string.acctedit_14'));
      this.toast(this.error); return;
    }
    // A keyboard controller may be unattached when the opening amount was never focused.
    // Dismissing input is best-effort and must not prevent a valid account from being saved.
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_) {}
    this.busy = true;
    try {
      this.onBusy(true);
      if (this.workspace === undefined) { throw new Error('WORKSPACE_UNAVAILABLE'); }
      if (this.original === undefined) { await this.workspace.createAccount(command); this.onCreated(command.id); }
      else { await this.workspace.updateAccount(command, this.saveRevision()); }
      this.onSaved();
    } catch (error) {
      if ((error as Error).message === 'ACCOUNT_CHANGED') {
        this.conflict = true; this.error = I18nText.get($r('app.string.acctedit_13'));
      } else { this.error = I18nText.get($r('app.string.acctedit_14')); }
      this.toast(this.error);
    } finally { this.busy = false; this.onBusy(false); }
  }

  @Builder
  private typeChooser() {
    Scroll(this.typeScroller) {
      Column({ space: 20 }) {
        if (this.original !== undefined) {
          Text(this.original.kind === 'liability' ? $r('app.string.acctedit_15') : $r('app.string.acctedit_16'))
            .fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
        }
        ForEach(this.typeGroups(), (group: string) => {
          Column({ space: 10 }) {
            Text(accountTypeGroupName(group)).fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.types(group), (type: AccountTypeDefinition) => {
                Column({ space: 8 }) {
                  AccountAvatar({ iconKey: type.styleKey, iconVariant: type.styleKey.endsWith('_color') ? 'color' : 'monochrome',
                    brandColor: this.typeColor(type), diameter: 44 })
                  Text(accountTypeName(type.key)).fontSize('12fp').fontColor($r('app.color.xq_font_primary')).maxLines(2).textAlign(TextAlign.Center)
                }.width('25%').height(90).justifyContent(FlexAlign.Center)
                  .onClick(() => { this.chooseType(type); }).id('account-type-' + type.key)
              }, (type: AccountTypeDefinition) => type.key)
            }.padding(12).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
          }.width('100%')
        }, (group: string) => group)
      }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 24 })
    }.width('100%').height('100%').align(Alignment.Top).clip(false)
      .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
  }

  build() {
    if (this.original !== undefined && this.balancePage === 1) {
      AccountCalibrationPage({ account: this.currentAccount(), workspace: this.workspace, onClose: () => { this.balancePage = 0; },
        onSaved: () => { this.onSaved(); }, onBusy: (value: boolean) => { this.busy = value; this.onBusy(value); } })
    } else if (this.original !== undefined && this.balancePage === 2) {
      AccountAdjustmentHistoryPage({ account: this.currentAccount(), workspace: this.workspace, refreshToken: this.refreshToken,
        onClose: () => { this.balancePage = 0; } })
    } else if (this.step === 1) {
      AccountBankPicker({ accountKind: this.kind, query: $bankQuery, scroller: this.bankScroller,
        statusBarContentColor: this.statusBarColor(),
        onBack: () => { this.back(); }, onSelectBank: (key: string) => { this.chooseBank(key); } })
    } else {
    HdsNavigation() {
      if (this.step === 0) {
        // Keep the Scroll as HDS content: the title bar owns its component safe
        // area. A full-height intermediary Column must not take that position.
        this.typeChooser()
      } else {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            Column({ space: 16 }) {
              AccountAvatar({ iconKey: this.styleKey, brandColor: this.style()?.color || this.original?.brandColor || '#5378B8',
                iconVariant: this.style()?.variant || this.original?.iconVariant || 'monochrome', diameter: 64 })
              Column({ space: 8 }) {
                Text($r('app.string.acctedit_44')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                TextInput({ text: this.name, placeholder: $r('app.string.acctedit_17') }).fontSize('14fp').placeholderFont({ size: '14fp' }).height(48)
                  .backgroundColor($r('app.color.xq_app_surface_keyboard')).borderRadius(12).maxLength(40)
                  .id('account-name').onChange((value: string) => { this.name = value; })
              }.width('100%').alignItems(HorizontalAlign.Start)
              Column({ space: 8 }) {
                Text($r('app.string.acctedit_45')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                Button({ type: ButtonType.Normal, stateEffect: true }) {
                  Row() {
                    Text(this.currencyCode).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
                    Image($r('app.media.lucide_chevron_right1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
                  }.width('100%')
                }.width('100%').height(48).padding({ left: 14, right: 14 }).borderRadius(12)
                  .backgroundColor($r('app.color.xq_app_surface_keyboard'))
                  .enabled(this.original === undefined && !this.busy).id('account-currency')
                  .onClick(() => { this.openCurrencySheet(); })
                  .bindSheet($$this.showCurrencySheet, this.currencySheet(), this.currencySheetOptions())
              }.width('100%').alignItems(HorizontalAlign.Start)
              if (this.original !== undefined) {
                Button(I18nText.get($r('app.string.acctedit_19')) + this.typeName(), { type: ButtonType.Capsule }).fontSize('14fp').height(48).width('100%')
                  .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
                  .enabled(!this.busy && !this.operationBusy && !this.conflict).id('account-change-type')
                  .onClick(() => { this.openTypeSelection(); })
              }
              if (isBankAccountType(this.typeKey)) {
                Column({ space: 8 }) {
                  Text($r('app.string.acctedit_46')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                  Button({ type: ButtonType.Normal, stateEffect: true }) {
                    Row() {
                      Text(ACCOUNT_STYLES.find((item: AccountStyle) => item.key === this.issuerKey)?.name || I18nText.get($r('app.string.bankpick_9')))
                        .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
                      Image($r('app.media.lucide_chevron_right1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
                    }.width('100%')
                  }.width('100%').height(48).padding({ left: 14, right: 14 }).borderRadius(12)
                    .backgroundColor($r('app.color.xq_app_surface_keyboard'))
                    .onClick(() => { this.bankQuery = ''; this.bankReturnStep = 2; this.step = 1; })
                }.width('100%').alignItems(HorizontalAlign.Start)
                Column({ space: 8 }) {
                  Text($r('app.string.acctedit_47')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                  TextInput({ text: this.cardTail, placeholder: $r('app.string.acctedit_23') }).type(InputType.Number).maxLength(4)
                    .height(48).fontSize('14fp').placeholderFont({ size: '14fp' }).backgroundColor($r('app.color.xq_app_surface_keyboard')).borderRadius(12)
                    .onChange((value: string) => { this.changeTail(value); })
                }.width('100%').alignItems(HorizontalAlign.Start)
              }
            }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            Column({ space: 12 }) {
              Text(this.original === undefined ? I18nText.get(this.openingLabel()) + this.currencyCode : I18nText.get($r('app.string.acctedit_27')) + this.amountCurrency().code)
                .fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%').id('account-opening-label')
              if (this.original === undefined) {
                Column() {
                  MoneyAmountField({ value: $opening, fieldId: 'account-opening', currency: this.amountCurrency(),
                    fontSize: '14fp', controller: this.openingController,
                    disabled: this.busy || this.operationBusy || this.conflict, onSubmit: () => { this.save(); } })
                }.padding({ left: 14, right: 14, top: 2, bottom: 2 }).width('100%').borderRadius(12)
                  .backgroundColor($r('app.color.xq_app_surface_keyboard'))
                Text(this.kind === 'liability' ? $r('app.string.acctedit_28') : $r('app.string.acctedit_29'))
                  .fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
              } else {
                Text(Money.fromMinorText(this.currentAccount()?.balanceMinor || '0', this.amountCurrency()).toDecimalString()).fontSize('14fp')
                  .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary')).width('100%').id('account-current-balance')
                Text($r('app.string.acctedit_30')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
                Row({ space: 12 }) {
                  Button($r('app.string.calib_31'), { type: ButtonType.Capsule }).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize'))
                    .backgroundColor($r('app.color.xq_app_surface_keyboard')).layoutWeight(1).height(40).id('account-calibrate')
                    .enabled(!this.busy && !this.operationBusy && !this.conflict && !(this.currentAccount()?.archived ?? false) && !this.metadataDirty())
                    .onClick(() => { this.balancePage = 1; })
                  Button($r('app.string.acctedit_31'), { type: ButtonType.Capsule }).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                    .backgroundColor($r('app.color.xq_app_surface_keyboard')).layoutWeight(1).height(40).id('account-adjustments')
                    .enabled(!this.busy && !this.operationBusy).onClick(() => { this.balancePage = 2; })
                }.width('100%')
                if (this.metadataDirty()) { Text($r('app.string.acctedit_32')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%') }

              }
            }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            if (isBillingCreditType(this.typeKey)) {
              Column({ space: 16 }) {
                Text($r('app.string.acctcredit_section')).fontSize('14fp').fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.xq_font_secondary')).width('100%')
                Column({ space: 8 }) {
                  Text($r('app.string.acctcredit_limit')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                  Column() {
                    MoneyAmountField({ value: $creditLimit, fieldId: 'account-credit-limit', currency: this.amountCurrency(),
                      controller: this.creditLimitController, disabled: this.busy || this.operationBusy || this.conflict,
                      fontSize: '20fp', fieldHeight: 44, onSubmit: () => {} })
                  }.padding({ left: 14, right: 14, top: 2, bottom: 2 }).width('100%').borderRadius(12)
                    .backgroundColor($r('app.color.xq_app_surface_keyboard'))
                }.width('100%').alignItems(HorizontalAlign.Start)
                Column({ space: 8 }) {
                  Text($r('app.string.acctcredit_bill_day')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                  Button({ type: ButtonType.Normal, stateEffect: true }) {
                    Row() {
                      Text(this.dayText(this.billDay)).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
                      Image($r('app.media.lucide_chevron_right1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
                    }.width('100%')
                  }.width('100%').height(48).padding({ left: 14, right: 14 }).borderRadius(12)
                    .backgroundColor($r('app.color.xq_app_surface_keyboard'))
                    .onClick(() => { this.pickDay(this.billDay, (day: number) => { this.billDay = day; }); })
                }.width('100%').alignItems(HorizontalAlign.Start)
                Column({ space: 8 }) {
                  Text($r('app.string.acctcredit_due_day')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                  Button({ type: ButtonType.Normal, stateEffect: true }) {
                    Row() {
                      Text(this.dayText(this.dueDay)).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
                      Image($r('app.media.lucide_chevron_right1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
                    }.width('100%')
                  }.width('100%').height(48).padding({ left: 14, right: 14 }).borderRadius(12)
                    .backgroundColor($r('app.color.xq_app_surface_keyboard'))
                    .onClick(() => { this.pickDay(this.dueDay, (day: number) => { this.dueDay = day; }); })
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            }
            if (isLoanCreditType(this.typeKey)) {
              Column({ space: 16 }) {
                Text($r('app.string.acctcredit_loan_section')).fontSize('14fp').fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.xq_font_secondary')).width('100%')
                Column({ space: 8 }) {
                  Text($r('app.string.acctcredit_next_due')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                  Row({ space: 8 }) {
                    Button({ type: ButtonType.Normal, stateEffect: true }) {
                      Row() {
                        Text(this.dueDateText()).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
                        Image($r('app.media.lucide_chevron_right1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
                      }.width('100%')
                    }.layoutWeight(1).height(48).padding({ left: 14, right: 14 }).borderRadius(12)
                      .backgroundColor($r('app.color.xq_app_surface_keyboard')).onClick(() => { this.pickNextDueDate(); })
                    if (this.nextDueDateMs > 0) {
                      Button($r('app.string.acctcredit_clear'), { type: ButtonType.Capsule }).height(48).fontSize('14fp')
                        .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
                        .onClick(() => { this.nextDueDateMs = 0; })
                    }
                  }.width('100%')
                }.width('100%').alignItems(HorizontalAlign.Start)
                Column({ space: 8 }) {
                  Text($r('app.string.acctcredit_next_amount')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
                  Column() {
                    MoneyAmountField({ value: $nextDueMinor, fieldId: 'account-next-due-amount', currency: this.amountCurrency(),
                      controller: this.nextDueController, disabled: this.busy || this.operationBusy || this.conflict,
                      fontSize: '20fp', fieldHeight: 44, onSubmit: () => {} })
                  }.padding({ left: 14, right: 14, top: 2, bottom: 2 }).width('100%').borderRadius(12)
                    .backgroundColor($r('app.color.xq_app_surface_keyboard'))
                }.width('100%').alignItems(HorizontalAlign.Start)
              }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            }
            Column({ space: 8 }) {
              Text($r('app.string.acctedit_48')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              TextArea({ text: this.note, placeholder: $r('app.string.acctedit_24') }).fontSize('14fp').placeholderFont({ size: '14fp' }).height(88).maxLength(500)
                .backgroundColor($r('app.color.xq_app_surface_keyboard')).borderRadius(12)
                .onChange((value: string) => { this.note = value; })
            }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).alignItems(HorizontalAlign.Start)
            Row() {
              Column({ space: 4 }) {
                Text($r('app.string.acctedit_33')).fontSize('16fp').fontColor($r('app.color.xq_font_primary'))
                Text($r('app.string.acctedit_34')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Toggle({ type: ToggleType.Switch, isOn: this.includeNet }).selectedColor($r('app.color.xq_brand'))
                .onChange((value: boolean) => { this.includeNet = value; }).id('account-include-net')
            }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            if (this.error.length > 0) { Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_warning')).id('account-error').width('100%').padding({ left: 8, right: 8 }) }
          }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 88 })
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off).clip(false).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        Row({ space: 12 }) {
          if (this.original !== undefined) {
            Button((this.currentAccount()?.archived ?? false) ? $r('app.string.acctedit_35') : $r('app.string.acctedit_36'), { type: ButtonType.Capsule }).height(48).layoutWeight(1)
              .fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).backgroundColor($r('app.color.xq_app_surface_card'))
              .enabled(!this.busy && !this.operationBusy && !this.conflict).id('account-archive').onClick(() => { this.onArchive(); })
          }
          Button(this.busy ? $r('app.string.acctedit_37') : $r('app.string.acctedit_38'), { type: ButtonType.Capsule }).height(48).layoutWeight(2)
            .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(!this.busy && !this.operationBusy && !this.conflict).id('account-save').onClick(() => { this.save(); })
        }.padding({ left: 16, right: 16, top: 12, bottom: this.currencyBottomInset }).width('100%')
          .zIndex(1)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }.width('100%').height('100%').constraintSize({ maxWidth: 720 }).align(Alignment.Top)
      }
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: this.pageTitle() },
          divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'account-close', action: () => { this.back(); } } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
          backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.step === 0 ? this.typeScroller : this.scroller])
      .width('100%').height('100%').backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .id('account-editor')
    }
  }
}
