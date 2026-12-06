import { AttachmentCloudService } from '../data/attachcloud/AttachmentCloudService';
import { Diag } from '../data/Diag';

@Component
export struct LedgerImageThumbnail {
  @Prop localPath: string = '';
  @Prop sha256: string = '';
  @Prop edgeLength: number = 52;
  @Prop imageLabel: Resource = $r('app.string.idx_93');
  @State private cachedPath: string = '';
  @State private localFailed: boolean = false;
  @State private failed: boolean = false;
  private active: boolean = false;
  private visible: boolean = false;
  private resolving: boolean = false;

  aboutToAppear(): void { this.active = true; }
  aboutToDisappear(): void { this.active = false; this.visible = false; }

  private imageFailed(): void {
    if (this.cachedPath.length > 0) {
      this.failed = true;
      return;
    }
    this.localFailed = true;
    this.resolveIfVisible();
  }

  private async resolveIfVisible(): Promise<void> {
    if (!this.active || !this.visible || !this.localFailed || this.failed || this.resolving || this.cachedPath.length > 0) { return; }
    this.resolving = true;
    try {
      const context = this.getUIContext().getHostContext();
      if (context === undefined) { throw new Error('PREVIEW_CONTEXT'); }
      const service = new AttachmentCloudService(context);
      const resolved = await service.materialize(context, this.sha256, this.localPath);
      if (this.active) {
        if (resolved.path === this.localPath) { this.failed = true; }
        else { this.cachedPath = resolved.path; }
      }
    } catch (error) {
      Diag.error('LedgerImageThumbnail.resolveIfVisible', error as Error);
      if (this.active) { this.failed = true; }
    } finally { this.resolving = false; }
  }

  build() {
    Stack() {
      if (this.failed) {
        Image($r('app.media.lucide_image_off1')).width(20).height(20).draggable(false)
          .fillColor($r('app.color.xq_icon_tertiary'))
          .accessibilityText($r('app.string.detail_12'))
      } else if (this.localFailed && this.cachedPath.length === 0) {
        LoadingProgress().width(18).height(18).color($r('app.color.xq_brand'))
          .accessibilityText($r('app.string.attachment_cloud_downloading'))
      } else {
        Image('file://' + (this.cachedPath || this.localPath)).width(this.edgeLength).height(this.edgeLength)
          .draggable(false).objectFit(ImageFit.Cover).accessibilityText(this.imageLabel)
          .onError(() => { this.imageFailed(); })
      }
    }.width(this.edgeLength).height(this.edgeLength)
      .onVisibleAreaChange([0.0], (visible: boolean) => {
        this.visible = visible;
        if (visible) { this.resolveIfVisible(); }
      })
  }
}
