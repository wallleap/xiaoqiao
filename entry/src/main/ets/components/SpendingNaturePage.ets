import { deviceInfo } from '@kit.BasicServicesKit';
import { applyPopupMaterial, applySegmentMaterial } from '../presentation/materials/MaterialOptions';
import { common } from '@kit.AbilityKit';
import { ItemRestriction, SegmentButton, SegmentButtonOptions, SegmentButtonTextItem, window } from '@kit.ArkUI';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, HdsColorPicker, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { util } from '@kit.ArkTS';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { Diag } from '../data/Diag';
import { SPENDING_NATURE_COLORS, SpendingNatureProfile, isCustomNatureColor } from '../domain/model/SpendingNature';
import { spendingNatureBackground, spendingNatureText } from '../presentation/ledger/SpendingNatureStyles';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';
import { InlineFieldLabel } from './FormFieldContainer';
import { MascotIllustration } from './MascotIllustration';

const CUSTOM_COLOR_ID = 'spending-nature-custom-color';

@Component
export struct SpendingNaturePage {
  workspace: LedgerWorkspace | undefined = undefined;
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  @Prop @Watch('applyArchiveMaterial') segmentMaterial: SystemUiMaterial | undefined = undefined;
  onClose: () => void = () => {};
  onCreated: (id: string) => void = () => {};
  onFeedback: (message: string) => void = () => {};
  @State private values: SpendingNatureProfile[] = [];
  @State private loading: boolean = true;
  @State private showArchived: boolean = false;
  @State @Watch('archiveSelectionChanged') private archiveSelection: number[] = [0];
  @State private archiveOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: $r('app.string.accounts_2') }, { text: $r('app.string.accounts_3') }] as ItemRestriction<SegmentButtonTextItem>,
    fontSize: '13fp', selectedFontSize: '13fp',
    fontColor: $r('sys.color.font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
    backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
  });

  private archiveSelectionChanged(): void {
    const next = this.archiveSelection[0] === 1;
    if (next === this.showArchived) { return; }
    this.switchDirection = next ? 1 : -1;
    this.switchReveal = 0;
    this.showArchived = next;
    this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
      this.switchReveal = 1;
    });
  }

  /** 平级切换动效：内容淡入并沿切换方向位移归位（同首页全部/收入/支出）。 */
  @State private switchReveal: number = 1;
  @State private switchDirection: number = 1;

  @State private showEditor: boolean = false;
  @State private editorBottomInset: number = 0;
  @State private listBottomInset: number = 0;
  @State private editing: SpendingNatureProfile | undefined = undefined;
  @State private name: string = '';
  @State private nameFocused: boolean = false;
  @State private colorKey: string = 'neutral';
  @State private showColorPicker: boolean = false;
  @State private customColor: string = '#FF5425';
  @State private colorError: string = '';
  @State private busy: boolean = false;
  @State private error: string = '';
  private readonly scroller: Scroller = new Scroller();
  private readonly editorScroller: Scroller = new Scroller();

  aboutToAppear(): void { this.applyArchiveMaterial(); this.load(); this.measureListBottomInset(); }

  private applyArchiveMaterial(): void {
    const options = SegmentButtonOptions.tab({
      buttons: [{ text: $r('app.string.accounts_2') }, { text: $r('app.string.accounts_3') }] as ItemRestriction<SegmentButtonTextItem>,
      fontSize: '13fp', selectedFontSize: '13fp',
      fontColor: $r('sys.color.font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
      backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
    });
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.segmentMaterial !== undefined) { applySegmentMaterial(options, this.segmentMaterial); }
    }
    this.archiveOptions = options;
  }

  @Builder
  private archiveAction() {
    Row() {
      SegmentButton({ options: this.archiveOptions, selectedIndexes: $archiveSelection })
        .width(168).constraintSize({ maxWidth: '100%' }).id('spending-nature-toggle-archive')
    }.width('100%').justifyContent(FlexAlign.End).padding({ left: 160, right: 16 })
      .hitTestBehavior(HitTestMode.Transparent)
  }

  private visible(): SpendingNatureProfile[] {
    return this.values.filter((item: SpendingNatureProfile) => item.archived === this.showArchived);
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

  private async load(): Promise<void> {
    if (this.workspace === undefined) { this.loading = false; return; }
    this.loading = true; this.error = '';
    try { this.values = await this.workspace.spendingNatures(); }
    catch (_) { this.error = I18nText.get($r('app.string.nature_1')); }
    finally { this.loading = false; }
  }

  private beginCreate(): void {
    this.nameFocused = false;
    this.showColorPicker = false;
    this.editing = undefined; this.name = ''; this.colorKey = 'neutral'; this.error = ''; this.showEditor = true;
  }

  private beginEdit(item: SpendingNatureProfile): void {
    this.nameFocused = false;
    this.showColorPicker = false;
    this.editing = item; this.name = item.name; this.colorKey = item.colorKey; this.error = ''; this.showEditor = true;
  }

  private async save(): Promise<void> {
    if (this.busy || this.workspace === undefined) { return; }
    this.busy = true; this.error = '';
    try {
      if (this.editing === undefined) {
        const id = util.generateRandomUUID();
        await this.workspace.createSpendingNature({ id: id, name: this.name, colorKey: this.colorKey });
        this.onCreated(id);
      } else {
        await this.workspace.updateSpendingNature({ id: this.editing.id, name: this.name, colorKey: this.colorKey }, this.editing.revision);
      }
      this.values = await this.workspace.spendingNatures();
      this.showEditor = false;
    } catch (error) {
      const code = (error as Error).message;
      this.error = code === 'SPENDING_NATURE_NAME_EXISTS' ? I18nText.get($r('app.string.nature_2')) :
        code === 'SPENDING_NATURE_CHANGED' ? I18nText.get($r('app.string.nature_3')) :
        this.name.trim().length === 0 ? I18nText.get($r('app.string.nature_4')) : I18nText.get($r('app.string.nature_5'));
    } finally { this.busy = false; }
  }

  private async archive(item: SpendingNatureProfile): Promise<void> {
    if (this.busy || this.workspace === undefined) { return; }
    const archived = !item.archived;
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: archived ? $r('app.string.nature_6') : $r('app.string.nature_7'),
        message: archived ? $r('app.string.nature_8') : $r('app.string.nature_9'),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') },
          { text: archived ? $r('app.string.nature_10') : $r('app.string.nature_11'), color: $r('app.color.xq_font_emphasize') }]
      });
      if (result.index !== 1 || this.busy || this.workspace === undefined) { return; }
    } catch (error) {
      Diag.error('SpendingNaturePage.archiveDialog', error);
      return;
    }
    this.busy = true;
    this.error = '';
    try {
      await this.workspace.archiveSpendingNature(item.id, item.revision, archived);
      this.values = await this.workspace.spendingNatures();
    } catch (error) {
      Diag.error('SpendingNaturePage.archive', error);
      this.onFeedback(I18nText.get($r('app.string.nature_13')));
    } finally { this.busy = false; }
  }

  private async remove(item: SpendingNatureProfile): Promise<void> {
    const workspace = this.workspace;
    if (this.busy || workspace === undefined || item.builtIn || !item.archived) { return; }
    this.busy = true;
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({
        title: I18nText.get($r('app.string.nature_delete_title')).replace('%1$s', () => SeedNames.nature(item.name)),
        message: $r('app.string.nature_delete_confirm'),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') },
          { text: $r('app.string.catmgmt_13'), color: $r('app.color.xq_warning') }]
      });
      if (result.index !== 1) { return; }
      await workspace.deleteSpendingNature(item.id, item.revision);
      this.values = this.values.filter((value: SpendingNatureProfile) => value.id !== item.id);
    } catch (error) {
      Diag.error('SpendingNaturePage.remove', error);
      const code = (error as Error).message;
      this.onFeedback(I18nText.get(
        code === 'SPENDING_NATURE_HAS_TRANSACTIONS' ? $r('app.string.nature_delete_has_transactions') :
        code === 'SPENDING_NATURE_HAS_BUDGET' ? $r('app.string.nature_delete_has_budget') :
        code === 'SPENDING_NATURE_HAS_PREPAID' ? $r('app.string.nature_delete_has_prepaid') :
        code === 'SPENDING_NATURE_CHANGED' || code === 'SPENDING_NATURE_DELETE_UNAVAILABLE' ? $r('app.string.catmgmt_18') :
        $r('app.string.nature_delete_failed')));
    } finally { this.busy = false; }
  }

  private async measureListBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('SpendingNaturePage.measureListBottomInset', error as Error); }
    if (inset !== this.listBottomInset) { this.listBottomInset = inset; }
  }

  private async measureEditorBottomInset(): Promise<void> {
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.editorBottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) {
      Diag.error('SpendingNaturePage.measureEditorBottomInset', error);
      this.editorBottomInset = 0;
    }
  }

  private sheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 540, showClose: false, onAppear: () => { this.measureEditorBottomInset(); } };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  private moreMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.BottomRight };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
    }
    return options;
  }

  private moreMenu(item: SpendingNatureProfile): MenuElement[] {
    const menu: MenuElement[] = [
      { value: $r('app.string.catmgmt_33'), action: () => { if (!this.busy) { this.beginEdit(item); } } },
      { value: item.archived ? $r('app.string.nature_11') : $r('app.string.nature_10'), action: () => { this.archive(item); } }
    ];
    if (item.archived && !item.builtIn) {
      menu.push({ value: $r('app.string.catmgmt_13'), action: () => { this.remove(item); } });
    }
    return menu;
  }

  @Builder
  private natureRow(item: SpendingNatureProfile) {
    Row({ space: 12 }) {
      Column() {
        Row({ space: 12 }) {
          Text(SeedNames.nature(item.name)).fontSize('14fp').fontWeight(FontWeight.Regular).height(38)
            .fontColor(spendingNatureText(item.colorKey)).backgroundColor(spendingNatureBackground(item.colorKey))
            .padding({ left: 16, right: 16 }).borderRadius(19)
            .border({ width: 1.5, color: spendingNatureBackground(item.colorKey) })
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '100%' })
        }.width('100%')
      }.height(40).layoutWeight(1).justifyContent(FlexAlign.Center)
      if (item.builtIn) {
        Text($r('app.string.nature_14')).fontSize('10fp').fontColor($r('app.color.xq_font_tertiary'))
          .backgroundColor($r('app.color.xq_app_surface_page')).borderRadius(4)
          .padding({ left: 6, right: 6, top: 2, bottom: 2 }).flexShrink(0)
      }
      Row() {
        Button({ type: ButtonType.Circle }) {
          Image($r('app.media.lucide_ellipsis1')).width(20).height(20).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
        }.width(40).height(40).padding(0).backgroundColor(Color.Transparent)
          .enabled(!this.busy).id('spending-nature-more-' + item.id).accessibilityText(SeedNames.nature(item.name) + I18nText.get($r('app.string.nature_15')))
          .bindMenu(this.moreMenu(item), this.moreMenuOptions())
      }.width(40).height(40).flexShrink(0)
    }.alignItems(VerticalAlign.Center).padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
      .id('spending-nature-row-' + item.id)
  }

  private nativeColorPickerAvailable(): boolean {
    return ApiInfo.isHdsPatternStandardAvailable();
  }

  private openCustomColor(): void {
    this.getUIContext().getFocusController().clearFocus();
    this.colorError = '';
    this.customColor = isCustomNatureColor(this.colorKey) ? this.colorKey : '#FF5425';
    this.showColorPicker = true;
  }

  private normalizedPickerColor(value: string): string {
    return /^#FF[0-9a-fA-F]{6}$/i.test(value) ? '#' + value.substring(3) : value;
  }

  private acceptPickedColor(value: string): void {
    const normalized = this.normalizedPickerColor(value);
    if (!isCustomNatureColor(normalized)) { this.colorError = I18nText.get($r('app.string.nature_16')); return; }
    this.colorKey = normalized.toUpperCase(); this.customColor = this.colorKey;
    this.showColorPicker = false;
  }

  @Builder
  private customColorPicker() {
    Column({ space: 12 }) {
      Row({ space: 12 }) {
        Row().width(32).height(32).borderRadius(8)
          .backgroundColor(isCustomNatureColor(this.customColor) ? this.customColor : '#FF5425')
          .border({ width: 1, color: $r('app.color.xq_comp_divider') })
        TextInput({ text: this.customColor, placeholder: '#RRGGBB' }).layoutWeight(1).height(48).maxLength(7)
          .fontSize('14fp').placeholderFont({ size: '14fp' }).padding({ left: 14, right: 14 })
          .backgroundColor($r('app.color.xq_exchange_form_field_background')).borderRadius(12)
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') })
          .onChange((value: string) => { this.customColor = value; this.colorError = ''; })
      }.width('100%')
      if (this.colorError.length > 0) { Text(this.colorError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%') }
      Button($r('app.string.nature_17'), { type: ButtonType.Capsule }).width('100%').height(44)
        .fontSize('14fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
        .onClick(() => { this.acceptPickedColor(this.customColor); })
    }.width('100%')
  }

  @Builder
  private editorSheet() {
    HdsNavigation() {
      Column({ space: 12 }) {
        Scroll(this.editorScroller) {
        Column({ space: 16 }) {
          Row({ space: 12 }) {
            InlineFieldLabel({ label: I18nText.get($r('app.string.catmgmt_26')) })
            TextInput({ text: this.name, placeholder: $r('app.string.nature_20') }).layoutWeight(1).fontSize('14fp').height(48).maxLength(20)
              .fontColor($r('app.color.xq_font_primary')).placeholderFont({ size: '14fp' })
              .placeholderColor($r('app.color.xq_font_tertiary')).padding({ left: 14, right: 14 })
              .caretColor($r('app.color.xq_brand')).borderRadius(12)
              .backgroundColor($r('app.color.xq_exchange_form_field_background'))
              .border({ width: 1, color: this.nameFocused ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
              .onFocus(() => { this.nameFocused = true; }).onBlur(() => { this.nameFocused = false; })
              .id('spending-nature-name').onChange((value: string) => { this.name = value; this.error = ''; })
          }.width('100%').alignItems(VerticalAlign.Center)
          Text($r('app.string.nature_21')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
          Flex({ wrap: FlexWrap.Wrap }) {
            if (deviceInfo.apiAvailable('26.0.0')) {
              if (this.nativeColorPickerAvailable()) {
                Stack({ alignContent: Alignment.Center }) {
                  HdsColorPicker({ initialColor: isCustomNatureColor(this.colorKey) ? this.colorKey : this.customColor,
                    onColorSelected: (color: string) => { this.acceptPickedColor(color); } })
                    .width(24).height(24)
                    .accessibilityText($r('app.string.nature_22')).id(CUSTOM_COLOR_ID)
                }.width(44).height(44).margin({ right: 8, bottom: 8 })
              } else {
                Button('+', { type: ButtonType.Circle }).width(44).height(44).padding(0)
                  .fontSize('20fp').fontColor($r('app.color.xq_font_primary'))
                  .margin({ right: 8, bottom: 8 }).backgroundColor($r('app.color.xq_app_surface_page'))
                  .border({ width: 1, color: $r('app.color.xq_comp_divider') })
                  .accessibilityText($r('app.string.nature_22')).id(CUSTOM_COLOR_ID)
                  .onClick(() => { if (this.showColorPicker) { this.showColorPicker = false; } else { this.openCustomColor(); } })
              }
            } else {
              Button('+', { type: ButtonType.Circle }).width(44).height(44).padding(0)
                .fontSize('20fp').fontColor($r('app.color.xq_font_primary'))
                .margin({ right: 8, bottom: 8 }).backgroundColor($r('app.color.xq_app_surface_page'))
                .border({ width: 1, color: $r('app.color.xq_comp_divider') })
                .accessibilityText($r('app.string.nature_22')).id(CUSTOM_COLOR_ID)
                .onClick(() => { if (this.showColorPicker) { this.showColorPicker = false; } else { this.openCustomColor(); } })
            }
            ForEach(SPENDING_NATURE_COLORS, (color: string) => {
              Button({ type: ButtonType.Circle }) {
                Stack() {
                  // @SuppressWarnings compatibility
                  Circle().width(30).height(30).fill(spendingNatureText(color))
                  if (this.colorKey === color) {
                    Image($r('app.media.lucide_check1')).width(18).height(18).fillColor($r('app.color.xq_font_primary')).draggable(false)
                  }
                }.width(40).height(40).borderRadius(20)
                  .backgroundColor(this.colorKey === color ? spendingNatureBackground(color) : Color.Transparent)
              }.width(44).height(44).padding(0).margin({ right: 8, bottom: 8 }).backgroundColor(Color.Transparent)
                .accessibilityText(I18nText.get($r('app.string.nature_23')) + (SPENDING_NATURE_COLORS.indexOf(color) + 1))
                .accessibilityDescription(this.colorKey === color ? $r('app.string.catmgmt_29') : $r('app.string.catmgmt_30'))
                .id('spending-nature-color-' + color).onClick(() => { this.colorKey = color; })
            }, (color: string) => color + ':' + this.colorKey)
          }.width('100%')
          if (this.showColorPicker) { this.customColorPicker() }
          if (!this.showColorPicker && this.colorError.length > 0) {
            Text(this.colorError).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          }
          if (this.error.length > 0) {
            Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%')
          }
        }.width('100%')
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
        Row({ space: 12 }) {
          Button($r('app.string.calib_9'), { type: ButtonType.Capsule }).layoutWeight(1).height(44).fontSize('14fp')
            .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
            .enabled(!this.busy).onClick(() => { this.showEditor = false; })
          Button(this.busy ? $r('app.string.acctedit_37') : $r('app.string.budget_6'), { type: ButtonType.Capsule }).layoutWeight(1).height(44).fontSize('14fp')
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.busy)
            .id('spending-nature-save').onClick(() => { this.save(); })
        }.width('100%').margin({ bottom: this.editorBottomInset })
      }.padding({ left: 16, right: 16, top: 12, bottom: 0 }).width('100%').height('100%')
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .onAreaChange((previous: Area, current: Area) => {
          if (previous.width !== current.width || previous.height !== current.height) {
            this.measureEditorBottomInset();
          }
        })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: this.editing === undefined ? $r('app.string.nature_18') : $r('app.string.nature_19') },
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
          Text(this.showArchived ? $r('app.string.nature_24') : $r('app.string.nature_25'))
            .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            .padding({ left: 8, right: 8 })
          if (this.loading) {
            Text($r('app.string.adjhist_7')).fontSize('14fp').padding(24)
          } else if (this.error.length > 0 && this.values.length === 0) {
            Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_warning')).padding(16)
            Button($r('app.string.adjhist_8')).onClick(() => { this.load(); })
          } else {
            if (this.visible().length === 0) {
              Column({ space: 8 }) {
                MascotIllustration({ artwork: this.showArchived ? $r('app.media.mascot_budget_archive_empty') :
                  $r('app.media.mascot_budget_active_empty') })
                Text(this.showArchived ? $r('app.string.nature_26') : $r('app.string.nature_27'))
                  .fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                  .width('100%').textAlign(TextAlign.Center)
              }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
                .opacity(this.switchReveal)
                .translate({ x: (1 - this.switchReveal) * 28 * this.switchDirection })
            } else {
              Column({ space: 12 }) {
                ForEach(this.visible(), (item: SpendingNatureProfile) => {
                  this.natureRow(item)
                }, (item: SpendingNatureProfile) => item.id + ':' + item.revision)
              }.width('100%')
                .opacity(this.switchReveal)
                .translate({ x: (1 - this.switchReveal) * 28 * this.switchDirection })
            }
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 88 })
      }.id('spending-nature-scroll').width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        Row() {
          Button($r('app.string.nature_28'), { type: ButtonType.Capsule }).width('100%').height(48)
            .fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(!this.busy && !this.loading).id('spending-nature-create').onClick(() => { this.beginCreate(); })
        }.width('100%').constraintSize({ maxWidth: 640 })
          .padding({ left: 16, right: 16, top: 12, bottom: this.listBottomInset })
          .zIndex(1)
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.detail_31') }, stackBuilder: (): void => { this.archiveAction(); }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'spending-nature-close', action: () => { if (!this.busy) { this.onClose(); } } } },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showEditor, this.editorSheet(), this.sheetOptions()).id('spending-nature-page')
  }
}
