import { deviceInfo } from '@kit.BasicServicesKit';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { DEFAULT_TRANSACTION_COLORS, TransactionColors, TransactionColorKind } from '../presentation/ledger/TransactionColors';
import { CategoryIconBadge } from './CategoryIconBadge';
import { MascotIllustration } from './MascotIllustration';
import { LedgerSwipeActions } from './LedgerSwipeActions';
import { AccountProfile } from '../domain/model/AccountProfile';
import { LedgerSearchCursor } from '../domain/model/LedgerSearch';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, BottomBuilderShowType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { LedgerEntry, presentEntry, displayAmount, ledgerEntryRenderKey } from '../presentation/ledger/LedgerOverview';
import { Money } from '../core/money/Money';
import { currencyUnit, currencyDefinition } from '../core/money/Currencies';
import { I18nText } from '../utils/I18nText';
import { Diag } from '../data/Diag';
import { TransactionTagSheet } from './TransactionTagSheet';
import { TagBatchBar } from './TagBatchBar';
import { TagBatchSelection } from '../presentation/ledger/TagBatchSelection';
import { TransactionTagBatchResult } from '../domain/model/EntryTagging';

const SEARCH_INPUT_ID = 'ledger-search-input';
const ACCOUNT_FILTER_ID = 'search-account-filter';

@Component
export struct LedgerSearchPage {
  @StorageProp('transactionColorSelection') private transactionColorSelection: string = DEFAULT_TRANSACTION_COLORS;
  private transactionColor(kind: TransactionColorKind): Resource { return TransactionColors.color(kind,this.transactionColorSelection); }
  workspace: LedgerWorkspace | undefined = undefined;
  pendingReimbursements: boolean = false;
  @Prop accounts: AccountProfile[] = [];
  chipMaterial: SystemUiMaterial | undefined = undefined;
  menuMaterial: SystemUiMaterial | undefined = undefined;
  @State private accountId: string = '';
  @Prop @Watch('reload') refreshToken: number = 0;
  onClose: () => void = () => {};
  onOpenEntry: (entry: LedgerEntry) => void = () => {};
  onEditEntry: (entry: LedgerEntry) => void = () => {};
  onDeleteEntry: (entry: LedgerEntry) => void = () => {};
  onPrepaidAction: (entry: LedgerEntry, action: string) => void = () => {};
  onEntryTagsSaved: () => void = () => {};
  onBatchTagsApplied: (result: TransactionTagBatchResult) => void = () => {};
  onRegisterTagBack: (handler: () => boolean) => void = () => {};
  editable: boolean = true;
  @Prop busy: boolean = false;
  @State private activeSwipeId: string = '';
  @State private tagBatchActive: boolean = false;
  @State private tagBatchVersion: number = 0;
  @State private tagBatchCount: number = 0;
  @State private tagBatchAllSelected: boolean = false;
  @State private tagBatchResolving: boolean = false;
  @State private showEntryTagSheet: boolean = false;
  @State private entryTagMode: 'single' | 'batch' = 'single';
  @State private entryTagTransactionId: string = '';
  @State private entryTagRequestToken: number = 0;
  private readonly tagSelection: TagBatchSelection = new TagBatchSelection();
  private tagCountRequest: number = 0;
  @State private keyword: string = '';
  @State private entries: LedgerEntry[] = [];
  @State private loading: boolean = false;
  @State private hasMore: boolean = false;
  private cursor: LedgerSearchCursor | undefined = undefined;
  private searchTimer: number = -1;
  private active: boolean = false;
  @State private error: string = '';
  private request: number = 0;
  private focusTimer: number = -1;
  private readonly controller: SearchController = new SearchController();
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.active = true; this.onRegisterTagBack(() => this.tagBackHandler()); this.reload(); }
  aboutToDisappear(): void {
    this.active = false; this.request++;
    if (this.searchTimer !== -1) { clearTimeout(this.searchTimer); this.searchTimer = -1; }
    if (this.focusTimer !== -1) { clearTimeout(this.focusTimer); this.focusTimer = -1; }
  }
  private focusSearch(): void {
    if (this.focusTimer !== -1) { clearTimeout(this.focusTimer); }
    this.focusTimer = setTimeout(() => {
      this.focusTimer = -1;
      this.getUIContext().getFocusController().requestFocus('ledger-search-input');
    }, 100);
  }
  private tagBackHandler(): boolean {
    if (this.showEntryTagSheet) { this.showEntryTagSheet = false; return true; }
    if (this.tagBatchActive) { this.exitTagBatch(); return true; }
    return false;
  }

  private close(): void {
    if (this.tagBatchActive) { this.exitTagBatch(); return; }
    this.controller.stopEditing(); this.onClose();
  }
  private queueSearch(): void {
    this.request++;
    if (this.searchTimer !== -1) { clearTimeout(this.searchTimer); }
    this.entries = []; this.cursor = undefined; this.hasMore = false; this.error = '';
    this.loading = this.keyword.trim().length > 0;
    this.searchTimer = setTimeout(() => { this.searchTimer = -1; this.reload(); }, 250);
  }
  private reload(): void {
    this.activeSwipeId = '';
    if (this.searchTimer !== -1) { clearTimeout(this.searchTimer); this.searchTimer = -1; }
    this.entries = []; this.cursor = undefined; this.hasMore = false;
    this.scroller.scrollTo({ xOffset: 0, yOffset: 0 });
    this.fetchPage(false);
  }
  private async fetchPage(append: boolean): Promise<void> {
    if (!this.active || !this.workspace) { return; }
    if (append && (this.loading || !this.hasMore)) { return; }
    const query = this.keyword.trim();
    const request = ++this.request;
    this.error = '';
    if (!query && !this.pendingReimbursements) { this.loading = false; return; }
    this.loading = true;
    try {
      const cursor = append ? this.cursor : undefined;
      const page = this.pendingReimbursements ? await this.workspace.pendingReimbursementEntries(cursor) :
        await this.workspace.searchEntries(query, cursor, 50, this.accountId);
      if (this.active && request === this.request) {
        const values = page.entries.map(presentEntry);
        this.entries = append ? this.entries.concat(values) : values;
        this.cursor = page.nextCursor; this.hasMore = page.hasMore;
      }
    } catch (error) {
      Diag.error('LedgerSearchPage.fetchPage', error);
      if (this.active && request === this.request) { this.error = I18nText.get($r('app.string.search_1')); }
    } finally { if (this.active && request === this.request) { this.loading = false; this.refreshTagBatchCount(); } }
  }
  private amount(entry: LedgerEntry): string {
    if (this.pendingReimbursements && entry.pendingReimbursementMinor !== undefined && entry.fx !== undefined) {
      const code = entry.fx.currencyId;
      return currencyDefinition(code).symbol + displayAmount(entry.pendingReimbursementMinor, currencyUnit(code));
    }
    const sign = entry.prepaidId ? (entry.prepaidKind === 'refund' ? '+' : '−') : entry.recoveryKind || entry.income ? '+' : entry.transfer ? '' : '−';
    if (entry.fx) {
      return sign + currencyDefinition(entry.fx.currencyId).symbol + Money.fromMinorText(entry.fx.paidMinor, currencyUnit(entry.fx.currencyId)).toDecimalString();
    }
    return sign + currencyDefinition(this.workspace?.bookCurrency.id || 'CNY').symbol + displayAmount(entry.recoveryKind ? (-BigInt(entry.minor)).toString() : entry.minor, currencyUnit(this.workspace?.bookCurrency.id || 'CNY'));
  }
  private taggableEntry(entry: LedgerEntry): boolean { return !entry.prepaidId && !entry.recoveryKind; }

  private async resolveTagFilterIds(): Promise<string[]> {
    if (!this.workspace || this.pendingReimbursements) { return []; }
    return this.workspace.searchTaggableTransactionIds(this.keyword.trim(), this.accountId);
  }

  private async resolveTagTargets(): Promise<string[]> {
    return this.tagSelection.resolve(await this.resolveTagFilterIds());
  }

  private refreshTagBatchCount(): void {
    if (!this.tagBatchActive) {
      this.tagBatchCount = 0; this.tagBatchResolving = false; this.tagBatchAllSelected = false;
      return;
    }
    const request = ++this.tagCountRequest;
    this.tagBatchResolving = true;
    this.resolveTagFilterIds().then((filterIds: string[]) => {
      if (this.active && request === this.tagCountRequest) {
        this.tagBatchCount = this.tagSelection.resolve(filterIds).length;
        this.tagBatchAllSelected = filterIds.length > 0 &&
          filterIds.every((id: string) => this.tagSelection.isSelected(id, true));
        this.tagBatchResolving = false;
      }
    }).catch((error: Error) => {
      Diag.error('LedgerSearchPage.tagBatchCount', error);
      if (this.active && request === this.tagCountRequest) { this.tagBatchResolving = false; }
    });
  }

  private tagBatchCountText(): string {
    if (this.tagSelection.allFilter) {
      return this.tagBatchResolving ? I18nText.get($r('app.string.entrytag_filter_pending')) :
        I18nText.format($r('app.string.entrytag_filter_count'), this.tagBatchCount);
    }
    return I18nText.format($r('app.string.entrytag_selected_count'), this.tagBatchCount);
  }

  private startTagBatch(id: string): void {
    if (!this.editable || this.pendingReimbursements || this.workspace === undefined) { return; }
    this.activeSwipeId = '';
    this.tagSelection.reset(id);
    this.tagBatchActive = true;
    this.refreshTagBatchCount();
    this.tagBatchVersion++;
  }

  private exitTagBatch(): void {
    this.tagBatchActive = false;
    this.tagSelection.reset();
    this.tagBatchCount = 0;
    this.tagBatchAllSelected = false;
    this.tagBatchVersion++;
  }

  private toggleTagBatchAll(): void {
    if (this.tagBatchAllSelected) { this.tagSelection.clearSelection(); }
    else { this.tagSelection.selectAll(); }
    this.refreshTagBatchCount();
    this.tagBatchVersion++;
  }

  private toggleTagBatchSelection(id: string): void {
    this.tagSelection.toggle(id, true);
    this.refreshTagBatchCount();
    this.tagBatchVersion++;
  }

  private openEntryTags(id: string): void {
    if (!this.editable || this.pendingReimbursements || this.workspace === undefined) { return; }
    this.entryTagMode = 'single';
    this.entryTagTransactionId = id;
    this.entryTagRequestToken++;
    this.showEntryTagSheet = true;
  }

  private openBatchTagSheet(): void {
    if (this.tagBatchCount === 0 || this.workspace === undefined) { return; }
    this.entryTagMode = 'batch';
    this.entryTagTransactionId = '';
    this.entryTagRequestToken++;
    this.showEntryTagSheet = true;
  }

  private entryTagSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: 480, showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE };
    if (deviceInfo.apiAvailable('26.0.0') && this.menuMaterial !== undefined) { applyPopupMaterial(options, this.menuMaterial); }
    else { options.backgroundColor = $r('app.color.xq_app_surface_page'); }
    return options;
  }

  @Builder
  private entryTagSheet() {
    TransactionTagSheet({ workspace: this.workspace, mode: this.entryTagMode, transactionId: this.entryTagTransactionId,
      requestToken: this.entryTagRequestToken, chipMaterial: this.chipMaterial,
      resolveTargets: (): Promise<string[]> => this.resolveTagTargets(),
      onClose: () => { this.showEntryTagSheet = false; },
      onSingleSaved: () => { this.onEntryTagsSaved(); },
      onBatchApplied: (result: TransactionTagBatchResult) => {
        this.exitTagBatch();
        this.onBatchTagsApplied(result);
      } })
  }

  @Builder
  private resultRow(entry: LedgerEntry) {
    Row({ space: 12 }) {
      CategoryIconBadge({ icon: entry.icon, badgeSize: 44, glyphSize: 28 })
        .id('search-receipt-' + entry.id + '-icon')
      Column({ space: 5 }) {
        Text(entry.title).fontSize('15fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
          .constraintSize({ maxWidth: '100%' }).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .id('search-receipt-' + entry.id + '-title')
        Row() {
          Text(entry.date.replace(/-/g, '/') + ' ' + entry.time + (entry.account && entry.account !== '不使用账户' ? ' · ' : ''))
            .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).maxLines(1)
          if (entry.account && entry.account !== '不使用账户') {
            Text(entry.account).fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).flexShrink(1)
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).id('search-receipt-' + entry.id + '-account-name')
          }
        }.width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Text(this.amount(entry)).fontSize('16fp').fontFamily('XiaoQiaoDINMedium')
        .fontColor(this.pendingReimbursements ? $r('app.color.xq_font_emphasize') :
          this.transactionColor(entry.prepaidId ? (entry.prepaidKind === 'refund' ? 'income' : 'transfer') : entry.transfer ? 'transfer' : entry.income || entry.recoveryKind ? 'income' : 'expense'))
        .maxLines(1).constraintSize({ maxWidth: '42%' })
        .id('search-receipt-' + entry.id + '-amount')
    }.width('100%').padding(16).borderRadius(16).backgroundColor($r('app.color.xq_comp_common_contrary'))
      .id('search-receipt-' + entry.id)
      .onClick(() => { this.controller.stopEditing(); this.onOpenEntry(entry); })
  }
  @Builder
  private titleSearch() {
    Row() {
      if (deviceInfo.apiAvailable('26.0.0')) {
        Search({ value: this.keyword, placeholder: $r('app.string.bill_28'), controller: this.controller })
            .id(SEARCH_INPUT_ID).width('100%').height(44).borderRadius(22)
            .backgroundColor(this.chipMaterial !== undefined ? Color.Transparent : $r('app.color.xq_app_surface_card'))
            .systemMaterial(this.chipMaterial).textFont({ size: '14fp' }).placeholderFont({ size: '14fp' })
            .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_secondary'))
            .searchIcon({ src: $r('app.media.lucide_search1'), size: 18, color: $r('app.color.xq_icon_secondary') })
            .cancelButton({ style: CancelButtonStyle.INPUT, icon: { src: $r('app.media.lucide_x1'), size: 18, color: $r('app.color.xq_icon_secondary') } })
            .enableKeyboardOnFocus(true)
            .onAppear(() => { this.focusSearch(); })
            .maxLength(200).onChange((value: string) => { this.keyword = value; this.queueSearch(); })
            .onSubmit(() => { this.controller.stopEditing(); this.reload(); })
      } else {
        Search({ value: this.keyword, placeholder: $r('app.string.bill_28'), controller: this.controller })
            .id(SEARCH_INPUT_ID).width('100%').height(44).borderRadius(22)
            .backgroundColor($r('app.color.xq_app_surface_card'))
            .textFont({ size: '14fp' }).placeholderFont({ size: '14fp' })
            .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_secondary'))
            .searchIcon({ src: $r('app.media.lucide_search1'), size: 18, color: $r('app.color.xq_icon_secondary') })
            .cancelButton({ style: CancelButtonStyle.INPUT, icon: { src: $r('app.media.lucide_x1'), size: 18, color: $r('app.color.xq_icon_secondary') } })
            .enableKeyboardOnFocus(true)
            .onAppear(() => { this.focusSearch(); })
            .maxLength(200).onChange((value: string) => { this.keyword = value; this.queueSearch(); })
            .onSubmit(() => { this.controller.stopEditing(); this.reload(); })
      }
    }.width('100%').height(56).alignItems(VerticalAlign.Center)
      .padding({ left: 64, right: 16 }).hitTestBehavior(HitTestMode.Transparent)
  }

  private selectAccount(id: string): void {
    if (id === this.accountId) { return; }
    this.accountId = id; this.reload();
  }
  private accountMenuOptions(): MenuOptions {
    const options: MenuOptions = { placement: Placement.BottomLeft };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.menuMaterial !== undefined) { applyPopupMaterial(options, this.menuMaterial); }
    }
    return options;
  }
  @Builder
  private accountMenu() {
    Menu() {
      MenuItem({ content: this.accountId ? $r('app.string.export_4') : $r('app.string.search_2') })
        .contentFontColor(!this.accountId ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
        .onClick(() => { this.selectAccount(''); })
      ForEach(this.accounts, (account: AccountProfile) => {
        MenuItem({ content: (this.accountId === account.id ? '✓ ' : '') + account.name + ' · ' + account.currencyId + (account.archived ? I18nText.get($r('app.string.recovery_1')) : '') })
          .contentFontColor(this.accountId === account.id ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
          .onClick(() => { this.selectAccount(account.id); })
      }, (account: AccountProfile) => account.id + ':' + account.revision + ':' + account.name + ':' +
        account.currencyId + ':' + String(account.archived))
    }
  }
  @Builder
  private accountFilter() {
    Row() {
      if (deviceInfo.apiAvailable('26.0.0')) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 6 }) {
            Text(this.accountId ? this.accounts.find((account: AccountProfile) => account.id === this.accountId)?.name || $r('app.string.search_3') : $r('app.string.export_4'))
              .fontSize('13fp').fontColor(this.accountId ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Image($r('app.media.lucide_chevron_down1')).width(12).height(12).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
          }
        }.height(32).padding({ left: 12, right: 12 }).constraintSize({ maxWidth: '80%' })
          .backgroundColor(this.chipMaterial !== undefined ? Color.Transparent : $r('app.color.xq_app_surface_card'))
          .systemMaterial(this.chipMaterial).id(ACCOUNT_FILTER_ID)
          .onClick(() => { this.controller.stopEditing(); })
          .bindMenu(this.accountMenu, this.accountMenuOptions())
      } else {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 6 }) {
            Text(this.accountId ? this.accounts.find((account: AccountProfile) => account.id === this.accountId)?.name || $r('app.string.search_3') : $r('app.string.export_4'))
              .fontSize('13fp').fontColor(this.accountId ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_primary'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
            Image($r('app.media.lucide_chevron_down1')).width(12).height(12).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
          }
        }.height(32).padding({ left: 12, right: 12 }).constraintSize({ maxWidth: '80%' })
          .backgroundColor($r('app.color.xq_app_surface_card'))
          .id(ACCOUNT_FILTER_ID)
          .onClick(() => { this.controller.stopEditing(); })
          .bindMenu(this.accountMenu, this.accountMenuOptions())
      }
      Blank()
    }.width('100%').height(48).padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center)
  }

  @Builder
  private tagBatchOverlay() {
    if (this.tagBatchActive) {
      TagBatchBar({ countText: this.tagBatchCountText(), allSelected: this.tagBatchAllSelected,
        busy: this.tagBatchResolving, actionEnabled: this.tagBatchCount > 0, bottomOffset: 12, includeSystemInset: true,
        onToggleAll: () => { this.toggleTagBatchAll(); },
        onOpenTags: () => { this.openBatchTagSheet(); },
        onExit: () => { this.exitTagBatch(); } })
    }
  }

  build() {
    HdsNavigation() {
      // Follow the HDS navigation example: bind the direct scrollable child so
      // the component safe area reserves both the title and bottomBuilder.
      List({ space: 12, scroller: this.scroller }) {
        if (!this.pendingReimbursements && !this.keyword.trim()) {
          ListItem() {
            Column({ space: 8 }) {
              MascotIllustration({ artwork: $r('app.media.mascot_search_prompt'), displayWidth: 128 })
              Text($r('app.string.search_4')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                .width('100%').textAlign(TextAlign.Center)
            }.width('100%').padding({ top: 20, bottom: 24, left: 8, right: 8 })
          }
        } else {
          ForEach(this.entries, (entry: LedgerEntry) => {
            ListItem() {
              if (this.pendingReimbursements) {
                this.resultRow(entry)
              } else {
                LedgerSwipeActions({ entryId: entry.id, activeId: this.activeSwipeId, busy: this.busy,
                  editable: this.editable, prepaid: !!entry.prepaidId,
                  taggable: this.taggableEntry(entry) && !this.pendingReimbursements,
                  selectionMode: this.tagBatchActive,
                  selected: this.tagBatchActive && this.tagBatchVersion >= 0 && this.tagSelection.isSelected(entry.id, true),
                  onTags: () => { this.openEntryTags(entry.id); },
                  onBatchSelect: () => { this.startTagBatch(entry.id); },
                  onToggleSelection: () => { this.toggleTagBatchSelection(entry.id); },
                  onPrepaidAction: (action: string) => { this.onPrepaidAction(entry, action); },
                  onEdit: () => { this.onEditEntry(entry); },
                  onDelete: () => { this.onDeleteEntry(entry); },
                  menuMaterial: this.menuMaterial,
                  content: () => { this.resultRow(entry); } }).width('100%')
              }
            }
          }, (entry: LedgerEntry) => ledgerEntryRenderKey(entry) + ':' + this.transactionColorSelection)
          if (this.loading) { ListItem() { Text($r('app.string.search_5')).fontSize('14fp').padding(24) } }
          else if (this.error) {
            ListItem() {
              Button(this.error + I18nText.get($r('app.string.bill_34')), { type: ButtonType.Capsule })
                .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
                .constraintSize({ minHeight: 40 })
                .onClick(() => { if (this.entries.length > 0) { this.fetchPage(true); } else { this.reload(); } })
            }
          } else if (this.entries.length === 0) {
            ListItem() {
              Column({ space: 8 }) {
                MascotIllustration({ artwork: $r('app.media.mascot_search_empty') })
                Text(this.pendingReimbursements ? $r('app.string.my_pending_reimbursements_empty') : $r('app.string.search_6'))
                  .fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
                  .width('100%').textAlign(TextAlign.Center)
              }.width('100%').padding({ top: 24, bottom: 24, left: 8, right: 8 })
            }
          } else if (!this.hasMore) {
            ListItem() {
              Text($r('app.string.bill_40')).fontSize('12fp').fontColor($r('app.color.xq_font_tertiary'))
                .width('100%').textAlign(TextAlign.Center).padding({ top: 24, bottom: 16 })
            }
          }
        }
      }.width('100%').height('100%').padding({ left: 16, right: 16 })
        .contentStartOffset(12).contentEndOffset(this.tagBatchActive ? 112 : 24)
        .clip(false).cachedCount(3, true)
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring)
        .onReachEnd(() => { if (!this.error) { this.fetchPage(true); } })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .dynamicHideTitleBar({ hideTitleArea: false, hideBottomBuilder: false, hideStatusBar: false })
      .titleBar({ avoidLayoutSafeArea: true, enableComponentSafeArea: true, content: {
        title: { mainTitle: this.pendingReimbursements ? $r('app.string.editor_86') : '' },
        stackBuilder: this.pendingReimbursements ? undefined : (): void => { this.titleSearch(); },
        bottomBuilder: this.pendingReimbursements ? undefined :
          { builder: (): void => { this.accountFilter(); }, height: 48, showType: BottomBuilderShowType.DIRECTLY_SHOW },
        divider: { showType: DividerShowType.OFF }, backIcon: { action: () => { this.close(); } } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .bindToScrollable([this.scroller]).backgroundColor($r('app.color.xq_app_surface_page'))
      .bindSheet($$this.showEntryTagSheet, this.entryTagSheet(), this.entryTagSheetOptions())
      .overlay(this.tagBatchOverlay(), { align: Alignment.Bottom })
  }
}
