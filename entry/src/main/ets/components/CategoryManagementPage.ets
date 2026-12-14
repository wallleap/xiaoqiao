import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Diag } from '../data/Diag';
import { applyPopupMaterial, applySegmentMaterial } from '../presentation/materials/MaterialOptions';
import { CategoryIconBadge } from './CategoryIconBadge';
import { MascotIllustration } from './MascotIllustration';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { ChipGroup, ChipSize, ItemRestriction, SegmentButton, SegmentButtonOptions, SegmentButtonTextItem } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { CategoryCommand, CategoryOrderItem, CategoryProfile, CategoryPrepaidReference } from '../domain/model/CategoryProfile';
import { categoryIcon, categoryIconKey } from '../presentation/ledger/CategoryIcons';
import { COLORFUL_CATEGORY_ICONS, ColorfulCategoryIcon } from '../presentation/ledger/ColorfulCategoryIcons';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';
import { FormFieldContainer, FieldChevron, InlineFieldLabel } from './FormFieldContainer';

const CATEGORY_PARENT_ID = 'category-parent';

interface CategorySelectOption {
  value: string;
}

@Component
export struct CategoryManagementPage {
  @Prop @Watch('reloadAfterPrepaid') prepaidRefresh: number = 0;
  private reloadAfterPrepaid(): void { if (this.active) { this.load(); } }
  workspace: LedgerWorkspace | undefined = undefined;
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  @Prop @Watch('applyKindMaterial') segmentMaterial: SystemUiMaterial | undefined = undefined;
  onClose: () => void = () => {};
  onOpenPrepaid: (projectId: string) => void = () => {};
  onCreated: (id: string) => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private values: CategoryProfile[] = [];
  @State private kind: string = 'expense';
  @State private browsingParentId: string = '';
  @State private draggedId: string = '';
  @State private dragOffset: number = 0;
  @State private dragTarget: number = -1;
  @State private dragLifted: boolean = false;
  @State private landing: boolean = false;
  @State private resettingDrag: boolean = false;
  private dragFrom: number = -1;
  private dragRows: CategoryProfile[] = [];
  private dragScrollStart: number = 0;
  private dragTravel: number = 0;
  private dragFingerY: number = 0;
  private dragFingerStartY: number = 0;
  private viewportTop: number = 0;
  private viewportHeight: number = 0;
  private autoScrollTimer: number = -1;
  private landingTimer: number = -1;
  private resetTimer: number = -1;
  private active: boolean = false;
  @State private contentOffsetX: number = 0;
  private contentWidthVp: number = 360;
  private readonly browseOffsets: Map<string, number> = new Map();
  @State private leavingRows: CategoryProfile[] = [];
  @State private leavingOffsetX: number = 0;
  @State private leavingOnTop: boolean = false;
  @State private leavingScrollY: number = 0;
  private drillTimer: number = -1;
  private drillStartTimer: number = -1;
  private readonly rowHeight: number = 76;
  private readonly rowGap: number = 12;
  @State private showArchived: boolean = false;
  @State @Watch('kindSelectionChanged') private kindSelection: number[] = [0];
  @State private focusedParent: boolean = false;
  @State private focusedName: boolean = false;
  @State private kindOptions: SegmentButtonOptions = SegmentButtonOptions.tab({
    buttons: [{ text: $r('app.string.bill_29') }, { text: $r('app.string.bill_30') }] as ItemRestriction<SegmentButtonTextItem>,
    fontSize: '13fp', selectedFontSize: '13fp',
    fontColor: $r('sys.color.font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
    backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
  });

  private kindSelectionChanged(): void {
    const nextKind = this.kindSelection[0] === 1 ? 'income' : 'expense';
    if (nextKind !== this.kind) {
      // 支出/收入平级切换：内容淡入并沿切换方向位移归位（同首页全部/收入/支出）。
      this.switchDirection = this.kindSelection[0] === 1 ? 1 : -1;
      this.switchReveal = 0;
      this.getUIContext().animateTo({ duration: 200, curve: Curve.EaseOut }, () => {
        this.switchReveal = 1;
      });
    }
    this.prepaidReferences = []; this.error = '';
    this.kind = this.kindSelection[0] === 1 ? 'income' : 'expense';
    this.parentId = ''; this.browsingParentId = ''; this.showArchived = false;
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
  }

  /** 平级切换动效状态（与层级下钻的快照层互不影响）。 */
  @State private switchReveal: number = 1;
  @State private switchDirection: number = 1;

  @State private loading: boolean = true;
  @State private showEditor: boolean = false;
  @State private editing: CategoryProfile | undefined = undefined;
  @State private name: string = '';
  @State private parentId: string = '';
  @State private iconKey: string = 'other';
  @State private busy: boolean = false;
  @State private error: string = '';
  @State private prepaidReferences: CategoryPrepaidReference[] = [];
  @State private blockedCategoryName: string = '';
  private readonly scroller: Scroller = new Scroller();
  private readonly editorScroller: Scroller = new Scroller();
  @State private bottomInset: number = 0;

  aboutToAppear(): void {
    this.measureBottomInset();
    this.active = true;
    this.onRegisterBack((): boolean => this.navigateBack());
    this.applyKindMaterial(); this.load();
  }
  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('CategoryManagementPage.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }


  aboutToDisappear(): void {
    this.active = false;
    clearInterval(this.autoScrollTimer); clearTimeout(this.landingTimer); clearTimeout(this.resetTimer);
    clearTimeout(this.drillTimer);
    this.onRegisterBack((): boolean => false);
  }

  private interactionLocked(): boolean { return this.loading || this.busy || this.draggedId.length > 0; }

  private navigateBack(): boolean {
    if (this.interactionLocked()) { return true; }
    if (this.showEditor) { this.showEditor = false; return true; }
    if (this.browsingParentId.length === 0) { return false; }
    const parent = this.values.find((item: CategoryProfile) => item.id === this.browsingParentId)?.parentId || '';
    // 返回上一级：当前子级内容向右滑出（在上层），父级从左侧轻微退入并滑回原位。
    if (this.contentOffsetX !== 0 || this.leavingOffsetX !== 0) { this.clearDrillState(); }
    this.leavingOnTop = true;
    this.leavingRows = this.visibleRows();
    this.leavingScrollY = -this.scroller.currentOffset().yOffset;
    this.leavingOffsetX = 0;
    this.contentOffsetX = -this.contentWidthVp * 0.25;
    this.browsingParentId = parent;
    this.scroller.scrollTo({ xOffset: 0, yOffset: this.browseOffsets.get(parent) || 0 });
    this.browseOffsets.delete(parent);
    this.beginDrill(this.contentWidthVp);
    return true;
  }

  private enterChildren(item: CategoryProfile): void {
    if (this.interactionLocked()) { return; }
    if (this.contentOffsetX !== 0 || this.leavingOffsetX !== 0) { this.clearDrillState(); }
    // 进入下一级：当前内容向左轻微退出（在下层），子级从屏右滑入；先记住父级滚动位置。
    this.leavingOnTop = false;
    this.leavingRows = this.visibleRows();
    this.leavingScrollY = -this.scroller.currentOffset().yOffset;
    this.leavingOffsetX = 0;
    this.browseOffsets.set(this.browsingParentId, this.scroller.currentOffset().yOffset);
    this.contentOffsetX = this.contentWidthVp;
    this.browsingParentId = item.id;
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
    this.beginDrill(-this.contentWidthVp * 0.25);
  }

  /** 同一帧内把两层位移交给响应式动画驱动：与数据突变同帧，避免命令式编排的帧错乱。 */
  private beginDrill(leavingTarget: number): void {
    clearTimeout(this.drillTimer);
    clearTimeout(this.drillStartTimer);
    // 等首帧把两层的初始位置渲染出来后，用单个 animateTo 同时驱动两层，保证严格同步。
    this.drillStartTimer = setTimeout(() => {
      this.drillStartTimer = -1;
      if (!this.active) { return; }
      this.getUIContext().animateTo({ duration: 250, curve: Curve.EaseInOut }, () => {
        this.contentOffsetX = 0;
        this.leavingOffsetX = leavingTarget;
      });
    }, 32);
    this.drillTimer = setTimeout(() => { this.clearDrillState(); }, 300);
  }

  private clearDrillState(): void {
    clearTimeout(this.drillTimer); this.drillTimer = -1;
    clearTimeout(this.drillStartTimer); this.drillStartTimer = -1;
    this.leavingRows = []; this.leavingScrollY = 0; this.leavingOffsetX = 0; this.contentOffsetX = 0;
  }

  private applyKindMaterial(): void {
    const options = SegmentButtonOptions.tab({
      buttons: [{ text: $r('app.string.bill_29') }, { text: $r('app.string.bill_30') }] as ItemRestriction<SegmentButtonTextItem>,
      fontSize: '13fp', selectedFontSize: '13fp',
      fontColor: $r('sys.color.font_primary'), selectedFontColor: $r('app.color.xq_font_on_primary'),
      backgroundColor: Color.Transparent, selectedBackgroundColor: $r('app.color.xq_brand')
    });
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.segmentMaterial !== undefined) { applySegmentMaterial(options, this.segmentMaterial); }
    }
    this.kindOptions = options;
  }

  @Builder
  private kindAction() {
    if (this.browsingParentId.length === 0) {
      Row() {
        SegmentButton({ options: this.kindOptions, selectedIndexes: $kindSelection })
          .width(168).constraintSize({ maxWidth: '100%' }).enabled(!this.interactionLocked()).id('category-kind-tabs')
      }.width('100%').justifyContent(FlexAlign.End).padding({ left: 160, right: 16 })
        .hitTestBehavior(HitTestMode.Transparent)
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

  private async load(): Promise<void> {
    if (this.workspace === undefined) { this.loading = false; return; }
    this.loading = true; this.error = ''; this.prepaidReferences = [];
    try { this.values = await this.workspace.categories(); }
    catch (_) { this.error = I18nText.get($r('app.string.catmgmt_1')); }
    finally { this.loading = false; }
  }

  private categoryPath(item: CategoryProfile): string {
    const names: string[] = [SeedNames.category(item.name)];
    const visited: Set<string> = new Set<string>([item.id]);
    let parentId = item.parentId;
    while (parentId.length > 0 && !visited.has(parentId)) {
      visited.add(parentId);
      const parent = this.values.find((value: CategoryProfile) => value.id === parentId);
      if (parent === undefined) { break; }
      names.unshift(SeedNames.category(parent.name)); parentId = parent.parentId;
    }
    return names.join(' / ');
  }

  private browsingTitle(): string {
    const parent = this.values.find((item: CategoryProfile) => item.id === this.browsingParentId);
    return this.browsingParentId.length === 0 ? I18nText.get($r('app.string.catmgmt_2')) : SeedNames.category(parent?.name || '') || I18nText.get($r('app.string.catmgmt_3'));
  }

  private hasArchivedDescendants(item: CategoryProfile): boolean {
    return this.values.some((child: CategoryProfile) => child.kind === this.kind && child.archived && this.isDescendant(child.id, item.id));
  }

  private visibleRows(): CategoryProfile[] {
    return this.values.filter((item: CategoryProfile) => item.kind === this.kind && item.parentId === this.browsingParentId &&
      (this.showArchived ? item.archived || this.hasArchivedDescendants(item) : !item.archived))
      .sort((left: CategoryProfile, right: CategoryProfile) => left.sortOrder - right.sortOrder || left.id.localeCompare(right.id));
  }

  private childCount(item: CategoryProfile): number {
    return this.values.filter((child: CategoryProfile) => child.parentId === item.id &&
      (this.showArchived ? child.archived || this.hasArchivedDescendants(child) : !child.archived)).length;
  }

  private startDrag(item: CategoryProfile, event: GestureEvent): void {
    if (this.workspace === undefined || this.interactionLocked() || this.showArchived || item.archived || this.visibleRows().length < 2) { return; }
    this.dragRows = this.visibleRows();
    this.dragFrom = this.dragRows.findIndex((row: CategoryProfile) => row.id === item.id);
    if (this.dragFrom < 0) { return; }
    this.error = ''; this.dragOffset = 0; this.dragTravel = 0;
    this.dragTarget = this.dragFrom; this.draggedId = item.id; this.dragLifted = true;
    this.dragScrollStart = this.scroller.currentOffset().yOffset;
    this.dragFingerY = event.fingerList[0]?.globalY || 0;
    this.dragFingerStartY = this.dragFingerY;
    this.autoScrollTimer = setInterval(() => { this.autoScrollDrag(); }, 16);
  }

  private updateDrag(event: GestureEvent): void {
    if (this.draggedId.length === 0 || this.landing) { return; }
    const finger = event.fingerList[0];
    this.dragFingerY = finger === undefined ? this.dragFingerY : finger.globalY;
    this.dragTravel = finger === undefined ? event.offsetY : this.dragFingerY - this.dragFingerStartY;
    this.updateDragOffset();
  }

  private updateDragOffset(): void {
    const stride = this.rowHeight + this.rowGap;
    this.dragOffset = Math.max(-this.dragFrom * stride, Math.min((this.dragRows.length - 1 - this.dragFrom) * stride,
      this.dragTravel + this.scroller.currentOffset().yOffset - this.dragScrollStart));
    this.dragTarget = Math.max(0, Math.min(this.dragRows.length - 1, this.dragFrom + Math.round(this.dragOffset / stride)));
  }

  private autoScrollDrag(): void {
    if (!this.active || this.draggedId.length === 0 || this.landing || this.viewportHeight <= 0) { return; }
    const top = this.viewportTop + 80; const bottom = this.viewportTop + this.viewportHeight - 64;
    let step = 0;
    if (this.dragFingerY < top) { step = -Math.min(10, (top - this.dragFingerY) / 5); }
    else if (this.dragFingerY > bottom) { step = Math.min(10, (this.dragFingerY - bottom) / 5); }
    if (step !== 0) { this.scroller.scrollBy(0, step); this.updateDragOffset(); }
  }

  private rowOffset(id: string): number {
    if (this.draggedId.length === 0) { return 0; }
    if (id === this.draggedId) { return this.dragOffset; }
    const index = this.dragRows.findIndex((item: CategoryProfile) => item.id === id);
    const stride = this.rowHeight + this.rowGap;
    if (this.dragTarget > this.dragFrom && index > this.dragFrom && index <= this.dragTarget) { return -stride; }
    if (this.dragTarget < this.dragFrom && index >= this.dragTarget && index < this.dragFrom) { return stride; }
    return 0;
  }

  private resetDrag(): void {
    this.resettingDrag = true;
    this.draggedId = ''; this.dragOffset = 0; this.dragTarget = -1; this.dragFrom = -1;
    this.dragLifted = false; this.landing = false; this.dragRows = [];
    this.resetTimer = setTimeout(() => { if (this.active) { this.resettingDrag = false; } }, 16);
  }

  private finishDrag(cancelled: boolean): void {
    if (this.draggedId.length === 0 || this.landing) { return; }
    clearInterval(this.autoScrollTimer);
    this.landing = true; this.dragLifted = false;
    if (cancelled) { this.dragTarget = this.dragFrom; }
    this.dragOffset = (this.dragTarget - this.dragFrom) * (this.rowHeight + this.rowGap);
    this.landingTimer = setTimeout(() => { this.persistDrag(); }, 200);
  }

  private async persistDrag(): Promise<void> {
    if (!this.active) { return; }
    if (this.workspace === undefined || this.dragTarget === this.dragFrom) { this.resetDrag(); return; }
    const order = this.dragRows.map((item: CategoryProfile): CategoryOrderItem => ({ id: item.id, revision: item.revision }));
    const moved = order.splice(this.dragFrom, 1)[0]; order.splice(this.dragTarget, 0, moved);
    this.busy = true;
    try {
      await this.workspace.reorderCategories(this.kind, this.browsingParentId, order);
      if (this.active) {
        // The write already checked every sibling revision. Apply that committed order without a fallible second read.
        this.resettingDrag = true;
        this.values = this.values.map((item: CategoryProfile): CategoryProfile => {
          const index = order.findIndex((entry: CategoryOrderItem) => entry.id === item.id);
          if (index < 0) { return item; }
          return { id: item.id, kind: item.kind, parentId: item.parentId, name: item.name, iconKey: item.iconKey,
            sortOrder: index, revision: order[index].revision + 1, archived: item.archived };
        });
        this.resetDrag();
      }
    } catch (_) {
      if (this.active) {
        this.error = I18nText.get($r('app.string.catmgmt_4'));
        this.dragTarget = this.dragFrom; this.dragOffset = 0;
        this.landingTimer = setTimeout(() => { if (this.active) { this.resetDrag(); } }, 200);
      }
    } finally { this.busy = false; }
  }

  private parentSelectOptions(): CategorySelectOption[] {
    const options: CategorySelectOption[] = [{ value: I18nText.get($r('app.string.catmgmt_5')) }];
    for (const item of this.parentChoices()) { options.push({ value: this.categoryPath(item) }); }
    return options;
  }

  private selectedParentLabel(): string {
    if (this.parentId.length === 0) { return I18nText.get($r('app.string.catmgmt_5')); }
    const parent = this.values.find((item: CategoryProfile) => item.id === this.parentId);
    return parent === undefined ? I18nText.get($r('app.string.catmgmt_5')) : this.categoryPath(parent);
  }

  private isDescendant(candidateId: string, ancestorId: string): boolean {
    let cursor = candidateId; const visited: Set<string> = new Set<string>();
    while (cursor.length > 0 && !visited.has(cursor)) {
      visited.add(cursor);
      const item = this.values.find((value: CategoryProfile) => value.id === cursor);
      if (item === undefined) { return false; }
      if (item.parentId === ancestorId) { return true; }
      cursor = item.parentId;
    }
    return false;
  }

  private parentChoices(): CategoryProfile[] {
    return this.values.filter((item: CategoryProfile) => item.kind === this.kind && !item.archived &&
      (this.editing === undefined || (item.id !== this.editing.id && !this.isDescendant(item.id, this.editing.id))))
      .sort((left: CategoryProfile, right: CategoryProfile) => this.categoryPath(left).localeCompare(this.categoryPath(right), 'zh-CN'));
  }

  private beginCreate(): void {
    this.editing = undefined; this.name = ''; this.parentId = this.browsingParentId; this.iconKey = this.kind === 'income' ? 'salary' : 'other';
    this.error = ''; this.showEditor = true;
  }

  private beginEdit(item: CategoryProfile): void {
    this.editing = item; this.name = item.name; this.parentId = item.parentId; this.iconKey = item.iconKey;
    this.error = ''; this.showEditor = true;
  }

  private async save(): Promise<void> {
    if (this.busy || this.workspace === undefined) { return; }
    this.busy = true; this.error = '';
    const command: CategoryCommand = { id: this.editing?.id || util.generateRandomUUID(), kind: this.kind,
      parentId: this.parentId.length > 0 ? this.parentId : undefined, name: this.name, iconKey: this.iconKey };
    try {
      if (this.editing === undefined) { await this.workspace.createCategory(command); this.onCreated(command.id); }
      else { await this.workspace.updateCategory(command, this.editing.revision); }
      this.values = await this.workspace.categories();
      this.showEditor = false;
    } catch (error) {
      const code = (error as Error).message;
      this.error = code === 'CATEGORY_NAME_EXISTS' ? I18nText.get($r('app.string.catmgmt_6')) :
        code === 'CATEGORY_CYCLE' ? I18nText.get($r('app.string.catmgmt_7')) :
        code === 'CATEGORY_CHANGED' ? I18nText.get($r('app.string.catmgmt_8')) : I18nText.get($r('app.string.catmgmt_9'));
    } finally { this.busy = false; }
  }

  private async remove(item: CategoryProfile): Promise<void> {
    if (this.interactionLocked() || this.workspace === undefined) { return; }
    this.busy = true; this.error = ''; this.prepaidReferences = []; this.blockedCategoryName = SeedNames.category(item.name);
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.catmgmt_10'),
        message: I18nText.get($r('app.string.catmgmt_11')) + SeedNames.category(item.name) + I18nText.get($r('app.string.catmgmt_12')),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') }, { text: $r('app.string.catmgmt_13'), color: $r('app.color.xq_warning') }]
      });
      if (result.index !== 1 || this.workspace === undefined) { return; }
      await this.workspace.deleteCategory(item.id, item.revision);
      this.values = await this.workspace.categories();
    } catch (error) {
      const code = typeof error === 'string' ? error : error instanceof Error ? error.message : '';
      this.error = code.includes('CATEGORY_HAS_CHILDREN') ? I18nText.get($r('app.string.catmgmt_14')) :
        code.includes('CATEGORY_HAS_BUDGET') ? I18nText.get($r('app.string.catmgmt_15')) :
        code.includes('CATEGORY_HAS_PREPAID') ? I18nText.get($r('app.string.catmgmt_16')) :
        code.includes('LAST_ACTIVE_CATEGORY') ? I18nText.get($r('app.string.catmgmt_17')) :
        code.includes('CATEGORY_HAS_EXPENSE_LINES') ? I18nText.get($r('app.string.catmgmt_43')) :
        code.includes('CATEGORY_CHANGED') ? I18nText.get($r('app.string.catmgmt_18')) : I18nText.get($r('app.string.catmgmt_19'));
      if (code.includes('CATEGORY_HAS_PREPAID') && this.workspace !== undefined) {
        try {
          this.prepaidReferences = await this.workspace.categoryPrepaidReferences(item.id);
          if (this.prepaidReferences.length === 0) { this.error = I18nText.get($r('app.string.catmgmt_20')); }
        } catch (_) { this.error = I18nText.get($r('app.string.catmgmt_21')); }
      }
      setTimeout(() => { this.scroller.scrollEdge(Edge.Bottom); }, 100);
    } finally { this.busy = false; }
  }

  private sheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 620, showClose: false };
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  private parentMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.Top, borderRadius: 16 };
    if (ApiInfo.isLightSenseApiAvailable() && this.sheetMaterial !== undefined) {
      applyPopupMaterial(options, this.sheetMaterial);
    }
    return options;
  }

  @Builder
  private parentMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.catmgmt_5') })
        .contentFontColor(this.parentId.length === 0 ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .selected(this.parentId.length === 0)
        .onClick(() => { this.parentId = ''; })
      ForEach(this.parentChoices(), (item: CategoryProfile) => {
        MenuItem({ content: this.categoryPath(item) })
          .contentFontColor(this.parentId === item.id ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
          .selected(this.parentId === item.id)
          .onClick(() => { this.parentId = item.id; })
      }, (item: CategoryProfile) => item.id)
    }
  }

  @Builder
  private parentSelect() {
    Button({ type: ButtonType.Normal, stateEffect: false }) {
      FormFieldContainer({ variant: 'sheet', mode: 'edit', focused: this.focusedParent, fieldHeight: 48 }) {
        Row() {
          Text(this.selectedParentLabel()).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).layoutWeight(1)
          FieldChevron()
        }.width('100%')
      }
    }.layoutWeight(1).enabled(!this.busy).backgroundColor(Color.Transparent).border({ width: 0 })
    .bindMenu(this.parentMenu, this.parentMenuOptions())
  }

  @Builder
  private editorSheet() {
    HdsNavigation() {
      Column({ space: 14 }) {
        Grid(this.editorScroller, { regularSize: [1, 1], irregularIndexes: [0] }) {
          GridItem() {
            Column({ space: 14 }) {
              if (this.editing === undefined) {
                ChipGroup({ items: [{ label: { text: I18nText.get($r('app.string.catmgmt_24')) } }, { label: { text: I18nText.get($r('app.string.catmgmt_25')) } }],
                  selectedIndexes: [this.kind === 'expense' ? 0 : 1], multiple: false,
                  itemStyle: { size: ChipSize.NORMAL, backgroundColor: $r('app.color.xq_app_filter_unselected'),
                    selectedBackgroundColor: $r('app.color.xq_brand'), fontColor: $r('app.color.xq_font_secondary'),
                    selectedFontColor: $r('app.color.xq_font_on_primary') },
                  onChange: (selected: number[]) => { this.kindSelection = [selected[0] === 1 ? 1 : 0]; this.kind = selected[0] === 1 ? 'income' : 'expense'; this.parentId = ''; this.browsingParentId = ''; }
                }).width(240).id('category-kind')
              }
              Row({ space: 12 }) {
                InlineFieldLabel({ label: I18nText.get($r('app.string.catmgmt_26')) })
                TextInput({ text: this.name }).layoutWeight(1).height(48)
                  .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary')).caretColor($r('app.color.xq_brand'))
                  .maxLength(20).id('category-name').padding({ left: 14, right: 14 })
                  .backgroundColor($r('app.color.xq_exchange_form_field_background'))
                  .border({ width: 1, color: this.focusedName ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') })
                  .borderRadius(12)
                  .onFocus(() => { this.focusedName = true; }).onBlur(() => { this.focusedName = false; })
                  .onChange((value: string) => { this.name = value; this.error = ''; })
              }.width('100%').alignItems(VerticalAlign.Center)
              Row({ space: 12 }) {
                InlineFieldLabel({ label: I18nText.get($r('app.string.catmgmt_27')) })
                this.parentSelect()
              }.width('100%').alignItems(VerticalAlign.Center)
              Text($r('app.string.coverpick_5')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
            }.width('100%').padding({ top: 12 })
          }
          ForEach(COLORFUL_CATEGORY_ICONS, (option: ColorfulCategoryIcon) => {
            GridItem() {
              Button({ type: ButtonType.Normal }) {
                Stack({ alignContent: Alignment.Center }) {
                  CategoryIconBadge({ icon: option.resource, badgeSize: 36, glyphSize: 26 })
                  if (categoryIconKey(this.iconKey, this.kind === 'income') === option.key) {
                    Image($r('app.media.lucide_check1')).width(12).height(12).draggable(false)
                      .fillColor($r('app.color.xq_font_on_primary')).padding(2).backgroundColor($r('app.color.xq_brand'))
                      .borderRadius(8).align(Alignment.BottomEnd)
                  }
                }.width('100%').height('100%')
              }.width('100%').height(52).padding(8).borderRadius(12)
                .backgroundColor(categoryIconKey(this.iconKey, this.kind === 'income') === option.key ? $r('app.color.xq_comp_emphasize_tertiary') : Color.Transparent)
                .border({ width: 1.5, color: categoryIconKey(this.iconKey, this.kind === 'income') === option.key ? $r('app.color.xq_brand') : Color.Transparent })
                .onClick(() => { this.iconKey = option.key; }).id('category-icon-' + option.key)
                .accessibilityText(I18nText.get($r('app.string.catmgmt_28')) + option.key.replace(/^icon0*/, ''))
                .accessibilityDescription(categoryIconKey(this.iconKey, this.kind === 'income') === option.key ? $r('app.string.catmgmt_29') : $r('app.string.catmgmt_30'))
            }
          }, (option: ColorfulCategoryIcon) => option.key + ':' + this.kind + ':' +
            categoryIconKey(this.iconKey, this.kind === 'income'))
        }.columnsTemplate('1fr 1fr 1fr 1fr 1fr').columnsGap(8).rowsGap(8).clip(false).cachedCount(2, true)
          .layoutWeight(1).width('100%').scrollBar(BarState.Auto).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).id('category-icon-grid')
        if (this.error.length > 0) {
          Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 })
        }
        Row({ space: 12 }) {
          Button($r('app.string.calib_9'), { type: ButtonType.Capsule }).layoutWeight(1).height(44)
            .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
            .enabled(!this.busy).onClick(() => { this.showEditor = false; })
          Button(this.busy ? $r('app.string.acctedit_37') : $r('app.string.budget_6'), { type: ButtonType.Capsule }).layoutWeight(1).height(44)
            .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.busy)
            .id('category-save').onClick(() => { this.save(); })
        }.width('100%')
      }.width('100%').height('100%')
        .padding({ left: 16, right: 16, bottom: this.bottomInset })
        .onSizeChange(() => { this.measureBottomInset(); })
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: this.editing === undefined ? $r('app.string.catmgmt_22') : $r('app.string.catmgmt_23') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { if (!this.busy) { this.showEditor = false; } }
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
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  @Builder
  private categoryRow(item: CategoryProfile) {
    Row({ space: 10 }) {
      Row({ space: 10 }) {
        CategoryIconBadge({ icon: categoryIcon(item.iconKey, item.kind === 'income'), badgeSize: 44, glyphSize: 30 })
        Column({ space: 4 }) {
          Text(SeedNames.category(item.name)).fontSize('16fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          if (this.childCount(item) > 0) {
            Text(I18nText.format(this.showArchived ? $r('app.string.catmgmt_archived_child_count') :
              $r('app.string.catmgmt_child_count'), this.childCount(item))).fontSize('11fp')
              .fontColor($r('app.color.xq_font_tertiary')).maxLines(1)
          }
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Image($r('app.media.lucide_chevron_right1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
      }.layoutWeight(1).height('100%').alignItems(VerticalAlign.Center)
        .onClick(() => { this.enterChildren(item); }).accessibilityText(SeedNames.category(item.name) + I18nText.get($r('app.string.catmgmt_32')))
      Button($r('app.string.catmgmt_33'), { type: ButtonType.Capsule }).height(32).fontSize('12fp').padding({ left: 12, right: 12 })
        .enabled(!this.interactionLocked()).backgroundColor($r('app.color.xq_app_surface_keyboard'))
        .fontColor($r('app.color.xq_font_emphasize')).onClick(() => { this.beginEdit(item); }).id('category-edit-' + item.id)
      Button($r('app.string.catmgmt_13'), { type: ButtonType.Capsule }).height(32).fontSize('12fp').padding({ left: 12, right: 12 })
        .enabled(!this.interactionLocked()).backgroundColor($r('app.color.xq_app_surface_keyboard'))
        .fontColor($r('app.color.xq_warning')).onClick(() => { this.remove(item); }).id('category-delete-' + item.id)
      Image($r('app.media.lucide_grip_vertical1')).width(20).height(24).flexShrink(0).draggable(false)
        .fillColor($r('app.color.xq_icon_tertiary')).opacity(this.showArchived ? 0.3 : 1)
        .accessibilityText(this.showArchived ? $r('app.string.catmgmt_34') : $r('app.string.catmgmt_35'))
    }.padding({ left: 14, right: 12 }).width('100%').height(this.rowHeight).alignItems(VerticalAlign.Center)
      .borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).id('category-row-' + item.id)
      .translate({ y: this.rowOffset(item.id) })
      .animation({ duration: this.resettingDrag || (this.draggedId === item.id && !this.landing) ? 0 : 200, curve: Curve.EaseOut })
      .scale({ x: this.draggedId === item.id && this.dragLifted ? 1.05 : 1, y: this.draggedId === item.id && this.dragLifted ? 1.05 : 1 })
      .shadow({ radius: this.draggedId === item.id && this.dragLifted ? 20 : 0,
        color: '#40000000', offsetX: 0, offsetY: this.draggedId === item.id && this.dragLifted ? 8 : 0 })
      .animation({ duration: this.resettingDrag ? 0 : 200, curve: Curve.EaseOut })
      .zIndex(this.draggedId === item.id ? 10 : 0)
      .gesture(GestureGroup(GestureMode.Sequence,
        LongPressGesture({ duration: 300 }).onAction((event: GestureEvent) => { this.startDrag(item, event); }),
        PanGesture({ direction: PanDirection.Vertical, distance: 0 })
          .onActionUpdate((event: GestureEvent) => { this.updateDrag(event); })
          .onActionEnd(() => { this.finishDrag(false); })
          .onActionCancel(() => { this.finishDrag(true); })
      ).onCancel(() => { this.finishDrag(true); }))
  }

  build() {
    HdsNavigation() {
      Column() {
        Stack() {
          Scroll(this.scroller) {
          Column({ space: 12 }) {
          if (this.loading) {
            Text($r('app.string.catmgmt_37')).fontSize('14fp').padding(24)
          } else if (this.visibleRows().length === 0) {
            if (this.error.length === 0) {
              Column({ space: 8 }) {
                MascotIllustration({ artwork: $r('app.media.mascot_categories_empty') })
                Text($r('app.string.catmgmt_38')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                  .width('100%').textAlign(TextAlign.Center)
              }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
            }
          } else {
            Column({ space: this.rowGap }) {
              ForEach(this.visibleRows(), (item: CategoryProfile) => { this.categoryRow(item) }, (item: CategoryProfile) => item.id + ':' + item.revision)
            }.width('100%').clip(false)
          }
          if (this.error.length > 0) {
            Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 })
            if (this.prepaidReferences.length > 0) {
              Column({ space: 12 }) {
                Text('“' + this.blockedCategoryName + I18nText.get($r('app.string.catmgmt_39'))).fontSize('14fp')
                  .fontColor($r('app.color.xq_font_primary')).width('100%')
                ForEach(this.prepaidReferences, (reference: CategoryPrepaidReference) => {
                  Row({ space: 12 }) {
                    Column({ space: 4 }) {
                      Text(reference.projectName).fontSize('15fp').fontColor($r('app.color.xq_font_primary'))
                      Text(reference.eventCount.toString() + I18nText.get($r('app.string.catmgmt_40')))
                        .fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                    Button($r('app.string.catmgmt_41'), { type: ButtonType.Capsule }).height(40).fontSize('14fp').fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
                      .enabled(!this.interactionLocked()).onClick(() => { this.onOpenPrepaid(reference.projectId); })
                      .id('category-prepaid-' + reference.projectId)
                  }.width('100%').padding(12).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
                }, (reference: CategoryPrepaidReference) => reference.projectId)
              }.width('100%')
            }
            Button($r('app.string.catmgmt_42'), { type: ButtonType.Capsule }).height(40).fontSize('14fp').fontWeight(FontWeight.Medium)
              .padding({ left: 20, right: 20 }).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
              .enabled(!this.interactionLocked()).onClick(() => { this.load(); }).id('category-refresh')
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 88 })
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .scrollable(this.draggedId.length > 0 ? ScrollDirection.None : ScrollDirection.Vertical)
        .opacity(this.switchReveal)
        .translate({ x: this.contentOffsetX + (1 - this.switchReveal) * 28 * this.switchDirection })
        .onAreaChange((_old: Area, area: Area) => {
          this.viewportTop = Number(area.globalPosition.y); this.viewportHeight = Number(area.height);
          const width = Number(area.width);
          if (width > 0) { this.contentWidthVp = width; }
        })
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .backgroundColor($r('app.color.xq_app_surface_page'))
          if (this.leavingRows.length > 0) {
            // 离开层的静态快照：只做位移动画，不响应交互，用内层纵向偏移还原离开前的滚动位置。
            Column() {
              Column({ space: this.rowGap }) {
                ForEach(this.leavingRows, (item: CategoryProfile) => { this.categoryRow(item); },
                  (item: CategoryProfile) => 'leaving-' + item.id + ':' + item.revision)
              }.width('100%').clip(false).constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12 })
                .translate({ y: this.leavingScrollY })
            }.width('100%').height('100%').alignItems(HorizontalAlign.Center).clip(true)
              .hitTestBehavior(HitTestMode.None)
              .translate({ x: this.leavingOffsetX })
              .backgroundColor($r('app.color.xq_app_surface_page'))
              .zIndex(this.leavingOnTop ? 2 : 0)
          }
        }.width('100%').layoutWeight(1)
        Row() {
          Button(this.browsingParentId.length > 0 ? $r('app.string.catmgmt_36') : $r('app.string.catmgmt_22'), { type: ButtonType.Capsule }).width('100%').height(48).fontSize('14fp')
            .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.interactionLocked())
            .id('category-create').onClick(() => { this.beginCreate(); })
        }.width('100%').constraintSize({ maxWidth: 640 })
          .padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
          .zIndex(1)
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: this.browsingTitle() }, stackBuilder: (): void => { this.kindAction(); }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'category-close', action: () => { if (!this.navigateBack()) { this.onClose(); } } } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
          backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') },
            backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
      .bindSheet($$this.showEditor, this.editorSheet(), this.sheetOptions()).id('category-management-page')
  }
}
