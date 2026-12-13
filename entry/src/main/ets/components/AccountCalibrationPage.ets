import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Diag } from '../data/Diag';
import { currencyUnit } from '../core/money/Currencies';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { ChipGroup, ChipSize } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { AccountProfile } from '../domain/model/AccountProfile';
import { AccountCalibration, AccountCalibrationCommand } from '../domain/model/AccountCalibration';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { Money } from '../core/money/Money';
import { MoneyAmountField } from './MoneyAmountField';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { I18nText } from '../utils/I18nText';

@Component
export struct AccountCalibrationPage {
  account: AccountProfile | undefined = undefined;
  workspace: LedgerWorkspace | undefined = undefined;
  onClose: () => void = () => {};
  onSaved: () => void = () => {};
  onBusy: (busy: boolean) => void = () => {};
  @State private current: AccountProfile | undefined = undefined;
  @State private amount: string = '0';
  @State private negative: boolean = false;
  @State private reason: string = '';
  @State private busy: boolean = false;
  @State private conflict: boolean = false;
  @State private error: string = '';
  @State private bottomInset: number = 0;
  private readonly operationId: string = util.generateRandomUUID();
  private amountCurrency(): CurrencyUnit { return currencyUnit(this.account?.currencyId || 'CNY'); }
  private readonly scroller: Scroller = new Scroller();
  private readonly amountController: TextInputController = new TextInputController();
  private readonly reasonController: TextInputController = new TextInputController();

  aboutToAppear(): void {
    this.measureBottomInset(); this.initialize(); }
  private async initialize(): Promise<void> {
    this.busy = true; this.onBusy(true);
    try {
      if (this.workspace === undefined || this.account === undefined) { throw new Error('ACCOUNT_UNAVAILABLE'); }
      // Account lists can carry an older snapshot after transactions change. Never preview that cached balance.
      const current = (await this.workspace.accountOverview()).accounts.find((item: AccountProfile) => item.id === this.account?.id);
      if (current === undefined || current.archived) { throw new Error('ACCOUNT_CHANGED'); }
      this.current = current;
      const minor = BigInt(current.balanceMinor);
      this.negative = minor < BigInt(0) || (minor === BigInt(0) && current.kind === 'liability');
      this.amount = Money.fromMinor(minor < BigInt(0) ? -minor : minor, this.amountCurrency()).toDecimalString();
      this.conflict = false; this.error = '';
    } catch (_) { this.conflict = true; this.error = I18nText.get($r('app.string.calib_1')); }
    finally { this.busy = false; this.onBusy(false); }
  }
  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('AccountCalibrationPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }

  private money(minor: string): string { return Money.fromMinorText(minor, this.amountCurrency()).toDecimalString(); }
  private after(): Money {
    const value = ExpenseAmountInput.nonnegative(this.amount, this.amountCurrency());
    return this.negative ? value.negate() : value;
  }
  private draft(): AccountCalibration {
    if (this.current === undefined || this.current.archived) { throw new Error('ACCOUNT_CHANGED'); }
    const command: AccountCalibrationCommand = { id: this.operationId, accountId: this.current.id,
      expectedRevision: this.current.revision, before: Money.fromMinorText(this.current.balanceMinor, this.amountCurrency()),
      after: this.after(), reason: this.reason };
    return new AccountCalibration(command);
  }
  private valid(): boolean { try { this.draft(); return true; } catch (_) { return false; } }
  private afterText(): string { try { return this.after().toDecimalString(); } catch (_) { return '—'; } }
  private deltaText(): string {
    try {
      const delta = this.after().subtract(Money.fromMinorText(this.current?.balanceMinor || '0', this.amountCurrency()));
      return (delta.minor > BigInt(0) ? '+' : '') + delta.toDecimalString();
    } catch (_) { return '—'; }
  }
  private async refresh(): Promise<void> {
    if (this.busy || this.workspace === undefined || this.account === undefined) { return; }
    if (this.current === undefined) { await this.initialize(); return; }
    this.busy = true; this.onBusy(true);
    try {
      const current = (await this.workspace.accountOverview()).accounts.find((item: AccountProfile) => item.id === this.account?.id);
      if (current === undefined || current.archived) { throw new Error('ACCOUNT_CHANGED'); }
      this.current = current; this.conflict = false;
      this.error = '';
    } catch (_) { this.conflict = true; this.error = I18nText.get($r('app.string.calib_2')); }
    finally { this.busy = false; this.onBusy(false); }
  }
  private async confirm(): Promise<void> {
    if (this.busy || this.conflict) { return; }
    let draft: AccountCalibration;
    try { draft = this.draft(); } catch (_) { this.error = I18nText.get($r('app.string.calib_3')); return; }
    this.amountController.stopEditing(); this.reasonController.stopEditing();
    this.busy = true; this.onBusy(true); this.error = '';
    try {
      const choice = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.calib_4'),
        message: (this.current?.name || '') + I18nText.get($r('app.string.calib_5')) + draft.command.before.toDecimalString() + I18nText.get($r('app.string.calib_6')) + draft.command.after.toDecimalString() + I18nText.get($r('app.string.calib_7')) + (draft.delta.minor > BigInt(0) ? '+' : '') + draft.delta.toDecimalString() + I18nText.get($r('app.string.calib_8')),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_secondary') }, { text: $r('app.string.calib_10'), color: $r('app.color.xq_font_emphasize') }] });
      if (choice.index !== 1) { return; }
      try {
        if (this.workspace === undefined) { throw new Error('WORKSPACE_UNAVAILABLE'); }
        await this.workspace.calibrateAccount(draft.command); this.onSaved();
      } catch (error) {
        if (['ACCOUNT_CHANGED', 'BALANCE_CHANGED'].includes((error as Error).message)) {
          this.conflict = true; this.error = I18nText.get($r('app.string.calib_11'));
        } else { this.conflict = true; this.error = I18nText.get($r('app.string.calib_12')); }
      }
    } catch (_) { /* Dismissing confirmation writes nothing. */ }
    finally { this.busy = false; this.onBusy(false); }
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

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            Column({ space: 8 }) {
              Text(this.current?.name || this.account?.name || '').fontSize('18fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).maxLines(2)
              Text(I18nText.get($r('app.string.calib_13')) + this.amountCurrency().code).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
              Text(this.current === undefined ? '—' : this.money(this.current.balanceMinor)).fontSize('30fp').fontFamily('XiaoQiaoDINBold')
                .fontColor($r('app.color.xq_font_primary')).maxLines(1).minFontSize('18fp').maxFontSize('30fp').id('calibration-before')
            }.padding(20).width('100%').alignItems(HorizontalAlign.Start).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            Column({ space: 16 }) {
              Text(this.current?.kind === 'liability' ? $r('app.string.calib_14') : $r('app.string.calib_15')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              ChipGroup({ items: [{ label: { text: this.current?.kind === 'liability' ? I18nText.get($r('app.string.calib_16')) : I18nText.get($r('app.string.calib_17')) } }, { label: { text: this.current?.kind === 'liability' ? I18nText.get($r('app.string.calib_18')) : I18nText.get($r('app.string.calib_19')) } }],
                selectedIndexes: [this.current?.kind === 'liability' ? (this.negative ? 0 : 1) : (this.negative ? 1 : 0)],
                itemStyle: { size: ChipSize.NORMAL, backgroundColor: $r('app.color.xq_app_filter_unselected'), selectedBackgroundColor: $r('app.color.xq_brand'), fontColor: $r('app.color.xq_font_secondary'), selectedFontColor: $r('app.color.xq_font_on_primary') },
                onChange: (values: number[]) => { if (values.length === 1 && !this.busy) { this.negative = this.current?.kind === 'liability' ? values[0] === 0 : values[0] === 1; } }
              }).width('100%').id('calibration-direction')
              MoneyAmountField({ value: $amount, fieldId: 'calibration-amount', fontSize: '30fp', fontFamily: 'XiaoQiaoDINBold',
                currency: this.amountCurrency(), controller: this.amountController, disabled: this.busy,
                canSubmit: !this.conflict && this.valid(), submitLabel: I18nText.get($r('app.string.calib_20')), onSubmit: () => { this.confirm(); } })
              if (this.current !== undefined && this.afterText() !== '—' && !this.valid()) {
                Text(this.afterText() === this.money(this.current.balanceMinor) ? $r('app.string.calib_21') : $r('app.string.calib_22'))
                  .fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
              }
              TextInput({ text: this.reason, placeholder: $r('app.string.calib_23'), controller: this.reasonController }).fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).maxLength(200).padding({ left: 14, right: 14 })
                .backgroundColor($r('app.color.xq_app_surface_keyboard')).borderRadius(12)
                .border({ width: 1, color: $r('app.color.xq_app_divider_subtle') }).enabled(!this.busy).id('calibration-reason')
                .onChange((value: string) => { this.reason = value; })
            }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            Column({ space: 12 }) {
              Row() {
                Text($r('app.string.calib_24')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                Blank()
                Text(this.afterText()).fontSize('18fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary')).id('calibration-after')
              }.width('100%')
              Row() {
                Text($r('app.string.calib_25')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                Blank()
                Text(this.deltaText()).fontSize('18fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary')).id('calibration-delta')
              }.width('100%')
              Text($r('app.string.calib_26')).fontSize('12fp').lineHeight('18fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
            }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            if (this.error) { Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_warning')).id('calibration-error').width('100%').padding({ left: 8, right: 8 }) }
          }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 88 })
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off).clip(false).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        Column() {
          if (this.conflict) {
            Button(this.busy ? $r('app.string.calib_27') : $r('app.string.calib_28'), { type: ButtonType.Capsule }).width('100%').height(48).fontSize('14fp')
              .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.busy)
              .onClick(() => { this.refresh(); }).id('calibration-refresh')
          } else {
            Button(this.busy ? $r('app.string.calib_29') : $r('app.string.calib_30'), { type: ButtonType.Capsule }).width('100%').height(48).fontSize('14fp')
              .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.busy && this.valid())
              .onClick(() => { this.confirm(); }).id('calibration-confirm')
          }
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
          .zIndex(1)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }.width('100%').height('100%').constraintSize({ maxWidth: 720 }).align(Alignment.Top)
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ avoidLayoutSafeArea: true, enableComponentSafeArea: true, content: { title: { mainTitle: $r('app.string.calib_31') }, divider: { showType: DividerShowType.OFF }, backIcon: { componentId: 'calibration-close', action: () => { if (!this.busy) { this.onClose(); } } } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } }, scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('account-calibration-page')
  }
}
