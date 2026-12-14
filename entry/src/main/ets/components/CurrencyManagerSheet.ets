import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode, TitleBarContentOptions, HdsNavigationMenuItemOptions, BottomBuilderShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { CurrencyProfile, CurrencyFlagChoice, ManualCurrencyRate, currencyProfiles, currencySettings,
  BUILTIN_CURRENCY_CODES, configuredFlag, validManualRate } from '../core/money/CurrencySettings';
import { crossRate } from '../core/money/Currencies';
import { REGION_FLAGS, RegionFlag, regionFlag, CURRENCY_FLAGS, CurrencyFlagAsset } from '../presentation/exchange/CurrencyFlags';
import { adaptiveColumns, gridColumnsTemplate } from '../presentation/layout/AdaptiveGrid';
import { CurrencyFlagBadge } from './CurrencyFlagBadge';
import { ExchangeRateField } from './ExchangeRateField';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';
import { SearchField } from './FormFieldContainer';

@Component
export struct CurrencyManagerSheet {
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop baseCode: string = 'CNY';
  initialTarget: string = '';
  searchMaterial: SystemUiMaterial | undefined = undefined;
  onSaved: (createdCode?: string) => void = () => {};
  onModeChanged: (mode: string) => void = () => {};
  onClose: () => void = () => {};
  @State private mode: string = 'list';
  @State private profiles: CurrencyProfile[] = [];
  @State private keyword: string = '';
  @State private code: string = '';
  @State private name: string = '';
  @State private symbol: string = '';
  @State private minorDigits: string = '2';
  @State private region: string = '';
  @State private rate: string = '';
  @State private working: boolean = false;
  @State private error: string = '';
  @State private revision: number = 0;
  @State private flagColumns: number = 4;
  @State private focusedField: string = '';
  @State private bottomInset: number = 0;
  private original: CurrencyProfile | undefined = undefined;
  private alive: boolean = false;
  private readonly selectionVersions: Map<string, number> = new Map();
  private readonly listScroller: Scroller = new Scroller();
  private readonly editorScroller: Scroller = new Scroller();
  private readonly flagScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.alive = true; this.profiles = currencyProfiles();
    const target = this.profiles.find((item: CurrencyProfile) => item.code === this.initialTarget);
    if (target !== undefined) { this.edit(target, true); }
    this.measureBottomInset();
  }
  aboutToDisappear(): void { this.alive = false; }
  private async measureBottomInset(): Promise<void> {
    this.bottomInset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.bottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) {
      Diag.error('CurrencyManagerSheet.measureBottomInset', error as Error);
    }
  }
  private setMode(mode: string): void {
    if (mode === this.mode) { return; }
    this.mode = mode; this.onModeChanged(mode);
  }
  private today(): string {
    const now = new Date();
    return now.getFullYear().toString() + '-' + (now.getMonth()+1).toString().padStart(2,'0') + '-' + now.getDate().toString().padStart(2,'0');
  }
  private title(): string {
    return this.mode === 'flags' ? I18nText.get($r('app.string.curr_1')) : this.mode === 'rate' ? I18nText.get($r('app.string.curr_2')) : this.mode === 'edit' ?
      (this.original === undefined ? I18nText.get($r('app.string.curr_3')) : I18nText.get($r('app.string.curr_4'))) : I18nText.get($r('app.string.curr_5'));
  }
  private edit(profile: CurrencyProfile | undefined, rateOnly: boolean = false): void {
    this.original = profile; this.error = ''; this.keyword = ''; this.focusedField = '';
    this.code = profile?.code || ''; this.name = profile?.name || ''; this.symbol = profile?.symbol || ''; this.minorDigits = (profile?.scale ?? 2).toString();
    this.region = profile === undefined ? '' : configuredFlag(profile.code) ??
      CURRENCY_FLAGS.find((item: CurrencyFlagAsset) => item.currencyCode === profile.code)?.regionCode ?? '';
    const rate = currencySettings().rates.find((item: ManualCurrencyRate) =>
      (item.from === this.baseCode && item.to === this.code) || (item.to === this.baseCode && item.from === this.code));
    this.rate = rate === undefined ? '' : rate.from === this.baseCode ? rate.rate : crossRate('1',rate.rate);
    this.setMode(rateOnly ? 'rate' : 'edit');
  }
  private async changed(): Promise<void> {
    const close = this.mode === 'rate' && this.initialTarget.length > 0;
    this.onSaved(this.original === undefined ? this.code.trim().toUpperCase() : '');
    if (!this.alive) { return; }
    if (close) { this.onClose(); return; }
    this.revision++; this.profiles = currencyProfiles(); this.setMode('list'); this.keyword = '';
  }
  private editFromCard(profile: CurrencyProfile): void {
    if (this.working) { return; }
    const current = this.profiles.find((item: CurrencyProfile) => item.code === profile.code);
    if (current !== undefined) { this.edit(current); }
  }
  private async toggleSelection(profile: CurrencyProfile): Promise<void> {
    if (profile.code === 'CNY' || this.working) { return; }
    const current = this.profiles.find((item: CurrencyProfile) => item.code === profile.code);
    if (current === undefined) { return; }
    await this.toggle(current, !current.enabled);
  }
  private async toggle(profile: CurrencyProfile, enabled: boolean): Promise<void> {
    if (this.working || this.workspace === undefined) { return; }
    const version = (this.selectionVersions.get(profile.code) || 0) + 1;
    this.selectionVersions.set(profile.code, version);
    this.error = '';
    this.setSelection(profile.code, enabled);
    try {
      // RdbSession serializes writes. Do not lock other cards or replace their pending UI choices.
      await this.workspace.currencySettings.setEnabled(profile, enabled);
      this.onSaved();
    } catch (_) {
      if (this.alive && this.selectionVersions.get(profile.code) === version) {
        const saved = currencyProfiles().find((item: CurrencyProfile) => item.code === profile.code);
        this.setSelection(profile.code, saved?.enabled ?? profile.enabled);
        this.error = I18nText.get($r('app.string.curr_6'));
      }
    }
  }
  private setSelection(code: string, selected: boolean): void {
    this.profiles = this.profiles.map((item: CurrencyProfile): CurrencyProfile => ({ code: item.code, name: item.name,
      symbol: item.symbol, scale: item.scale, custom: item.custom, enabled: item.code === code ? selected : item.enabled }));
  }
  private isSelected(code: string): boolean {
    return this.profiles.find((item: CurrencyProfile) => item.code === code)?.enabled ?? false;
  }
  private profileName(code: string): string {
    const profile = this.profiles.find((item: CurrencyProfile) => item.code === code);
    return profile === undefined ? code : SeedNames.currency(profile.code, profile.name);
  }

  private async save(): Promise<void> {
    if (this.working || this.workspace === undefined) { return; }
    const code = this.code.trim().toUpperCase();
    if (!/^[A-Z]{3}$/.test(code) || !this.name.trim() || !this.symbol.trim() || !/^[0-4]$/.test(this.minorDigits)) {
      this.error = I18nText.get($r('app.string.curr_7')); return;
    }
    if (this.original === undefined && this.profiles.some((item: CurrencyProfile) => item.code === code)) {
      this.error = I18nText.get($r('app.string.curr_8')); return;
    }
    if (code !== this.baseCode && ((this.original === undefined || this.mode === 'rate') && !validManualRate(this.rate) ||
      this.rate.length > 0 && !validManualRate(this.rate))) { this.error = I18nText.get($r('app.string.curr_9')); return; }
    const settings = currencySettings();
    if (this.mode !== 'rate') {
      settings.flags = settings.flags.filter((item: CurrencyFlagChoice) => item.code !== code);
      settings.flags.push({ code: code, region: this.region });
    }
    if (code !== this.baseCode && this.rate.length > 0) {
      settings.rates = settings.rates.filter((item: ManualCurrencyRate) =>
        !((item.from === this.baseCode && item.to === code) || (item.to === this.baseCode && item.from === code)));
      settings.rates.push({ from: this.baseCode, to: code, rate: this.rate, date: this.today() });
    }
    const profile: CurrencyProfile = { code: code, name: this.name.trim(), symbol: this.symbol.trim(), scale: Number(this.minorDigits),
      enabled: this.original?.enabled ?? true, custom: this.original?.custom ?? true };
    this.working = true; this.error = '';
    try { await this.workspace.currencySettings.save(profile, settings); await this.changed(); }
    catch (_) { if (this.alive) { this.error = I18nText.get($r('app.string.curr_10')); } }
    finally { if (this.alive) { this.working = false; } }
  }
  private canRestoreOnline(): boolean {
    return this.original !== undefined && this.code !== this.baseCode &&
      BUILTIN_CURRENCY_CODES.includes(this.baseCode) && BUILTIN_CURRENCY_CODES.includes(this.code);
  }
  private async resetRate(): Promise<void> {
    if (this.working || this.workspace === undefined || !this.canRestoreOnline()) { return; }
    const settings = currencySettings();
    settings.rates = settings.rates.filter((item: ManualCurrencyRate) =>
      !((item.from === this.baseCode && item.to === this.code) || (item.to === this.baseCode && item.from === this.code)));
    this.working = true;
    try { await this.workspace.currencySettings.save(undefined, settings); await this.changed(); }
    catch (_) { if (this.alive) { this.error = I18nText.get($r('app.string.curr_11')); } }
    finally { if (this.alive) { this.working = false; } }
  }
  private async remove(): Promise<void> {
    if (this.working || this.workspace === undefined || !this.original?.custom) { return; }
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.curr_12'), message: $r('app.string.curr_13'),
        buttons: [{ text: $r('app.string.calib_9'), color: '#808080' }, { text: $r('app.string.catmgmt_13'), color: '#D94838' }] });
      if (!this.alive || result.index !== 1) { return; }
    } catch (error) { Diag.error('CurrencyManagerSheet.remove', error); return; }
    const settings = currencySettings();
    settings.rates = settings.rates.filter((item: ManualCurrencyRate) => item.from !== this.code && item.to !== this.code);
    settings.flags = settings.flags.filter((item: CurrencyFlagChoice) => item.code !== this.code);
    this.working = true;
    try { await this.workspace.currencySettings.save(undefined, settings, this.code); await this.changed(); }
    catch (_) { if (this.alive) { this.error = I18nText.get($r('app.string.curr_14')); } }
    finally { if (this.alive) { this.working = false; } }
  }
  private profileKey(profile: CurrencyProfile): string {
    // The row renders the live name, symbol, enabled state and flag; a stable code-only
    // key would keep the old card after an inline edit or enable toggle.
    return [profile.code, profile.name, profile.symbol, profile.scale, String(profile.enabled),
      String(profile.custom)].join(':');
  }
  private visibleProfiles(): CurrencyProfile[] {
    const keyword = this.keyword.trim().toLowerCase();
    const matches = this.profiles.filter((item: CurrencyProfile) => (item.code + ' ' + item.name).toLowerCase().includes(keyword));
    return matches.filter((item: CurrencyProfile) => item.custom).concat(matches.filter((item: CurrencyProfile) => !item.custom));
  }
  private flags(): RegionFlag[] {
    const keyword = this.keyword.trim().toLowerCase();
    return REGION_FLAGS.filter((item: RegionFlag) => (item.region + ' ' + item.name).toLowerCase().includes(keyword));
  }
  private showBack(): boolean {
    return this.mode !== 'list' && !(this.mode === 'rate' && this.initialTarget.length > 0);
  }
  private fieldBorder(field: string): ResourceColor {
    return this.focusedField === field ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border');
  }
  private chooseMinorDigits(): void {
    if (this.original !== undefined || this.working) { return; }
    this.getUIContext().showTextPickerDialog({ range: ['0','1','2','3','4'], selected: Number(this.minorDigits),
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_secondary') },
      onAccept: (value: TextPickerResult) => { const index = typeof value.index === 'number' ? value.index : value.index[0]; this.minorDigits = index.toString(); } });
  }
  @Builder
  private inlineLabel(label: string) {
    // Fixed label column so every field's control starts at the same x regardless of label length.
    Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width(72)
      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
  }

  @Builder
  private sheetSearchBar() {
    Row() {
      SearchField({ value: this.keyword, placeholder: I18nText.get(this.mode === 'list' ? $r('app.string.curr_17') : $r('app.string.curr_42')),
        material: this.searchMaterial, onChange: (value: string) => { this.keyword = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }

  @Builder
  private management() {
    List({ space: 8, scroller: this.listScroller }) {
      ForEach(this.visibleProfiles(), (profile: CurrencyProfile) => {
        ListItem() {
          Row({ space: 8 }) {
            Row({ space: 8 }) {
              // Passive content; the outer card owns selection, including gaps and edge padding.
              Stack({ alignContent: Alignment.Center }) {
                // @SuppressWarnings compatibility
                Circle().width(20).height(20)
                  .fill(this.isSelected(profile.code) ? $r('app.color.xq_brand') : Color.Transparent)
                  .stroke(this.isSelected(profile.code) ? Color.Transparent : $r('app.color.xq_icon_secondary')).strokeWidth(1)
                if (this.isSelected(profile.code)) {
                  Image($r('app.media.lucide_check1')).width(14).height(14).fillColor(Color.White).draggable(false)
                }
              }.width(32).height(40).opacity(profile.code === 'CNY' ? 0.45 : 1).hitTestBehavior(HitTestMode.None)
              CurrencyFlagBadge({ currencyCode: profile.code, refreshToken: this.revision })
              Column({ space: 4 }) {
                Text(this.profileName(profile.code)).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).copyOption(CopyOptions.None)
                Text(profile.code).fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).copyOption(CopyOptions.None)
              }.layoutWeight(1).alignItems(HorizontalAlign.Start).hitTestBehavior(HitTestMode.None)
            }.layoutWeight(1).padding(12).constraintSize({ minHeight: 64 }).backgroundColor(Color.Transparent)
              .hitTestBehavior(HitTestMode.None)
            Button($r('app.string.catmgmt_33')).stateEffect(false).fontSize('12fp').padding(8).backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_emphasize'))
              .enabled(!this.working).monopolizeEvents(true).onClick(() => { this.editFromCard(profile); })
          }.width('100%').padding({ right: 12 }).borderRadius(14).backgroundColor($r('app.color.xq_exchange_currency_card_background'))
            .hoverEffect(HoverEffect.None).accessibilityLevel('yes')
            .accessibilityText(this.profileName(profile.code) + I18nText.get(profile.code === 'CNY' ?
              $r('app.string.curr_19') : this.isSelected(profile.code) ? $r('app.string.curr_20') : $r('app.string.curr_21')))
            .onClick(() => { this.toggleSelection(profile); })
        }
      }, (profile: CurrencyProfile) => this.profileKey(profile))
    }.width('100%').layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .clip(false).cachedCount(3, true)
      .contentEndOffset(this.bottomInset)
      .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
  }
  @Builder
  private editor() {
    Scroll(this.editorScroller) {
      Column({ space: 20 }) {
        if (this.mode === 'edit') {
          Row({ space: 12 }) {
            this.inlineLabel(I18nText.get($r('app.string.curr_22')))
            if (this.original !== undefined) {
              Row({ space: 8 }) {
                Text(this.code).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
                Image($r('app.media.lucide_lock1')).width(14).height(14)
                  .fillColor($r('app.color.xq_font_tertiary')).draggable(false)
              }.layoutWeight(1).height(48).padding({ left: 14, right: 14 })
                .backgroundColor($r('app.color.xq_exchange_form_readonly_background'))
                .border({ width: 1, color: $r('app.color.xq_exchange_form_readonly_border') }).borderRadius(12)
            } else {
              TextInput({ text: this.code, placeholder: $r('app.string.curr_23') }).maxLength(3).fontSize('14fp').placeholderFont({ size: '14fp' }).height(48)
                .layoutWeight(1)
                .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary'))
                .backgroundColor($r('app.color.xq_exchange_form_field_background')).caretColor($r('app.color.xq_brand'))
                .padding({ left: 14, right: 14 }).border({ width: 1, color: this.fieldBorder('code') }).borderRadius(12)
                .enabled(!this.working).onChange((value: string) => { this.code = value.toUpperCase(); })
                .onFocus(() => { this.focusedField = 'code'; }).onBlur(() => { this.focusedField = ''; }).id('currency-code')
            }
          }.width('100%').alignItems(VerticalAlign.Center)
          Row({ space: 12 }) {
            this.inlineLabel(I18nText.get($r('app.string.curr_24')))
            TextInput({ text: this.name, placeholder: $r('app.string.curr_25') }).maxLength(40).fontSize('14fp').placeholderFont({ size: '14fp' }).height(48)
              .layoutWeight(1)
              .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary'))
              .backgroundColor($r('app.color.xq_exchange_form_field_background')).caretColor($r('app.color.xq_brand'))
              .padding({ left: 14, right: 14 }).border({ width: 1, color: this.fieldBorder('name') }).borderRadius(12)
              .enabled(!this.working).onChange((value: string) => { this.name = value; })
              .onFocus(() => { this.focusedField = 'name'; }).onBlur(() => { this.focusedField = ''; }).id('currency-name')
          }.width('100%').alignItems(VerticalAlign.Center)
          Row({ space: 12 }) {
            this.inlineLabel(I18nText.get($r('app.string.curr_26')))
            TextInput({ text: this.symbol, placeholder: $r('app.string.curr_27') }).maxLength(12).fontSize('14fp').placeholderFont({ size: '14fp' }).height(48)
              .layoutWeight(1)
              .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary'))
              .backgroundColor($r('app.color.xq_exchange_form_field_background')).caretColor($r('app.color.xq_brand'))
              .padding({ left: 14, right: 14 }).border({ width: 1, color: this.fieldBorder('symbol') }).borderRadius(12)
              .enabled(!this.working).onChange((value: string) => { this.symbol = value; })
              .onFocus(() => { this.focusedField = 'symbol'; }).onBlur(() => { this.focusedField = ''; }).id('currency-symbol')
          }.width('100%').alignItems(VerticalAlign.Center)
          Row({ space: 12 }) {
            this.inlineLabel(I18nText.get($r('app.string.curr_28')))
            if (this.original !== undefined) {
              Row({ space: 8 }) {
                Text(this.minorDigits + I18nText.get($r('app.string.curr_29'))).fontSize('14fp')
                  .fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
                Image($r('app.media.lucide_lock1')).width(14).height(14)
                  .fillColor($r('app.color.xq_font_tertiary')).draggable(false)
              }.layoutWeight(1).height(48).padding({ left: 14, right: 14 })
                .backgroundColor($r('app.color.xq_exchange_form_readonly_background'))
                .border({ width: 1, color: $r('app.color.xq_exchange_form_readonly_border') }).borderRadius(12)
            } else {
              Button({ type: ButtonType.Normal, stateEffect: false }) {
                Row() {
                  Text(this.minorDigits + I18nText.get($r('app.string.curr_29'))).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
                  Image($r('app.media.lucide_chevron_down1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
                }.width('100%')
              }.layoutWeight(1).height(48).padding({ left: 14, right: 14 })
                .backgroundColor($r('app.color.xq_exchange_form_field_background')).border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
                .enabled(!this.working).onClick(() => { this.chooseMinorDigits(); }).id('currency-scale-picker')
            }
          }.width('100%').alignItems(VerticalAlign.Center)
          Row({ space: 12 }) {
            this.inlineLabel(I18nText.get($r('app.string.curr_30')))
            Button({ type: ButtonType.Normal, stateEffect: false }) {
              Row({ space: 10 }) {
                if (regionFlag(this.region) !== undefined) {
                  Image(regionFlag(this.region) || $r('app.media.lucide_globe1')).width(32).height(24).objectFit(ImageFit.Contain).draggable(false)
                }
                Text(this.region ? this.region.toUpperCase() : $r('app.string.curr_31')).fontSize('15fp').fontColor($r('app.color.xq_font_primary'))
                  .layoutWeight(1).textAlign(TextAlign.Start)
                Text($r('app.string.curr_32')).fontSize('12fp').fontColor($r('app.color.xq_font_emphasize'))
                Image($r('app.media.lucide_chevron_right1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
              }.width('100%')
            }.layoutWeight(1).height(48).padding({ left: 14, right: 14 })
              .backgroundColor($r('app.color.xq_exchange_form_field_background')).border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
              .enabled(!this.working).onClick(() => { this.keyword = ''; this.setMode('flags'); }).id('currency-flag-picker')
          }.width('100%').alignItems(VerticalAlign.Center)
        }
        if (this.code !== this.baseCode) {
          Row({ space: 12 }) {
            this.inlineLabel(I18nText.get($r('app.string.curr_33')))
            Column({ space: 6 }) {
              Text('1 ' + this.baseCode + I18nText.get($r('app.string.curr_34')) + (this.code || I18nText.get($r('app.string.curr_35'))) + I18nText.get($r('app.string.curr_36')))
                .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              ExchangeRateField({ value: $rate, disabled: this.working })
              Text($r('app.string.curr_37')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          }.width('100%').alignItems(VerticalAlign.Top)
        }
        Button(this.working ? $r('app.string.accksort_9') : this.mode === 'rate' ? $r('app.string.curr_38') : $r('app.string.curr_39')).stateEffect(false).width('100%').height(46)
          .fontSize('14fp').fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary')).enabled(!this.working).onClick(() => { this.save(); })
        if (this.canRestoreOnline()) {
          Button($r('app.string.curr_40')).stateEffect(false).width('100%').height(40).backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_emphasize'))
            .enabled(!this.working).onClick(() => { this.resetRate(); })
        }
        if (this.mode === 'edit' && this.original?.custom) {
          Button($r('app.string.curr_41')).stateEffect(false).width('100%').height(40).backgroundColor(Color.Transparent).fontColor($r('app.color.xq_warning'))
            .enabled(!this.working).onClick(() => { this.remove(); })
        }
      }.width('100%').padding(12).justifyContent(FlexAlign.Start).alignItems(HorizontalAlign.Start)
        .borderRadius(16).backgroundColor($r('app.color.xq_exchange_form_panel_background'))
    }.width('100%').layoutWeight(1).align(Alignment.TopStart).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .clip(false).padding({ bottom: this.bottomInset })
      .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
  }
  @Builder
  private flagPicker() {
    Grid(this.flagScroller, { regularSize: [1, 1], irregularIndexes: [0] }) {
      GridItem() {
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row({ space: 12 }) {
            Text(this.code || 'ABC').fontSize('12fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_secondary'))
              .width(42).height(32).textAlign(TextAlign.Center).borderRadius(6).backgroundColor($r('app.color.xq_exchange_form_field_background'))
            Text($r('app.string.curr_31')).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
            if (!this.region) { Image($r('app.media.lucide_check1')).width(18).height(18).fillColor($r('app.color.xq_brand')).draggable(false) }
          }.width('100%')
        }.width('100%').height(52).padding({ left: 14, right: 14 })
          .backgroundColor($r('app.color.xq_exchange_form_field_background'))
          .border({ width: 1, color: !this.region ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .onClick(() => { this.region = ''; this.setMode('edit'); this.keyword = ''; }).id('currency-no-flag-choice')
      }
      ForEach(this.flags(), (flag: RegionFlag) => {
        GridItem() {
          Button({ type: ButtonType.Normal, stateEffect: false }) {
            Column({ space: 6 }) {
              Image(flag.flag).width(32).height(24).objectFit(ImageFit.Contain).draggable(false)
              Text(flag.region.toUpperCase()).fontSize('11fp').fontColor($r('app.color.xq_font_primary'))
            }.width('100%').height('100%').justifyContent(FlexAlign.Center)
          }.width('100%').height(72).backgroundColor($r('app.color.xq_exchange_currency_card_background'))
            .border({ width: 1, color: this.region === flag.region ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') }).borderRadius(12)
            .accessibilityText(flag.name).onClick(() => { this.region = flag.region; this.setMode('edit'); this.keyword = ''; })
        }.height(72)
      }, (flag: RegionFlag) => flag.region)
    }.columnsTemplate(gridColumnsTemplate(this.flagColumns)).columnsGap(8).rowsGap(8).width('100%').layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .clip(false).cachedCount(2, true).padding({ bottom: this.bottomInset })
      .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
      .onAreaChange((_old: Area, area: Area) => { const ui = this.getUIContext(); this.flagColumns = adaptiveColumns(Number(area.width),64,8,8,ui.fp2px(12)/ui.vp2px(12)); })
  }
  private sheetTitleBarContent(): TitleBarContentOptions {
    const menuItems: HdsNavigationMenuItemOptions[] = [];
    if (this.mode === 'list') {
      menuItems.push({
        content: {
          icon: $r('app.media.lucide_plus1'), label: $r('app.string.curr_18'),
          isEnabled: !this.working,
          action: (): void => { this.edit(undefined); }
        }
      });
    }
    menuItems.push({
      content: {
        icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
        action: (): void => { this.onClose(); }
      }
    });
    const content: TitleBarContentOptions = {
      title: { mainTitle: this.title() },
      menu: { value: menuItems },
      divider: { showType: DividerShowType.OFF }
    };
    if (this.mode === 'list' || this.mode === 'flags') {
      content.bottomBuilder = { builder: (): void => { this.sheetSearchBar(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW };
    }
    if (this.showBack()) {
      content.backIcon = {
        label: $r('app.string.curr_16'), isEnabled: !this.working,
        action: (): void => { this.setMode(this.mode === 'flags' ? 'edit' : 'list'); this.keyword = ''; this.error = ''; }
      };
    }
    return content;
  }
  build() {
    HdsNavigation() {
      Column({ space: 12 }) {
        if (this.error) { Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 }) }
        if (this.mode === 'list') { this.management() }
        else if (this.mode === 'flags') { this.flagPicker() }
        else { this.editor() }
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12, bottom: 0 })
        .justifyContent(FlexAlign.Start).alignItems(HorizontalAlign.Start)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: this.sheetTitleBarContent(),
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') }, backIconStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') }, backIconStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.listScroller, this.editorScroller, this.flagScroller])
  }
}
