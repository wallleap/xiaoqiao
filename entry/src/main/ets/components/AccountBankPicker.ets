import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, BottomBuilderShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { BANK_ACCOUNT_STYLES, BankAccountStyle } from '../domain/model/BankAccountStyles';
import { ACCOUNT_STYLES, AccountStyle } from '../domain/model/AccountProfile';
import { AccountAvatar } from './AccountAvatar';
import { I18nText } from '../utils/I18nText';
import { SearchField } from './FormFieldContainer';

/** Native alphabet index + grouped list, following ArkUI's list navigation API. */
@Component
export struct AccountBankPicker {
  onBack: () => void = () => {};
  statusBarContentColor: string = '#E5000000';
  onSelectBank: (key: string) => void = () => {};
  @Prop accountKind: string = 'asset';
  scroller: Scroller = new Scroller();
  @Link @Watch('resetIndex') query: string;
  @State private selectedLetter: number = 0;
  @State private hostTop: number = 0;
  @State private hostHeight: number = 0;
  @State private searchBottom: number = 0;
  @State private bottomInset: number = 0;

  private resetIndex(): void {
    this.selectedLetter = 0;
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  private indexStart(): number { return Math.max(0, this.searchBottom - this.hostTop) + 8; }

  private indexAvailableHeight(): number {
    return Math.max(0, this.hostHeight - this.indexStart() - this.bottomInset - 8);
  }

  private indexHeight(): number {
    return Math.min(this.indexAvailableHeight(), this.letters().length * 16 + 16);
  }

  private async measureBottomInset(): Promise<void> {
    try {
      const ui = this.getUIContext();
      const mainWindow = await window.getLastWindow(ui.getHostContext() as common.UIAbilityContext);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.bottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (_) { /* The list and index retain their base clearance. */ }
  }

  private titleScrollEffect(): ScrollEffectType {
    return ImmersiveUtil.materialType() === hdsMaterial.MaterialType.NONE ?
      ScrollEffectType.GRADIENT_BLUR : ScrollEffectType.IMMERSIVE_GRADIENT_BLUR;
  }

  private commonLetter(): string { return I18nText.get($r('app.string.bankpick_8')); }
  private commonBanks(): BankAccountStyle[] {
    const names: string[] = [I18nText.get($r('app.string.bankpick_1')), I18nText.get($r('app.string.bankpick_2')), I18nText.get($r('app.string.bankpick_3')), I18nText.get($r('app.string.bankpick_4')), I18nText.get($r('app.string.bankpick_5')), I18nText.get($r('app.string.bankpick_6')), I18nText.get($r('app.string.bankpick_7'))];
    const result: BankAccountStyle[] = [];
    for (const name of names) {
      const bank = BANK_ACCOUNT_STYLES.find((item: BankAccountStyle) => item.name === name && item.variant === 'monochrome' && !item.historical);
      if (bank !== undefined) { result.push(bank); }
    }
    return result;
  }
  private banks(): BankAccountStyle[] {
    const query = this.query.trim().toLowerCase();
    return BANK_ACCOUNT_STYLES.filter((item: BankAccountStyle) => item.variant === 'monochrome' && !item.historical &&
      (!query || (item.name + ' ' + (item.searchText || '')).toLowerCase().includes(query)));
  }
  private letters(): string[] {
    const letters: string[] = [];
    for (const item of this.banks()) {
      const letter = item.indexLetter || '#';
      if (!letters.includes(letter)) { letters.push(letter); }
    }
    return this.query.trim().length === 0 ? [I18nText.get($r('app.string.bankpick_8'))].concat(letters.sort()) : letters.sort();
  }
  private group(letter: string): BankAccountStyle[] {
    if (letter === this.commonLetter()) { return this.commonBanks(); }
    return this.banks().filter((item: BankAccountStyle) => item.indexLetter === letter);
  }
  private select(key: string): void {
    try { this.getUIContext().getFocusController().clearFocus(); } catch (_) {}
    this.onSelectBank(key);
  }
  @Builder
  private groupTitle(letter: string) {
    Text(letter).fontSize('13fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_secondary'))
      .width('100%').padding({ left: 12, top: 12, bottom: 8 })
  }
  private otherBankStyle(): AccountStyle | undefined {
    const key = this.accountKind === 'liability' ? 'credit_card' : 'bank_card';
    return ACCOUNT_STYLES.find((item: AccountStyle) => item.key === key);
  }
  @Builder
  private otherBankRow() {
    Row({ space: 12 }) {
      AccountAvatar({ iconKey: this.otherBankStyle()?.key || 'bank_card',
        brandColor: this.otherBankStyle()?.color || '#5378B8', diameter: 36 })
      Text($r('app.string.bankpick_9')).fontSize('15fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
    }.width('100%').padding(12)
      .onClick(() => { this.select('other_bank'); })
  }
  @Builder
  private bankSearch() {
    Row() {
      SearchField({ value: this.query, placeholder: I18nText.get($r('app.string.bankpick_10')), variant: 'page',
        onChange: (value: string) => { this.query = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
      .id('account-bank-search-bar')
      .onAreaChange((_old: Area, area: Area) => {
        this.searchBottom = Number(area.globalPosition.y) + Number(area.height);
      })
  }

  @Builder
  private bankIndex() {
    if (this.letters().length > 0 && this.searchBottom > this.hostTop && this.indexHeight() >= 32) {
      Column() {
        AlphabetIndexer({ arrayValue: this.letters(), selected: this.selectedLetter })
          .selected(this.selectedLetter).itemSize(16).font({ size: '10fp' }).autoCollapse(true)
          .color($r('app.color.xq_font_secondary')).selectedColor($r('app.color.xq_font_on_primary'))
          .selectedBackgroundColor($r('app.color.xq_brand'))
          .width(24).height('100%').id('account-bank-index')
          .onSelect((index: number) => {
            this.selectedLetter = index;
            this.scroller.scrollToIndex(index, false, ScrollAlign.START);
          })
      }.width(28).height(this.indexHeight())
        .margin({ top: this.indexStart() + (this.indexAvailableHeight() - this.indexHeight()) / 2, right: 4 })
        .alignItems(HorizontalAlign.Center).zIndex(2)
    }
  }
  build() {
    // Render the index as a real sibling, not a custom overlay on a native
    // navigation/list node. Only this narrow column intercepts index touches.
    Stack({ alignContent: Alignment.TopEnd }) {
      HdsNavigation() {
        // Bind the direct List to HDS; intermediate full-height rows/columns
        // prevent the list from extending beneath the immersive title area.
        List({ scroller: this.scroller }) {
          if (this.banks().length === 0) {
            ListItem() {
              Column() {
                Text($r('app.string.bankpick_11')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).padding(24)
                this.otherBankRow()
              }.width('100%')
            }
          } else {
            ForEach(this.letters(), (letter: string) => {
              ListItemGroup({ header: this.groupTitle(letter) }) {
                ForEach(this.group(letter), (bank: BankAccountStyle, index: number) => {
                  ListItem() {
                    Column() {
                      Row({ space: 12 }) {
                        AccountAvatar({ iconKey: bank.preferredVariant === 'color' ? bank.key + '_color' : bank.key,
                          iconVariant: bank.preferredVariant || 'monochrome', brandColor: bank.color, diameter: 36 })
                        Text(bank.name).fontSize('15fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(2)
                      }.width('100%').padding(12).onClick(() => { this.select(bank.key); })
                      if (letter === this.commonLetter() || index < this.group(letter).length - 1) {
                        Divider().color($r('app.color.xq_app_divider_subtle')).strokeWidth(0.5).margin({ left: 60 })
                      }
                    }.width('100%')
                  }
                }, (bank: BankAccountStyle) => bank.key)
                if (letter === this.commonLetter()) {
                  ListItem() { this.otherBankRow() }
                }
              }
            }, (letter: string) => letter)
          }
        }.width('100%').height(LayoutPolicy.matchParent).padding({ left: 16, right: 36 })
          .contentEndOffset(16 + this.bottomInset).clip(false).cachedCount(2)
          .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .onScrollIndex((first: number) => {
            if (first >= 0 && first < this.letters().length) { this.selectedLetter = first; }
          })
      }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
        .hideToolBar(true)
        .titleBar({ avoidLayoutSafeArea: true, enableComponentSafeArea: true,
          content: { title: { mainTitle: $r('app.string.bankpick_12') },
            bottomBuilder: { builder: (): void => { this.bankSearch(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW },
            divider: { showType: DividerShowType.OFF }, backIcon: { action: () => { this.onBack(); } } },
          style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
            scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
              backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
            systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
            scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: this.titleScrollEffect() } } })
        .bindToScrollable([this.scroller])
        .systemBarStyle({ statusBarContentColor: this.statusBarContentColor }, { statusBarContentColor: this.statusBarContentColor })
        .width('100%').height(LayoutPolicy.matchParent).backgroundColor($r('app.color.xq_app_surface_page'))
        .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.BOTTOM])
      this.bankIndex()
    }.width('100%').height(LayoutPolicy.matchParent).backgroundColor($r('app.color.xq_app_surface_page'))
      // ArkUI needs matchParent for ignoring the safe area to expand the measured height.
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .onAreaChange((_old: Area, area: Area) => {
        this.hostTop = Number(area.globalPosition.y);
        this.hostHeight = Number(area.height);
        this.measureBottomInset();
      })
      .id('account-bank-picker')
  }
}
