import { webview } from '@kit.ArkWeb';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { Diag } from '../data/Diag';

export const PRIVACY_POLICY_URL: string = 'https://agreement-drcn.hispace.dbankcloud.cn/index.html?lang=zh&agreementId=2093439141139240192';

/**
 * 内嵌隐私政策网页。Web 铺满窗口滚动到沉浸光感标题栏背面，标题栏实时采样下层内容模糊；
 * 网页下滑超过阈值后标题淡出，滚回顶部恢复；支持下拉刷新与加载失败重试。
 */
@Component
export struct PrivacyPage {
  onClose: () => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private loadingProgress: number = 0;
  @State private loadFailed: boolean = false;
  @State private refreshing: boolean = false;
  @State private refreshState: RefreshStatus = RefreshStatus.Inactive;
  @State private titleVisible: boolean = true;
  @State private titleBarBottom: number = -1;
  @State private refreshTop: number = -1;
  @State private webTop: number = -1;
  private webPageLoaded: boolean = false;
  private readonly controller: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    this.onRegisterBack((): boolean => { this.handleBack(); return true; });
  }
  aboutToDisappear(): void { this.onRegisterBack((): boolean => false); }

  private handleBack(): void {
    try {
      if (this.controller.accessBackward()) {
        this.controller.backward();
      } else {
        this.onClose();
      }
    } catch (error) {
      Diag.error('PrivacyPage.handleBack', error);
      this.onClose();
    }
  }

  private handleShare(): void {
    try {
      const data: systemShare.SharedData = new systemShare.SharedData({
        utd: utd.UniformDataType.HYPERLINK,
        content: PRIVACY_POLICY_URL,
        title: I18nText.get($r('app.string.privacy_1')),
        description: PRIVACY_POLICY_URL
      });
      const shareController: systemShare.ShareController = new systemShare.ShareController(data);
      const context: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      shareController.show(context, {} as systemShare.ShareControllerOptions).catch((error: Error) => {
        Diag.error('PrivacyPage.handleShare', error);
      });
    } catch (error) {
      Diag.error('PrivacyPage.handleShare', error);
    }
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

  private updateTitleBarBottom(bottom: number): void {
    if (bottom >= 0 && bottom !== this.titleBarBottom) {
      this.titleBarBottom = bottom;
      this.updateWebSafeArea();
    }
  }

  /** 内容铺满标题栏背面后，正文起点用注入的 body padding 兜底，避免首屏被顶栏遮挡。 */
  private updateWebSafeArea(): void {
    if (!this.webPageLoaded || this.titleBarBottom < 0 || this.webTop < 0) { return; }
    const topSafe: number = Math.max(0, this.titleBarBottom - this.webTop);
    this.controller.runJavaScript(
      `document.documentElement.style.setProperty('--xq-safe-top', '${topSafe}px');` +
        `if(!document.getElementById('xq-privacy-safe-style')){` +
        `let s=document.createElement('style');s.id='xq-privacy-safe-style';` +
        `s.textContent='body{padding-top:var(--xq-safe-top) !important;}';` +
        `document.head.appendChild(s);}`
    ).catch((error: Error) => {
      Diag.error('PrivacyPage.updateWebSafeArea', error);
    });
  }

  /** HDS 标题栏本身不可测量，透明探针铺满内容区只读位置。 */
  @Builder
  private titleBarProbe() {
    Row()
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)
      .onAreaChange((_old: Area, area: Area) => {
        this.updateTitleBarBottom((area.globalPosition.y as number) + (area.height as number));
      });
  }

  @Builder
  private refreshHeaderBuilder() {
    Column() {
      Row().height(this.titleBarBottom >= 0 && this.refreshTop >= 0 ? Math.max(0, this.titleBarBottom - this.refreshTop) : 0)
      if (this.refreshState !== RefreshStatus.Inactive) {
        LoadingProgress().width(28).height(28).color($r('app.color.xq_brand')).margin({ top: 8 })
      }
    }.width('100%').alignItems(HorizontalAlign.Center)
  }

  @Builder
  private webBody() {
    Column() {
      Refresh({ refreshing: this.refreshing, builder: this.refreshHeaderBuilder() }) {
        Web({ src: PRIVACY_POLICY_URL, controller: this.controller })
          .width('100%').height('100%')
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .cacheMode(CacheMode.Online)
          .zoomAccess(false)
          .darkMode(WebDarkMode.Auto)
          .id('privacy-web')
          // 内容必须能向上穿出 Refresh 边界进入标题栏背面，材质才能采样到。
          .clip(false)
          .onAreaChange((_old: Area, area: Area) => {
            const top: number = area.globalPosition.y as number;
            if (!this.refreshing && this.refreshState === RefreshStatus.Inactive && top !== this.webTop) {
              this.webTop = top;
              this.updateWebSafeArea();
            }
          })
          .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
          .onProgressChange((data) => { this.loadingProgress = data.newProgress; })
          .onScroll((event) => { this.titleVisible = event.yOffset < 64; })
          .onPageEnd(() => {
            this.refreshing = false;
            this.loadingProgress = 100;
            this.webPageLoaded = true;
            this.updateWebSafeArea();
          })
          .onErrorReceive((event) => {
            if (event.error.getErrorInfo() !== undefined && event.request.isMainFrame()) {
              this.loadFailed = true;
              this.refreshing = false;
            }
          })
      }.width('100%').height('100%')
        .clip(false)
        .onAreaChange((_old: Area, area: Area) => {
          const top: number = area.globalPosition.y as number;
          if (!this.refreshing && this.refreshState === RefreshStatus.Inactive && top !== this.refreshTop) {
            this.refreshTop = top;
          }
        })
        .onStateChange((state: RefreshStatus) => {
          this.refreshState = state === RefreshStatus.Done ? RefreshStatus.Inactive : state;
        })
        .onRefreshing(() => {
          this.refreshing = true;
          try { this.controller.refresh(); } catch (error) {
            Diag.error('PrivacyPage.refresh', error);
            this.refreshing = false;
          }
        })
    }.width('100%').height('100%').clip(false)
  }

  @Builder
  private failedBody() {
    Column({ space: 16 }) {
      Text($r('app.string.privacy_2')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        .textAlign(TextAlign.Center).width('100%')
      Button($r('app.string.privacy_3'), { type: ButtonType.Capsule })
        .fontSize('14fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
        .constraintSize({ minHeight: 40 })
        .onClick(() => {
          this.loadFailed = false;
          try { this.controller.refresh(); } catch (error) { Diag.error('PrivacyPage.retry', error); this.loadFailed = true; }
        }).id('privacy-retry')
    }.width('100%').height('100%').justifyContent(FlexAlign.Center).padding(24)
  }

  build() {
    HdsNavigation() {
      Stack({ alignContent: Alignment.Top }) {
        if (this.loadFailed) { this.failedBody() } else { this.webBody() }
        Progress({ value: this.loadingProgress, total: 100, type: ProgressType.Linear })
          .width('100%').height(2).color($r('app.color.xq_brand'))
          .backgroundColor(Color.Transparent).opacity(this.loadingProgress < 100 && !this.loadFailed ? 1 : 0)
      }.width('100%').height('100%').clip(false)
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({
        // 内容区不避让标题栏：网页铺满全窗滚入顶栏背面，沉浸光感材质实时采样模糊。
        enableComponentSafeArea: false,
        // 返回键/标题/菜单避让状态栏。
        avoidLayoutSafeArea: true,
        content: {
          stackBuilder: (): void => { this.titleBarProbe(); },
          // 网页下滑超过 64vp 标题淡出，滚回顶部恢复。
          title: { mainTitle: this.titleVisible ? I18nText.get($r('app.string.privacy_1')) : '' },
          divider: { showType: DividerShowType.OFF },
          backIcon: { action: () => { this.handleBack(); } },
          menu: { value: [{ content: { icon: $r('app.media.lucide_share1'), action: () => { this.handleShare(); } } }] }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE }
        } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .hideBackButton(false)
      .backgroundColor($r('app.color.xq_app_surface_page'))
      .id('privacy-page')
  }
}
