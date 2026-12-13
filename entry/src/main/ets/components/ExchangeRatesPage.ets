import { deviceInfo } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { LedgerLoadingIndicator, LedgerLoadingSkeleton } from './LedgerLoadingSkeleton';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { enabledCurrencies } from '../core/money/CurrencySettings';
import { CurrencyManagerSheet } from './CurrencyManagerSheet';
import { adaptiveColumns, gridColumnsTemplate } from '../presentation/layout/AdaptiveGrid';
import { CurrencyFlagBadge } from './CurrencyFlagBadge';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode, BottomBuilderShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { CURRENCIES, CurrencyDefinition, currencyDefinition } from '../core/money/Currencies';
import { OfficialExchangeRates } from '../data/exchange/OfficialExchangeRates';
import { ExchangeRateRow, queryExchangeRates, filterExchangeRates, exchangeRateRowKey } from '../presentation/exchange/ExchangeRateQuery';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';
import { SearchField } from './FormFieldContainer';
import { MascotIllustration } from './MascotIllustration';

const BASE_SELECTOR_ID = 'exchange-base-selector';

@Component
export struct ExchangeRatesPage {
  workspace: LedgerWorkspace | undefined = undefined;
  onClose: () => void = () => {};
  actionMaterial: SystemUiMaterial | undefined = undefined;
  searchMaterial: SystemUiMaterial | undefined = undefined;
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  @State private showManager: boolean = false;
  @State private managerTarget: string = '';
  @State private managerMode: string = 'list';
  private settingsDirty: boolean = false;
  private addedCurrencyCode: string = '';
  private quietSheetMaterial: SystemUiMaterial | undefined = undefined;
  private preparingSheetMaterial: Promise<void> | undefined = undefined;
  @State private configVersion: number = 0;
  @State private showBaseSheet: boolean = false;
  @State private baseKeyword: string = '';
  @State private baseCode: string = 'CNY';
  @State private keyword: string = '';
  @State private rows: ExchangeRateRow[] = [];
  @State private loading: boolean = false;
  @State private error: string = '';
  @State private baseGridColumns: number = 3;
  @State private baseGridFontScale: number = 1;
  @State private bottomInset: number = 0;

  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('ExchangeRatesPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }
  private active: boolean = false;
  private request: number = 0;
  private readonly scroller: Scroller = new Scroller();
  private readonly baseGridScroller: Scroller = new Scroller();

  aboutToAppear(): void { this.active = true; this.openRates(); }
  aboutToDisappear(): void { this.active = false; this.request++; this.loading = false; this.showBaseSheet = false; this.showManager = false; }
  private async openRates(): Promise<void> {
    const version = ++this.request;
    this.loading = true; this.error = '';
    try {
      await this.workspace?.currencySettings.load();
      if (!this.active || version !== this.request) { return; }
      if (!enabledCurrencies().some((item: CurrencyDefinition) => item.code === this.baseCode)) { this.baseCode = 'CNY'; }
      await this.reload();
    } catch (_) {
      if (this.active && version === this.request) { this.loading = false; this.error = I18nText.get($r('app.string.fx_1')); }
    }
  }
  private today(): string {
    const now = new Date();
    return now.getFullYear().toString() + '-' + (now.getMonth() + 1).toString().padStart(2, '0') + '-' + now.getDate().toString().padStart(2, '0');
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
  private visibleRows(): ExchangeRateRow[] { return filterExchangeRates(this.rows, this.keyword); }
  private showFeedback(message: string): void {
    try { this.getUIContext().getPromptAction().showToast({ message: message, duration: 2000 }); }
    catch (error) { Diag.error('ExchangeRatesPage.showFeedback', error); }
  }
  private async reload(manual: boolean = false): Promise<void> {
    const version = ++this.request;
    const base = this.baseCode;
    this.loading = true; this.error = '';
    if (manual) { this.showFeedback(I18nText.get($r('app.string.fx_2'))); }
    try {
      const rows = await queryExchangeRates(base, this.today(), (from: string, to: string, date: string) => OfficialExchangeRates.quote(from, to, date));
      if (!this.active || version !== this.request || base !== this.baseCode) { return; }
      if (rows.length > 0 && rows.every((row: ExchangeRateRow) => row.rate.length === 0)) {
        this.error = I18nText.get($r('app.string.fx_3'));
        if (this.rows.length === 0) { this.rows = rows; }
      } else { this.rows = rows; }
    } catch (_) {
      if (this.active && version === this.request) { this.error = I18nText.get($r('app.string.fx_4')); }
    } finally {
      if (this.active && version === this.request) {
        this.loading = false;
        if (manual) {
          if (this.error) { this.showFeedback(I18nText.get($r('app.string.fx_5'))); }
          else {
            const unavailable = this.rows.filter((row: ExchangeRateRow) => !row.rate).length;
            const cached = this.rows.some((row: ExchangeRateRow) => row.cached);
            this.showFeedback(I18nText.get(cached ? $r('app.string.fx_6') : $r('app.string.fx_7')) +
              (unavailable > 0 ? I18nText.get($r('app.string.common_2')) + unavailable.toString() + I18nText.get($r('app.string.fx_8')) : ''));
          }
        }
      }
    }
  }
  private async selectBase(selected: number | number[]): Promise<void> {
    if (!this.active) { return; }
    const index = typeof selected === 'number' ? selected : selected.length === 1 ? selected[0] : -1;
    const currency = CURRENCIES[index];
    if (currency === undefined) { return; }
    this.showBaseSheet = false;
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_) {}
    if (currency.code === this.baseCode) { return; }
    this.baseCode = currency.code; this.rows = []; this.keyword = '';
    // A scroll controller reset is optional; a temporarily detached controller
    // must never prevent the newly selected quote direction from being loaded.
    try { this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); } catch (_) {}
    await this.reload();
  }
  private async chooseBase(): Promise<void> {
    if (!this.active || this.showBaseSheet) { return; }
    await this.prepareSheetMaterial();
    if (!this.active || this.showBaseSheet) { return; }
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_) {}
    this.showManager = false; this.baseKeyword = ''; this.showBaseSheet = true;
  }
  private baseChoices(): CurrencyDefinition[] {
    const keyword = this.baseKeyword.trim().toLowerCase();
    return enabledCurrencies().filter((item: CurrencyDefinition) => !keyword || (item.code + ' ' + item.name).toLowerCase().includes(keyword));
  }
  private prepareSheetMaterial(): Promise<void> {
    if (this.preparingSheetMaterial !== undefined) { return this.preparingSheetMaterial; }
    this.preparingSheetMaterial = this.loadSheetMaterial();
    return this.preparingSheetMaterial;
  }
  private async loadSheetMaterial(): Promise<void> {
    if (this.sheetMaterial === undefined) { return; }
    try {
      const factory = await import('../presentation/exchange/ExchangeSheetMaterial');
      this.quietSheetMaterial = factory.createExchangeSheetMaterial();
    } catch (_) { /* Keep the themed fallback instead of reusing an interactive material. */ }
  }
  private baseSheetOptions(): SheetOptions {
    const height: SheetSize | Length = this.showManager && this.managerMode === 'rate' ? '55%' : SheetSize.LARGE;
    const options: SheetOptions = { height: height, detents: [height], dragBar: false, showClose: false, onDisappear: () => { this.sheetClosed(); },
      onAppear: () => { this.measureBottomInset(); },
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.quietSheetMaterial !== undefined) { applyPopupMaterial(options, this.quietSheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_page'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }
  private converted(row: ExchangeRateRow): string { return row.rate || row.error; }
  private async manage(target: string = ''): Promise<void> {
    if (this.showBaseSheet || !this.active) { return; }
    await this.prepareSheetMaterial();
    if (!this.active || this.showBaseSheet) { return; }
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_) {}
    this.managerTarget = target; this.managerMode = target ? 'rate' : 'list'; this.showManager = true; this.showBaseSheet = true;
  }
  private settingsChanged(createdCode: string = ''): void {
    if (!this.active) { return; }
    if (createdCode) { this.addedCurrencyCode = createdCode; }
    this.settingsDirty = true;
    // Persist now, but do not rebuild the presenting page/material while the native sheet is open.
    this.request++;
    if (!this.showBaseSheet) { this.applySettingsChanges(); }
  }
  private sheetClosed(): void {
    this.showBaseSheet = false; this.showManager = false;
    this.applySettingsChanges();
  }
  private applySettingsChanges(): void {
    if (!this.active || !this.settingsDirty) { return; }
    this.settingsDirty = false; this.configVersion++;
    if (this.addedCurrencyCode) {
      this.keyword = ''; this.addedCurrencyCode = '';
      try { this.scroller.scrollTo({ xOffset: 0, yOffset: 0 }); } catch (_) {}
    }
    // A changed/deleted override must not remain visible when its replacement fails.
    this.rows = [];
    if (!enabledCurrencies().some((item: CurrencyDefinition) => item.code === this.baseCode)) { this.baseCode = 'CNY'; }
    this.reload();
  }
  @Builder
  private currencyManager() {
    CurrencyManagerSheet({ workspace: this.workspace, baseCode: this.baseCode, initialTarget: this.managerTarget,
      searchMaterial: this.searchMaterial,
      onSaved: (createdCode?: string) => { this.settingsChanged(createdCode || ''); },
      onModeChanged: (mode: string) => { this.managerMode = mode; },
      onClose: () => { this.showBaseSheet = false; } })
  }
  @Builder
  private sheetContent() {
    // The dedicated material disables press deformation; no extra scroll interceptor is needed.
    if (this.showManager) { this.currencyManager() }
    else { this.baseCurrencySheet() }
  }
  @Builder
  private baseSheetSearchBar() {
    Row() {
      SearchField({ value: this.baseKeyword, placeholder: I18nText.get($r('app.string.fx_10')), material: this.searchMaterial, fieldId: 'exchange-base-search',
        onChange: (value: string) => { this.baseKeyword = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }
  @Builder
  private baseCurrencySheet() {
    HdsNavigation() {
      Column({ space: 16 }) {
        if (this.baseChoices().length === 0) {
          Text($r('app.string.fx_11')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
        }
        Grid(this.baseGridScroller) {
        ForEach(this.baseChoices(), (currency: CurrencyDefinition) => {
          GridItem() {
            Button({ type: ButtonType.Normal, stateEffect: false }) {
              Column({ space: 4 }) {
                CurrencyFlagBadge({ currencyCode: currency.code, flagWidth: 32, refreshToken: this.configVersion })
                Text(SeedNames.currency(currency.code, currency.name)).fontSize('12fp').minFontSize('10fp').maxFontSize('12fp').maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).textAlign(TextAlign.Center).width('100%').height(30 * this.baseGridFontScale)
                  .fontColor(this.baseCode === currency.code ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
                Text(currency.code).fontSize('11fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_secondary'))
              }.width('100%').justifyContent(FlexAlign.Center)
            }.width('100%').height(100 + 44 * (this.baseGridFontScale - 1)).padding(8)
              .backgroundColor($r('app.color.xq_exchange_currency_card_background'))
              .border({ width: 1, color: this.baseCode === currency.code ? $r('app.color.xq_brand') : Color.Transparent })
              .borderRadius(14).clip(true)
              .id('exchange-base-' + currency.code)
              .accessibilityText(SeedNames.currency(currency.code, currency.name) + ' ' + currency.code + (this.baseCode === currency.code ? I18nText.get($r('app.string.fx_12')) : ''))
              .onClick(() => { this.selectBase(CURRENCIES.findIndex((item: CurrencyDefinition) => item.code === currency.code)); })
          }.height(100 + 44 * (this.baseGridFontScale - 1)).borderRadius(14).clip(true)
        }, (currency: CurrencyDefinition) => currency.code + ':' + this.configVersion.toString())
      }.columnsTemplate(gridColumnsTemplate(this.baseGridColumns)).columnsGap(8).rowsGap(8).width('100%').layoutWeight(1)
        .onAreaChange((_oldArea: Area, area: Area) => {
          const ui = this.getUIContext();
          this.baseGridFontScale = Math.max(1, ui.fp2px(12) / ui.vp2px(12));
          this.baseGridColumns = adaptiveColumns(Number(area.width), 96, 8, 6, this.baseGridFontScale);
        })
        .clip(false).cachedCount(2, true)
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.fx_9') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showBaseSheet = false; }
              }
            }]
          },
          bottomBuilder: { builder: (): void => { this.baseSheetSearchBar(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.baseGridScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .onSizeChange(() => { this.measureBottomInset(); })
  }
  @Builder
  private baseSelector() {
    Row({ space: 12 }) {
      Text($r('app.string.fx_13')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
      Blank()
      if (deviceInfo.apiAvailable('26.0.0')) {
        Button({ type: ButtonType.Capsule, stateEffect: false }) {
          Row({ space: 6 }) {
            CurrencyFlagBadge({ currencyCode: this.baseCode, flagWidth: 24, refreshToken: this.configVersion })
            Text(this.baseCode + ' · ' + SeedNames.currency(this.baseCode, currencyDefinition(this.baseCode).name)).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
            Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_primary')).draggable(false)
          }
        }.height(36).padding({ left: 12, right: 12 })
          .backgroundColor(this.actionMaterial === undefined ? $r('app.color.xq_app_surface_card') : Color.Transparent)
          .systemMaterial(this.actionMaterial).onClick(() => { this.chooseBase(); })
          .accessibilityText(I18nText.get($r('app.string.fx_14')) + SeedNames.currency(this.baseCode, currencyDefinition(this.baseCode).name)).id(BASE_SELECTOR_ID)
      } else {
        Button({ type: ButtonType.Capsule, stateEffect: false }) {
          Row({ space: 6 }) {
            CurrencyFlagBadge({ currencyCode: this.baseCode, flagWidth: 24, refreshToken: this.configVersion })
            Text(this.baseCode + ' · ' + SeedNames.currency(this.baseCode, currencyDefinition(this.baseCode).name)).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
            Image($r('app.media.lucide_chevron_down1')).width(14).height(14).fillColor($r('app.color.xq_icon_primary')).draggable(false)
          }
        }.height(36).padding({ left: 12, right: 12 })
          .backgroundColor($r('app.color.xq_app_surface_card'))
          .onClick(() => { this.chooseBase(); })
          .accessibilityText(I18nText.get($r('app.string.fx_14')) + SeedNames.currency(this.baseCode, currencyDefinition(this.baseCode).name)).id(BASE_SELECTOR_ID)
      }
    }.width('100%').height(52)
  }
  @Builder
  private rateRow(row: ExchangeRateRow) {
    Row({ space: 12 }) {
      CurrencyFlagBadge({ currencyCode: row.code, refreshToken: this.configVersion })
      Column({ space: 4 }) {
        Text(row.code).fontSize('16fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
        Text(row.name).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: 4 }) {
        Text(this.converted(row)).fontSize(row.rate ? '18fp' : '13fp').fontFamily('XiaoQiaoDINMedium')
          .fontColor($r('app.color.xq_font_primary')).maxLines(1).minFontSize('12fp').maxFontSize('18fp')
          .constraintSize({ maxWidth: 200 }).textOverflow({ overflow: TextOverflow.Ellipsis })
        if (row.date) {
          Text(row.date + (row.manual ? I18nText.get($r('app.string.fx_15')) : row.cached ? I18nText.get($r('app.string.fx_16')) : '')).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
        }
      }.alignItems(HorizontalAlign.End)
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .accessibilityText('1 ' + this.baseCode + I18nText.get($r('app.string.fx_17')) + this.converted(row) + ' ' + row.code + I18nText.get($r('app.string.fx_18')))
      .onClick(() => { this.manage(row.code); })
  }
  @Builder
  private rateSearchBar() {
    Row() {
      SearchField({ value: this.keyword, placeholder: I18nText.get($r('app.string.curr_17')), variant: 'page',
        fieldId: 'exchange-currency-search', onChange: (value: string) => { this.keyword = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }
  build() {
    HdsNavigation() {
      // Follow the working search-page structure. HDS owns only its title safe
      // area; the search stays fixed in the title bottomBuilder, the base selector scrolls.
      List({ space: 12, scroller: this.scroller }) {
        ListItem() {
          Column({ space: 12 }) {
            this.baseSelector()
            Text('1 ' + this.baseCode + I18nText.get($r('app.string.fx_19'))).fontSize('20fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%').padding({ left: 8, right: 8 })
            Text($r('app.string.fx_20')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          }.width('100%').padding({ bottom: 4 })
        }
        if (this.loading && this.rows.length === 0) {
          ListItem() { LedgerLoadingSkeleton({ variant: 'rates', label: $r('app.string.fx_2') }) }
        } else if (this.loading) {
          ListItem() { LedgerLoadingIndicator({ label: $r('app.string.fx_21') }) }
        }
        if (this.error && !this.loading && !this.rows.some((row: ExchangeRateRow) => row.rate.length > 0)) {
          ListItem() {
            Column({ space: 8 }) {
              MascotIllustration({ artwork: $r('app.media.mascot_rates_unavailable') })
              Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_warning'))
                .width('100%').textAlign(TextAlign.Center)
              Button($r('app.string.adjhist_8'), { type: ButtonType.Capsule }).fontSize('14fp')
                .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary'))
                .backgroundColor($r('app.color.xq_brand')).constraintSize({ minHeight: 40 })
                .padding({ top: 8, bottom: 8, left: 20, right: 20 })
                .enabled(!this.loading).onClick(() => { this.openRates(); })
            }.width('100%').padding({ top: 12, bottom: 16, left: 8, right: 8 })
          }
        } else if (this.error) {
          ListItem() {
            Button(this.error + I18nText.get($r('app.string.fx_22'))).fontSize('13fp').fontColor($r('app.color.xq_font_emphasize'))
              .backgroundColor(Color.Transparent).enabled(!this.loading).onClick(() => { this.openRates(); })
          }
        }
        ForEach(this.visibleRows(), (row: ExchangeRateRow) => { ListItem() { this.rateRow(row) } }, (row: ExchangeRateRow) => exchangeRateRowKey(this.baseCode, row) + ':' + this.configVersion.toString())
        if (!this.loading && !this.error && this.rows.length === 0) {
          ListItem() {
            Column({ space: 8 }) {
              MascotIllustration({ artwork: $r('app.media.mascot_currency_targets_empty'), displayWidth: 128 })
              Text($r('app.string.fx_23')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').textAlign(TextAlign.Center)
            }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
          }
        }
        if (!this.loading && !this.error && this.rows.length > 0 && this.visibleRows().length === 0) {
          ListItem() {
            Column({ space: 8 }) {
              MascotIllustration({ artwork: $r('app.media.mascot_currency_search_empty'), displayWidth: 128 })
              Text($r('app.string.fx_11')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').textAlign(TextAlign.Center)
            }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
          }
        }
      }.width('100%').height(LayoutPolicy.matchParent).padding({ left: 16, right: 16 }).contentStartOffset(12).contentEndOffset(24)
        .clip(false).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .dynamicHideTitleBar({ hideTitleArea: false, hideBottomBuilder: false, hideStatusBar: false })
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.fx_24') }, backIcon: { action: () => { this.onClose(); } },
          menu: { maxCount: 1, value: [{ content: { icon: $r('app.media.lucide_plus1'), label: $r('app.string.curr_5'), isEnabled: this.workspace !== undefined, action: () => { this.manage(); } } }] },
          bottomBuilder: { builder: (): void => { this.rateSearchBar(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW },
          divider: { showType: DividerShowType.OFF } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
          backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .bindToScrollable([this.scroller]).systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .width('100%').height(LayoutPolicy.matchParent).backgroundColor($r('app.color.xq_app_surface_page'))
      .bindSheet($$this.showBaseSheet, this.sheetContent(), this.baseSheetOptions())
  }
}
