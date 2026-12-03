import { deviceInfo } from '@kit.BasicServicesKit';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, HdsColorPicker, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { util } from '@kit.ArkTS';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { TAG_COLORS, TagProfile, isCustomTagColor } from '../domain/model/TagProfile';
import { tagBackground, tagTextColor } from '../presentation/ledger/TagStyles';
import { I18nText } from '../utils/I18nText';
import { InlineFieldLabel } from './FormFieldContainer';
import { MascotIllustration } from './MascotIllustration';

const TAG_CREATE_ID = 'tag-create';

@Component
export struct TagManagementPage {
  workspace: LedgerWorkspace | undefined = undefined;
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  onClose: () => void = () => {};
  onCreated: (id: string) => void = () => {};
  @State private values: TagProfile[] = [];
  @State private loading: boolean = true;
  @State private showEditor: boolean = false;
  @State private editing: TagProfile | undefined = undefined;
  @State private name: string = '';
  @State private nameFocused: boolean = false;
  @State private colorKey: string = 'brand';
  @State private busy: boolean = false;
  @State private error: string = '';
  private readonly scroller: Scroller = new Scroller();
  private readonly editorScroller: Scroller = new Scroller();

  aboutToAppear(): void { this.load(); }

  private statusBarColor(): string {
    const host = this.getUIContext().getHostContext();
    if (host === undefined) { return '#E5000000'; }
    try {
      return '#' + (host.resourceManager.getColorSync($r('app.color.xq_font_primary').id) >>> 0).toString(16).padStart(8, '0');
    } catch (_) {
      return '#E5000000';
    }
  }

  private async load(): Promise<void> {
    if (this.workspace === undefined) { this.loading = false; return; }
    this.loading = true;
    this.error = '';
    try { this.values = await this.workspace.tags(); }
    catch (_) { this.error = I18nText.get($r('app.string.tag_1')); }
    finally { this.loading = false; }
  }

  private beginCreate(): void {
    this.editing = undefined;
    this.name = '';
    this.colorKey = 'brand';
    this.error = '';
    this.nameFocused = false;
    this.showEditor = true;
  }

  private beginEdit(item: TagProfile): void {
    this.editing = item;
    this.name = item.name;
    this.colorKey = item.colorKey;
    this.error = '';
    this.nameFocused = false;
    this.showEditor = true;
  }

  private async save(): Promise<void> {
    if (this.busy || this.workspace === undefined) { return; }
    this.busy = true;
    this.error = '';
    try {
      if (this.editing === undefined) {
        const id = util.generateRandomUUID();
        await this.workspace.createTag({ id: id, name: this.name, colorKey: this.colorKey });
        this.onCreated(id);
      } else {
        await this.workspace.updateTag({ id: this.editing.id, name: this.name, colorKey: this.colorKey }, this.editing.revision);
      }
      this.values = await this.workspace.tags();
      this.showEditor = false;
    } catch (error) {
      const code = (error as Error).message;
      this.error = code === 'TAG_NAME_EXISTS' ? I18nText.get($r('app.string.tag_2')) :
        code === 'TAG_CHANGED' ? I18nText.get($r('app.string.tag_3')) :
        this.name.trim().length === 0 ? I18nText.get($r('app.string.tag_4')) : I18nText.get($r('app.string.nature_5'));
    } finally { this.busy = false; }
  }

  private remove(item: TagProfile): void {
    if (this.busy || this.workspace === undefined) { return; }
    this.getUIContext().getPromptAction().showDialog({
      title: $r('app.string.tag_5'),
      message: I18nText.format($r('app.string.tagmgmt_delete_confirm'), item.name),
      buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_secondary') },
        { text: $r('app.string.catmgmt_13'), color: $r('app.color.xq_warning') }]
    }).then(async (result) => {
      if (result.index !== 1 || this.workspace === undefined) { return; }
      this.busy = true;
      this.error = '';
      try {
        await this.workspace.deleteTag(item.id, item.revision);
        this.values = await this.workspace.tags();
      } catch (_) { this.error = I18nText.get($r('app.string.tag_6')); }
      finally { this.busy = false; }
    }).catch(() => {});
  }

  private sheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 440, showClose: false };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  private nativeColorPickerAvailable(): boolean {
    return ApiInfo.isHdsPatternStandardAvailable();
  }

  private acceptPickedColor(value: string): void {
    const normalized = /^#FF[0-9a-fA-F]{6}$/i.test(value) ? '#' + value.substring(3) : value;
    if (!isCustomTagColor(normalized)) { this.error = I18nText.get($r('app.string.tag_7')); return; }
    this.colorKey = normalized.toUpperCase();
    this.error = '';
  }

  @Builder
  private editorSheet() {
    HdsNavigation() {
      Scroll(this.editorScroller) {
        Column({ space: 16 }) {
          Row({ space: 12 }) {
            InlineFieldLabel({ label: I18nText.get($r('app.string.tag_10')) })
            TextInput({ text: this.name, placeholder: $r('app.string.tag_11') }).layoutWeight(1).fontSize('14fp').height(48).maxLength(20)
              .fontColor($r('app.color.xq_font_primary')).placeholderFont({ size: '14fp' })
              .placeholderColor($r('app.color.xq_font_tertiary')).padding({ left: 14, right: 14 })
              .caretColor($r('app.color.xq_brand')).borderRadius(12).backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: this.nameFocused ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
              .onFocus(() => { this.nameFocused = true; }).onBlur(() => { this.nameFocused = false; })
              .id('tag-name').onChange((value: string) => { this.name = value; this.error = ''; })
          }.width('100%').alignItems(VerticalAlign.Center)
          Text($r('app.string.nature_21')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            if (deviceInfo.apiAvailable('26.0.0')) {
              if (this.nativeColorPickerAvailable()) {
                Stack({ alignContent: Alignment.Center }) {
                  HdsColorPicker({ initialColor: isCustomTagColor(this.colorKey) ? this.colorKey : '#FF5425',
                    onColorSelected: (color: string) => { this.acceptPickedColor(color); } })
                    .width(24).height(24).accessibilityText($r('app.string.tag_12')).id('tag-custom-color')
                }.width(44).height(44).margin({ right: 8, bottom: 8 })
              }
            }
            ForEach(TAG_COLORS, (color: string) => {
              Button({ type: ButtonType.Circle }) {
                Stack() {
                  // @SuppressWarnings compatibility
                  Circle().width(24).height(24).fill(tagTextColor(color))
                  if (this.colorKey === color) {
                    Image($r('app.media.lucide_check1')).width(16).height(16).fillColor($r('app.color.xq_font_primary')).draggable(false)
                  }
                }.width(36).height(36).borderRadius(18)
                  .backgroundColor(this.colorKey === color ? tagBackground(color) : Color.Transparent)
              }.width(44).height(44).padding(0).backgroundColor(Color.Transparent)
                .margin({ right: 8, bottom: 8 }).id('tag-color-' + color)
                .accessibilityText(I18nText.get($r('app.string.tag_13')) + (TAG_COLORS.indexOf(color) + 1))
                .accessibilityDescription(this.colorKey === color ? $r('app.string.catmgmt_29') : $r('app.string.catmgmt_30'))
                .onClick(() => { this.colorKey = color; })
            }, (color: string) => color)
          }.width('100%')
          if (!this.nativeColorPickerAvailable()) {
            TextInput({ text: isCustomTagColor(this.colorKey) ? this.colorKey : '', placeholder: $r('app.string.tag_14') })
              .width('100%').height(48).maxLength(7).fontSize('14fp').placeholderFont({ size: '14fp' }).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
              .onChange((value: string) => { if (isCustomTagColor(value)) { this.acceptPickedColor(value); } })
          }
          if (this.error.length > 0) {
            Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          }
          Row({ space: 12 }) {
            Button($r('app.string.calib_9'), { type: ButtonType.Capsule }).layoutWeight(1).height(44)
              .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
              .enabled(!this.busy).onClick(() => { this.showEditor = false; })
            Button(this.busy ? $r('app.string.acctedit_37') : $r('app.string.budget_6'), { type: ButtonType.Capsule }).layoutWeight(1).height(44)
              .fontColor(Color.White).backgroundColor($r('app.color.xq_brand')).enabled(!this.busy)
              .id('tag-save').onClick(() => { this.save(); })
          }.width('100%')
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 16 })
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: this.editing === undefined ? $r('app.string.tag_8') : $r('app.string.tag_9') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showEditor = false; }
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
      .bindToScrollable([this.editorScroller])
  }

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
        Column({ space: 16 }) {
          Text($r('app.string.tag_15')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          Row() {
            Text($r('app.string.tag_16')).fontSize('16fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_primary'))
            Text(I18nText.format($r('app.string.catmgmt_count'), this.values.length)).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).margin({ left: 8 })
          }.width('100%').padding({ left: 8, right: 8 })
          if (this.loading) {
            Text($r('app.string.adjhist_7')).fontSize('14fp').padding(24)
          } else if (this.error.length > 0 && this.values.length === 0) {
            Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_warning')).padding(16)
            Button($r('app.string.adjhist_8')).onClick(() => { this.load(); })
          } else if (this.values.length === 0) {
            Column({ space: 8 }) {
              MascotIllustration({ artwork: $r('app.media.mascot_tags_empty') })
              Text($r('app.string.tag_18')).fontSize('16fp').fontColor($r('app.color.xq_font_primary'))
                .width('100%').textAlign(TextAlign.Center)
              Text($r('app.string.tag_19')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').textAlign(TextAlign.Center)
            }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
          } else {
            Column() {
              ForEach(this.values, (item: TagProfile, index: number) => {
                Row({ space: 10 }) {
                  // @SuppressWarnings compatibility
                  Circle().width(8).height(8).fill(tagTextColor(item.colorKey)).flexShrink(0)
                  Text('#' + item.name).fontSize('16fp').fontColor($r('app.color.xq_font_primary')).maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                  Button($r('app.string.catmgmt_33'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
                    .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
                    .enabled(!this.busy).id('tag-edit-' + item.id).onClick(() => { this.beginEdit(item); })
                  Button($r('app.string.catmgmt_13'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
                    .fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
                    .enabled(!this.busy).id('tag-delete-' + item.id).onClick(() => { this.remove(item); })
                }.padding({ left: 16, right: 16, top: 10, bottom: 10 }).constraintSize({ minHeight: 60 }).width('100%')
                  .alignItems(VerticalAlign.Center).id('tag-row-' + item.id)
                if (index < this.values.length - 1) {
                  Divider().color($r('app.color.xq_comp_divider')).margin({ left: 34, right: 16 })
                }
              }, (item: TagProfile) => item.id + ':' + item.revision)
            }.width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.id('tag-scroll').width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        Row() {
          Button($r('app.string.tag_8'), { type: ButtonType.Capsule }).width('100%').height(48).fontSize('15fp')
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(!this.busy && !this.loading)
            .id(TAG_CREATE_ID).onClick(() => { this.beginCreate(); })
        }.width('100%').constraintSize({ maxWidth: 640 })
          .padding({ left: 16, right: 16, top: 12, bottom: 8 })
          .zIndex(1)
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        content: { title: { mainTitle: $r('app.string.detail_34') }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'tag-close', action: () => { if (!this.busy) { this.onClose(); } } } },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(),
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() },
        { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showEditor, this.editorSheet(), this.sheetOptions()).id('tag-page')
  }
}
