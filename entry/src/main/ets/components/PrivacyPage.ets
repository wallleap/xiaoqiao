import { webview } from '@kit.ArkWeb';
import { systemShare } from '@kit.ShareKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { Diag } from '../data/Diag';

export const PRIVACY_POLICY_URL: string = 'https://agreement-drcn.hispace.dbankcloud.cn/index.html?lang=zh&agreementId=2093439141139240192';

/** 内嵌隐私政策网页：顶栏返回/分享、加载进度条、下拉刷新与失败重试。 */
@Component
export struct PrivacyPage {
  onClose: () => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private loadingProgress: number = 0;
  @State private loadFailed: boolean = false;
  @State private refreshing: boolean = false;
  @State private refreshState: RefreshStatus = RefreshStatus.Inactive;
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

  @Builder
  private refreshHeaderBuilder() {
    Column() {
      if (this.refreshState !== RefreshStatus.Inactive) {
        LoadingProgress().width(28).height(28).color($r('app.color.xq_brand')).margin({ top: 8 })
      }
    }.width('100%').alignItems(HorizontalAlign.Center)
  }

  build() {
    HdsNavigation() {
      Column() {
        Progress({ value: this.loadingProgress, total: 100, type: ProgressType.Linear })
          .width('100%').height(2).color($r('app.color.xq_brand'))
          .backgroundColor(Color.Transparent).opacity(this.loadingProgress < 100 && !this.loadFailed ? 1 : 0)
        if (this.loadFailed) {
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
          }.width('100%').layoutWeight(1).justifyContent(FlexAlign.Center).padding(24)
        } else {
          Refresh({ refreshing: this.refreshing, builder: this.refreshHeaderBuilder() }) {
            Web({ src: PRIVACY_POLICY_URL, controller: this.controller })
              .width('100%').height('100%')
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .cacheMode(CacheMode.Online)
              .zoomAccess(false)
              .darkMode(WebDarkMode.Auto)
              .id('privacy-web')
              .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
              .onProgressChange((data) => { this.loadingProgress = data.newProgress; })
              .onPageEnd(() => { this.refreshing = false; this.loadingProgress = 100; })
              .onErrorReceive((event) => {
                if (event.error.getErrorInfo() !== undefined && event.request.isMainFrame()) {
                  this.loadFailed = true;
                  this.refreshing = false;
                }
              })
          }.layoutWeight(1)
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
        }
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        content: {
          title: { mainTitle: I18nText.get($r('app.string.privacy_1')) },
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
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .id('privacy-page')
  }
}
