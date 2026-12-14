import { currencyUnit } from '../core/money/Currencies';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { AccountAdjustment, AdjustmentCursor } from '../domain/model/AccountCalibration';
import { AccountProfile } from '../domain/model/AccountProfile';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { Money } from '../core/money/Money';
import { CurrencyUnit } from '../core/money/CurrencyUnit';
import { I18nText } from '../utils/I18nText';
import { MascotIllustration } from './MascotIllustration';

@Component
export struct AccountAdjustmentHistoryPage {
  @Prop account: AccountProfile | undefined = undefined;
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop @Watch('reload') refreshToken: number = 0;
  onClose: () => void = () => {};
  @State private items: AccountAdjustment[] = [];
  @State private loading: boolean = false;
  @State private error: string = '';
  @State private next: AdjustmentCursor | undefined = undefined;
  private request: number = 0;
  private active: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  private amountCurrency(): CurrencyUnit { return currencyUnit(this.account?.currencyId || 'CNY'); }

  aboutToAppear(): void { this.active = true; this.load(false); }
  aboutToDisappear(): void { this.active = false; this.request++; }

  private reload(): void {
    if (this.active) { this.load(false); }
  }

  private async load(more: boolean): Promise<void> {
    // A refresh must replace an in-flight page request instead of being dropped;
    // otherwise a write committed while "load more" is running stays invisible.
    if (more && (this.loading || this.next === undefined)) { return; }
    const request = ++this.request;
    this.loading = true; this.error = '';
    try {
      if (this.workspace === undefined || this.account === undefined) { throw new Error('ACCOUNT_UNAVAILABLE'); }
      const page = await this.workspace.accountAdjustments(this.account.id, more ? this.next : undefined);
      if (this.active && request === this.request) {
        this.items = more ? this.items.concat(page.items) : page.items; this.next = page.next;
      }
    } catch (_) {
      if (this.active && request === this.request) { this.error = I18nText.get($r('app.string.adjhist_1')); }
    }
    finally { if (request === this.request) { this.loading = false; } }
  }
  private money(minor: string): string { return Money.fromMinorText(minor, this.amountCurrency()).toDecimalString(); }
  private signed(minor: string): string { return (BigInt(minor) > BigInt(0) ? '+' : '') + this.money(minor); }
  private dateText(time: number): string {
    const date = new Date(time);
    return `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')} ${String(date.getHours()).padStart(2, '0')}:${String(date.getMinutes()).padStart(2, '0')}`;
  }
  private historyDate(item: AccountAdjustment): string {
    if (item.offsetMinutes === undefined) { return this.dateText(item.occurredAtMs); }
    return new Date(item.occurredAtMs + item.offsetMinutes * 60000).toISOString().slice(0, 19).replace('T', ' ');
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
          Text(this.account?.name || '').fontSize('18fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
          Text($r('app.string.adjhist_2')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
          ForEach(this.items, (item: AccountAdjustment) => {
            Column({ space: 12 }) {
              Row({ space: 12 }) {
                Text(item.kind === 'balance_snapshot' ? $r('app.string.balance_snapshot_title') :
                  item.kind === 'opening' ? $r('app.string.adjhist_3') : $r('app.string.adjhist_4'))
                  .fontSize('16fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
                Text(item.kind === 'balance_snapshot' ? this.money(item.afterMinor) : this.signed(item.deltaMinor)).fontSize('20fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
                  .maxLines(1).minFontSize('12fp').maxFontSize('20fp').constraintSize({ maxWidth: '60%' }).id((item.kind === 'balance_snapshot' ? 'adjustment-after-' : 'adjustment-delta-') + item.id)
              }.width('100%')
              if (item.kind === 'balance_snapshot') {
                Text(I18nText.get($r('app.string.import_84')) + ' ' + (item.rawAmount || ''))
                  .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              } else {
                Row({ space: 12 }) {
                  Column({ space: 4 }) {
                    Text($r('app.string.adjhist_5')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
                    Text(this.money(item.beforeMinor)).fontSize('16fp').fontFamily('XiaoQiaoDINRegular').fontColor($r('app.color.xq_font_secondary')).maxLines(1).minFontSize('10fp').maxFontSize('16fp')
                  }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                  Image($r('app.media.lucide_arrow_right1')).width(18).height(18).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
                  Column({ space: 4 }) {
                    Text($r('app.string.adjhist_6')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
                    Text(this.money(item.afterMinor)).fontSize('16fp').fontFamily('XiaoQiaoDINRegular').fontColor($r('app.color.xq_font_primary')).maxLines(1).minFontSize('10fp').maxFontSize('16fp')
                      .id('adjustment-after-' + item.id)
                  }.layoutWeight(1).alignItems(HorizontalAlign.End)
                }.width('100%')
              }
              if (item.reason) {
                Text(item.reason).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
              }
              Text(this.historyDate(item)).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
            }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card')).id('adjustment-row-' + item.id)
          }, (item: AccountAdjustment) => JSON.stringify([item.id, item.kind, item.beforeMinor, item.afterMinor,
            item.deltaMinor, item.reason, item.rawAmount || '', item.offsetMinutes === undefined ? 0 : item.offsetMinutes,
            item.occurredAtMs]))
          if (this.loading) { Text($r('app.string.adjhist_7')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).padding(16) }
          if (this.error) {
            Text(this.error).fontSize('14fp').fontColor($r('app.color.xq_warning')).width('100%').padding({ left: 8, right: 8 })
            Button($r('app.string.adjhist_8')).onClick(() => { this.load(this.items.length > 0); }).id('adjustment-history-retry')
          } else if (!this.loading && this.items.length === 0) {
            Column({ space: 8 }) {
              MascotIllustration({ artwork: $r('app.media.mascot_balance_adjustments_empty'), displayWidth: 128 })
              Text($r('app.string.adjhist_9')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').textAlign(TextAlign.Center)
            }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
          }
          if (this.next !== undefined && !this.loading && !this.error) {
            Button($r('app.string.adjhist_10')).fontSize('14fp').fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_card'))
              .onClick(() => { this.load(true); }).id('adjustment-history-more')
          }
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 24 })
      }.width('100%').height('100%').constraintSize({ maxWidth: 720 }).align(Alignment.Top).scrollBar(BarState.Off).clip(false).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ avoidLayoutSafeArea: true, enableComponentSafeArea: true, content: { title: { mainTitle: $r('app.string.adjhist_11') }, divider: { showType: DividerShowType.OFF }, backIcon: { componentId: 'adjustment-history-close', action: () => { this.onClose(); } } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } }, scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .systemBarStyle({ statusBarContentColor: this.statusBarColor() }, { statusBarContentColor: this.statusBarColor() })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('account-adjustment-history')
  }
}
