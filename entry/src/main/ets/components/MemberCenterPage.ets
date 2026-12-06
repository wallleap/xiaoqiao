import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
import { MembershipStore } from '../data/membership/MembershipStore';

interface BenefitSpec {
  icon: Resource;
  title: string;
  detail: string;
}

@Component
export struct MemberCenterPage {
  onClose: () => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  onOpenHuaweiCloud: () => void = () => {};
  @State private member: boolean = false;
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    try {
      const host = this.getUIContext().getHostContext();
      if (host !== undefined) { MembershipStore.initialize(host); }
    } catch (error) { Diag.error('MemberCenterPage.initialize', error); }
    this.member = MembershipStore.isMember();
    this.onRegisterBack((): boolean => { this.onClose(); return true; });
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

  private memberBenefits(): BenefitSpec[] {
    return [
      { icon: $r('app.media.lucide_cloud_upload1'), title: I18nText.get($r('app.string.member_benefit_cloud_sync_title')),
        detail: I18nText.get($r('app.string.member_benefit_cloud_sync_desc')) },
      { icon: $r('app.media.lucide_file_image1'), title: I18nText.get($r('app.string.member_benefit_cloud_attachments_title')),
        detail: I18nText.get($r('app.string.member_benefit_cloud_attachments_desc')) }
    ];
  }

  private baseBenefits(): BenefitSpec[] {
    return [
      { icon: $r('app.media.lucide_circle_check1'), title: I18nText.get($r('app.string.member_base_entries_title')),
        detail: I18nText.get($r('app.string.member_base_entries_desc')) },
      { icon: $r('app.media.lucide_circle_check1'), title: I18nText.get($r('app.string.member_base_planning_title')),
        detail: I18nText.get($r('app.string.member_base_planning_desc')) },
      { icon: $r('app.media.lucide_circle_check1'), title: I18nText.get($r('app.string.member_base_tools_title')),
        detail: I18nText.get($r('app.string.member_base_tools_desc')) },
      { icon: $r('app.media.lucide_circle_check1'), title: I18nText.get($r('app.string.member_base_local_backup_title')),
        detail: I18nText.get($r('app.string.member_base_local_backup_desc')) }
    ];
  }

  private activate(): void {
    try {
      MembershipStore.activate();
      this.member = true;
    } catch (error) { Diag.error('MemberCenterPage.activate', error); }
  }

  private deactivate(): void {
    try {
      MembershipStore.deactivate();
      this.member = false;
    } catch (error) { Diag.error('MemberCenterPage.deactivate', error); }
  }

  @Builder
  private headerCard() {
    Column({ space: 8 }) {
      Row({ space: 6 }) {
        Image($r('app.media.vip_wordmark')).width(30).height(13.4).objectFit(ImageFit.Contain).draggable(false)
          .fillColor(this.member ? '#FFD18F' : '#D6D9DF')
        Text($r('app.string.member_brand')).fontSize('15fp').fontWeight(FontWeight.Medium)
          .fontColor(this.member ? '#FFD18F' : '#D6D9DF')
      }.width('100%')
      Text(this.member ? $r('app.string.member_status_active') : $r('app.string.member_status_inactive')).fontSize('12fp')
        .fontColor(this.member ? '#B3FFD18F' : '#99D6D9DF').width('100%')
      if (!this.member) {
        Button($r('app.string.member_cta_activate')).width('100%').height(44).margin({ top: 16 })
          .fontSize('14fp').fontWeight(FontWeight.Medium).type(ButtonType.Capsule)
          .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
          .onClick(() => { this.activate(); })
      }
    }.width('100%').padding(16).borderRadius(16)
      .linearGradient({ angle: 135, colors: this.member ?
        [['#402716', 0.0], ['#2E1D0F', 1.0]] :
        [['#34383F', 0.0], ['#23262C', 1.0]] })
  }

  @Builder
  private benefitRow(spec: BenefitSpec) {
    Row({ space: 12 }) {
      Image(spec.icon).width(20).height(20).flexShrink(0).draggable(false)
        .fillColor($r('app.color.xq_font_emphasize'))
      Column({ space: 2 }) {
        Text(spec.title).fontSize('15fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
        Text(spec.detail).fontSize('11fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
    }.width('100%').padding({ left: 16, right: 16, top: 8, bottom: 8 }).constraintSize({ minHeight: 56 })
  }

  @Builder
  private benefitCard(title: Resource, rows: BenefitSpec[]) {
    Column() {
      Text(title).fontSize('18fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
        .width('100%').padding({ left: 8, right: 8 })
      Column() {
        ForEach(rows, (spec: BenefitSpec, index: number) => {
          this.benefitRow(spec)
          if (index < rows.length - 1) {
            Divider().color($r('app.color.xq_app_surface_page')).margin({ left: 16, right: 16 })
          }
        }, (spec: BenefitSpec, index: number) => `${index}-${spec.title}`)
      }.width('100%').margin({ top: 8 }).borderRadius(16).clip(true)
        .backgroundColor($r('app.color.xq_app_surface_card'))
    }.width('100%').alignItems(HorizontalAlign.Start)
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 24 }) {
          this.headerCard()
          this.benefitCard($r('app.string.member_section_benefits'), this.memberBenefits())
          this.benefitCard($r('app.string.member_section_base'), this.baseBenefits())
          if (this.member) {
            Button($r('app.string.member_cta_deactivate')).width('100%').height(44)
              .fontSize('14fp').type(ButtonType.Capsule)
              .fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_card'))
              .onClick(() => { this.deactivate(); })
          }
          Text($r('app.string.member_footer_note')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_tertiary')).width('100%').padding({ left: 8, right: 8 })
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring)
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true, content: { title: { mainTitle: $r('app.string.my_member_center') }, divider: { showType: DividerShowType.OFF },
        backIcon: { action: () => { this.onClose(); } } }, style: {
        originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
        scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
        systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
        scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }
}
