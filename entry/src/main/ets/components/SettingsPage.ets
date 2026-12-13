import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { Diag } from '../data/Diag';
import { clearLocalAppData, clearPreviewCache } from '../data/settings/LocalAppData';
import { TransactionColorsPage } from './TransactionColorsPage';
import { AttachmentCloudPage } from './AttachmentCloudPage';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { AppearanceMode, AppearanceSettings } from '../data/settings/AppearanceSettings';
import { AppLanguageMode, LanguageSettings } from '../data/settings/LanguageSettings';
import { WeekStartSettings } from '../data/settings/WeekStartSettings';
import { InstallmentBudgetSettings } from '../data/settings/InstallmentBudgetSettings';
import { MembershipStore } from '../data/membership/MembershipStore';
import { ApiInfo } from '../utils/ApiInfo';

@Component
export struct SettingsPage {
  workspace: LedgerWorkspace | undefined = undefined;
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private showColors: boolean = false;
  @State private colorSaving: boolean = false;
  @State private showAttachmentCloud: boolean = false;
  @State private storageBusy: boolean = false;
  @State private member: boolean = false;
  private readonly memberChanged: () => void = () => {
    try { this.member = MembershipStore.isMember(); } catch (_) { this.member = false; }
    MembershipStore.onChange(this.memberChanged);
  };
  private navigateBack(): boolean {
    if (this.storageBusy) { return true; }
    if (this.showAttachmentCloud) { this.showAttachmentCloud = false; return true; }
    if (!this.showColors) { return false; }
    if (!this.colorSaving) { this.showColors = false; }
    return true;
  }
  onClose: () => void = () => {};
  onOpenLocalBackup: () => void = () => {};
  menuMaterial: SystemUiMaterial | undefined = undefined;
  @State private appearance: AppearanceMode = AppearanceMode.SYSTEM;
  @State private language: AppLanguageMode = AppLanguageMode.SYSTEM;
  @State private weekStart: number = 1;
  @State private installmentBudgetByPeriod: boolean = false;
  onWeekStartChanged: (day: number) => void = () => {};
  onInstallmentBudgetChanged: () => void = () => {};
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.onRegisterBack((): boolean => this.navigateBack());
    const host = this.getUIContext().getHostContext();
    if (host !== undefined) {
      AppearanceSettings.initialize(host);
      LanguageSettings.initialize(host);
      WeekStartSettings.initialize(host);
      InstallmentBudgetSettings.initialize(host);
      try { MembershipStore.initialize(host); } catch (_) { /* Already initialised or unavailable. */ }
    }
    try { this.member = MembershipStore.isMember(); } catch (_) { this.member = false; }
    this.appearance = AppearanceSettings.mode();
    this.language = LanguageSettings.mode();
    this.weekStart = WeekStartSettings.day();
    this.installmentBudgetByPeriod = InstallmentBudgetSettings.enabled();
  }

  private weekStartLabel(): Resource {
    switch (this.weekStart) {
      case 2: return $r('app.string.settings_week_tuesday');
      case 3: return $r('app.string.settings_week_wednesday');
      case 4: return $r('app.string.settings_week_thursday');
      case 5: return $r('app.string.settings_week_friday');
      case 6: return $r('app.string.settings_week_saturday');
      case 7: return $r('app.string.settings_week_sunday');
      default: return $r('app.string.settings_week_monday');
    }
  }

  private selectWeekStart(day: number): void {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return; }
    WeekStartSettings.apply(host, day);
    this.weekStart = day;
    this.onWeekStartChanged(day);
  }

  private setInstallmentBudgetByPeriod(enabled: boolean): void {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return; }
    InstallmentBudgetSettings.apply(host, enabled);
    this.installmentBudgetByPeriod = enabled;
    this.onInstallmentBudgetChanged();
  }

  aboutToDisappear(): void {
    this.onRegisterBack((): boolean => false);
    MembershipStore.offChange(this.memberChanged);
  }

  private selectAppearance(mode: AppearanceMode): void {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return; }
    AppearanceSettings.apply(host, mode);
    this.appearance = mode;
  }

  private appearanceLabel(): Resource {
    return this.appearance === AppearanceMode.LIGHT ? $r('app.string.settings_appearance_light')
      : this.appearance === AppearanceMode.DARK ? $r('app.string.settings_appearance_dark')
        : $r('app.string.settings_follow_system');
  }

  private languageLabel(): Resource {
    return this.language === AppLanguageMode.CHINESE ? $r('app.string.settings_language_chinese')
      : this.language === AppLanguageMode.ENGLISH ? $r('app.string.settings_language_english')
        : this.language === AppLanguageMode.TRADITIONAL ? $r('app.string.settings_language_traditional')
          : this.language === AppLanguageMode.HONGKONG ? $r('app.string.settings_language_hongkong')
            : this.language === AppLanguageMode.JAPANESE ? $r('app.string.settings_language_japanese')
              : this.language === AppLanguageMode.KOREAN ? $r('app.string.settings_language_korean')
                : $r('app.string.settings_follow_system');
  }

  private selectLanguage(mode: AppLanguageMode): void {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return; }
    LanguageSettings.apply(host, mode);
    this.language = mode;
  }

  private resString(res: Resource): string {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return ''; }
    try { return host.resourceManager.getStringSync(res.id); } catch (_) { return ''; }
  }

  private appearanceMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.BottomRight, borderRadius: 20 };
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.menuMaterial !== undefined) { applyPopupMaterial(options, this.menuMaterial); }
    }
    return options;
  }

  @Builder
  private appearanceMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.settings_follow_system') })
        .contentFontColor(this.appearance === AppearanceMode.SYSTEM ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectAppearance(AppearanceMode.SYSTEM); })
      MenuItem({ content: $r('app.string.settings_appearance_light') })
        .contentFontColor(this.appearance === AppearanceMode.LIGHT ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectAppearance(AppearanceMode.LIGHT); })
      MenuItem({ content: $r('app.string.settings_appearance_dark') })
        .contentFontColor(this.appearance === AppearanceMode.DARK ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectAppearance(AppearanceMode.DARK); })
    }.width(224)
  }

  @Builder
  private languageMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.settings_follow_system') })
        .contentFontColor(this.language === AppLanguageMode.SYSTEM ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectLanguage(AppLanguageMode.SYSTEM); })
      MenuItem({ content: $r('app.string.settings_language_chinese') })
        .contentFontColor(this.language === AppLanguageMode.CHINESE ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectLanguage(AppLanguageMode.CHINESE); })
      MenuItem({ content: $r('app.string.settings_language_traditional') })
        .contentFontColor(this.language === AppLanguageMode.TRADITIONAL ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectLanguage(AppLanguageMode.TRADITIONAL); })
      MenuItem({ content: $r('app.string.settings_language_hongkong') })
        .contentFontColor(this.language === AppLanguageMode.HONGKONG ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectLanguage(AppLanguageMode.HONGKONG); })
      MenuItem({ content: $r('app.string.settings_language_english') })
        .contentFontColor(this.language === AppLanguageMode.ENGLISH ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectLanguage(AppLanguageMode.ENGLISH); })
      MenuItem({ content: $r('app.string.settings_language_japanese') })
        .contentFontColor(this.language === AppLanguageMode.JAPANESE ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectLanguage(AppLanguageMode.JAPANESE); })
      MenuItem({ content: $r('app.string.settings_language_korean') })
        .contentFontColor(this.language === AppLanguageMode.KOREAN ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectLanguage(AppLanguageMode.KOREAN); })
    }.width(224)
  }

  @Builder
  private weekStartMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.settings_week_monday') })
        .contentFontColor(this.weekStart === 1 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectWeekStart(1); })
      MenuItem({ content: $r('app.string.settings_week_tuesday') })
        .contentFontColor(this.weekStart === 2 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectWeekStart(2); })
      MenuItem({ content: $r('app.string.settings_week_wednesday') })
        .contentFontColor(this.weekStart === 3 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectWeekStart(3); })
      MenuItem({ content: $r('app.string.settings_week_thursday') })
        .contentFontColor(this.weekStart === 4 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectWeekStart(4); })
      MenuItem({ content: $r('app.string.settings_week_friday') })
        .contentFontColor(this.weekStart === 5 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectWeekStart(5); })
      MenuItem({ content: $r('app.string.settings_week_saturday') })
        .contentFontColor(this.weekStart === 6 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectWeekStart(6); })
      MenuItem({ content: $r('app.string.settings_week_sunday') })
        .contentFontColor(this.weekStart === 7 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectWeekStart(7); })
    }.width(224)
  }

  @Builder
  private periodSection() {
    Column({ space: 8 }) {
      Text($r('app.string.settings_section_period')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        .width('100%').padding({ left: 8, right: 8 })
      Column() {
        Button({ type: ButtonType.Normal }) {
          Stack() {
            this.cellFeedbackEdge()
            Row() {
              Text($r('app.string.settings_week_start')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Row({ space: 4 }) {
                Text(this.weekStartLabel()).fontSize('13fp').fontColor($r('app.color.xq_font_emphasize'))
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Image($r('app.media.lucide_chevron_down1')).width(12).height(12).draggable(false)
                  .fillColor($r('app.color.xq_icon_secondary')).flexShrink(0)
              }.flexShrink(0)
            }.width('100%').height('100%').padding({ left: 16, right: 16 })
          }.width('100%').height('100%')
        }.width('100%').height(52).padding(0).borderRadius(20).clip(true)
          .fontColor($r('app.color.xq_font_primary')).backgroundColor(Color.Transparent)
          .id('settings-week-start')
          .accessibilityText($r('app.string.settings_week_start'))
          .bindMenu(this.weekStartMenu, this.appearanceMenuOptions())
        Row() {
          Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
        }.width('100%').padding({ left: 16, right: 16 })
        Row({ space: 12 }) {
          Column({ space: 3 }) {
            Text($r('app.string.settings_installment_budget_by_period')).fontSize('14fp')
              .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Text($r('app.string.settings_installment_budget_by_period_desc')).fontSize('11fp').lineHeight('15fp')
              .fontColor($r('app.color.xq_font_secondary'))
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
          Toggle({ type: ToggleType.Switch, isOn: this.installmentBudgetByPeriod })
            .selectedColor($r('app.color.xq_brand')).id('settings-installment-budget-by-period')
            .onChange((enabled: boolean) => { this.setInstallmentBudgetByPeriod(enabled); })
        }.width('100%').padding({ left: 16, right: 16, top: 10, bottom: 10 }).constraintSize({ minHeight: 64 })
          .alignItems(VerticalAlign.Center)
      }.width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
    }.width('100%')
  }

  @Builder
  private cellFeedbackEdge() {
    Row()
      .width('100%').height('100%').borderRadius(20)
      .border({ width: 4, color: $r('app.color.xq_app_surface_card') })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  @Builder
  private languageSection() {
    Column({ space: 8 }) {
      Text($r('app.string.settings_section_language')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        .width('100%').padding({ left: 8, right: 8 })
      Column() {
        Button({ type: ButtonType.Normal }) {
          Stack() {
            this.cellFeedbackEdge()
            Row() {
              Text($r('app.string.settings_app_language')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Row({ space: 4 }) {
                Text(this.languageLabel()).fontSize('13fp').fontColor($r('app.color.xq_font_emphasize'))
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Image($r('app.media.lucide_chevron_down1')).width(12).height(12).draggable(false)
                  .fillColor($r('app.color.xq_icon_secondary')).flexShrink(0)
              }.flexShrink(0)
            }.width('100%').height('100%').padding({ left: 16, right: 16 })
          }.width('100%').height('100%')
        }.width('100%').height(52).padding(0).borderRadius(20).clip(true)
          .fontColor($r('app.color.xq_font_primary')).backgroundColor(Color.Transparent)
          .id('settings-app-language')
          .accessibilityText($r('app.string.settings_app_language_acc', this.resString(this.languageLabel())))
          .bindMenu(this.languageMenu, this.appearanceMenuOptions())
      }.width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
    }.width('100%')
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

  private async clearCache(): Promise<void> {
    if (this.storageBusy) { return; }
    this.storageBusy = true;
    const ui = this.getUIContext();
    try {
      const context = ui.getHostContext();
      if (context === undefined) { throw new Error('SETTINGS_CONTEXT'); }
      await clearPreviewCache(context);
      ui.getPromptAction().showToast({ message: $r('app.string.settings_cache_cleared') });
    } catch (error) {
      Diag.error('SettingsPage.clearCache', error as Error);
      ui.getPromptAction().showToast({ message: $r('app.string.settings_cache_clear_failed') });
    } finally { this.storageBusy = false; }
  }

  private async requestClearAppData(): Promise<void> {
    if (this.storageBusy) { return; }
    this.storageBusy = true;
    const ui = this.getUIContext();
    const prompt = ui.getPromptAction();
    try {
      const choice = await prompt.showDialog({
        title: $r('app.string.settings_clear_app_data'),
        message: $r('app.string.settings_clear_app_scope'),
        buttons: [
          { text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') },
          { text: $r('app.string.settings_back_up_first'), color: $r('app.color.xq_font_emphasize') },
          { text: $r('app.string.settings_clear_continue'), color: $r('app.color.xq_warning') }
        ]
      });
      if (choice.index === 1) { this.onOpenLocalBackup(); return; }
      if (choice.index !== 2) { return; }

      const confirmed = await prompt.showDialog({
        title: $r('app.string.settings_clear_app_data'),
        message: $r('app.string.settings_clear_confirm_message'),
        buttons: [
          { text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') },
          { text: $r('app.string.settings_clear_now'), color: $r('app.color.xq_warning') }
        ]
      });
      if (confirmed.index !== 1) { return; }
    } catch (error) {
      Diag.error('SettingsPage.requestClearAppData', error as Error);
      return;
    } finally { this.storageBusy = false; }
    await this.clearAppData();
  }

  private async clearAppData(): Promise<void> {
    this.storageBusy = true;
    const ui = this.getUIContext();
    try {
      const context = ui.getHostContext();
      if (context === undefined) { throw new Error('SETTINGS_CONTEXT'); }
      await clearLocalAppData(context);
    } catch (error) {
      Diag.error('SettingsPage.clearAppData', error as Error);
      ui.getPromptAction().showToast({ message: $r('app.string.settings_clear_app_failed') });
    } finally { this.storageBusy = false; }
  }

  @Builder
  private storageAction(label: Resource, id: string, danger: boolean, enabled: boolean, vip: boolean, action: () => void) {
    Button({ type: ButtonType.Normal }) {
      Stack() {
        this.cellFeedbackEdge()
        Row({ space: 12 }) {
          Text(label).fontSize('14fp').fontColor(danger ? $r('app.color.xq_warning') : $r('app.color.xq_font_primary'))
            .layoutWeight(1)
          if (vip) {
            Row() {
              Image($r('app.media.vip_wordmark')).width(18).height(8).objectFit(ImageFit.Contain).draggable(false)
                .fillColor(this.member ? '#FFD18F' : '#D6D9DF')
            }.height(16).padding({ left: 6, right: 6 }).borderRadius(8).flexShrink(0)
              .backgroundColor(this.member ? '#402716' : '#34383F')
          }
          Image($r('app.media.lucide_chevron_right1')).width(16).height(16)
            .fillColor($r('app.color.xq_icon_secondary')).draggable(false).flexShrink(0)
        }.width('100%').height('100%').padding({ left: 16, right: 16 })
      }.width('100%').height('100%')
    }.width('100%').height(52).padding(0).borderRadius(20).clip(true)
      .fontColor(danger ? $r('app.color.xq_warning') : $r('app.color.xq_font_primary')).backgroundColor(Color.Transparent)
      .enabled(enabled && !this.storageBusy).onClick(() => { action(); }).id(id)
  }

  @Builder
  private storageDivider() {
    Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle')).margin({ left: 16, right: 16 })
  }

  @Builder
  private storageSection() {
    Column({ space: 8 }) {
      Text($r('app.string.settings_section_storage')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        .width('100%').padding({ left: 8, right: 8 })
      Column() {
        this.storageAction($r('app.string.settings_attach_cloud'), 'settings-attachment-cloud', false,
          this.workspace !== undefined, true, () => { this.showAttachmentCloud = true; })
        this.storageDivider()
        this.storageAction($r('app.string.settings_clear_cache'), 'settings-clear-cache', false, true, false,
          () => { this.clearCache(); })
        this.storageDivider()
        this.storageAction($r('app.string.settings_clear_app_data'), 'settings-clear-app-data', true, true, false,
          () => { this.requestClearAppData(); })
      }.width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
    }.width('100%')
  }

  @Builder
  private appearanceSection() {
    Column({ space: 8 }) {
      Text($r('app.string.settings_section_appearance')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        .width('100%').padding({ left: 8, right: 8 })
      Column() {
        Button({ type: ButtonType.Normal }) {
          Stack() {
            this.cellFeedbackEdge()
            Row() {
              Text($r('app.string.settings_dark_mode')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              Row({ space: 4 }) {
                Text(this.appearanceLabel()).fontSize('13fp').fontColor($r('app.color.xq_font_emphasize'))
                  .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                Image($r('app.media.lucide_chevron_down1')).width(12).height(12).draggable(false)
                  .fillColor($r('app.color.xq_icon_secondary')).flexShrink(0)
              }.flexShrink(0)
            }.width('100%').height('100%').padding({ left: 16, right: 16 })
          }.width('100%').height('100%')
        }.width('100%').height(52).padding(0).borderRadius(20).clip(true)
          .fontColor($r('app.color.xq_font_primary')).backgroundColor(Color.Transparent)
          .id('settings-appearance-mode')
          .accessibilityText($r('app.string.settings_dark_mode_acc', this.resString(this.appearanceLabel())))
          .bindMenu(this.appearanceMenu, this.appearanceMenuOptions())
        Row() {
          Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
        }.width('100%').padding({ left: 16, right: 16 })
        Button({ type: ButtonType.Normal }) {
          Stack() {
            this.cellFeedbackEdge()
            Row({ space: 12 }) {
              Text($r('app.string.settings_transaction_colors')).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
              Image($r('app.media.lucide_chevron_right1')).width(16).height(16).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
            }.width('100%').padding({ left: 16, right: 16 })
          }.width('100%').height('100%')
        }.width('100%').height(52).padding(0).borderRadius(20).clip(true)
          .fontColor($r('app.color.xq_font_primary')).backgroundColor(Color.Transparent)
          .enabled(this.workspace !== undefined).onClick(() => { this.showColors = true; }).id('settings-transaction-colors')
      }.width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
    }.width('100%')
  }

  @Builder
  private settingsContent() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          this.appearanceSection()
          this.periodSection()
          this.languageSection()
          this.storageSection()
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.id('settings-page-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.settings_title') }, divider: { showType: DividerShowType.OFF },
          backIcon: { action: () => { if (!this.navigateBack()) { this.onClose(); } } } },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM]).id('settings-page')
  }
  build() {
    Stack() {
      Column() { this.settingsContent() }.width('100%').height('100%')
        .visibility(this.showColors || this.showAttachmentCloud ? Visibility.Hidden : Visibility.Visible)
        .translate({ x: this.showColors || this.showAttachmentCloud ? '-25%' : '0%' })
        .animation({ duration: 250, curve: Curve.EaseInOut })
      if (this.showColors) {
        Column() {
          TransactionColorsPage({ workspace: this.workspace, onSaving: (saving: boolean) => { this.colorSaving = saving; },
            onClose: () => { if (!this.colorSaving) { this.showColors = false; } } })
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: 250, curve: Curve.EaseInOut }))
      }
      if (this.showAttachmentCloud) {
        Column() {
          AttachmentCloudPage({ workspace: this.workspace, menuMaterial: this.menuMaterial,
            onClose: () => { this.showAttachmentCloud = false; } })
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: 250, curve: Curve.EaseInOut }))
      }
    }.width('100%').height('100%')
  }

}
