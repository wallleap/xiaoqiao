import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { MembershipStore } from '../data/membership/MembershipStore';

/**
 * Backup hub: entries only. Each row opens a dedicated subpage —
 * Huawei Cloud sync/backup, WebDAV backup or local backup/restore.
 */
@Component
export struct BackupRestorePage {
  onOpenHuaweiCloud: () => void = () => {};
  onOpenWebDav: () => void = () => {};
  onOpenLocalBackup: () => void = () => {};
  onClose: () => void = () => {};
  @State private member: boolean = false;
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    const host = this.getUIContext().getHostContext();
    if (host !== undefined) {
      try { MembershipStore.initialize(host); } catch (_) { /* Already initialised or unavailable. */ }
    }
    try { this.member = MembershipStore.isMember(); } catch (_) { this.member = false; }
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

  @Builder
  private vipPill() {
    Row() {
      Image($r('app.media.vip_wordmark')).width(18).height(8).objectFit(ImageFit.Contain).draggable(false)
        .fillColor(this.member ? '#FFD18F' : '#D6D9DF')
    }.height(16).padding({ left: 6, right: 6 }).borderRadius(8)
      .backgroundColor(this.member ? '#402716' : '#34383F')
      .flexShrink(0)
  }

  @Builder
  private entryCard(icon: Resource, title: Resource, detail: Resource, entryId: string, vip: boolean, action: () => void) {
    Row({ space: 12 }) {
      Stack() {
        Image(icon).width(26).height(26).draggable(false)
          .fillColor($r('app.color.xq_font_emphasize'))
      }.width(48).height(48).borderRadius(14).flexShrink(0)
        .backgroundColor($r('app.color.xq_comp_emphasize_tertiary'))
      Column({ space: 4 }) {
        Row({ space: 6 }) {
          Text(title).fontSize('16fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
          if (vip) {
            this.vipPill()
          }
        }.alignItems(VerticalAlign.Center)
        Text(detail).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Image($r('app.media.lucide_chevron_right1')).width(20).height(20).flexShrink(0).draggable(false)
        .fillColor($r('app.color.xq_icon_tertiary'))
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .accessibilityText(title)
      .id(entryId)
      .onClick(() => { action(); })
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          this.entryCard($r('app.media.lucide_cloud_upload1'), $r('app.string.backup_entry_cloud'), $r('app.string.backup_entry_cloud_desc'),
            'backup-entry-cloud', true, () => { this.onOpenHuaweiCloud(); })
          this.entryCard($r('app.media.lucide_database_backup1'), $r('app.string.webdav_7'), $r('app.string.backup_entry_webdav_desc'),
            'backup-entry-webdav', false, () => { this.onOpenWebDav(); })
          this.entryCard($r('app.media.lucide_archive_restore1'), $r('app.string.backup_19'), $r('app.string.backup_entry_local_desc'),
            'backup-entry-local', false, () => { this.onOpenLocalBackup(); })
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.id('backup-restore-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.backup_29') }, divider: { showType: DividerShowType.OFF },
          backIcon: { action: () => { this.onClose(); } } },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM]).id('backup-restore-page')
  }
}
