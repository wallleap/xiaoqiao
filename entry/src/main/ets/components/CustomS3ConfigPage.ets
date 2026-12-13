import { common } from '@kit.AbilityKit';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { S3Config, S3PublicConfig, validateConfig, deriveConfigId, publicConfig } from '../data/attachcloud/S3Config';
import { S3Client } from '../data/attachcloud/S3Client';
import { NativeS3Transport } from '../data/attachcloud/NativeS3Transport';
import { DeviceCryptoPrimitives } from '../data/attachcloud/DeviceCryptoPrimitives';
import { AttachmentCloudCredentials } from '../data/attachcloud/AttachmentCloudCredentials';
import { AttachmentCloudSettings } from '../data/attachcloud/AttachmentCloudSettings';
import { copySnapshot, copyPublicConfig } from '../data/attachcloud/AttachmentCloudSnapshot';
import { Diag } from '../data/Diag';

/** Custom S3 configuration subpage: validates, probes read-only, then saves secrets to the
 * Asset Store and public fields to preferences. A failed save never disturbs the active setup. */
@Component
export struct CustomS3ConfigPage {
  onClose: () => void = () => {};
  onEnabled: () => void = () => {};
  @State private endpoint: string = '';
  @State private region: string = '';
  @State private bucket: string = '';
  @State private accessKeyId: string = '';
  @State private secretAccessKey: string = '';
  @State private prefix: string = '';
  @State private sessionToken: string = '';
  @State private cdnDomain: string = '';
  @State private cdnAccessKey: string = '';
  @State private sharePublicLinks: boolean = false;
  @State private pathStyle: boolean = false;
  @State private advanced: boolean = false;
  @State private busy: boolean = false;
  @State private message: string = '';
  @State private error: boolean = false;
  @State private focusedField: string = '';
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    const host = this.getUIContext().getHostContext();
    if (host !== undefined) { try { AttachmentCloudSettings.initialize(host as common.Context); } catch (_) { /* Already initialised. */ } }
    const snapshot = AttachmentCloudSettings.current();
    const active = snapshot.customConfigId.length > 0 ? snapshot.customConfigs[snapshot.customConfigId] : undefined;
    if (active !== undefined) {
      this.endpoint = active.endpoint; this.region = active.region; this.bucket = active.bucket;
      this.prefix = active.prefix; this.pathStyle = active.pathStyle; this.accessKeyId = active.accessKeyId;
      this.cdnDomain = typeof active.cdnDomain === 'string' ? active.cdnDomain : '';
      this.sharePublicLinks = active.sharePublicLinks === true;
      const context = this.getUIContext().getHostContext() as common.Context;
      if (context !== undefined) {
        new AttachmentCloudCredentials().loadS3Secret(active.id).then((secret) => {
          if (secret !== undefined) {
            this.secretAccessKey = secret.secretAccessKey; this.sessionToken = secret.sessionToken;
            if (this.cdnDomain === active.cdnDomain) { this.cdnAccessKey = secret.cdnAccessKey ?? ''; }
          }
        }).catch(() => {});
      }
    }
  }

  private fieldBorder(field: string): Resource {
    return this.focusedField === field ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_page');
  }

  private feedback(message: string, error: boolean): void {
    this.message = message; this.error = error;
  }

  private buildConfig(): S3Config {
    return validateConfig({ id: '', endpoint: this.endpoint, region: this.region, bucket: this.bucket,
      prefix: this.prefix, pathStyle: this.pathStyle, accessKeyId: this.accessKeyId,
      secretAccessKey: this.secretAccessKey, sessionToken: this.sessionToken, cdnDomain: this.cdnDomain,
      cdnAccessKey: this.sharePublicLinks ? '' : this.cdnAccessKey, sharePublicLinks: this.sharePublicLinks });
  }

  private validationMessage(code: string): string {
    const map: Record<string, string> = { 'S3_ENDPOINT': 's3_err_endpoint', 'S3_REGION': 's3_err_region', 'S3_BUCKET': 's3_err_bucket',
      'S3_ACCESS_KEY': 's3_err_access_key', 'S3_SECRET_KEY': 's3_err_secret_key', 'S3_PREFIX': 's3_err_prefix',
      'S3_AUTH': 's3_err_auth', 'S3_NETWORK': 's3_err_network', 'S3_NOT_FOUND': 's3_err_bucket_missing',
      'S3_CDN_ACCESS_KEY': 's3_cdn_access_key_error' };
    const http = /^S3_HTTP_([1-5][0-9]{2})(?:\/([A-Za-z]+))?$/.exec(code);
    if (http !== null) {
      const status = http[1];
      const serviceCode = http[2];
      const key = status === '401' || status === '403' ? 's3_err_auth' :
        status === '404' ? 's3_err_bucket_missing' : 's3_err_http';
      const detail = serviceCode === undefined ? status : status + ' / ' + serviceCode;
      return I18nText.get($r(`app.string.${key}`)) + ' (' + detail + ')';
    }
    if (code === 'CLOUD_CRYPTO') { return I18nText.get($r('app.string.s3_err_http')) + ' (CLOUD_CRYPTO)'; }
    const key = map[code] ?? 's3_err_http';
    return I18nText.get($r(`app.string.${key}`));
  }

  private async withConfig(action: (config: S3Config) => Promise<void>): Promise<void> {
    if (this.busy) { return; }
    this.busy = true;
    this.feedback('', false);
    try {
      const config = this.buildConfig();
      await action(config);
    } catch (error) {
      const code = (error as Error).message;
      if (code === 'CLOUD_CRYPTO' || code === 'S3_NETWORK' || /^S3_HTTP_[1-5][0-9]{2}(?:\/[A-Za-z]+)?$/.test(code)) {
        Diag.error('CustomS3ConfigPage.connection', new Error(code));
      }
      this.feedback(this.validationMessage(code), true);
    } finally { this.busy = false; }
  }

  private async test(): Promise<void> {
    await this.withConfig(async (config: S3Config) => {
      this.feedback(I18nText.get($r('app.string.s3_testing')), false);
      const client = new S3Client(new DeviceCryptoPrimitives(), new NativeS3Transport(), () => new Date());
      await client.testConnection(config);
      this.feedback(I18nText.get($r('app.string.s3_test_ok')), false);
    });
  }

  private async save(): Promise<void> {
    await this.withConfig(async (config: S3Config) => {
      try {
        const client = new S3Client(new DeviceCryptoPrimitives(), new NativeS3Transport(), () => new Date());
        await client.testConnection(config);
        const id = await deriveConfigId(new DeviceCryptoPrimitives(), config.endpoint, config.region, config.bucket, config.prefix);
        const finalConfig: S3Config = { id: id, endpoint: config.endpoint, region: config.region, bucket: config.bucket,
          prefix: config.prefix, pathStyle: config.pathStyle, accessKeyId: config.accessKeyId,
          secretAccessKey: config.secretAccessKey, sessionToken: config.sessionToken, cdnDomain: config.cdnDomain,
          cdnAccessKey: config.cdnAccessKey, sharePublicLinks: config.sharePublicLinks };
        const credentials = new AttachmentCloudCredentials();
        await credentials.saveS3Secret(id, { accessKeyId: finalConfig.accessKeyId,
          secretAccessKey: finalConfig.secretAccessKey, sessionToken: finalConfig.sessionToken, cdnAccessKey: finalConfig.cdnAccessKey });
        AttachmentCloudSettings.update((snapshot) => {
          const next = copySnapshot(snapshot);
          next.customConfigs[id] = copyPublicConfig(publicConfig(finalConfig));
          next.customConfigId = id;
          next.target = 'custom';
          return next;
        });
        this.feedback(I18nText.get($r('app.string.s3_saved')), false);
        this.onEnabled();
      } catch (error) {
        Diag.error('CustomS3ConfigPage.save', error);
        if ((error as Error).message.startsWith('S3_')) { throw error as Error; }
        this.feedback(I18nText.get($r('app.string.s3_err_save')), true);
      }
    });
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

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          Text($r('app.string.s3_intro')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            .width('100%').padding({ left: 8, right: 8 })
          Column({ space: 12 }) {
            TextInput({ placeholder: $r('app.string.s3_endpoint'), text: this.endpoint }).maxLength(2048).type(InputType.Normal)
              .fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).padding({ left: 14, right: 14 })
              .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
              .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
              .border({ width: 1, color: this.fieldBorder('endpoint') })
              .onFocus(() => { this.focusedField = 'endpoint'; }).onBlur(() => { this.focusedField = ''; })
              .enabled(!this.busy).id('s3-endpoint').onChange((value: string) => { this.endpoint = value; })
            TextInput({ placeholder: $r('app.string.s3_region'), text: this.region }).maxLength(64).type(InputType.Normal)
              .fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).padding({ left: 14, right: 14 })
              .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
              .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
              .border({ width: 1, color: this.fieldBorder('region') })
              .onFocus(() => { this.focusedField = 'region'; }).onBlur(() => { this.focusedField = ''; })
              .enabled(!this.busy).id('s3-region').onChange((value: string) => { this.region = value; })
            TextInput({ placeholder: $r('app.string.s3_bucket'), text: this.bucket }).maxLength(64).type(InputType.Normal)
              .fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).padding({ left: 14, right: 14 })
              .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
              .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
              .border({ width: 1, color: this.fieldBorder('bucket') })
              .onFocus(() => { this.focusedField = 'bucket'; }).onBlur(() => { this.focusedField = ''; })
              .enabled(!this.busy).id('s3-bucket').onChange((value: string) => { this.bucket = value; })
            TextInput({ placeholder: $r('app.string.s3_access_key'), text: this.accessKeyId }).maxLength(128).type(InputType.Normal)
              .fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).padding({ left: 14, right: 14 })
              .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
              .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
              .border({ width: 1, color: this.fieldBorder('access-key') })
              .onFocus(() => { this.focusedField = 'access-key'; }).onBlur(() => { this.focusedField = ''; })
              .enabled(!this.busy).id('s3-access-key').onChange((value: string) => { this.accessKeyId = value; })
            TextInput({ placeholder: $r('app.string.s3_secret_key'), text: this.secretAccessKey }).maxLength(256).type(InputType.Password)
              .fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).padding({ left: 14, right: 14 })
              .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
              .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
              .border({ width: 1, color: this.fieldBorder('secret-key') })
              .onFocus(() => { this.focusedField = 'secret-key'; }).onBlur(() => { this.focusedField = ''; })
              .enabled(!this.busy).id('s3-secret-key').onChange((value: string) => { this.secretAccessKey = value; })
            Row() {
              Text($r('app.string.s3_advanced')).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize'))
              Blank()
              Image(this.advanced ? $r('app.media.lucide_chevron_up1') : $r('app.media.lucide_chevron_down1')).width(16).height(16)
                .fillColor($r('app.color.xq_icon_secondary')).draggable(false)
            }.width('100%').height(40).padding({ left: 4, right: 4 }).id('s3-advanced-toggle')
              .onClick(() => { this.advanced = !this.advanced; })
            if (this.advanced) {
              TextInput({ placeholder: $r('app.string.s3_prefix'), text: this.prefix }).maxLength(256).type(InputType.Normal)
                .fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).padding({ left: 14, right: 14 })
                .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
                .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
                .border({ width: 1, color: this.fieldBorder('prefix') })
                .onFocus(() => { this.focusedField = 'prefix'; }).onBlur(() => { this.focusedField = ''; })
                .enabled(!this.busy).id('s3-prefix').onChange((value: string) => { this.prefix = value; })
              TextInput({ placeholder: $r('app.string.s3_session_token'), text: this.sessionToken }).maxLength(2048).type(InputType.Password)
                .fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).padding({ left: 14, right: 14 })
                .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
                .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
                .border({ width: 1, color: this.fieldBorder('session-token') })
                .onFocus(() => { this.focusedField = 'session-token'; }).onBlur(() => { this.focusedField = ''; })
                .enabled(!this.busy).id('s3-session-token').onChange((value: string) => { this.sessionToken = value; })
              TextInput({ placeholder: $r('app.string.s3_cdn_domain'), text: this.cdnDomain }).maxLength(512).type(InputType.Normal)
                .fontSize('14fp').placeholderFont({ size: '14fp' }).height(48).padding({ left: 14, right: 14 })
                .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
                .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
                .border({ width: 1, color: this.fieldBorder('cdn-domain') })
                .onFocus(() => { this.focusedField = 'cdn-domain'; }).onBlur(() => { this.focusedField = ''; })
                .enabled(!this.busy).id('s3-cdn-domain').onChange((value: string) => {
                  if (value !== this.cdnDomain) { this.cdnAccessKey = ''; }
                  this.cdnDomain = value;
                })
              Text($r('app.string.s3_cdn_hint')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%').padding({ left: 4, right: 4 })
              Row({ space: 8 }) {
                Text($r('app.string.s3_public_links')).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
                Toggle({ type: ToggleType.Switch, isOn: this.sharePublicLinks }).selectedColor($r('app.color.xq_brand'))
                  .enabled(!this.busy).accessibilityText($r('app.string.s3_public_links')).id('s3-public-links')
                  .onChange((value: boolean) => { this.sharePublicLinks = value; })
              }.width('100%').constraintSize({ minHeight: 40 }).padding({ left: 4, right: 4 })
              Text($r('app.string.s3_public_links_hint')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
                .width('100%').padding({ left: 4, right: 4 })
              if (this.cdnDomain.trim().length > 0 && !this.sharePublicLinks) {
                Column({ space: 8 }) {
                  Text($r('app.string.s3_cdn_access_key')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                  TextInput({ text: this.cdnAccessKey }).maxLength(128).type(InputType.Password)
                    .fontSize('14fp').height(48).padding({ left: 14, right: 14 })
                    .fontColor($r('app.color.xq_font_primary')).caretColor($r('app.color.xq_brand'))
                    .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
                    .border({ width: 1, color: this.fieldBorder('cdn-access-key') })
                    .onFocus(() => { this.focusedField = 'cdn-access-key'; }).onBlur(() => { this.focusedField = ''; })
                    .accessibilityText($r('app.string.s3_cdn_access_key'))
                    .enabled(!this.busy).id('s3-cdn-access-key').onChange((value: string) => { this.cdnAccessKey = value; })
                }.width('100%').alignItems(HorizontalAlign.Start)
              }
              Row() {
                Text($r('app.string.s3_path_style')).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                Blank()
                Toggle({ type: ToggleType.Switch, isOn: this.pathStyle }).selectedColor($r('app.color.xq_brand')).id('s3-path-style')
                  .onChange((value: boolean) => { this.pathStyle = value; })
              }.width('100%').height(40).padding({ left: 4, right: 4 })
            }
          }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
          Row({ space: 8 }) {
            Button($r('app.string.s3_test')).fontSize('14fp').constraintSize({ minHeight: 44 }).layoutWeight(1)
              .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_card'))
              .enabled(!this.busy).id('s3-test').onClick(() => { this.test(); })
            Button($r('app.string.s3_save')).fontSize('14fp').fontWeight(FontWeight.Medium).constraintSize({ minHeight: 44 }).layoutWeight(1)
              .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
              .enabled(!this.busy).id('s3-save').onClick(() => { this.save(); })
          }.width('100%')
          if (this.busy) {
            Row({ space: 8 }) {
              LoadingProgress().width(20).height(20).color($r('app.color.xq_brand'))
            }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 8, bottom: 8 })
          }
          if (this.message.length > 0) {
            Text(this.message).width('100%').padding({ left: 8, right: 8, top: 8, bottom: 8 }).fontSize('14fp')
              .fontColor(this.error ? $r('app.color.xq_warning') : $r('app.color.xq_confirm')).id('s3-feedback')
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.id('s3-config-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.s3_page_title') }, divider: { showType: DividerShowType.OFF },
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
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM]).id('s3-config-page')
  }
}
