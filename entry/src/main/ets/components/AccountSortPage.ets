import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { AccountProfile, AccountOrderItem } from '../domain/model/AccountProfile';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { AccountAvatar } from './AccountAvatar';
import { MascotIllustration } from './MascotIllustration';
import { I18nText } from '../utils/I18nText';

@Component
export struct AccountSortPage {
  @Prop @Watch('accountsChanged') accounts: AccountProfile[] = [];
  workspace: LedgerWorkspace | undefined = undefined;
  onClose: () => void = () => {};
  onSaved: () => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private rows: AccountProfile[] = [];
  @State private saving: boolean = false;
  @State private dragging: boolean = false;
  @State private confirming: boolean = false;
  @State private error: string = '';
  private originalIds: string[] = [];
  private active: boolean = false;
  private pendingAccountsChange: boolean = false;
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.active = true;
    this.rows = this.accounts.filter((item: AccountProfile) => !item.archived);
    this.originalIds = this.rows.map((item: AccountProfile) => item.id);
    this.onRegisterBack((): boolean => { this.closePage(); return true; });
  }
  aboutToDisappear(): void { this.active = false; this.onRegisterBack((): boolean => false); }

  /**
   * Background balance writes advance account revisions but must not discard the
   * local drag order. A clean page adopts the authoritative order; a dirty page
   * refreshes each row, appends newly active accounts and drops archived/deleted
   * ones from both the rows and the original-order baseline.
   */
  private accountsChanged(): void {
    if (!this.active) { return; }
    if (this.saving || this.dragging || this.confirming) { this.pendingAccountsChange = true; return; }
    this.applyAccounts();
  }

  private flushPendingAccountsChange(): void {
    if (!this.pendingAccountsChange || !this.active || this.saving || this.dragging || this.confirming) { return; }
    this.applyAccounts();
  }

  private applyAccounts(): void {
    this.pendingAccountsChange = false;
    const live = this.accounts.filter((item: AccountProfile) => !item.archived);
    const incomingIds = live.map((item: AccountProfile) => item.id);
    if (!this.dirty()) {
      this.rows = live;
      this.originalIds = incomingIds;
      return;
    }
    const byId = new Map<string, AccountProfile>();
    for (const account of live) { byId.set(account.id, account); }
    const rows = this.rows.filter((item: AccountProfile) => byId.has(item.id))
      .map((item: AccountProfile) => byId.get(item.id) as AccountProfile);
    for (const account of live) {
      if (!rows.some((item: AccountProfile) => item.id === account.id)) { rows.push(account); }
    }
    this.rows = rows;
    this.originalIds = incomingIds;
  }

  private dirty(): boolean { return this.rows.some((item: AccountProfile, index: number) => item.id !== this.originalIds[index]); }
  private move(from: number, to: number): void {
    if (this.saving || this.confirming || !Number.isInteger(from) || !Number.isInteger(to) ||
      from < 0 || to < 0 || from >= this.rows.length || to >= this.rows.length || from === to) { return; }
    const next = this.rows.slice();
    const moved = next.splice(from, 1)[0]; next.splice(to, 0, moved); this.rows = next;
  }
  private finishDrag(): void { this.dragging = false; this.flushPendingAccountsChange(); }
  private async closePage(): Promise<void> {
    if (this.saving || this.dragging || this.confirming) { return; }
    if (!this.dirty()) { this.onClose(); return; }
    this.confirming = true;
    try {
      const result = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.accksort_1'),
        message: $r('app.string.accksort_2'),
        buttons: [{ text: $r('app.string.accksort_3'), color: $r('app.color.xq_font_primary') }, { text: $r('app.string.accksort_4'), color: $r('app.color.xq_warning') }] });
      if (result.index === 1 && this.active) { this.onClose(); }
    } catch (_) { /* Dismissing keeps the local order. */ }
    finally { if (this.active) { this.confirming = false; this.flushPendingAccountsChange(); } }
  }
  private async save(): Promise<void> {
    if (this.workspace === undefined || this.saving || this.dragging || this.confirming || !this.dirty()) { return; }
    this.saving = true; this.error = '';
    try {
      await this.workspace.reorderAccounts(this.rows.map((item: AccountProfile): AccountOrderItem => ({ id: item.id, revision: item.revision })));
    } catch (_) {
      if (this.active) {
        this.error = I18nText.get($r('app.string.accksort_5')); this.saving = false;
        this.flushPendingAccountsChange();
      }
      return;
    }
    if (this.active) { this.saving = false; this.onSaved(); this.flushPendingAccountsChange(); }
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
      Column({ space: 12 }) {
        Text($r('app.string.accksort_6')).fontSize('13fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
        List({ space: 12, scroller: this.scroller }) {
          if (this.rows.length === 0) {
            ListItem() {
              Column({ space: 8 }) {
                MascotIllustration({ artwork: $r('app.media.mascot_account_sort_empty') })
                Text($r('app.string.accksort_8')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
                  .width('100%').textAlign(TextAlign.Center)
              }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
            }
          }
          ForEach(this.rows, (item: AccountProfile) => {
            ListItem() {
              Row({ space: 12 }) {
                AccountAvatar({ iconKey: item.iconKey, iconVariant: item.iconVariant, brandColor: item.brandColor, diameter: 40 })
                Column({ space: 4 }) {
                  Text(item.name).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(item.currencyId).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                Image($r('app.media.lucide_grip_vertical1')).width(20).height(24).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
              }.width('100%').padding(16).constraintSize({ minHeight: 72 }).borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
            }.id('account-sort-row-' + item.id).accessibilityText(item.name + I18nText.get($r('app.string.accksort_7')))
          }, (item: AccountProfile) => item.id + ':' + item.revision + ':' + item.name + ':' + item.currencyId + ':' +
            item.iconKey + ':' + (item.iconVariant || '') + ':' + item.brandColor)
            .onMove((from: number, to: number) => { this.move(from, to); }, {
              onDragStart: () => { this.dragging = true; }, onDrop: () => { this.finishDrag(); }
            })
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).enabled(!this.saving && !this.confirming)
        if (this.rows.length === 1) { Text($r('app.string.accksort_8')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')) }
        if (this.error.length > 0) { Text(this.error).fontSize('13fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 }) }
        Button(this.saving ? $r('app.string.accksort_9') : $r('app.string.accksort_10'), { type: ButtonType.Capsule }).width('100%').height(48)
          .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
          .enabled(this.rows.some((item: AccountProfile, index: number) => item.id !== this.originalIds[index]) && !this.saving && !this.dragging && !this.confirming && this.workspace !== undefined)
          .onClick(() => { this.save(); }).id('account-sort-save')
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12, bottom: 32 })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ avoidLayoutSafeArea: true, enableComponentSafeArea: true, content: { title: { mainTitle: $r('app.string.accksort_11') }, divider: { showType: DividerShowType.OFF },
        backIcon: { action: () => { this.closePage(); } } }, style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM]).id('account-sort-page')
  }
}
