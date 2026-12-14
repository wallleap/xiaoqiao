import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { currencyDefinition, currencyUnit } from '../core/money/Currencies';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerSnapshot } from '../domain/model/LedgerSnapshot';
import { BudgetNatureLine } from '../domain/model/SpendingNature';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { Money } from '../core/money/Money';
import { ExpenseAmountInput } from '../presentation/ledger/ExpenseAmountInput';
import { displayAmount } from '../presentation/ledger/LedgerOverview';
import { spendingNatureText } from '../presentation/ledger/SpendingNatureStyles';
import { MoneyAmountField } from './MoneyAmountField';
import { I18nText } from '../utils/I18nText';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Diag } from '../data/Diag';

@Component
export struct BudgetPage {
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop @Watch('reload') refreshToken: number = 0;
  monthKey: string = '';
  monthLabel: string = '';
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  onClose: () => void = () => {};
  @State private snapshot: LedgerSnapshot | undefined = undefined;
  @State private totalInput: string = '0';
  @State private loading: boolean = true;
  @State private busy: boolean = false;
  @State private editing: BudgetNatureLine | undefined = undefined;
  @State private natureInput: string = '0';
  @State private showNatureEditor: boolean = false;
  @State private error: string = '';
  @State private bottomInset: number = 0;
  private loadRequest: number = 0;
  private totalDirty: boolean = false;
  private pendingReload: boolean = false;
  // Read the code at each render call; do not rely on a component accessor-backed property.
  private amountCurrency(): CurrencyUnit {
    return currencyUnit(this.snapshot?.currencyId || this.workspace?.bookCurrency?.id || 'CNY');
  }
  private symbol(): string { return currencyDefinition(this.amountCurrency().id).symbol; }
  private amount(minor: string): string { return displayAmount(minor, this.amountCurrency()); }
  private readonly totalController: TextInputController = new TextInputController();
  private readonly natureController: TextInputController = new TextInputController();
  private readonly scroller: Scroller = new Scroller();
  private readonly natureScroller: Scroller = new Scroller();

  aboutToAppear(): void { this.load(); }

  private reload(): void {
    if (this.busy) { this.pendingReload = true; return; }
    this.load();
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
    if (this.workspace === undefined) { this.loading = false; return; }
    const request = ++this.loadRequest;
    this.loading = true; this.error = '';
    try {
      const snapshot = await this.workspace.snapshot(this.monthKey.replace(I18nText.get($r('app.string.bill_8')), '-').replace(I18nText.get($r('app.string.bill_9')), '-01'));
      if (request !== this.loadRequest) { return; }
      this.snapshot = snapshot;
      // Never replace a draft the user is still editing with a background snapshot.
      if (!this.totalDirty) {
        this.totalInput = Money.fromMinorText(snapshot.budgetTotalMinor, this.amountCurrency()).toDecimalString();
      }
      this.reconcileEditingNature(snapshot);
    } catch (_) {
      if (request === this.loadRequest) { this.error = I18nText.get($r('app.string.budget_1')); }
    }
    finally { if (request === this.loadRequest) { this.loading = false; } }
  }

  private reconcileEditingNature(snapshot: LedgerSnapshot): void {
    const editing = this.editing;
    if (editing === undefined) { return; }
    const current = snapshot.budgetNatureLines.find((line: BudgetNatureLine): boolean =>
      line.natureId === editing.natureId);
    if (current === undefined) {
      this.showNatureEditor = false; this.editing = undefined;
    } else {
      this.editing = current;
    }
  }

  private validTotal(): boolean {
    try { ExpenseAmountInput.nonnegative(this.totalInput, this.amountCurrency()); return true; } catch (_) { return false; }
  }

  private validNature(): boolean {
    try { ExpenseAmountInput.nonnegative(this.natureInput, this.amountCurrency()); return true; } catch (_) { return false; }
  }

  private sumAllocated(): bigint {
    return (this.snapshot?.budgetNatureLines || []).reduce((sum: bigint, line: BudgetNatureLine) =>
      sum + BigInt(line.amountMinor), BigInt(0));
  }

  private previewTotalMinor(): bigint {
    try { return ExpenseAmountInput.nonnegative(this.totalInput, this.amountCurrency()).minor; }
    catch (_) { return BigInt(this.snapshot?.budgetTotalMinor || '0'); }
  }

  private previewUnallocated(): string {
    const value = this.previewTotalMinor() - this.sumAllocated();
    return value > BigInt(0) ? value.toString() : '0';
  }

  private exceedsAllocated(): boolean {
    return this.validTotal() && this.previewTotalMinor() < this.sumAllocated();
  }

  private natureCount(): number {
    return this.snapshot?.budgetNatureLines.length || 0;
  }

  private hasUsage(line: BudgetNatureLine): boolean {
    return line.amountMinor !== '0' || BigInt(line.usedMinor) > BigInt(0);
  }

  private async saveTotal(): Promise<void> {
    if (this.busy || this.workspace === undefined) { return; }
    this.busy = true; this.error = '';
    try {
      await this.workspace.setMonthlyBudget(this.monthKey, this.totalInput);
      this.totalController.stopEditing();
      this.onClose();
    } catch (_) {
      this.error = I18nText.get($r('app.string.budget_2'));
    } finally {
      this.busy = false;
      this.flushPendingReload();
    }
  }

  private flushPendingReload(): void {
    if (!this.pendingReload) { return; }
    this.pendingReload = false;
    this.load();
  }

  private editNature(line: BudgetNatureLine): void {
    this.editing = line;
    this.natureInput = Money.fromMinorText(line.amountMinor, this.amountCurrency()).toDecimalString();
    this.error = '';
    this.showNatureEditor = true;
  }

  private async saveNature(): Promise<void> {
    if (this.busy || this.workspace === undefined || this.editing === undefined) { return; }
    this.busy = true; this.error = '';
    try {
      await this.workspace.setBudgetNatureAmount(this.monthKey, this.editing.natureId, this.natureInput);
      this.natureController.stopEditing();
      this.showNatureEditor = false;
      await this.load();
    } catch (_) {
      this.error = I18nText.get($r('app.string.budget_3'));
    } finally {
      this.busy = false;
      this.flushPendingReload();
    }
  }

  private sheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 360, showClose: false,
      onAppear: () => { this.measureBottomInset(); } };
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('BudgetPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }

  @Builder
  private natureEditor() {
    HdsNavigation() {
      Scroll(this.natureScroller) {
        Column({ space: 16 }) {
          Text($r('app.string.budget_5')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%')
          MoneyAmountField({ value: $natureInput, fieldId: 'budget-nature-input', currency: this.amountCurrency(),
            controller: this.natureController, disabled: this.busy, canSubmit: this.validNature() && !this.busy,
            submitLabel: I18nText.get($r('app.string.budget_6')), onSubmit: () => { this.saveNature(); } })
          if (this.error.length > 0) {
            Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          }
          Button($r('app.string.calib_9'), { type: ButtonType.Capsule }).width('100%').height(44)
            .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
            .enabled(!this.busy).onClick(() => { this.showNatureEditor = false; })
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: (this.editing?.name || '') + I18nText.get($r('app.string.budget_4')) },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showNatureEditor = false; }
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
      .bindToScrollable([this.natureScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .onSizeChange(() => { this.measureBottomInset(); })
  }

  @Builder
  private natureRow(line: BudgetNatureLine) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Row().width(8).height(8).borderRadius(4).flexShrink(0)
          .backgroundColor(spendingNatureText(line.colorKey))
        Text(line.name).fontSize('16fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
        if (line.archived) {
          Text($r('app.string.accounts_3')).fontSize('10fp').fontColor($r('app.color.xq_font_tertiary')).flexShrink(0)
        }
        if (line.amountMinor === '0') {
          Text($r('app.string.budget_7')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).flexShrink(0)
        } else {
          Text(this.symbol() + this.amount(line.amountMinor)).fontSize('16fp')
            .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary')).flexShrink(0)
        }
        Image($r('app.media.lucide_chevron_right1')).width(16).height(16)
          .fillColor($r('app.color.xq_icon_tertiary')).flexShrink(0).draggable(false)
      }.width('100%').alignItems(VerticalAlign.Center)
      if (this.hasUsage(line)) {
        Row() {
          Text(I18nText.get($r('app.string.budget_8')) + this.symbol() + this.amount(line.usedMinor))
            .fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
          Blank()
          if (line.amountMinor === '0') {
            Text($r('app.string.budget_9')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
          } else if (BigInt(line.usedMinor) > BigInt(line.amountMinor)) {
            Text($r('app.string.budget_10')).fontSize('12fp').fontColor($r('app.color.xq_warning'))
          }
        }.width('100%')
        if (line.amountMinor !== '0') {
          Progress({ value: Number(Math.max(0, Math.min(100, Number(line.usedMinor) * 100 / Math.max(1, Number(line.amountMinor))))),
            total: 100, type: ProgressType.Linear }).height(4)
            .color(BigInt(line.usedMinor) > BigInt(line.amountMinor) ? $r('app.color.xq_warning') : spendingNatureText(line.colorKey))
            .backgroundColor($r('app.color.xq_comp_background_tertiary')).width('100%').borderRadius(2)
        }
      }
    }.padding({ left: 16, right: 16, top: 14, bottom: 14 }).width('100%').constraintSize({ minHeight: 56 })
      .justifyContent(FlexAlign.Center).id('budget-nature-' + line.natureId)
      .onClick(() => { this.editNature(line); })
  }

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            Column({ space: 12 }) {
              Row() {
                Text($r('app.string.budget_12')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                Blank()
                if (this.monthLabel.length > 0) {
                  Text(this.monthLabel).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
                }
              }.width('100%').alignItems(VerticalAlign.Center)
              Row() {
                MoneyAmountField({ value: $totalInput, fieldId: 'ledger-budget-input', currency: this.amountCurrency(),
                  currencySymbol: this.symbol(), symbolSize: 20, symbolColor: $r('app.color.xq_font_secondary'),
                  controller: this.totalController, disabled: this.busy,
                  canSubmit: this.validTotal() && !this.exceedsAllocated() && !this.busy,
                  onChange: () => { this.totalDirty = true; },
                  submitLabel: I18nText.get($r('app.string.budget_6')), onSubmit: () => { this.saveTotal(); },
                  fontSize: '28fp', fontFamily: 'XiaoQiaoDINMedium', fieldHeight: 56 }).layoutWeight(1)
              }.width('100%').padding({ left: 14, right: 14, top: 2, bottom: 2 })
                .borderRadius(12).backgroundColor($r('app.color.xq_app_surface_keyboard'))
                .border({ width: 1, color: $r('app.color.xq_app_divider_subtle') })
                .alignItems(VerticalAlign.Center)
              Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle')).width('100%')
              Row() {
                Text($r('app.string.budget_13')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                Blank()
                Text(this.symbol() + this.amount(this.sumAllocated().toString())).fontSize('14fp')
                  .fontFamily('XiaoQiaoDINRegular').fontColor($r('app.color.xq_font_primary'))
              }.width('100%')
              Row() {
                Text($r('app.string.budget_14')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                Blank()
                Text(this.symbol() + this.amount(this.previewUnallocated())).fontSize('14fp')
                  .fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
              }.width('100%')
              if (this.exceedsAllocated()) {
                Text($r('app.string.budget_2')).fontSize('12fp')
                  .fontColor($r('app.color.xq_warning')).width('100%')
              }
            }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            if (this.error.length > 0 && this.snapshot !== undefined) {
              Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 })
            }
            Column({ space: 8 }) {
              Row() {
                Text($r('app.string.budget_15')).fontSize('18fp').fontWeight(FontWeight.Medium)
                Blank()
                Text($r('app.string.budget_16')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
              }.width('100%').padding({ left: 8, right: 8 })
              if (this.loading) {
                Text($r('app.string.budget_17')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                  .width('100%').padding({ left: 8, right: 8, top: 8, bottom: 8 })
              } else if (this.snapshot === undefined) {
                Column({ space: 12 }) {
                  Text(this.error.length > 0 ? this.error : I18nText.get($r('app.string.budget_1')))
                    .fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                    .width('100%').textAlign(TextAlign.Center)
                  Button($r('app.string.adjhist_8'), { type: ButtonType.Capsule }).height(40)
                    .fontSize('14fp').fontWeight(FontWeight.Medium)
                    .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
                    .enabled(!this.loading).id('budget-retry').onClick(() => { this.load(); })
                }.width('100%').padding({ top: 16, bottom: 24 })
              } else {
                Column() {
                  ForEach(this.snapshot.budgetNatureLines, (line: BudgetNatureLine, index: number) => {
                    this.natureRow(line)
                    if (index < this.natureCount() - 1) {
                      Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
                        .margin({ left: 16, right: 16 })
                    }
                  }, (line: BudgetNatureLine) => line.natureId + ':' + line.name + ':' + line.colorKey + ':' +
                    line.amountMinor + ':' + line.usedMinor + ':' + String(line.archived))
                }.width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
              }
              Text($r('app.string.budget_18'))
                .fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
                .width('100%').padding({ left: 8, right: 8 })
            }.width('100%')
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.budget_19') }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'budget-close', action: () => { if (!this.busy) { this.onClose(); } } } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
          backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showNatureEditor, this.natureEditor(), this.sheetOptions()).id('budget-page')
  }
}
