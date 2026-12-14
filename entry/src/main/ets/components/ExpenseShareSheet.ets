import { HdsNavigation, HdsNavigationTitleMode, HdsNavigationMenuItemOptions, hdsMaterial, DividerShowType,
  ScrollEffectType, IconStyleMode, TextStyleMode } from '@kit.UIDesignKit';
import { currencyUnit, currencyDefinition } from '../core/money/Currencies';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { Money } from '../core/money/Money';
import { MAX_SHARE_MEMBERS } from '../domain/model/ExpenseShare';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { AllocationDraft } from '../presentation/ledger/AllocationDraft';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { AmountKeyboard } from './AmountKeyboard';

/** 账目编辑页的分摊 Sheet：编辑成员与金额草稿，完成后标记分摊生效；数据由编辑页双向绑定。 */
@Component
export struct ExpenseShareSheet {
  @Link names: string[];
  @Link amountTexts: string[];
  @Link evenMode: boolean;
  @Link error: string;
  @Link active: boolean;
  @Link show: boolean;
  @Prop currencyCode: string = 'CNY';
  /** 实付金额（最小单位整数字符串）。 */
  @Prop paidMinor: string = '0';
  @Prop bottomInset: number = 0;
  /** 完成分摊后回调，用于清除编辑页的保存错误。 */
  onApplied: () => void = () => {};
  /** 清除分摊；是否允许（例如已结算锁定）由编辑页判断。 */
  onClear: () => void = () => {};
  private readonly scroller: Scroller = new Scroller();
  private inputControllers: TextInputController[] = [];

  private currency(): CurrencyUnit { return currencyUnit(this.currencyCode); }

  private paid(): bigint { return BigInt(this.paidMinor); }

  private allocatedMinor(): bigint { return AllocationDraft.allocatedMinor(this.amountTexts, this.currency()); }

  private remainingMinor(): bigint { return this.paid() - this.allocatedMinor(); }

  private hint(): string { return AllocationDraft.shareHint(this.names, this.amountTexts, this.currency()); }

  private valid(): boolean { return this.hint().length === 0 && this.remainingMinor() === BigInt(0); }

  private applyEven(): void {
    this.amountTexts = AllocationDraft.evenTexts(this.names.length, this.paid(), this.currency());
  }

  private addMember(): void {
    if (this.names.length >= MAX_SHARE_MEMBERS) { return; }
    this.names = this.names.concat(['']);
    this.amountTexts = this.amountTexts.concat(['0']);
    if (this.evenMode) { this.applyEven(); }
  }

  private removeMember(index: number): void {
    if (index === 0) { return; }
    this.names = this.names.filter((_value: string, i: number) => i !== index);
    this.amountTexts = this.amountTexts.filter((_value: string, i: number) => i !== index);
    if (this.evenMode) { this.applyEven(); }
  }

  private apply(): void {
    const hint = this.hint();
    if (hint.length > 0) { this.error = hint; return; }
    if (this.remainingMinor() !== BigInt(0)) {
      this.error = I18nText.get($r('app.string.share_err_sum'));
      return;
    }
    this.active = true;
    this.show = false;
    this.onApplied();
  }

  private controllerAt(index: number): TextInputController {
    while (this.inputControllers.length <= index) { this.inputControllers.push(new TextInputController()); }
    return this.inputControllers[index];
  }

  private amountTextReady(text: string): boolean {
    try { ExpenseAmountInput.nonnegative(text.length > 0 ? text : '0', this.currency()); return true; } catch (_) { return false; }
  }

  private pressAmount(index: number, key: string): void {
    if (key === '保存') { this.controllerAt(index).stopEditing(); return; }
    const next = ExpenseAmountInput.appendDecimal(this.amountTexts[index], key, this.currency().scale);
    if (next !== this.amountTexts[index]) {
      const texts = this.amountTexts.slice();
      texts[index] = next;
      this.amountTexts = texts;
      this.error = '';
    }
  }

  private menu(): HdsNavigationMenuItemOptions[] {
    const items: HdsNavigationMenuItemOptions[] = [];
    if (this.active) {
      items.push({ content: {
        icon: $r('app.string.share_clear'), label: $r('app.string.share_clear'),
        type: TextStyleMode.NORMAL, componentId: 'expense-share-clear',
        action: (): void => { this.onClear(); }
      } });
    }
    items.push({ content: {
      icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
      action: (): void => { this.show = false; }
    } });
    return items;
  }

  private money(minor: bigint): string {
    return currencyDefinition(this.currencyCode).symbol + Money.fromMinorText(minor.toString(), this.currency()).toDecimalString();
  }

  @Builder
  private amountKeypad(index: number) {
    AmountKeyboard({ prefix: 'expense-share-amount-' + index, disabled: this.evenMode,
      canSubmit: this.amountTextReady(this.amountTexts[index]),
      onDismiss: () => { this.controllerAt(index).stopEditing(); },
      onKey: (key: string) => { this.pressAmount(index, key); } })
  }

  @Builder
  private modeChip(label: Resource, even: boolean) {
    Button(label, { type: ButtonType.Capsule }).height(32).padding({ left: 16, right: 16 })
      .fontSize('13fp').fontWeight(FontWeight.Medium)
      .fontColor(this.evenMode === even ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_secondary'))
      .backgroundColor(this.evenMode === even ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_keyboard'))
      .accessibilityText(label)
      .onClick(() => {
        if (even) {
          if (!this.evenMode) { this.evenMode = true; this.applyEven(); this.error = ''; }
        } else if (this.evenMode) { this.evenMode = false; this.error = ''; }
      })
  }

  @Builder
  private memberRow(index: number) {
    Row({ space: 8 }) {
      TextInput({ text: index === 0 ? AllocationDraft.selfName() : this.names[index],
        placeholder: $r('app.string.share_member_name_placeholder') })
        .fontSize('14fp').placeholderFont({ size: '14fp' }).height(44).layoutWeight(1).padding({ left: 12, right: 12 })
        .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
        .placeholderColor($r('app.color.xq_font_secondary'))
        .backgroundColor($r('app.color.xq_exchange_form_field_background'))
        .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
        .maxLength(40).enabled(index !== 0)
        .onChange((value: string) => {
          if (index > 0 && this.names[index] !== value) {
            const next = this.names.slice();
            next[index] = value;
            this.names = next;
            this.error = '';
          }
        })
        .id('expense-share-name-' + index)
      TextInput({ text: this.amountTexts[index], controller: this.controllerAt(index) }).fontSize('16fp')
        .height(44).width(116).padding({ left: 12, right: 12 }).textAlign(TextAlign.End)
        .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
        .backgroundColor($r('app.color.xq_exchange_form_field_background'))
        .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
        .enabled(!this.evenMode).opacity(this.evenMode ? 0.7 : 1)
        .copyOption(CopyOptions.None).selectionMenuHidden(true)
        .customKeyboard(this.amountKeypad(index), { supportAvoidance: true })
        .onWillInsert((value: InsertValue): boolean => {
          for (const character of value.insertValue) { this.pressAmount(index, character); }
          return false;
        })
        .onWillDelete((): boolean => { this.pressAmount(index, '⌫'); return false; })
        .id('expense-share-amount-' + index)
      if (index === 0) {
        Text($r('app.string.share_self_name')).fontSize('10fp')
          .fontColor($r('app.color.xq_font_on_primary'))
          .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(8)
          .backgroundColor($r('app.color.xq_brand'))
          .constraintSize({ minWidth: 18 }).textAlign(TextAlign.Center)
      } else {
        Row() {
          Image($r('app.media.lucide_x1')).width(18).height(18)
            .fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        }.constraintSize({ minWidth: 18 }).justifyContent(FlexAlign.Center)
          .onClick(() => { this.removeMember(index); }).id('expense-share-remove-' + index)
      }
    }.width('100%').alignItems(VerticalAlign.Center)
      .padding(8).borderRadius(14)
      .backgroundColor($r('app.color.xq_app_surface_card'))
      .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 10 }) {
          Row() {
            Text($r('app.string.split_paid_label')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            Blank()
            Text(this.money(this.paid()))
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
              .id('expense-share-paid')
          }.width('100%')
          Row({ space: 8 }) {
            this.modeChip($r('app.string.share_mode_even'), true)
            this.modeChip($r('app.string.share_mode_custom'), false)
          }.width('100%').id('expense-share-mode')
          ForEach(this.names, (name: string, index: number) => {
            this.memberRow(index)
          }, (_name: string, index: number) => this.names.length + ':' + index + ':' + String(this.evenMode))
          if (this.names.length < MAX_SHARE_MEMBERS) {
            Row({ space: 6 }) {
              Image($r('app.media.lucide_plus1')).width(16).height(16).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
              Text($r('app.string.share_add_member')).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize'))
            }.height(44).justifyContent(FlexAlign.Center).width('100%').borderRadius(12)
              .onClick(() => { this.addMember(); }).id('expense-share-add')
          }
          Row({ space: 12 }) {
            Column({ space: 2 }) {
              Text($r('app.string.split_allocated_label')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
              Text(this.money(this.allocatedMinor()))
                .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            if (this.remainingMinor() >= BigInt(0)) {
              Column({ space: 2 }) {
                Text($r('app.string.split_unallocated_label')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                Text(this.money(this.remainingMinor()))
                  .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_emphasize'))
              }.alignItems(HorizontalAlign.End)
            } else {
              Column({ space: 2 }) {
                Text($r('app.string.split_over_label')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                Text(this.money(this.allocatedMinor() - this.paid()))
                  .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_warning'))
              }.alignItems(HorizontalAlign.End)
            }
          }.width('100%').padding({ left: 4, right: 4 }).id('expense-share-summary-row')
          if (this.hint().length > 0) {
            Text(this.hint()).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
          }
          if (this.error.length > 0) {
            Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          }
          Button($r('app.string.split_done'), { type: ButtonType.Capsule }).height(44).width('100%')
            .fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(this.valid())
            .onClick(() => { this.apply(); }).id('expense-share-done')
        }.width('100%').padding({ left: 16, right: 16, top: 4, bottom: this.bottomInset })
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.share_title') },
          menu: { value: this.menu() },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_warning') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_warning') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.scroller])
  }
}
