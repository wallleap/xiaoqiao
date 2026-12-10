import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';

/** Floating batch-selection action bar. Data resolution stays in the host page. */
@Component
export struct TagBatchBar {
  @Prop countText: string = '';
  @Prop allSelected: boolean = false;
  @Prop busy: boolean = false;
  @Prop actionEnabled: boolean = false;
  @Prop bottomOffset: number = 0;
  /** Page overlays extend into the system gesture area; the home tab bar already accounts for it. */
  @Prop includeSystemInset: boolean = false;
  @State private systemInset: number = 0;
  private active: boolean = false;
  onToggleAll: () => void = () => {};
  onOpenTags: () => void = () => {};
  onExit: () => void = () => {};

  aboutToAppear(): void {
    this.active = true;
    if (this.includeSystemInset) { this.measureBottomInset(); }
  }

  aboutToDisappear(): void { this.active = false; }

  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('TagBatchBar.inset', error as Error); }
    if (this.active && inset !== this.systemInset) { this.systemInset = inset; }
  }

  build() {
    Row({ space: 8 }) {
      Text(this.countText).fontSize('13fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      Button(this.allSelected ? $r('app.string.entrytag_selected_all') : $r('app.string.entrytag_select_all'), { type: ButtonType.Capsule })
        .height(34).fontSize('12fp').padding({ left: 10, right: 10 })
        .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_comp_background_secondary'))
        .enabled(!this.busy).id('tag-batch-select-all')
        .onClick(() => { this.onToggleAll(); })
      Button($r('app.string.entrytag_batch_action'), { type: ButtonType.Capsule })
        .height(34).fontSize('12fp').fontWeight(FontWeight.Medium).padding({ left: 12, right: 12 })
        .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
        .enabled(!this.busy && this.actionEnabled).id('tag-batch-open')
        .onClick(() => { this.onOpenTags(); })
      Button($r('app.string.entrytag_exit'), { type: ButtonType.Capsule })
        .height(34).fontSize('12fp').padding({ left: 10, right: 10 })
        .fontColor($r('app.color.xq_font_secondary')).backgroundColor(Color.Transparent)
        .enabled(!this.busy).id('tag-batch-exit')
        .onClick(() => { this.onExit(); })
    }.width('calc(100% - 32vp)').height(56).padding({ left: 14, right: 8 })
      .borderRadius(18).backgroundColor($r('app.color.xq_comp_common_contrary'))
      .border({ width: 1, color: $r('app.color.xq_app_divider_subtle') })
      .shadow({ radius: 16, color: '#18000000', offsetY: 4 })
      .margin({ left: 16, right: 16, bottom: this.bottomOffset + (this.includeSystemInset ? this.systemInset : 0) })
      .id('tag-batch-bar')
      .accessibilityText(I18nText.get($r('app.string.entrytag_batch_mode')))
  }
}
