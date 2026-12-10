import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode, BottomBuilderShowType } from '@kit.UIDesignKit';
import { ItemRestriction, LengthMetrics, SegmentButton, SegmentButtonOptions, SegmentButtonTextItem, window } from '@kit.ArkUI';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { TransactionTagBatchResult, TransactionTagChoice } from '../domain/model/EntryTagging';
import { TagChoice } from '../domain/model/LedgerSnapshot';
import { TagProfile } from '../domain/model/TagProfile';
import { groupTags, TagGroup } from '../presentation/ledger/TagGroups';
import { tagBackground, tagTextColor } from '../presentation/ledger/TagStyles';
import { applySegmentMaterial } from '../presentation/materials/MaterialOptions';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { Diag } from '../data/Diag';
import { SearchField } from './FormFieldContainer';

@Component
export struct TransactionTagSheet {
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop mode: 'single' | 'batch' = 'single';
  @Prop transactionId: string = '';
  @Prop @Watch('reload') requestToken: number = 0;
  chipMaterial: SystemUiMaterial | undefined = undefined;
  segmentMaterial: SystemUiMaterial | undefined = undefined;
  resolveTargets: () => Promise<string[]> = async (): Promise<string[]> => [];
  onClose: () => void = () => {};
  onSingleSaved: () => void = () => {};
  onBatchApplied: (result: TransactionTagBatchResult) => void = () => {};

  @State private loading: boolean = true;
  @State private saving: boolean = false;
  @State private error: string = '';
  @State private activeTags: TagChoice[] = [];
  @State private linkedTags: TagChoice[] = [];
  @State private targetLinkedIds: string[] = [];
  @State private targetIds: string[] = [];
  @State private selectedTagIds: string[] = [];
  @State private tagSearch: string = '';
  @State private bottomInset: number = 0;
  @State @Watch('operationChanged') private operationSelection: number[] = [0];
  @State private operationOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: $r('app.string.entrytag_add') }, { text: $r('app.string.entrytag_remove') }] as ItemRestriction<SegmentButtonTextItem>,
    fontSize: '13fp', selectedFontSize: '13fp',
    fontColor: $r('app.color.xq_font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
    backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
  });
  private initialTagIds: string[] = [];
  private revision: number = 0;
  private request: number = 0;
  private active: boolean = false;
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.active = true;
    if (deviceInfo.apiAvailable('26.0.0') && this.segmentMaterial !== undefined) {
      applySegmentMaterial(this.operationOptions, this.segmentMaterial);
    }
    this.measureBottomInset();
    this.load();
  }

  aboutToDisappear(): void {
    this.active = false;
    this.request++;
  }

  private reload(): void {
    if (this.active) { this.load(); }
  }

  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('entryTag.sheetInset', error as Error); }
    if (this.active && inset !== this.bottomInset) { this.bottomInset = inset; }
  }

  private operation(): 'add' | 'remove' { return this.operationSelection[0] === 1 ? 'remove' : 'add'; }

  private async load(): Promise<void> {
    const request = ++this.request;
    this.error = '';
    if (this.workspace === undefined) {
      this.loading = false;
      this.error = I18nText.get($r('app.string.entrytag_load_failed'));
      return;
    }
    this.loading = true;
    try {
      const workspace = this.workspace;
      const profiles: TagProfile[] = await workspace.tags();
      const activeTags = profiles.map((tag: TagProfile): TagChoice => ({ id: tag.id, name: tag.name, colorKey: tag.colorKey, groupName: tag.groupName }));
      let linked: TagChoice[] = [];
      let targetLinkedIds: string[] = [];
      let targets: string[] = [];
      let selected: string[] = [];
      let revision = 0;
      if (this.mode === 'single') {
        const detail = await workspace.entryDetail(this.transactionId);
        revision = detail.revision;
        const detailTags = detail.tags || [];
        selected = detailTags.map((tag: TagChoice) => tag.id);
        const activeIds = new Set<string>(activeTags.map((tag: TagChoice) => tag.id));
        linked = detailTags.filter((tag: TagChoice) => !activeIds.has(tag.id));
      } else {
        targets = await this.resolveTargets();
        const targetTags: TransactionTagChoice[] = await workspace.tagChoicesForTransactions(targets);
        targetLinkedIds = targetTags.map((tag: TransactionTagChoice) => tag.id);
        linked = targetTags.filter((tag: TransactionTagChoice) => tag.deleted)
          .map((tag: TransactionTagChoice): TagChoice => ({ id: tag.id, name: tag.name, colorKey: tag.colorKey,
            groupName: I18nText.get($r('app.string.entrytag_deleted_group')) }));
      }
      if (this.active && request === this.request) {
        this.activeTags = activeTags;
        this.linkedTags = linked;
        this.targetLinkedIds = targetLinkedIds;
        this.targetIds = targets;
        this.selectedTagIds = selected;
        this.initialTagIds = selected.slice();
        this.revision = revision;
        this.tagSearch = '';
        this.operationSelection = [0];
        this.loading = false;
      }
    } catch (error) {
      Diag.error('TransactionTagSheet.load', error);
      if (this.active && request === this.request) {
        this.error = I18nText.get($r('app.string.entrytag_load_failed'));
        this.loading = false;
      }
    }
  }

  private availableTags(): TagChoice[] {
    if (this.mode === 'single') { return this.activeTags.concat(this.linkedTags); }
    if (this.operation() === 'remove') {
      const linkedIds = new Set<string>(this.targetLinkedIds);
      return this.activeTags.filter((tag: TagChoice) => linkedIds.has(tag.id)).concat(this.linkedTags);
    }
    return this.activeTags;
  }

  private groups(): TagGroup<TagChoice>[] {
    const groups = groupTags(this.availableTags(), this.tagSearch);
    const deletedName = I18nText.get($r('app.string.entrytag_deleted_group'));
    const index = groups.findIndex((group: TagGroup<TagChoice>) => group.name === deletedName);
    if (index >= 0) {
      const deleted = groups.splice(index, 1);
      groups.push(deleted[0]);
    }
    return groups;
  }

  private operationChanged(): void {
    if (this.operation() === 'add') {
      const active = new Set<string>(this.activeTags.map((tag: TagChoice) => tag.id));
      this.selectedTagIds = this.selectedTagIds.filter((id: string) => active.has(id));
    }
  }

  private toggleTag(id: string): void {
    if (this.saving) { return; }
    if (this.selectedTagIds.includes(id)) {
      this.selectedTagIds = this.selectedTagIds.filter((value: string) => value !== id);
    } else if (this.selectedTagIds.length < 20) {
      this.selectedTagIds = this.selectedTagIds.concat([id]);
    }
  }

  private dirty(): boolean {
    if (this.mode === 'batch') { return this.selectedTagIds.length > 0; }
    if (this.selectedTagIds.length !== this.initialTagIds.length) { return true; }
    return this.selectedTagIds.some((id: string) => !this.initialTagIds.includes(id));
  }

  private orderedSelectedIds(): string[] {
    const selected = new Set<string>(this.selectedTagIds);
    return this.availableTags().filter((tag: TagChoice) => selected.has(tag.id)).map((tag: TagChoice) => tag.id);
  }

  private canSave(): boolean {
    if (this.loading || this.saving || !this.dirty()) { return false; }
    if (this.mode === 'batch') { return this.targetIds.length > 0 && this.selectedTagIds.length > 0; }
    return this.transactionId.trim().length > 0 && this.revision > 0;
  }

  private async save(): Promise<void> {
    if (!this.canSave() || this.workspace === undefined) { return; }
    this.saving = true;
    this.error = '';
    try {
      if (this.mode === 'single') {
        await this.workspace.replaceTransactionTags(this.transactionId, this.selectedTagIds, this.revision);
        this.onSingleSaved();
      } else {
        const targets = await this.resolveTargets();
        if (targets.length === 0) { throw new Error('INVALID_TAG_BATCH'); }
        const result = await this.workspace.applyTransactionTagBatch(targets, this.orderedSelectedIds(), this.operation());
        this.onBatchApplied(result);
      }
      this.onClose();
    } catch (error) {
      Diag.error('TransactionTagSheet.save', error);
      const code = (error as Error).message;
      this.error = code === 'TRANSACTION_CHANGED' || code === 'TAG_TARGETS_CHANGED' || code === 'INVALID_TAG_BATCH' ?
        I18nText.get($r('app.string.entrytag_targets_changed')) : I18nText.get($r('app.string.entrytag_save_failed'));
    } finally {
      if (this.active) { this.saving = false; }
    }
  }

  @Builder
  private searchBar() {
    Column({ space: 10 }) {
      if (this.mode === 'batch') {
        Text(I18nText.format($r('app.string.entrytag_targets'), this.targetIds.length)).fontSize('13fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
        SegmentButton({ options: this.operationOptions, selectedIndexes: $operationSelection })
          .width(176).height(36).id('entrytag-operation')
      }
      SearchField({ value: this.tagSearch, placeholder: I18nText.get($r('app.string.entrytag_search_placeholder')),
        material: this.chipMaterial, fieldId: 'entrytag-search', disabled: this.loading || this.saving,
        onChange: (value: string) => { this.tagSearch = value; } })
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }

  @Builder
  private tagChip(tag: TagChoice) {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 4 }) {
        Text('# ' + tag.name).fontSize('14fp').flexShrink(1)
          .fontColor(this.selectedTagIds.includes(tag.id) ? $r('app.color.xq_font_emphasize') : tagTextColor(tag.colorKey))
        Stack() {
          if (this.selectedTagIds.includes(tag.id)) {
            Image($r('app.media.lucide_check1')).width(14).height(14).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
          }
        }.width(14).height(14).flexShrink(0).hitTestBehavior(HitTestMode.None)
      }
    }.constraintSize({ minHeight: 36, maxWidth: '100%' }).padding({ left: 12, right: 12, top: 4, bottom: 4 })
      .backgroundColor(this.selectedTagIds.includes(tag.id) ? $r('app.color.xq_comp_emphasize_tertiary') : tagBackground(tag.colorKey))
      .border({ width: 1, color: this.selectedTagIds.includes(tag.id) ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_exchange_form_border') })
      .enabled(!this.saving && (this.selectedTagIds.includes(tag.id) || this.selectedTagIds.length < 20))
      .accessibilityText(tag.name)
      .id('entrytag-choice-' + tag.id)
      .onClick(() => { this.toggleTag(tag.id); })
  }

  @Builder
  private tagList() {
    Column({ space: 16 }) {
      ForEach(this.groups(), (group: TagGroup<TagChoice>) => {
        Column({ space: 8 }) {
          Text(group.name || I18nText.get($r('app.string.tag_group_ungrouped'))).fontSize('14fp')
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_secondary'))
            .width('100%').padding({ left: 8, right: 8 })
          Flex({ wrap: FlexWrap.Wrap, space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
            ForEach(group.tags, (tag: TagChoice) => {
              this.tagChip(tag)
            }, (tag: TagChoice) => tag.id)
          }.width('100%')
        }.width('100%')
      }, (group: TagGroup<TagChoice>) => JSON.stringify([group.name, group.tags.map((tag: TagChoice) => [tag.id, tag.name])]))
      if (!this.loading && this.availableTags().length === 0) {
        Text(this.mode === 'batch' && this.operation() === 'remove' ? I18nText.get($r('app.string.entrytag_no_removable')) :
          I18nText.get($r('app.string.entrytag_empty'))).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
          .width('100%').textAlign(TextAlign.Center).padding(24)
      } else if (!this.loading && this.groups().length === 0) {
        Text($r('app.string.entrytag_no_matches')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
          .width('100%').textAlign(TextAlign.Center).padding(24)
      }
    }.width('100%').padding({ left: 16, right: 16, top: 4, bottom: 16 })
  }

  @Builder
  private body() {
    Column({ space: 10 }) {
      if (this.loading) {
        Column() {
          Text($r('app.string.bill_38')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
      } else if (this.error.length > 0 && this.activeTags.length === 0) {
        Column({ space: 12 }) {
          Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
          Button($r('app.string.entrytag_retry'), { type: ButtonType.Capsule }).height(40).padding({ left: 20, right: 20 })
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .id('entrytag-retry').onClick(() => { this.load(); })
        }.layoutWeight(1).width('100%').justifyContent(FlexAlign.Center)
      } else {
        Scroll(this.scroller) {
          this.tagList()
        }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
      }
      if (this.error.length > 0 && this.activeTags.length > 0) {
        Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 16, right: 16 })
      }
      Column({ space: 8 }) {
        Text(this.mode === 'single' ? I18nText.format($r('app.string.entrytag_selected_limit'), this.selectedTagIds.length) :
          I18nText.format($r('app.string.entrytag_selected_limit'), this.selectedTagIds.length)).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%').textAlign(TextAlign.End)
        Button(this.mode === 'single' ? $r('app.string.entrytag_save') :
          this.operation() === 'add' ? $r('app.string.entrytag_add') : $r('app.string.entrytag_remove'), { type: ButtonType.Capsule })
          .width('100%').height(44).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_on_primary'))
          .backgroundColor(this.mode === 'batch' && this.operation() === 'remove' ? $r('app.color.xq_warning') : $r('app.color.xq_brand'))
          .enabled(this.canSave()).id('entrytag-save')
          .onClick(() => { this.save(); })
      }.width('100%').padding({ left: 16, right: 16, bottom: 16 + this.bottomInset })
    }.width('100%').height('100%').justifyContent(FlexAlign.Start)
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  build() {
    HdsNavigation() {
      this.body()
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: this.mode === 'batch' ? $r('app.string.entrytag_batch_mode') : $r('app.string.entrytag_sheet_title') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.onClose(); }
              }
            }]
          },
          bottomBuilder: { builder: (): void => { this.searchBar(); }, height: this.mode === 'batch' ? 138 : 60, showType: BottomBuilderShowType.DIRECTLY_SHOW },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.scroller])
  }
}
