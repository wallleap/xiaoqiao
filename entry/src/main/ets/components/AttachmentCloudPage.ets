import { common } from '@kit.AbilityKit';
import { authentication } from '@kit.AccountKit';
import { util } from '@kit.ArkTS';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { AttachmentCloudService } from '../data/attachcloud/AttachmentCloudService';
import { AttachmentCloudSettings } from '../data/attachcloud/AttachmentCloudSettings';
import { copySnapshot } from '../data/attachcloud/AttachmentCloudSnapshot';
import { HuaweiAccountConnection } from '../data/cloud/HuaweiCloudBackup';
import { CustomS3ConfigPage } from './CustomS3ConfigPage';
import { AttachmentRecordsPage } from './AttachmentRecordsPage';
import { Diag } from '../data/Diag';

// Attachment cloud storage settings: auto-upload switch, storage target sheet, queue counts
// with retry and the custom S3 configuration subpage. Objects are plaintext content-addressed.
@Component
export struct AttachmentCloudPage {
  workspace: LedgerWorkspace | undefined = undefined;
  menuMaterial: SystemUiMaterial | undefined = undefined;
  onClose: () => void = () => {};
  @State private autoUpload: boolean = false;
  @State private targetLabel: string = '';
  @State private configured: boolean = false;
  @State private pending: number = 0;
  @State private lastError: string = '';
  @State private failed: number = 0;
  @State private uploaded: number = 0;
  @State private busy: boolean = false;
  @State private message: string = '';
  @State private error: boolean = false;
  @State private showTargetSheet: boolean = false;
  @State private targetKind: string = 'none';
  @State private targetBottomInset: number = 0;
  @State private showS3: boolean = false;
  @State private showRecords: boolean = false;
  private authorizing: boolean = false;
  private service: AttachmentCloudService | undefined = undefined;
  private readonly scroller: Scroller = new Scroller();
  private readonly targetSheetScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    const host = this.getUIContext().getHostContext() as common.Context;
    if (host === undefined) { return; }
    try { AttachmentCloudSettings.initialize(host); } catch (_) { /* Already initialised. */ }
    this.service = new AttachmentCloudService(host);
    this.refresh();
  }

  private refresh(): void {
    const snapshot = AttachmentCloudSettings.current();
    this.autoUpload = snapshot.autoUpload;
    const active = snapshot.customConfigId.length > 0 ? snapshot.customConfigs[snapshot.customConfigId] : undefined;
    this.targetKind = snapshot.target === 'custom' && active !== undefined ? 'custom' : snapshot.target === 'hosted' ? 'hosted' : 'none';
    this.configured = active !== undefined;
    this.targetLabel = snapshot.target === 'custom' && active !== undefined ? active.bucket :
      snapshot.target === 'hosted' ? I18nText.get($r('app.string.acl_target_hosted')) : I18nText.get($r('app.string.acl_target_none'));
    this.service?.counts().then((value) => {
      this.pending = value.pending; this.failed = value.failed; this.uploaded = value.uploaded;
    }).catch(() => {});
    this.service?.document().then((doc) => {
      const failed = doc.records.filter((record) => record.state === 'failed');
      this.lastError = failed.length > 0 ? this.describeError(failed[0].lastError) : '';
    }).catch(() => {});
  }

  private feedback(message: string, error: boolean = false): void {
    this.message = message; this.error = error;
  }

  /** Map known pipeline error codes to readable text; unknown codes stay visible for diagnosis. */
  private describeError(code: string): string {
    if (/^HUAWEI_ACCOUNT_REQUIRED|^HUAWEI_IDTOKEN|^BROKER_UNAUTHORIZED/.test(code)) {
      return I18nText.get($r('app.string.acl_err_hosted'));
    }
    if (/^BROKER_/.test(code)) { return I18nText.get($r('app.string.acl_err_generic')); }
    return code;
  }

  private targetReady(): boolean {
    const snapshot = AttachmentCloudSettings.current();
    if (snapshot.target === 'hosted') { return true; }
    return snapshot.customConfigId.length > 0 && snapshot.customConfigs[snapshot.customConfigId] !== undefined;
  }

  private async runQueue(): Promise<void> {
    const service = this.service;
    const workspace = this.workspace;
    if (service === undefined || workspace === undefined) { return; }
    try {
      const entries = await workspace.scanCloudAttachments();
      await service.scanAndEnqueue(entries, workspace.backup.resources);
      const result = await service.drain(entries, workspace.backup.resources);
      this.refresh();
      if (result.failed > 0) { this.feedback(I18nText.get($r('app.string.acl_err_generic')), true); }
    } catch (error) {
      Diag.error('AttachmentCloudPage.runQueue', error);
      this.feedback(I18nText.get($r('app.string.acl_err_generic')), true);
    }
  }

  private async toggleAuto(value: boolean): Promise<void> {
    if (this.busy) { return; }
    if (!value) {
      AttachmentCloudSettings.update((snapshot) => { const next = copySnapshot(snapshot); next.autoUpload = false; return next; });
      this.autoUpload = false;
      this.feedback(I18nText.get($r('app.string.acl_disabled')));
      return;
    }
    if (!this.targetReady()) {
      this.feedback(I18nText.get($r('app.string.acl_err_no_target')), true);
      return;
    }
    if (AttachmentCloudSettings.current().target === 'hosted') {
      this.requireHuaweiAuthorized(() => { this.enableNow(); });
      return;
    }
    this.enableNow();
  }

  private enableNow(): void {
    AttachmentCloudSettings.update((snapshot) => { const next = copySnapshot(snapshot); next.autoUpload = true; return next; });
    this.autoUpload = true;
    this.feedback(I18nText.get($r('app.string.acl_enabled')));
    this.busy = true;
    this.runQueue().finally(() => { this.busy = false; });
  }

  private retry(): void {
    if (this.busy || !this.autoUpload) { return; }
    this.busy = true;
    this.feedback(I18nText.get($r('app.string.acl_working')));
    this.runQueue().then(() => {
      this.service?.counts().then((value) => {
        if (value.failed === 0) { this.feedback(I18nText.get($r('app.string.acl_retry_done'))); }
      });
    }).finally(() => { this.busy = false; });
  }

  private selectHosted(): void {
    this.showTargetSheet = false;
    this.requireHuaweiAuthorized(() => {
      AttachmentCloudSettings.update((current) => { const next = copySnapshot(current); next.target = 'hosted'; return next; });
      this.refresh();
    });
  }

  /**
   * The hosted target authenticates with the same Account Kit authorization the cloud
   * backup page uses: silent check first, interactive login + profile consent if needed.
   * The continuation runs only after the account is connected; failure keeps the old target.
   */
  private requireHuaweiAuthorized(continuation: () => void): void {
    if (this.authorizing) { return; }
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return; }
    this.authorizing = true;
    this.ensureHuaweiAuthorized(host).then((ok) => {
      if (ok) { continuation(); }
      else { this.feedback(I18nText.get($r('app.string.acl_err_hosted')), true); }
    }).finally(() => { this.authorizing = false; });
  }

  private async ensureHuaweiAuthorized(host: common.Context): Promise<boolean> {
    try {
      HuaweiAccountConnection.initialize(host);
      try {
        await HuaweiAccountConnection.current();
        // Signed in before but profile consent was skipped: fetch it again so the
        // mine page's avatar/nickname syncs the same way its login does.
        if (HuaweiAccountConnection.profile().nickName.length === 0) {
          try { await HuaweiAccountConnection.loadProfile(host, true); }
          catch (profileError) { Diag.error('AttachmentCloudPage.ensureHuaweiAuthorized.profile', profileError); }
        }
        return true;
      } catch (_) { /* Interactive auth below. */ }
      try {
        // Same as the mine-page login: revoke stale grants so the profile consent sheet can reappear.
        const cancel = new authentication.HuaweiIDProvider().createCancelAuthorizationRequest();
        cancel.state = util.generateRandomUUID();
        await new authentication.AuthenticationController(host).executeRequest(cancel);
      } catch (cancelError) { Diag.error('AttachmentCloudPage.ensureHuaweiAuthorized.cancel', cancelError); }
      const request = new authentication.HuaweiIDProvider().createLoginWithHuaweiIDRequest();
      request.forceLogin = true;
      request.state = util.generateRandomUUID();
      const response = await new authentication.AuthenticationController(host).executeRequest(request) as authentication.LoginWithHuaweiIDResponse;
      if (response.data === undefined || response.state !== request.state) { throw new Error('HUAWEI_LOGIN_INVALID'); }
      HuaweiAccountConnection.connect(response.data.openID);
      try {
        // Avatar/nickname consent is optional — same as the mine-page login, declining it
        // must not undo a successful sign-in or the hosted target can never upload.
        await HuaweiAccountConnection.loadProfile(host, true);
      } catch (profileError) { Diag.error('AttachmentCloudPage.ensureHuaweiAuthorized.profile', profileError); }
      return true;
    } catch (error) {
      Diag.error('AttachmentCloudPage.ensureHuaweiAuthorized', error);
      return false;
    }
  }

  private selectCustom(): void {
    this.showTargetSheet = false;
    const snapshot = AttachmentCloudSettings.current();
    if (snapshot.customConfigId.length > 0 && snapshot.customConfigs[snapshot.customConfigId] !== undefined) {
      AttachmentCloudSettings.update((current) => { const next = copySnapshot(current); next.target = 'custom'; return next; });
      this.refresh();
    } else {
      this.showS3 = true;
    }
  }

  private sheetOptions(): SheetOptions {
    const options: SheetOptions = { height: SheetSize.MEDIUM, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.menuMaterial !== undefined) { applyPopupMaterial(options, this.menuMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  @Builder
  private targetSheet() {
    HdsNavigation() {
      Scroll(this.targetSheetScroller) {
        Column({ space: 8 }) {
          Button({ type: ButtonType.Normal }) {
            Row({ space: 12 }) {
              Image($r('app.media.lucide_cloud1')).width(20).height(20)
                .fillColor(this.targetKind === 'hosted' ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_icon_secondary')).draggable(false)
              Column({ space: 2 }) {
                Text($r('app.string.acl_target_hosted')).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
                Text($r('app.string.acl_hosted_desc')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
              }.alignItems(HorizontalAlign.Start).layoutWeight(1)
              if (this.targetKind === 'hosted') {
                Image($r('app.media.lucide_check1')).width(18).height(18).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
              }
            }.width('100%').padding({ left: 14, right: 14, top: 12, bottom: 12 })
              .borderRadius(16).backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: this.targetKind === 'hosted' ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_exchange_form_border') })
          }.width('100%').constraintSize({ minHeight: 64 }).padding(0).borderRadius(16).clip(true)
            .backgroundColor(Color.Transparent)
            .id('acl-target-hosted').onClick(() => { this.selectHosted(); })
          Button({ type: ButtonType.Normal }) {
            Row({ space: 12 }) {
              Image($r('app.media.lucide_server1')).width(20).height(20)
                .fillColor(this.targetKind === 'custom' ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_icon_secondary')).draggable(false)
              Text($r('app.string.acl_target_custom')).fontSize('14fp').fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
              if (this.targetKind === 'custom') {
                Image($r('app.media.lucide_check1')).width(18).height(18).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
              }
            }.width('100%').padding({ left: 14, right: 14, top: 12, bottom: 12 })
              .borderRadius(16).backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: this.targetKind === 'custom' ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_exchange_form_border') })
          }.width('100%').constraintSize({ minHeight: 64 }).padding(0).borderRadius(16).clip(true)
            .backgroundColor(Color.Transparent)
            .id('acl-target-custom').onClick(() => { this.selectCustom(); })
        }
      }.width('100%').align(Alignment.Top)
        .padding({ left: 16, right: 16, top: 12, bottom: this.targetBottomInset })
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.acl_sheet_target') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showTargetSheet = false; }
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
      .bindToScrollable([this.targetSheetScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  private measureTargetBottomInset(): void {
    this.targetBottomInset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      window.getLastWindow(host).then((mainWindow) => {
        const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
        this.targetBottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
      }).catch(() => {});
    } catch (_) { /* Keep zero extra clearance if the window is unavailable. */ }
  }

  @Builder
  private cellFeedbackEdge() {
    Row()
      .width('100%').height('100%').borderRadius(20)
      .border({ width: 4, color: $r('app.color.xq_app_surface_card') })
      .hitTestBehavior(HitTestMode.None).accessibilityLevel('no')
  }

  @Builder
  private cellContent(title: Resource, trailing: string, chevron: boolean) {
    Row() {
      Text(title).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      if (trailing.length > 0) {
        Text(trailing).fontSize('13fp').fontColor($r('app.color.xq_font_emphasize'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (chevron) {
        Image($r('app.media.lucide_chevron_right1')).width(16).height(16).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
      }
    }.width('100%').height('100%').padding({ left: 16, right: 16 })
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
  private mainContent() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          Column({ space: 8 }) {
            Column({ space: 12 }) {
              Row() {
                Text($r('app.string.acl_auto')).fontSize('15fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.autoUpload }).selectedColor($r('app.color.xq_brand')).enabled(!this.busy)
                  .id('acl-auto-toggle').onChange((value: boolean) => { this.toggleAuto(value); })
              }.width('100%')
              Text($r('app.string.acl_auto_hint')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            Text($r('app.string.acl_scan_hint')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
              .width('100%').padding({ left: 8, right: 8 })
          }.width('100%')
          Column({ space: 8 }) {
            Column() {
              Button({ type: ButtonType.Normal }) {
                Stack() {
                  this.cellFeedbackEdge()
                  // Inlined: @Builder by-value params are captured once, so a trailing Text fed by
                  // cellContent($r(...), this.targetLabel, true) never repaints on target changes.
                  Row() {
                    Text($r('app.string.acl_target')).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
                      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    if (this.targetLabel.length > 0) {
                      Text(this.targetLabel).fontSize('13fp').fontColor($r('app.color.xq_font_emphasize'))
                        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    Image($r('app.media.lucide_chevron_right1')).width(16).height(16).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
                  }.width('100%').height('100%').padding({ left: 16, right: 16 })
                }.width('100%').height('100%')
              }.width('100%').height(52).padding(0).borderRadius(20).clip(true)
                .backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_primary'))
                .id('acl-target-cell').onClick(() => { this.measureTargetBottomInset(); this.showTargetSheet = true; })
                .bindSheet($$this.showTargetSheet, this.targetSheet(), this.sheetOptions())
              Row() {
                Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
              }.width('100%').padding({ left: 16, right: 16 })
              Button({ type: ButtonType.Normal }) {
                Stack() {
                  this.cellFeedbackEdge()
                  this.cellContent($r('app.string.acl_s3_config'), '', true)
                }.width('100%').height('100%')
              }.width('100%').height(52).padding(0).borderRadius(20).clip(true)
                .backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_primary'))
                .id('acl-s3-config-cell').onClick(() => { this.showS3 = true; })
            }.width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
          }.width('100%')
          Column({ space: 12 }) {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 12 }) {
                Text(I18nText.format($r('app.string.acl_stats'), this.pending, this.failed, this.uploaded))
                  .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
                Image($r('app.media.lucide_chevron_right1')).width(16).height(16).flexShrink(0).draggable(false)
                  .fillColor($r('app.color.xq_icon_secondary'))
              }.width('100%')
            }.width('100%').padding(0).borderRadius(8).clip(true)
              .backgroundColor(Color.Transparent).fontColor($r('app.color.xq_font_primary'))
              .id('acl-stats-cell').onClick(() => { this.showRecords = true; })
            if (this.failed > 0) {
              Button($r('app.string.acl_retry')).width('100%').constraintSize({ minHeight: 44 }).fontSize('14fp')
                .fontWeight(FontWeight.Medium).backgroundColor($r('app.color.xq_brand')).fontColor($r('app.color.xq_font_on_primary'))
                .enabled(!this.busy && this.autoUpload).id('acl-retry').onClick(() => { this.retry(); })
            }
            Text($r('app.string.acl_queue_hint')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
            if (this.lastError.length > 0) {
              Text(I18nText.format($r('app.string.acl_last_error'), this.lastError)).fontSize('12fp')
                .fontColor($r('app.color.xq_font_tertiary')).width('100%').id('acl-last-error')
            }
          }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
            .alignItems(HorizontalAlign.Start)
          if (this.busy) {
            Row({ space: 8 }) {
              LoadingProgress().width(20).height(20).color($r('app.color.xq_brand'))
              Text($r('app.string.acl_working')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
            }.width('100%').padding({ left: 8 })
          }
          if (this.message.length > 0) {
            Text(this.message).fontSize('14fp').width('100%').padding({ left: 8, right: 8 })
              .fontColor(this.error ? $r('app.color.xq_warning') : $r('app.color.xq_confirm')).id('acl-feedback')
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.id('acl-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.acl_page_title') }, divider: { showType: DividerShowType.OFF },
          backIcon: { action: () => { if (!this.busy) { this.onClose(); } } } },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM]).id('acl-page')
  }

  build() {
    Stack() {
      Column() { this.mainContent() }.width('100%').height('100%')
        .visibility(this.showS3 || this.showRecords ? Visibility.Hidden : Visibility.Visible)
        .translate({ x: this.showS3 || this.showRecords ? '-25%' : '0%' })
        .animation({ duration: 250, curve: Curve.EaseInOut })
      if (this.showS3) {
        Column() {
          CustomS3ConfigPage({
            onClose: () => { this.showS3 = false; this.refresh(); },
            onEnabled: () => { this.showS3 = false; this.refresh(); }
          })
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: 250, curve: Curve.EaseInOut }))
      }
      if (this.showRecords) {
        Column() {
          AttachmentRecordsPage({
            service: this.service,
            onClose: () => { this.showRecords = false; this.refresh(); }
          })
        }.width('100%').height('100%')
          .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
            .animation({ duration: 250, curve: Curve.EaseInOut }))
      }
    }.width('100%').height('100%')
  }
}
