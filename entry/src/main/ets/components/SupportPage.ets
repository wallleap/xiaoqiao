import { bundleManager, common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, TitleBarContentOptions, BottomBuilderShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { SupportPageKind, HelpQuestion, FeedbackDraft, FEEDBACK_EMAIL, ICP_RECORD_TEXT, ICP_RECORD_URL, supportTitle, searchHelp, feedbackText, feedbackMailUri } from '../presentation/support/SupportContent';
import { I18nText } from '../utils/I18nText';
import { InlineFieldLabel, SearchField } from './FormFieldContainer';
import { MascotIllustration } from './MascotIllustration';
import { Diag } from '../data/Diag';

/** Three local-information subpages share navigation and return handling, without requiring a ledger or login. */
@Component
export struct SupportPage {
  @Prop kind: SupportPageKind = 'help';
  onClose: () => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  onOpenPrivacy: () => void = () => {};
  @State private query: string = '';
  @State private expanded: string[] = [];
  @State private titleText: string = '';
  @State private detailText: string = '';
  @State private contactText: string = '';
  @State private titleError: string = '';
  @State private detailError: string = '';
  @State private message: string = '';
  @State private error: boolean = false;
  @State private focusedField: string = '';
  @State private working: boolean = false;
  @State private confirming: boolean = false;
  @State private version: string = I18nText.get($r('app.string.support_1'));
  @State private versionLoading: boolean = false;
  @State private versionError: string = '';
  private active: boolean = false;
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.active = true;
    this.onRegisterBack((): boolean => { this.closePage(); return true; });
    this.loadVersion();
  }
  aboutToDisappear(): void { this.active = false; this.onRegisterBack((): boolean => false); }
  private async loadVersion(): Promise<void> {
    if (this.versionLoading) { return; }
    this.versionLoading = true; this.versionError = '';
    try {
      const info = await bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (this.active) { this.version = info.versionName + ' (' + info.versionCode.toString() + ')'; }
    } catch (_) { if (this.active) { this.version = I18nText.get($r('app.string.support_2')); this.versionError = I18nText.get($r('app.string.support_3')); } }
    finally { if (this.active) { this.versionLoading = false; } }
  }
  private hasDraft(): boolean { return !!(this.titleText.trim() || this.detailText.trim() || this.contactText.trim()); }
  private async closePage(): Promise<void> {
    if (this.working || this.confirming) { return; }
    this.getUIContext().getFocusController().clearFocus();
    if (this.kind !== 'feedback' || !this.hasDraft()) { this.onClose(); return; }
    this.confirming = true;
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.support_4'),
        message: $r('app.string.support_5'),
        buttons: [{ text: $r('app.string.support_6'), color: $r('app.color.xq_font_primary') }, { text: $r('app.string.support_7'), color: $r('app.color.xq_warning') }] });
      if (result.index === 1 && this.active) { this.onClose(); }
    } catch (_) { /* Dismissing the dialog retains the draft. */ }
    finally { if (this.active) { this.confirming = false; } }
  }
  private draft(): FeedbackDraft {
    return { title: this.titleText, detail: this.detailText, contact: this.contactText, version: this.version };
  }
  private validFeedback(): boolean {
    this.titleError = this.titleText.trim() ? '' : I18nText.get($r('app.string.support_8'));
    this.detailError = this.detailText.trim() ? '' : I18nText.get($r('app.string.support_9'));
    return !this.titleError && !this.detailError;
  }
  private async openMail(): Promise<void> {
    if (this.working || !this.validFeedback()) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.working = true; this.message = ''; this.error = false;
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (host === undefined) { throw new Error('CONTEXT_UNAVAILABLE'); }
      await host.startAbility({ action: 'ohos.want.action.viewData', uri: feedbackMailUri(this.draft()) });
      if (this.active) { this.message = I18nText.get($r('app.string.support_10')); }
    } catch (_) {
      if (this.active) { this.message = I18nText.get($r('app.string.support_11')) + FEEDBACK_EMAIL; this.error = true; }
    } finally { if (this.active) { this.working = false; } }
  }
  private async copyFeedback(): Promise<void> {
    if (this.working || !this.validFeedback()) { return; }
    this.working = true; this.message = ''; this.error = false;
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN,
        I18nText.get($r('app.string.support_12')) + FEEDBACK_EMAIL + '\n\n' + feedbackText(this.draft())));
      if (this.active) { this.message = I18nText.get($r('app.string.support_13')); }
    } catch (_) { if (this.active) { this.message = I18nText.get($r('app.string.support_14')); this.error = true; } }
    finally { if (this.active) { this.working = false; } }
  }
  private toggleQuestion(id: string): void {
    this.expanded = this.expanded.includes(id) ? this.expanded.filter((value: string) => value !== id) : [...this.expanded,id];
  }
  private openIcpRecord(): void {
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext;
      if (host === undefined) { return; }
      host.startAbility({ action: 'ohos.want.action.viewData', uri: ICP_RECORD_URL }).catch((error: Error) => {
        Diag.error('SupportPage.openIcpRecord', error);
      });
    } catch (error) {
      Diag.error('SupportPage.openIcpRecord', error);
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
  private helpSearchBar() {
    Row() {
      SearchField({ value: this.query, placeholder: I18nText.get($r('app.string.support_15')), variant: 'page',
        fieldId: 'help-query', onChange: (value: string) => { this.query = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }
  @Builder
  private helpContent() {
    ForEach(searchHelp(this.query), (item: HelpQuestion) => {
      Column() {
        Button({ type: ButtonType.Normal }) {
          Row({ space: 12 }) {
            Text(item.question).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
            Image(this.expanded.includes(item.id) ? $r('app.media.lucide_chevron_up1') : $r('app.media.lucide_chevron_down1')).draggable(false)
              .width(16).height(16).fillColor($r('app.color.xq_icon_secondary')).flexShrink(0)
          }.width('100%')
        }.width('100%').constraintSize({ minHeight: 52 }).padding(16).borderRadius(0)
          .fontColor($r('app.color.xq_font_primary')).backgroundColor(Color.Transparent)
          .onClick(() => { this.toggleQuestion(item.id); }).accessibilityText(item.question + (this.expanded.includes(item.id) ? I18nText.get($r('app.string.support_16')) : I18nText.get($r('app.string.support_17'))))
          .id('help-question-' + item.id)
        if (this.expanded.includes(item.id)) {
          Text(item.answer).fontSize('14fp').lineHeight('22fp').fontColor($r('app.color.xq_font_secondary'))
            .width('100%').padding({ left: 16, right: 16, bottom: 16 })
        }
      }.width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
    }, (item: HelpQuestion) => item.id)
    if (searchHelp(this.query).length === 0) {
      Column({ space: 8 }) {
        MascotIllustration({ artwork: $r('app.media.mascot_help_search_empty'), displayWidth: 120 })
        Text($r('app.string.support_18')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
          .width('100%').textAlign(TextAlign.Center)
      }.width('100%').padding({ top: 16, bottom: 20, left: 8, right: 8 })
    }
  }
  @Builder
  private feedbackContent() {
    Text(I18nText.get($r('app.string.support_19')) + FEEDBACK_EMAIL).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      .padding({ left: 8, right: 8 }).copyOption(CopyOptions.LocalDevice)
    Column({ space: 16 }) {
      Row({ space: 12 }) {
        InlineFieldLabel({ label: I18nText.get($r('app.string.support_20')), labelWidth: 112 })
        TextInput({ text: this.titleText, placeholder: $r('app.string.support_21') }).layoutWeight(1).height(48).fontSize('14fp').placeholderFont({ size: '14fp' }).padding({ left: 14, right: 14 })
          .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
          .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
          .border({ width: 1, color: this.focusedField === 'title' ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
          .onFocus(() => { this.focusedField = 'title'; }).onBlur(() => { this.focusedField = ''; })
          .onChange((value: string) => { this.titleText = value; this.titleError = ''; }).maxLength(80).enabled(!this.working).id('feedback-title')
      }.width('100%').alignItems(VerticalAlign.Center)
      if (this.titleError) { Text(this.titleError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%') }
      Column({ space: 8 }) {
        Text($r('app.string.support_22')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
        TextArea({ text: this.detailText, placeholder: $r('app.string.support_23') }).height(160).fontSize('14fp').placeholderFont({ size: '14fp' }).padding(14)
          .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
          .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
          .border({ width: 1, color: this.focusedField === 'detail' ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
          .onFocus(() => { this.focusedField = 'detail'; }).onBlur(() => { this.focusedField = ''; })
          .onChange((value: string) => { this.detailText = value; this.detailError = ''; }).maxLength(2000).enabled(!this.working).id('feedback-detail')
        if (this.detailError) { Text(this.detailError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%') }
      }.width('100%')
      Row({ space: 12 }) {
        InlineFieldLabel({ label: I18nText.get($r('app.string.support_24')), labelWidth: 112 })
        TextInput({ text: this.contactText, placeholder: $r('app.string.support_25') }).layoutWeight(1).height(48).fontSize('14fp').placeholderFont({ size: '14fp' }).padding({ left: 14, right: 14 })
          .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
          .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(12)
          .border({ width: 1, color: this.focusedField === 'contact' ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
          .onFocus(() => { this.focusedField = 'contact'; }).onBlur(() => { this.focusedField = ''; })
          .onChange((value: string) => { this.contactText = value; }).maxLength(100).enabled(!this.working).id('feedback-contact')
      }.width('100%').alignItems(VerticalAlign.Center)
    }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
    Text($r('app.string.support_26')).fontSize('12fp')
      .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
    Button(this.working ? $r('app.string.cloud_64') : $r('app.string.support_27'), { type: ButtonType.Capsule }).width('100%').height(48)
      .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
      .enabled(!this.working && !this.versionLoading).onClick(() => { this.openMail(); }).id('feedback-open-mail')
    Button($r('app.string.support_28'), { type: ButtonType.Capsule }).height(40).fontSize('14fp').fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_card'))
      .enabled(!this.working && !this.versionLoading).onClick(() => { this.copyFeedback(); }).id('feedback-copy')
    if (this.message) { Text(this.message).fontSize('13fp').fontColor(this.error ? $r('app.color.xq_warning') : $r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 }) }
  }
  @Builder
  private aboutContent() {
    Column({ space: 12 }) {
      Image($r('app.media.startIcon')).width(72).height(72).objectFit(ImageFit.Contain).draggable(false)
      Text($r('app.string.app_name')).fontSize('22fp').fontWeight(FontWeight.Bold).fontColor($r('app.color.xq_font_primary'))
      Text($r('app.string.support_29')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
    }.width('100%').padding(24).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
    Column({ space: 16 }) {
      Row({ space: 16 }) {
        Text($r('app.string.support_30')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
        Text(this.version).fontSize('14fp').fontFamily('XiaoQiaoDINRegular').fontColor($r('app.color.xq_font_primary'))
      }.width('100%')
      Divider().strokeWidth(0.5).color($r('app.color.xq_app_divider_subtle'))
      Row({ space: 16 }) {
        Text($r('app.string.support_31')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).layoutWeight(1)
        Text(FEEDBACK_EMAIL).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).copyOption(CopyOptions.LocalDevice)
      }.width('100%')
    }.width('100%').padding(16).borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
    Button({ type: ButtonType.Normal }) {
      Row({ space: 12 }) {
        Text($r('app.string.privacy_1')).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1).textAlign(TextAlign.Start)
        Image($r('app.media.lucide_chevron_right1')).width(16).height(16).draggable(false)
          .fillColor($r('app.color.xq_icon_secondary')).flexShrink(0)
      }.width('100%')
    }.width('100%').constraintSize({ minHeight: 52 }).padding(16).borderRadius(20)
      .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_card'))
      .onClick(() => { this.onOpenPrivacy(); }).id('about-privacy')
    // 工信部备案公示：灰色居中文字链接，点击用系统浏览器打开备案查询页。
    Text(ICP_RECORD_TEXT).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      .width('100%').textAlign(TextAlign.Center).padding({ top: 8 })
      .onClick(() => { this.openIcpRecord(); }).id('about-icp-record')
    if (this.versionError) {
      Text(this.versionError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 })
      Button($r('app.string.support_32'), { type: ButtonType.Capsule }).height(40).fontSize('14fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_card'))
        .enabled(!this.versionLoading).onClick(() => { this.loadVersion(); })
    }
  }
  private titleBarContent(): TitleBarContentOptions {
    const content: TitleBarContentOptions = {
      title: { mainTitle: supportTitle(this.kind) },
      divider: { showType: DividerShowType.OFF },
      backIcon: { action: () => { this.closePage(); } }
    };
    if (this.kind === 'help') {
      content.bottomBuilder = { builder: (): void => { this.helpSearchBar(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW };
    }
    return content;
  }
  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          if (this.kind === 'help') { this.helpContent() }
          else if (this.kind === 'feedback') { this.feedbackContent() }
          else { this.aboutContent() }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: this.titleBarContent(),
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM]).id('support-' + this.kind + '-page')
  }
}
