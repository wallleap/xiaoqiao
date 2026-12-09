import { curves } from '@kit.ArkUI';

/** Keeps the HDS card's intrinsic height and the parent List's vertical scrolling. */
@Component
export struct LedgerSwipeActions {
  @Prop entryId: string = '';
  @Link @Watch('activeChanged') activeId: string;
  @Prop busy: boolean = false;
  @Prop menuMaterial: SystemUiMaterial | undefined = undefined;
  @BuilderParam content: () => void;
  onDelete: () => void = () => {};
  onEdit: () => void = () => {};
  @Prop editable: boolean = false;
  @Prop prepaid: boolean = false;
  /** 不可编辑行（如期初余额/余额调整）：仅提供查看入口。 */
  @Prop viewOnly: boolean = false;
  onView: () => void = () => {};
  onPrepaidAction: (action: string) => void = () => {};
  /** 账户流水等可对账行：长按菜单追加「核对」入口。 */
  @Prop reconcileEnabled: boolean = false;
  onReconcile: () => void = () => {};
  /** 真实交易行可提供快捷标签与批量选择。 */
  @Prop taggable: boolean = false;
  @Prop selectionMode: boolean = false;
  @Prop selected: boolean = false;
  onTags: () => void = () => {};
  onBatchSelect: () => void = () => {};
  onToggleSelection: () => void = () => {};
  @State private swipeOffset: number = 0;
  @State private contentHeight: number = 0;
  private startOffset: number = 0;
  private dragging: boolean = false;
  /** Initial estimate until the measured action row reports its real width. */
  @State private actionWidth: number = 128;

  private settle(open: boolean): void {
    this.getUIContext().animateTo({ curve: curves.springMotion(0.28, 0.90) }, () => {
      this.swipeOffset = open ? -this.actionWidth : 0;
    });
  }

  private activeChanged(): void {
    if (this.activeId !== this.entryId) { this.settle(false); }
  }

  @Builder
  private contextMenu() {
    Menu() {
      if (this.prepaid) {
        MenuItem({ content: $r('app.string.swipe_1') }).enabled(this.editable && !this.busy).onClick(() => { this.onPrepaidAction('consume'); })
        MenuItem({ content: $r('app.string.recovery_4') }).enabled(this.editable && !this.busy).onClick(() => { this.onPrepaidAction('refund'); })
        MenuItem({ content: $r('app.string.swipe_2') }).enabled(this.editable && !this.busy).onClick(() => { this.onPrepaidAction('fund'); })
        MenuItem({ content: $r('app.string.swipe_3') }).enabled(this.editable && !this.busy).onClick(() => { this.onPrepaidAction('edit'); })
        MenuItem({ content: $r('app.string.swipe_4') }).enabled(!this.busy).onClick(() => { this.onPrepaidAction('view'); })
        if (this.reconcileEnabled) {
          MenuItem({ content: $r('app.string.acctdetail_61') }).enabled(!this.busy)
            .id('ledger-menu-reconcile-' + this.entryId).onClick(() => { this.onReconcile(); })
        }
      } else if (this.viewOnly) {
        MenuItem({ content: $r('app.string.adjhist_11') }).enabled(!this.busy)
          .id('ledger-menu-view-' + this.entryId).onClick(() => { this.onView(); })
      } else {
      if (this.taggable) {
        MenuItem({ content: $r('app.string.entrytag_menu_tags') }).enabled(this.editable && !this.busy)
          .id('ledger-menu-tags-' + this.entryId).onClick(() => { this.onTags(); })
        MenuItem({ content: $r('app.string.entrytag_menu_batch') }).enabled(this.editable && !this.busy)
          .id('ledger-menu-batch-' + this.entryId).onClick(() => { this.onBatchSelect(); })
      }
      MenuItem({ content: $r('app.string.catmgmt_33') }).enabled(this.editable && !this.busy).id('ledger-menu-edit-' + this.entryId)
        .onClick(() => { this.onEdit(); })
      if (this.reconcileEnabled) {
        MenuItem({ content: $r('app.string.acctdetail_61') }).enabled(!this.busy)
          .id('ledger-menu-reconcile-' + this.entryId).onClick(() => { this.onReconcile(); })
      }
      MenuItem({ content: $r('app.string.catmgmt_13') }).contentFontColor($r('app.color.xq_warning')).enabled(!this.busy)
        .id('ledger-menu-delete-' + this.entryId).onClick(() => { this.onDelete(); })
      }
    }.width(224)
  }

  @Builder
  private swipeSurface() {
    if (!this.selectionMode) {
      Column() { this.content() }.width('100%').translate({ x: this.swipeOffset })
        .onAreaChange((_old: Area, area: Area) => {
          const height = Number(area.height);
          if (height !== this.contentHeight) { this.contentHeight = height; }
        })
        .bindContextMenu(this.contextMenu, ResponseType.LongPress, {
          preview: MenuPreviewMode.IMAGE, previewBorderRadius: 16, borderRadius: 20,
          mask: true, systemMaterial: this.menuMaterial,
          aboutToAppear: () => {
            this.activeId = '';
            this.swipeOffset = 0;
          }
        })
        .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 10 })
          .onActionStart(() => {
            if (this.busy) { return; }
            this.dragging = true;
            this.startOffset = this.swipeOffset;
            this.activeId = this.entryId;
          })
          .onActionUpdate((event: GestureEvent) => {
            if (!this.busy) { this.swipeOffset = Math.max(-this.actionWidth, Math.min(0, this.startOffset + event.offsetX)); }
          })
          .onActionEnd((event: GestureEvent) => {
            if (this.busy) { return; }
            this.dragging = false;
            const open = event.velocityX < -300 || (event.velocityX <= 300 && this.swipeOffset < -this.actionWidth / 2);
            if (!open) { this.activeId = ''; }
            this.settle(open);
          })
          .onActionCancel(() => {
            if (this.dragging) {
              this.dragging = false;
              this.activeId = ''; this.settle(false);
            }
          }))
    } else {
      Stack() {
        Column() { this.content() }.width('100%')
          .onAreaChange((_old: Area, area: Area) => {
            const height = Number(area.height);
            if (height !== this.contentHeight) { this.contentHeight = height; }
          })
          .hitTestBehavior(HitTestMode.BLOCK_DESCENDANTS)
      }.width('100%').onClick(() => { if (this.taggable) { this.onToggleSelection(); } })
    }
  }

  build() {
    Stack({ alignContent: Alignment.End }) {
      Row({ space: 4 }) {
        if (this.viewOnly) {
          Button($r('app.string.swipe_5')).fontSize('14fp').fontColor(Color.White)
            .backgroundColor($r('app.color.xq_brand')).enabled(!this.busy)
            .padding({ left: 16, right: 16 }).height('100%').borderRadius(12).id('ledger-view-' + this.entryId)
            .onClick(() => { this.onView(); })
        } else {
          Button(this.prepaid ? $r('app.string.swipe_1') : $r('app.string.catmgmt_33')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
            .backgroundColor($r('app.color.xq_background_secondary')).enabled(this.editable && !this.busy)
            .padding({ left: 16, right: 16 }).height('100%').borderRadius(12).id('ledger-edit-' + this.entryId)
            .onClick(() => { this.activeId = ''; this.settle(false); if (this.prepaid) { this.onPrepaidAction('consume'); } else { this.onEdit(); } })
          Button(this.prepaid ? $r('app.string.swipe_5') : $r('app.string.catmgmt_13')).fontSize('14fp').fontColor(Color.White)
            .backgroundColor(this.prepaid ? $r('app.color.xq_brand') : $r('app.color.xq_warning')).enabled(!this.busy)
            .padding({ left: 16, right: 16 }).height('100%').borderRadius(12).id('ledger-delete-' + this.entryId)
            .onClick(() => { if (this.prepaid) { this.activeId = ''; this.settle(false); this.onPrepaidAction('view'); } else { this.onDelete(); } })
        }
      }.height(this.contentHeight).padding({ left: 4 })
        .visibility(this.swipeOffset < 0 ? Visibility.Visible : Visibility.Hidden)
        .hitTestBehavior(this.swipeOffset <= -this.actionWidth + 1 ? HitTestMode.Default : HitTestMode.None)
        .accessibilityLevel(this.swipeOffset <= -this.actionWidth + 1 ? 'auto' : 'no-hide-descendants')
        .onAreaChange((_old: Area, area: Area) => {
          const width = Math.round(Number(area.width));
          if (width > 0 && width !== this.actionWidth) { this.actionWidth = width; }
        })
      this.swipeSurface()
      if (this.selectionMode && this.taggable) {
        Column() {
          Row() {
            Blank()
            Column() {
              if (this.selected) {
                Image($r('app.media.lucide_check1')).width(13).height(13).fillColor($r('app.color.xq_font_on_primary')).draggable(false)
              }
            }.width(22).height(22).borderRadius(11).justifyContent(FlexAlign.Center)
              .backgroundColor(this.selected ? $r('app.color.xq_brand') : Color.Transparent)
              .border({ width: 1.5, color: this.selected ? $r('app.color.xq_brand') : $r('app.color.xq_icon_secondary') })
              .hitTestBehavior(HitTestMode.None)
              .id('tag-batch-check-' + this.entryId)
          }.width('100%').padding({ top: 6, right: 6 })
        }.width('100%').height('100%').hitTestBehavior(HitTestMode.None)
      }
    }.width('100%').borderRadius(16).clip(true).id('ledger-swipe-' + this.entryId)
      .border({ width: this.selectionMode && this.selected ? 2 : 0, color: $r('app.color.xq_brand') })
  }
}
