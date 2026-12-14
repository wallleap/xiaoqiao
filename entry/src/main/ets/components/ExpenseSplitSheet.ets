import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { currencyUnit, currencyDefinition } from '../core/money/Currencies';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { Money } from '../core/money/Money';
import { MAX_EXPENSE_LINES } from '../domain/model/ExpenseLine';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { AllocationDraft } from '../presentation/ledger/AllocationDraft';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { AmountKeyboard } from './AmountKeyboard';

/** 账目编辑页的分类拆分 Sheet：编辑各行分类、金额与备注，完成后标记拆分生效；数据由编辑页双向绑定。 */
@Component
export struct ExpenseSplitSheet {
  @Link categoryIds: string[];
  @Link amountTexts: string[];
  @Link noteTexts: string[];
  @Link error: string;
  @Link active: boolean;
  @Link show: boolean;
  @Prop currencyCode: string = 'CNY';
  /** 实付金额（最小单位整数字符串）。 */
  @Prop paidMinor: string = '0';
  @Prop bottomInset: number = 0;
  categoryName: (id: string) => string = (id: string) => id;
  /** 点选某行分类：由编辑页打开分类选择 Sheet 并回填该行。 */
  onPickCategory: (index: number) => void = () => {};
  onLineRemoved: (index: number) => void = () => {};
  /** 拆分生效后回调：编辑页把首行分类设为主分类并清除分类错误。 */
  onApplied: () => void = () => {};
  private readonly scroller: Scroller = new Scroller();
  private inputControllers: TextInputController[] = [];

  private currency(): CurrencyUnit { return currencyUnit(this.currencyCode); }

  private paid(): bigint { return BigInt(this.paidMinor); }

  private allocatedMinor(): bigint { return AllocationDraft.allocatedMinor(this.amountTexts, this.currency()); }

  private remainingMinor(): bigint { return this.paid() - this.allocatedMinor(); }

  private hint(): string { return AllocationDraft.splitHint(this.categoryIds, this.amountTexts, this.currency()); }

  private valid(): boolean { return this.hint().length === 0 && this.remainingMinor() === BigInt(0); }

  private addLine(): void {
    if (this.categoryIds.length >= MAX_EXPENSE_LINES) { return; }
    this.categoryIds = this.categoryIds.concat(['']);
    this.amountTexts = this.amountTexts.concat(['0']);
    this.noteTexts = this.noteTexts.concat(['']);
  }

  private removeLine(index: number): void {
    this.categoryIds = this.categoryIds.filter((_value: string, i: number) => i !== index);
    this.amountTexts = this.amountTexts.filter((_value: string, i: number) => i !== index);
    this.noteTexts = this.noteTexts.filter((_value: string, i: number) => i !== index);
    this.onLineRemoved(index);
  }

  private apply(): void {
    if (!this.valid()) {
      this.error = I18nText.get($r('app.string.split_err_invalid'));
      return;
    }
    this.active = true;
    this.onApplied();
    this.show = false;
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

  private money(minor: bigint): string {
    return currencyDefinition(this.currencyCode).symbol + Money.fromMinorText(minor.toString(), this.currency()).toDecimalString();
  }

  @Builder
  private amountKeypad(index: number) {
    AmountKeyboard({ prefix: 'expense-split-line-amount-' + index,
      canSubmit: this.amountTextReady(this.amountTexts[index]),
      onDismiss: () => { this.controllerAt(index).stopEditing(); },
      onKey: (key: string) => { this.pressAmount(index, key); } })
  }

  @Builder
  private lineRow(index: number) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Text(this.categoryIds[index].length > 0 ? this.categoryName(this.categoryIds[index]) : I18nText.get($r('app.string.editor_41')))
            .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
        }.constraintSize({ minWidth: 96 }).height(44).padding({ left: 12, right: 12 })
          .backgroundColor($r('app.color.xq_exchange_form_field_background'))
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .onClick(() => { this.onPickCategory(index); }).id('expense-split-line-category-' + index)
        TextInput({ text: this.amountTexts[index], controller: this.controllerAt(index) }).fontSize('16fp')
          .height(44).width(116).padding({ left: 12, right: 12 }).textAlign(TextAlign.End)
          .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
          .backgroundColor($r('app.color.xq_exchange_form_field_background'))
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .copyOption(CopyOptions.None).selectionMenuHidden(true)
          .customKeyboard(this.amountKeypad(index), { supportAvoidance: true })
          .onWillInsert((value: InsertValue): boolean => {
            for (const character of value.insertValue) { this.pressAmount(index, character); }
            return false;
          })
          .onWillDelete((): boolean => { this.pressAmount(index, '⌫'); return false; })
          .id('expense-split-line-amount-' + index)
        Image($r('app.media.lucide_x1')).width(18).height(18).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
          .onClick(() => { this.removeLine(index); }).id('expense-split-line-remove-' + index)
      }.width('100%').alignItems(VerticalAlign.Center)
      TextInput({ text: this.noteTexts[index], placeholder: $r('app.string.split_line_note_label') })
        .fontSize('13fp').placeholderFont({ size: '13fp' }).height(40).padding({ left: 12, right: 12 })
        .caretColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_primary'))
        .placeholderColor($r('app.color.xq_font_secondary'))
        .backgroundColor($r('app.color.xq_exchange_form_field_background'))
        .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
        .onChange((value: string) => {
          if (this.noteTexts[index] !== value) {
            const notes = this.noteTexts.slice();
            notes[index] = value;
            this.noteTexts = notes;
          }
        })
        .id('expense-split-line-note-' + index)
    }.width('100%').padding(12).borderRadius(14)
      .backgroundColor($r('app.color.xq_app_surface_card'))
      .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          Row() {
            Text($r('app.string.split_paid_label')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            Blank()
            Text(this.money(this.paid()))
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
              .id('expense-split-paid')
          }.width('100%')
          ForEach(this.categoryIds, (categoryId: string, index: number) => {
            this.lineRow(index)
          }, (categoryId: string, index: number) => index + '-' + categoryId)
          if (this.categoryIds.length < MAX_EXPENSE_LINES) {
            Row({ space: 6 }) {
              Image($r('app.media.lucide_plus1')).width(16).height(16).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
              Text($r('app.string.split_add_line')).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize'))
            }.height(44).justifyContent(FlexAlign.Center).width('100%').borderRadius(12)
              .onClick(() => { this.addLine(); }).id('expense-split-add')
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
          }.width('100%').padding({ left: 4, right: 4 }).id('expense-split-summary-row')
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
            .onClick(() => { this.apply(); }).id('expense-split-done')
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
          title: { mainTitle: $r('app.string.split_title') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.show = false; }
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
      .bindToScrollable([this.scroller])
  }
}
