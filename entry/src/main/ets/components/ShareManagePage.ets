import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { ShareEntrySummary, ShareSettlementHistoryItem } from '../domain/model/ExpenseShare';
import { I18nText } from '../utils/I18nText';
import { ManagementListAmount, ManagementListEmpty, ManagementListError, MANAGEMENT_ROW_INSET,
  MANAGEMENT_ROW_VERTICAL_INSET, MANAGEMENT_ROW_MIN_HEIGHT, MANAGEMENT_ROW_COLUMN_GAP, MANAGEMENT_ROW_LINE_GAP,
  MANAGEMENT_CARD_RADIUS, MANAGEMENT_CAPTION_INSET, MANAGEMENT_METADATA_SIZE, MANAGEMENT_TITLE_SIZE } from './ManagementListStyle';
import { Money } from '../core/money/Money';
import { currencyUnit } from '../core/money/Currencies';
import { Diag } from '../data/Diag';

/** 「我的 → 多人分摊」管理页：当前账本的待收、已结清与结算历史。 */
@Component
export struct ShareManagePage {
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop @Watch('reload') refreshToken: number = 0;
  bookName: string = '';
  onClose: () => void = () => {};
  onOpenEntry: (id: string) => void = () => {};
  @State private segment: number = 0;
  @State private entries: ShareEntrySummary[] = [];
  @State private settlements: ShareSettlementHistoryItem[] = [];
  @State private loading: boolean = true;
  @State private error: string = '';
  private request: number = 0;
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.reload(); }
  aboutToDisappear(): void { this.request++; }

  private async reload(): Promise<void> {
    if (this.workspace === undefined) { this.loading = false; return; }
    const request = ++this.request;
    this.loading = true;
    this.error = '';
    try {
      const overview = await this.workspace.shareOverview();
      if (request === this.request) {
        this.entries = overview[0];
        this.settlements = overview[1];
      }
    } catch (error) {
      Diag.error('ShareManagePage.reload', error);
      if (request === this.request) { this.error = I18nText.get($r('app.string.share_manage_load_error')); }
    } finally {
      if (request === this.request) { this.loading = false; }
    }
  }

  private pendingEntries(): ShareEntrySummary[] {
    return this.entries.filter((item: ShareEntrySummary) => BigInt(item.pendingMinor) > BigInt(0));
  }

  private settledEntries(): ShareEntrySummary[] {
    return this.entries.filter((item: ShareEntrySummary) => BigInt(item.pendingMinor) === BigInt(0));
  }

  private amount(minor: string, currencyId: string): string {
    return Money.fromMinorText(minor, currencyUnit(currencyId)).toDecimalString();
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
  private segmentChip(index: number, label: string) {
    Button(label, { type: ButtonType.Capsule }).layoutWeight(1).height(36).fontSize('14fp')
      .fontColor(this.segment === index ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_secondary'))
      .backgroundColor(this.segment === index ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_card'))
      .accessibilityText(label + (this.segment === index ? I18nText.get($r('app.string.recovery_10')) : ''))
      .id('share-manage-segment-' + index)
      .onClick(() => { if (this.segment !== index) { this.segment = index; } })
  }

  @Builder
  private emptyState(message: Resource, artwork: Resource) {
    ManagementListEmpty({ artwork: artwork, title: message,
      hint: $r('app.string.share_manage_empty_hint'), componentId: 'share-manage-empty' })
  }

  @Builder
  private entryRow(item: ShareEntrySummary, emphasizePending: boolean) {
    Row({ space: MANAGEMENT_ROW_COLUMN_GAP }) {
      Column({ space: MANAGEMENT_ROW_LINE_GAP }) {
        Text(item.title.length > 0 ? item.title : item.localDate).fontSize(MANAGEMENT_TITLE_SIZE)
          .fontColor($r('app.color.xq_font_primary')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.localDate).fontSize(MANAGEMENT_METADATA_SIZE).fontColor($r('app.color.xq_font_secondary'))
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: MANAGEMENT_ROW_LINE_GAP }) {
        ManagementListAmount({ currency: item.currencySymbol,
          amount: this.amount(emphasizePending ? item.pendingMinor : item.paidMinor, item.currencyId),
          amountColor: emphasizePending ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary') })
        Text(I18nText.format($r('app.string.share_manage_progress'), item.settledCount, item.memberCount))
          .fontSize(MANAGEMENT_METADATA_SIZE).fontColor($r('app.color.xq_font_secondary'))
      }.alignItems(HorizontalAlign.End)
    }.padding({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET,
      top: MANAGEMENT_ROW_VERTICAL_INSET, bottom: MANAGEMENT_ROW_VERTICAL_INSET })
      .constraintSize({ minHeight: MANAGEMENT_ROW_MIN_HEIGHT }).width('100%')
      .alignItems(VerticalAlign.Center)
      .accessibilityText(item.title + ' ' + I18nText.format($r('app.string.share_manage_progress'), item.settledCount, item.memberCount))
      .id('share-manage-entry-' + item.id)
      .onClick(() => { this.onOpenEntry(item.id); })
  }

  @Builder
  private entryList(items: ShareEntrySummary[], emphasizePending: boolean) {
    Column() {
      ForEach(items, (item: ShareEntrySummary, index: number) => {
        this.entryRow(item, emphasizePending)
        if (index < items.length - 1) {
          Divider().color($r('app.color.xq_comp_divider')).margin({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET })
        }
      }, (item: ShareEntrySummary) => JSON.stringify([item.id, item.currencyId, item.currencySymbol, item.title,
        item.localDate, item.occurredAtMs, item.paidMinor, item.pendingMinor, item.memberCount, item.settledCount,
        emphasizePending]))
    }.width('100%').borderRadius(MANAGEMENT_CARD_RADIUS).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
  }

  @Builder
  private historyRow(item: ShareSettlementHistoryItem) {
    Row({ space: MANAGEMENT_ROW_COLUMN_GAP }) {
      Column({ space: MANAGEMENT_ROW_LINE_GAP }) {
        Text((item.direction === 'received' ? I18nText.get($r('app.string.share_settle_received')) :
          I18nText.get($r('app.string.share_settle_returned'))) + ' · ' + item.memberName)
          .fontSize(MANAGEMENT_TITLE_SIZE).fontColor($r('app.color.xq_font_primary')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.entryTitle + ' · ' + item.localDate + (item.accountName.length > 0 ? ' · ' + item.accountName : ''))
          .fontSize(MANAGEMENT_METADATA_SIZE).fontColor($r('app.color.xq_font_secondary')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      ManagementListAmount({ currency: (item.direction === 'received' ? '+ ' : '− ') + item.currencySymbol,
        amount: this.amount(item.amountMinor, item.currencyId),
        currencyColor: item.direction === 'received' ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_warning'),
        amountColor: item.direction === 'received' ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_warning') })
    }.padding({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET,
      top: MANAGEMENT_ROW_VERTICAL_INSET, bottom: MANAGEMENT_ROW_VERTICAL_INSET })
      .constraintSize({ minHeight: MANAGEMENT_ROW_MIN_HEIGHT }).width('100%')
      .alignItems(VerticalAlign.Center)
      .id('share-manage-history-' + item.id)
      .onClick(() => { this.onOpenEntry(item.transactionId); })
  }

  @Builder
  private historyList() {
    Column() {
      ForEach(this.settlements, (item: ShareSettlementHistoryItem, index: number) => {
        this.historyRow(item)
        if (index < this.settlements.length - 1) {
          Divider().color($r('app.color.xq_comp_divider')).margin({ left: MANAGEMENT_ROW_INSET, right: MANAGEMENT_ROW_INSET })
        }
      }, (item: ShareSettlementHistoryItem) => item.id + ':' + item.transactionId + ':' + item.direction + ':' +
        item.memberName + ':' + item.entryTitle + ':' + item.localDate + ':' + item.accountName + ':' +
        item.currencyId + ':' + item.amountMinor)
    }.width('100%').borderRadius(MANAGEMENT_CARD_RADIUS).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
  }

  build() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            if (this.bookName.length > 0) {
              Text(this.bookName).fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').padding({ left: MANAGEMENT_CAPTION_INSET, right: MANAGEMENT_CAPTION_INSET }).id('share-manage-book')
            }
            Row({ space: 8 }) {
              this.segmentChip(0, I18nText.get($r('app.string.share_member_pending_label')))
              this.segmentChip(1, I18nText.get($r('app.string.share_member_settled_label')))
              this.segmentChip(2, I18nText.get($r('app.string.share_manage_history')))
            }.width('100%').id('share-manage-segments')
            if (this.loading) {
              Text($r('app.string.adjhist_7')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                .padding(24).id('share-manage-loading')
            } else if (this.error.length > 0 && this.entries.length === 0) {
              ManagementListError({ message: this.error, retryId: 'share-manage-retry',
                onRetry: () => { this.reload(); } })
            } else if (this.segment === 0) {
              if (this.pendingEntries().length === 0) {
                this.emptyState($r('app.string.share_manage_pending_empty'), $r('app.media.mascot_share_pending_empty'))
              } else {
                this.entryList(this.pendingEntries(), true)
              }
            } else if (this.segment === 1) {
              if (this.settledEntries().length === 0) {
                this.emptyState($r('app.string.share_manage_settled_empty'), $r('app.media.mascot_share_settled_empty'))
              } else {
                this.entryList(this.settledEntries(), false)
              }
            } else {
              if (this.settlements.length === 0) {
                this.emptyState($r('app.string.share_manage_history_empty'), $r('app.media.mascot_share_history_empty'))
              } else {
                this.historyList()
              }
            }
          }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
        }.id('share-manage-scroll').width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.share_title') }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'share-manage-close', action: (): void => { this.onClose(); } } },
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
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('share-manage-page')
  }
}
