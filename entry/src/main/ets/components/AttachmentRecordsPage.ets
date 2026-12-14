import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { AttachmentCloudService } from '../data/attachcloud/AttachmentCloudService';
import { AttachmentCloudRecord, UploadState } from '../data/attachcloud/AttachmentCloudStore';
import { Diag } from '../data/Diag';

/** Attachment upload status subpage: read-only list of cloud queue records keyed by content
 * hash, polled while visible so background pipeline progress shows up live. Records carry no
 * file names (content-addressed plaintext), so the hash prefix is the stable identity. */
@Component
export struct AttachmentRecordsPage {
  service: AttachmentCloudService | undefined = undefined;
  onClose: () => void = () => {};
  @State private records: AttachmentCloudRecord[] = [];
  @State private loaded: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  private poller: number = -1;

  aboutToAppear(): void {
    this.reload();
    this.poller = setInterval(() => { this.reload(); }, 2000);
  }

  aboutToDisappear(): void {
    if (this.poller >= 0) { clearInterval(this.poller); this.poller = -1; }
  }

  private reload(): void {
    if (this.service === undefined) { return; }
    this.service.document().then((doc) => {
      this.records = doc.records.slice().sort((a: AttachmentCloudRecord, b: AttachmentCloudRecord) => b.updatedMs - a.updatedMs);
      this.loaded = true;
    }).catch((error: Object) => { Diag.error('AttachmentRecordsPage.reload', error as Error); });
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

  private stateIcon(state: UploadState): Resource {
    switch (state) {
      case 'uploading': return $r('app.media.lucide_cloud_sync1');
      case 'uploaded': return $r('app.media.lucide_cloud_check1');
      case 'failed': return $r('app.media.lucide_cloud_alert1');
      default: return $r('app.media.lucide_cloud_upload1');
    }
  }

  private stateColor(state: UploadState): Resource {
    switch (state) {
      case 'uploading': return $r('app.color.xq_font_emphasize');
      case 'uploaded': return $r('app.color.xq_confirm');
      case 'failed': return $r('app.color.xq_warning');
      default: return $r('app.color.xq_icon_secondary');
    }
  }

  private stateLabel(state: UploadState): Resource {
    switch (state) {
      case 'uploading': return $r('app.string.acl_state_uploading');
      case 'uploaded': return $r('app.string.acl_state_uploaded');
      case 'failed': return $r('app.string.acl_state_failed');
      default: return $r('app.string.acl_state_pending');
    }
  }

  private sizeText(bytes: number): string {
    if (bytes < 1024) { return bytes.toString() + ' B'; }
    const kb = bytes / 1024;
    if (kb < 1024) { return (kb >= 100 ? Math.round(kb).toString() : kb.toFixed(1)) + ' KB'; }
    const mb = kb / 1024;
    return (mb >= 100 ? Math.round(mb).toString() : mb.toFixed(1)) + ' MB';
  }

  private timeText(ms: number): string {
    const date = new Date(ms);
    const pad = (value: number): string => value.toString().padStart(2, '0');
    return date.getFullYear() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate()) +
      ' ' + pad(date.getHours()) + ':' + pad(date.getMinutes());
  }

  /** Map known pipeline error codes to readable text; unknown codes stay visible for diagnosis. */
  private describeError(code: string): string {
    if (/^HUAWEI_ACCOUNT_REQUIRED|^HUAWEI_IDTOKEN|^BROKER_UNAUTHORIZED/.test(code)) {
      return I18nText.get($r('app.string.acl_err_hosted'));
    }
    if (/^BROKER_/.test(code)) { return I18nText.get($r('app.string.acl_err_generic')); }
    return code;
  }

  @Builder
  private recordRow(record: AttachmentCloudRecord) {
    Row({ space: 12 }) {
      Image(this.stateIcon(record.state)).width(22).height(22).flexShrink(0).draggable(false)
        .fillColor(this.stateColor(record.state))
      Column({ space: 3 }) {
        Text(record.hash.substring(0, 12)).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_primary')).maxLines(1)
        Text(this.sizeText(record.plainBytes) + ' · ' + this.timeText(record.updatedMs)).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).maxLines(1)
        if (record.state === 'failed' && record.lastError.length > 0) {
          Text(this.describeError(record.lastError)).fontSize('12fp').fontColor($r('app.color.xq_warning')).maxLines(2)
        }
      }.alignItems(HorizontalAlign.Start).layoutWeight(1)
      Text(this.stateLabel(record.state)).fontSize('12fp').fontColor(this.stateColor(record.state)).flexShrink(0)
    }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 12 })
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          if (this.records.length === 0) {
            Text(this.loaded ? $r('app.string.acl_records_empty') : '').fontSize('14fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%').textAlign(TextAlign.Center)
              .padding({ top: 48 })
          } else {
            Column() {
              ForEach(this.records, (record: AttachmentCloudRecord, index: number) => {
                if (index > 0) {
                  Row() {
                    Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
                  }.width('100%').padding({ left: 16, right: 16 })
                }
                this.recordRow(record)
              }, (record: AttachmentCloudRecord) => [record.hash, record.state, record.updatedMs, record.attempts,
                record.lastError, record.plainBytes, String(record.localRecycled)].join(':'))
            }.width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.id('acl-records-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.acl_records_title') }, divider: { showType: DividerShowType.OFF },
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
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM]).id('acl-records-page')
  }
}
