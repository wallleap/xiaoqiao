import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { TagChoice } from '../domain/model/LedgerSnapshot';
import { tagBackground, tagTextColor } from '../presentation/ledger/TagStyles';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Diag } from '../data/Diag';

/** 首页账目筛选 Sheet 内容：账户单选与标签多选，确认后由首页应用到列表。 */
@Component
export struct LedgerFilterSheet {
  @Prop preview: boolean = false;
  /** 可选账户名称；空字符串表示“全部账户”，由本组件自动置于首位。 */
  @Prop accountNames: string[] = [];
  @Prop tags: TagChoice[] = [];
  @Link pendingAccount: string;
  @Link pendingTagIds: string[];
  onApply: () => void = () => {};
  onClose: () => void = () => {};
  private readonly scroller: Scroller = new Scroller();
  @State private bottomInset: number = 0;

  aboutToAppear(): void { this.measureBottomInset(); }

  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('LedgerFilterSheet.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }

  private toggleTag(id: string): void {
    this.pendingTagIds = this.pendingTagIds.includes(id) ?
      this.pendingTagIds.filter((value: string) => value !== id) : [...this.pendingTagIds, id];
  }

  build() {
    HdsNavigation() {
      Column({ space: 20 }) {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            Text($r('app.string.detail_7')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            ForEach(this.preview ? ['', $r('app.string.idx_129'), $r('app.string.idx_130')] :
              ['', ...this.accountNames], (name: string) => {
              Row() {
                Text(name.length > 0 ? name : $r('app.string.export_4')).fontSize('16fp').layoutWeight(1)
                Radio({ value: name, group: 'account' })
                  .radioStyle({ checkedBackgroundColor: $r('app.color.xq_brand'), indicatorColor: Color.White })
                  .checked(this.pendingAccount === name)
                  .onChange((checked: boolean) => { if (checked) { this.pendingAccount = name; } })
              }.width('100%').height(44).onClick(() => { this.pendingAccount = name; })
            }, (name: string) => name + ':' + String(this.pendingAccount === name))
            if (!this.preview) {
              Text($r('app.string.detail_34')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              if (this.tags.length === 0) {
                Text($r('app.string.idx_131')).fontSize('12fp')
                  .fontColor($r('app.color.xq_font_tertiary')).width('100%')
              } else {
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.tags, (tag: TagChoice) => {
                    Button('#' + tag.name, { type: ButtonType.Capsule }).height(36).fontSize('13fp')
                      .fontColor(tagTextColor(tag.colorKey)).backgroundColor(tagBackground(tag.colorKey))
                      .border({ width: this.pendingTagIds.includes(tag.id) ? 1.5 : 0,
                        color: this.pendingTagIds.includes(tag.id) ? tagTextColor(tag.colorKey) : Color.Transparent })
                      .margin({ right: 8, bottom: 8 }).id('ledger-tag-filter-' + tag.id)
                      .onClick(() => { this.toggleTag(tag.id); })
                  }, (tag: TagChoice) => [tag.id, tag.name, tag.colorKey,
                    String(this.pendingTagIds.includes(tag.id))].join(':'))
                }.width('100%')
                Text($r('app.string.idx_132')).fontSize('12fp')
                  .fontColor($r('app.color.xq_font_tertiary')).width('100%')
              }
            }
          }.width('100%')
        }.layoutWeight(1).width('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        Row({ space: 12 }) {
          Button($r('app.string.idx_133')).layoutWeight(1).height(48)
            .backgroundColor($r('app.color.xq_app_surface_page')).fontColor($r('app.color.xq_font_primary'))
            .onClick(() => { this.pendingAccount = ''; this.pendingTagIds = []; })
          Button($r('app.string.fxfield_1')).layoutWeight(1).height(48).fontSize('14fp').fontWeight(FontWeight.Medium)
            .backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
            .onClick(() => { this.onApply(); })
        }.width('100%')
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset }).id('ledger-filter-sheet')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.idx_100') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.onClose(); }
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
      .bindToScrollable([this.scroller])
  }
}
