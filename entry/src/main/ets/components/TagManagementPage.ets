import { deviceInfo } from '@kit.BasicServicesKit';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, HdsColorPicker, HdsNavigationMenuItemOptions, IconStyleMode, TextStyleMode, TitleBarContentOptions } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { util } from '@kit.ArkTS';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { TAG_COLORS, TagCommand, TagProfile, isCustomTagColor } from '../domain/model/TagProfile';
import { tagBackground, tagTextColor } from '../presentation/ledger/TagStyles';
import { groupTags, TagGroup } from '../presentation/ledger/TagGroups';
import { TAG_PRESETS, TagPreset, TagPresetGroup } from '../presentation/ledger/TagPresets';
import { Diag } from '../data/Diag';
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
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private values: TagProfile[] = [];
  @State private loading: boolean = true;
  @State private showEditor: boolean = false;
  @State private pane: string = 'editor';
  @State private groupName: string = '';
  @State private groupInput: string = '';
  @State private groupFocused: boolean = false;
  @State private recommendationKeys: string[] = [];
  @State private bottomInset: number = 0;
  @State private pageError: string = '';
  @State private feedback: string = '';
  private valuesBookId: string = '';
  private recommendationBookId: string = '';
  @State private editing: TagProfile | undefined = undefined;
  @State private name: string = '';
  @State private nameFocused: boolean = false;
  @State private colorKey: string = 'brand';
  @State private busy: boolean = false;
  @State private error: string = '';
  private readonly scroller: Scroller = new Scroller();
  private readonly editorScroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.onRegisterBack((): boolean => this.navigateBack());
    this.load();
    this.measureBottomInset();
  }

  aboutToDisappear(): void { this.onRegisterBack((): boolean => false); }

  private navigateBack(): boolean {
    if (this.busy) { return true; }
    if (!this.showEditor) { return false; }
    if (this.pane === 'groups') { this.leaveGroups(); }
    else { this.showEditor = false; }
    return true;
  }

  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('tag.sheetInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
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

  private async load(afterSave: boolean = false): Promise<void> {
    if (this.workspace === undefined) { this.loading = false; return; }
    this.loading = true;
    this.pageError = '';
    try {
      this.values = await this.workspace.tags();
      this.valuesBookId = this.workspace.bookId();
    } catch (error) {
      Diag.error('tag.load', error as Error);
      this.pageError = I18nText.get(afterSave ? $r('app.string.tag_recommend_refresh_failed') : $r('app.string.tag_1'));
    } finally { this.loading = false; }
  }

  private openEditor(): void {
    this.pane = 'editor';
    this.error = '';
    this.nameFocused = false;
    this.showEditor = true;
  }

  private beginCreate(): void {
    this.editing = undefined;
    this.name = '';
    this.colorKey = 'brand';
    this.groupName = '';
    this.openEditor();
  }

  private beginEdit(item: TagProfile): void {
    this.editing = item;
    this.name = item.name;
    this.colorKey = item.colorKey;
    this.groupName = item.groupName;
    this.openEditor();
  }

  private openGroups(): void {
    if (this.busy) { return; }
    this.getUIContext().getFocusController().clearFocus();
    this.groupInput = '';
    this.groupFocused = false;
    this.error = '';
    this.editorScroller.scrollEdge(Edge.Top);
    this.pane = 'groups';
  }

  private leaveGroups(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.error = '';
    this.editorScroller.scrollEdge(Edge.Top);
    this.pane = 'editor';
  }

  private chooseGroup(name: string): void {
    this.groupName = name;
    this.leaveGroups();
  }

  private useGroupInput(): void {
    const name = this.groupInput.trim();
    if (!name || name.length > 20) {
      this.error = I18nText.get($r('app.string.tag_group_invalid'));
    } else if (name === I18nText.get($r('app.string.tag_group_ungrouped'))) {
      this.error = I18nText.get($r('app.string.tag_group_reserved'));
    } else {
      this.chooseGroup(name);
    }
  }

  private openRecommendations(): void {
    if (!this.valuesBookId || this.busy || this.loading || this.pageError.length > 0) { return; }
    this.recommendationBookId = this.valuesBookId;
    this.recommendationKeys = [];
    this.error = '';
    this.feedback = '';
    this.pane = 'recommend';
    this.showEditor = true;
  }

  private hasPreset(preset: TagPreset): boolean {
    const name = I18nText.get(preset.name).trim();
    return this.values.some((tag: TagProfile) => tag.name === name);
  }

  private togglePreset(preset: TagPreset): void {
    if (this.busy || this.hasPreset(preset)) { return; }
    this.recommendationKeys = this.recommendationKeys.includes(preset.key) ?
      this.recommendationKeys.filter((key: string) => key !== preset.key) : [...this.recommendationKeys, preset.key];
  }

  private hasAvailablePresets(): boolean {
    return TAG_PRESETS.some((group: TagPresetGroup) => group.tags.some((preset: TagPreset) => !this.hasPreset(preset)));
  }

  private async addRecommendations(all: boolean = false): Promise<void> {
    if (this.busy || this.workspace === undefined || (all ? !this.hasAvailablePresets() : !this.recommendationKeys.length)) { return; }
    this.busy = true;
    this.error = '';
    try {
      const commands: TagCommand[] = [];
      for (const group of TAG_PRESETS) {
        for (const preset of group.tags) {
          // The repository still rechecks names inside the write transaction.
          if (all ? !this.hasPreset(preset) : this.recommendationKeys.includes(preset.key)) {
            commands.push({ id: util.generateRandomUUID(), name: I18nText.get(preset.name),
              groupName: I18nText.get(group.name), colorKey: group.colorKey });
          }
        }
      }
      const result = await this.workspace.addRecommendedTags(this.recommendationBookId, commands);
      this.showEditor = false;
      this.feedback = I18nText.format($r('app.string.tag_recommend_added'), result.added, result.skipped);
      await this.load(true);
    } catch (error) {
      Diag.error('tag.addRecommendations', error as Error);
      if ((error as Error).message === 'TAG_BOOK_CHANGED') {
        this.showEditor = false;
        this.values = [];
        this.feedback = I18nText.get($r('app.string.tag_recommend_book_changed'));
        await this.load();
      } else {
        this.error = I18nText.get($r('app.string.tag_recommend_failed'));
      }
    } finally { this.busy = false; }
  }

  private async save(): Promise<void> {
    if (this.busy || this.workspace === undefined) { return; }
    this.busy = true;
    this.error = '';
    try {
      if (this.editing === undefined) {
        const id = util.generateRandomUUID();
        await this.workspace.createTag({ id: id, name: this.name, colorKey: this.colorKey, groupName: this.groupName });
        this.onCreated(id);
      } else {
        await this.workspace.updateTag({ id: this.editing.id, name: this.name, colorKey: this.colorKey,
          groupName: this.groupName }, this.editing.revision);
      }
      this.showEditor = false;
      await this.load(true);
    } catch (error) {
      Diag.error('tag.save', error as Error);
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
      if (this.busy) { return; }
      this.busy = true;
      this.pageError = '';
      try {
        await this.workspace.deleteTag(item.id, item.revision);
        await this.load();
      } catch (error) {
        Diag.error('tag.delete', error as Error);
        this.pageError = I18nText.get($r('app.string.tag_6'));
      } finally { this.busy = false; }
    }).catch((error: Error) => { Diag.error('tag.deleteDialog', error); });
  }

  private sheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 520, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      onAppear: () => { this.measureBottomInset(); },
      onWillDismiss: (action: DismissSheetAction) => {
        if (this.busy) { return; }
        if (action.reason === DismissReason.PRESS_BACK && this.pane === 'groups') { this.leaveGroups(); return; }
        action.dismiss();
        this.showEditor = false;
      } };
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
    if (this.busy) { return; }
    const normalized = /^#FF[0-9a-fA-F]{6}$/i.test(value) ? '#' + value.substring(3) : value;
    if (!isCustomTagColor(normalized)) { this.error = I18nText.get($r('app.string.tag_7')); return; }
    this.colorKey = normalized.toUpperCase();
    this.error = '';
  }

  private sheetTitle(): TitleBarContentOptions {
    const content: TitleBarContentOptions = {
      title: { mainTitle: this.pane === 'recommend' ? $r('app.string.tag_recommend') : this.pane === 'groups' ?
        $r('app.string.tag_group_field') : this.editing === undefined ? $r('app.string.tag_8') : $r('app.string.tag_9') },
      divider: { showType: DividerShowType.OFF }
    };
    if (this.pane === 'groups') {
      content.backIcon = { label: $r('app.string.curr_16'), action: (): void => { this.navigateBack(); } };
    } else {
      const items: HdsNavigationMenuItemOptions[] = [];
      if (this.pane === 'recommend') {
        items.push({ content: {
          icon: $r('app.string.tag_recommend_add_all'), label: $r('app.string.tag_recommend_add_all'),
          type: TextStyleMode.NORMAL, componentId: 'tag-recommend-add-all', isEnabled: !this.busy && this.hasAvailablePresets(),
          action: (): void => { this.addRecommendations(true); }
        } });
      }
      items.push({ content: { icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
        isEnabled: !this.busy, action: (): void => { this.navigateBack(); } } });
      content.menu = { value: items };
    }
    return content;
  }

  @Builder
  private editorSheet() {
    HdsNavigation() {
      Column() {
        Scroll(this.editorScroller) {
          Column({ space: 16 }) {
            if (this.pane === 'groups') { this.groupPicker() }
            else if (this.pane === 'recommend') { this.recommendations() }
            else { this.editorForm() }
          }.width('100%').padding({ top: 12, bottom: this.bottomInset })
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        if (this.pane === 'recommend') {
          Column({ space: 8 }) {
            this.sheetError()
            Button(this.busy ? I18nText.get($r('app.string.acctedit_37')) :
              I18nText.format($r('app.string.tag_recommend_add'), this.recommendationKeys.length), { type: ButtonType.Capsule })
              .width('100%').constraintSize({ minHeight: 44 }).fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
              .enabled(!this.busy && this.recommendationKeys.length > 0).id('tag-recommend-add')
              .onClick(() => { this.addRecommendations(); })
          }.width('100%').padding({ bottom: this.bottomInset })
        }
      }.width('100%').height('100%').padding({ left: 16, right: 16 })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .onSizeChange(() => { this.measureBottomInset(); })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: this.sheetTitle(),
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') },
            backIconStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') },
            backIconStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      }).bindToScrollable([this.editorScroller])
  }

  @Builder
  private sheetError() {
    if (this.error.length > 0) {
      Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
    }
  }

  @Builder
  private groupChoice(name: string, label: string, id: string) {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 8 }) {
        Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
        if (this.groupName === name) {
          Image($r('app.media.lucide_check1')).width(18).height(18).fillColor($r('app.color.xq_brand')).draggable(false)
        }
      }.width('100%').padding({ left: 14, right: 14, top: 8, bottom: 8 }).constraintSize({ minHeight: 48 })
    }.width('100%').padding(0).backgroundColor($r('app.color.xq_exchange_form_field_background'))
      .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12).accessibilityText(label)
      .accessibilityDescription(this.groupName === name ? $r('app.string.catmgmt_29') : $r('app.string.catmgmt_30'))
      .id(id).onClick(() => { this.chooseGroup(name); })
  }

  @Builder
  private groupPicker() {
    Column({ space: 8 }) {
      this.groupChoice('', I18nText.get($r('app.string.tag_group_ungrouped')), 'tag-group-none')
      ForEach(groupTags(this.values).filter((group: TagGroup<TagProfile>) => group.name.length > 0), (group: TagGroup<TagProfile>) => {
        this.groupChoice(group.name, group.name, 'tag-group-option-' + group.name)
      }, (group: TagGroup<TagProfile>) => group.name)
    }.width('100%')
    Column({ space: 8 }) {
      Text($r('app.string.tag_group_create')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      TextInput({ text: this.groupInput, placeholder: $r('app.string.tag_group_placeholder') })
        .width('100%').height(48).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
        .placeholderFont({ size: '14fp' }).placeholderColor($r('app.color.xq_font_tertiary'))
        .padding({ left: 14, right: 14 }).caretColor($r('app.color.xq_brand')).borderRadius(12)
        .backgroundColor($r('app.color.xq_exchange_form_field_background'))
        .border({ width: 1, color: this.groupFocused ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
        .onFocus(() => { this.groupFocused = true; }).onBlur(() => { this.groupFocused = false; })
        .accessibilityText($r('app.string.tag_group_create')).id('tag-group-name')
        .onChange((value: string) => { this.groupInput = value; this.error = ''; })
      this.sheetError()
      Button($r('app.string.tag_group_use'), { type: ButtonType.Capsule }).width('100%').constraintSize({ minHeight: 44 })
        .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary'))
        .backgroundColor($r('app.color.xq_brand')).id('tag-group-use').onClick(() => { this.useGroupInput(); })
    }.width('100%').padding(12).borderRadius(16).backgroundColor($r('app.color.xq_exchange_form_panel_background'))
      .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
  }

  @Builder
  private recommendations() {
    ForEach(TAG_PRESETS, (group: TagPresetGroup) => {
      Column({ space: 8 }) {
        Text(group.name).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_secondary'))
          .width('100%').padding({ left: 8, right: 8 })
        Column() {
          ForEach(group.tags, (preset: TagPreset) => {
            Button({ type: ButtonType.Normal }) {
              Row({ space: 8 }) {
                Text(preset.name).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
                if (this.hasPreset(preset)) {
                  Text($r('app.string.tag_recommend_exists')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                } else if (this.recommendationKeys.includes(preset.key)) {
                  Image($r('app.media.lucide_check1')).width(18).height(18)
                    .fillColor($r('app.color.xq_brand')).draggable(false).hitTestBehavior(HitTestMode.None)
                }
              }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: 14, right: 14, top: 8, bottom: 8 })
            }.width('100%').padding(0).borderRadius(12).backgroundColor(Color.Transparent)
              .enabled(!this.busy && !this.hasPreset(preset)).accessibilityText(preset.name).accessibilityDescription(this.hasPreset(preset) ? $r('app.string.tag_recommend_exists') :
                this.recommendationKeys.includes(preset.key) ? $r('app.string.catmgmt_29') : $r('app.string.catmgmt_30'))
              .id('tag-preset-' + preset.key).onClick(() => { this.togglePreset(preset); })
          }, (preset: TagPreset) => preset.key)
        }.width('100%').borderRadius(16).backgroundColor($r('app.color.xq_exchange_form_panel_background'))
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).clip(true)
      }.width('100%')
    }, (group: TagPresetGroup) => group.key)
  }

  @Builder
  private editorForm() {
        Column({ space: 16 }) {
          Row({ space: 12 }) {
            InlineFieldLabel({ label: I18nText.get($r('app.string.tag_10')) })
            TextInput({ text: this.name, placeholder: $r('app.string.tag_11') }).layoutWeight(1).fontSize('14fp').height(48).maxLength(20)
              .fontColor($r('app.color.xq_font_primary')).placeholderFont({ size: '14fp' })
              .placeholderColor($r('app.color.xq_font_tertiary')).padding({ left: 14, right: 14 })
              .caretColor($r('app.color.xq_brand')).borderRadius(12).backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: this.nameFocused ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
              .onFocus(() => { this.nameFocused = true; }).onBlur(() => { this.nameFocused = false; })
              .enabled(!this.busy).id('tag-name').onChange((value: string) => { this.name = value; this.error = ''; })
          }.width('100%').alignItems(VerticalAlign.Center)
          Row({ space: 12 }) {
            InlineFieldLabel({ label: I18nText.get($r('app.string.tag_group_field')) })
            Button({ type: ButtonType.Normal }) {
              Row({ space: 8 }) {
                Text(this.groupName || I18nText.get($r('app.string.tag_group_ungrouped'))).fontSize('14fp')
                  .fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
                Image($r('app.media.lucide_chevron_right1')).width(16).height(16)
                  .fillColor($r('app.color.xq_icon_secondary')).draggable(false)
              }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: 14, right: 14, top: 8, bottom: 8 })
            }.layoutWeight(1).padding(0).backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12).enabled(!this.busy)
              .accessibilityDescription($r('app.string.tag_group_field')).id('tag-group-field').onClick(() => { this.openGroups(); })
          }.width('100%')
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
            }, (color: string) => color + ':' + this.colorKey)
          }.width('100%')
          if (!this.nativeColorPickerAvailable()) {
            TextInput({ text: isCustomTagColor(this.colorKey) ? this.colorKey : '', placeholder: $r('app.string.tag_14') })
              .width('100%').height(48).maxLength(7).fontSize('14fp').placeholderFont({ size: '14fp' }).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
              .onChange((value: string) => { if (isCustomTagColor(value)) { this.acceptPickedColor(value); } })
          }
          this.sheetError()
          Row({ space: 12 }) {
            Button($r('app.string.calib_9'), { type: ButtonType.Capsule }).layoutWeight(1).height(44)
              .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
              .enabled(!this.busy).onClick(() => { this.showEditor = false; })
            Button(this.busy ? $r('app.string.acctedit_37') : $r('app.string.budget_6'), { type: ButtonType.Capsule }).layoutWeight(1).height(44)
              .fontSize('14fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.busy)
              .id('tag-save').onClick(() => { this.save(); })
          }.width('100%')
        }.width('100%').padding(12).borderRadius(16).backgroundColor($r('app.color.xq_exchange_form_panel_background'))
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
  }

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
        Column({ space: 16 }) {
          Text($r('app.string.tag_15')).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          Row({ space: 8 }) {
            Column({ space: 2 }) {
              Text($r('app.string.tag_16')).fontSize('16fp').fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.xq_font_primary'))
              Text(I18nText.format($r('app.string.catmgmt_count'), this.values.length)).fontSize('12fp')
                .fontColor($r('app.color.xq_font_tertiary'))
            }.alignItems(HorizontalAlign.Start).layoutWeight(1)
            Button($r('app.string.tag_recommend'), { type: ButtonType.Capsule }).constraintSize({ minHeight: 40 })
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_emphasize'))
              .backgroundColor(Color.Transparent).enabled(!this.busy && !this.loading && !this.pageError.length)
              .id('tag-recommend-open').onClick(() => { this.openRecommendations(); })
          }.width('100%').padding({ left: 8, right: 8 })
          if (this.feedback.length > 0) {
            Text(this.feedback).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              .width('100%').padding({ left: 8, right: 8 }).id('tag-feedback')
          }
          if (this.pageError.length > 0) {
            Column({ space: 8 }) {
              Text(this.pageError).fontSize('14fp').fontColor($r('app.color.xq_warning')).width('100%')
              Button($r('app.string.adjhist_8'), { type: ButtonType.Capsule }).constraintSize({ minHeight: 40 })
                .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary'))
                .backgroundColor($r('app.color.xq_brand')).enabled(!this.busy && !this.loading).onClick(() => { this.load(); })
            }.width('100%').padding({ left: 8, right: 8 }).alignItems(HorizontalAlign.Start)
          }
          if (this.loading && this.values.length === 0) {
            Text($r('app.string.adjhist_7')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).padding(24)
          } else if (this.values.length === 0 && !this.pageError.length) {
            Column({ space: 8 }) {
              MascotIllustration({ artwork: $r('app.media.mascot_tags_empty') })
              Text($r('app.string.tag_18')).fontSize('16fp').fontColor($r('app.color.xq_font_primary'))
                .width('100%').textAlign(TextAlign.Center)
              Text($r('app.string.tag_19')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').textAlign(TextAlign.Center)
            }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
          } else if (this.values.length > 0) {
            ForEach(groupTags(this.values), (group: TagGroup<TagProfile>) => {
              Column({ space: 8 }) {
                Text(I18nText.format($r('app.string.tag_group_section'),
                  group.name || I18nText.get($r('app.string.tag_group_ungrouped')), group.tags.length))
                  .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_secondary'))
                  .width('100%').padding({ left: 8, right: 8 }).id('tag-group-section-' + group.name)
                Column() {
                  ForEach(group.tags, (item: TagProfile, index: number) => {
                Row({ space: 10 }) {
                  // @SuppressWarnings compatibility
                  Circle().width(8).height(8).fill(tagTextColor(item.colorKey)).flexShrink(0)
                  Text('#' + item.name).fontSize('16fp').fontColor($r('app.color.xq_font_primary')).maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis }).layoutWeight(1)
                  Button($r('app.string.catmgmt_33'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
                    .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
                    .enabled(!this.busy && !this.loading).id('tag-edit-' + item.id).onClick(() => { this.beginEdit(item); })
                  Button($r('app.string.catmgmt_13'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
                    .fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
                    .enabled(!this.busy && !this.loading).id('tag-delete-' + item.id).onClick(() => { this.remove(item); })
                }.padding({ left: 16, right: 16, top: 10, bottom: 10 }).constraintSize({ minHeight: 60 }).width('100%')
                  .alignItems(VerticalAlign.Center).id('tag-row-' + item.id)
                    if (index < group.tags.length - 1) {
                      Divider().color($r('app.color.xq_comp_divider')).margin({ left: 34, right: 16 })
                    }
                  }, (item: TagProfile) => item.id + ':' + item.revision)
                }.width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
              }.width('100%')
            }, (group: TagGroup<TagProfile>) => JSON.stringify([group.name, group.tags.map((item: TagProfile) => item.id + ':' + item.revision)]))
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 88 })
      }.id('tag-scroll').width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        Row() {
          Button($r('app.string.tag_8'), { type: ButtonType.Capsule }).width('100%').height(48).fontSize('14fp')
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(!this.busy && !this.loading)
            .id(TAG_CREATE_ID).onClick(() => { this.beginCreate(); })
        }.width('100%').constraintSize({ maxWidth: 640 })
          .padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
          .zIndex(1)
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.detail_34') }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'tag-close', action: () => { if (!this.navigateBack()) { this.onClose(); } } } },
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
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showEditor, this.editorSheet(), this.sheetOptions()).id('tag-page')
  }
}
