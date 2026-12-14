import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { LedgerLoadingIndicator, LedgerLoadingSkeleton } from './LedgerLoadingSkeleton';
import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { window } from '@kit.ArkUI';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode, TextStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { ApiInfo } from '../utils/ApiInfo';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { BackupFiles } from '../data/backup/BackupFiles';
import { AttachmentCloudService } from '../data/attachcloud/AttachmentCloudService';
import { Diag } from '../data/Diag';
import { DEFAULT_LEDGER_EXPORT_KEYS, exportLedgerCsv, filterLedgerEntries, LEDGER_EXPORT_COLUMNS,
  LedgerExportColumn, LedgerImportSourceValue } from '../data/exchange/LedgerCsvExport';
import { LedgerXlsxExport } from '../data/exchange/LedgerXlsxExport';
import { LedgerAttachmentZipExport } from '../data/exchange/LedgerAttachmentZipExport';
import { LedgerAccount, LedgerSnapshot, RecentAccountIds, SavedLedgerEntry } from '../domain/model/LedgerSnapshot';
import { AccountProfile } from '../domain/model/AccountProfile';
import { LedgerBook } from '../domain/model/LedgerBook';
import { AccountAvatar } from './AccountAvatar';
import { BookCoverBadge } from './BookCoverBadge';
import { SeedNames } from '../utils/SeedNames';
import { localDate, parseLocalDate } from '../presentation/statistics/StatisticsPeriod';
import { I18nText } from '../utils/I18nText';
import { FieldChevron, DateRangeFields } from './FormFieldContainer';

@Component
export struct LedgerExportPage {
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop @Watch('refreshTokenChanged') refreshToken: number = 0;
  monthKey: string = '';
  @Prop accountProfiles: AccountProfile[] = [];
  sheetMaterial: SystemUiMaterial | undefined = undefined;
  onClose: () => void = () => {};
  @State private snapshot: LedgerSnapshot | undefined = undefined;
  @State private exportSnapshot: LedgerSnapshot | undefined = undefined;
  @State private exportRangeEntries: SavedLedgerEntry[] = [];
  @State private exportBookName: string = '';
  @State private exportKind: string = 'all';
  @State private exportAccountNames: string[] = [];
  private selectedExportAccountIds: string[] = [];
  private knownExportAccountIds: string[] = [];
  private accountSelectionInitialized: boolean = false;
  @State private showAccountSheet: boolean = false;
  @State private accountBottomInset: number = 0;
  @State private exportBookIds: string[] = [];
  @State private exportBooks: LedgerBook[] = [];
  @State private pendingBookIds: string[] = [];
  @State private showBookSheet: boolean = false;
  @State private bookBottomInset: number = 0;
  @State private bookSheetHeight: number = 0;
  @State private exportStartDate: string = '';
  @State private exportEndDate: string = '';
  @State private showRangeSheet: boolean = false;
  @State private showFieldSheet: boolean = false;
  @State private rangeQuerying: boolean = false;
  @State private rangeStart: string = '';
  @State private rangeEnd: string = '';
  @State private loading: boolean = true;
  @State private busy: boolean = false;
  @State private message: string = '';
  @State private error: boolean = false;
  @State private selectedExportKeys: string[] = DEFAULT_LEDGER_EXPORT_KEYS.slice();
  private active: boolean = false;
  private loadRequest: number = 0;
  private rangeRequest: number = 0;
  private pendingRefresh: boolean = false;
  private readonly scroller: Scroller = new Scroller();
  private readonly bookSheetScroller: Scroller = new Scroller();
  private readonly accountSheetScroller: Scroller = new Scroller();
  private readonly rangeSheetScroller: Scroller = new Scroller();
  private readonly fieldSheetScroller: Scroller = new Scroller();

  aboutToAppear(): void { this.active = true; this.load(); }

  aboutToDisappear(): void {
    this.active = false;
    this.loadRequest++;
    this.rangeRequest++;
    this.pendingRefresh = false;
  }

  /** A committed write changes the rows the preview and CSV are built from. */
  private refreshTokenChanged(): void {
    if (!this.active) { return; }
    if (this.loading || this.rangeQuerying) { this.pendingRefresh = true; return; }
    this.load();
  }

  /** Replay one refresh that arrived while the preview was reading. */
  private consumePendingRefresh(): void {
    if (!this.active || !this.pendingRefresh || this.loading || this.rangeQuerying) { return; }
    this.pendingRefresh = false;
    this.load();
  }

  private dateText(value: string): string {
    return value.replace(/-/g, '/');
  }

  private monthEnd(year: number, month: number): string {
    const date = new Date(year, month, 0);
    return `${year}-${String(month).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`;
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
    const request = ++this.loadRequest;
    this.loading = true;
    this.message = '';
    this.error = false;
    try {
      const books = (await this.workspace.books()).filter((book: LedgerBook) => !book.archived);
      if (request !== this.loadRequest) { return; }
      this.exportBooks = books;
      const availableBookIds = new Set(books.map((book: LedgerBook) => book.id));
      const selectedBooks = this.exportBookIds.filter((id: string) => availableBookIds.has(id));
      this.exportBookIds = selectedBooks.length > 0 ? selectedBooks : [this.workspace.bookId()];
      this.pendingBookIds = this.pendingBookIds.filter((id: string) => availableBookIds.has(id));
      const allAccountsSelected = this.accountSelectionInitialized && this.knownExportAccountIds.length > 0 &&
        this.knownExportAccountIds.every((id: string) => this.selectedExportAccountIds.includes(id));
      const snapshot = await this.workspace.snapshot(this.monthKey, this.exportBookIds[0]);
      if (request !== this.loadRequest) { return; }
      this.snapshot = snapshot;
      const accountIds = (this.snapshot?.accounts || []).map((account: LedgerAccount) => account.id);
      this.reconcileExportAccountSelection(accountIds, allAccountsSelected);
      if (this.exportStartDate.length === 0) {
        const monthParts = this.monthKey.split('-');
        this.exportStartDate = this.monthKey + '-01';
        this.exportEndDate = this.monthEnd(Number(monthParts[0]), Number(monthParts[1]));
      }
      await this.loadExportRange();
    }
    catch (_) {
      if (request === this.loadRequest) { this.message = I18nText.get($r('app.string.export_1')); this.error = true; }
    }
    finally {
      if (request === this.loadRequest) {
        this.loading = false;
        this.consumePendingRefresh();
      }
    }
  }

  private async loadExportRange(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.exportStartDate.length === 0 || this.exportEndDate.length === 0) { return; }
    const request = ++this.rangeRequest;
    this.rangeQuerying = true;
    this.exportSnapshot = undefined;
    this.exportRangeEntries = [];
    if (this.exportStartDate > this.exportEndDate) {
      this.message = I18nText.get($r('app.string.export_2'));
      this.error = true;
      this.rangeQuerying = false;
      return;
    }
    try {
      const startMonth = this.exportStartDate.substring(0, 7);
      const endMonth = this.exportEndDate.substring(0, 7);
      const bookIds: string[] = this.exportBookIds;
      if (bookIds.length === 0) {
        this.exportRangeEntries = [];
        this.exportSnapshot = undefined;
        this.exportBookName = '';
        return;
      }
      const entries: SavedLedgerEntry[] = [];
      const bookNames: string[] = [];
      // 「来源平台/原始交易单号」导出列：每账本整段区间只查一次导入来源。
      const importSourcesByBook = new Map<string, Map<string, LedgerImportSourceValue>>();
      let cursor = startMonth;
      while (cursor <= endMonth) {
        for (const bookId of bookIds) {
          const snapshot = await workspace.snapshot(cursor, bookId);
          if (request !== this.rangeRequest) { return; }
          if (!bookNames.includes(snapshot.bookName)) { bookNames.push(snapshot.bookName); }
          let importSources = importSourcesByBook.get(bookId);
          if (importSources === undefined) {
            importSources = await workspace.importSourcesForExport(bookId, this.exportStartDate, this.exportEndDate);
            if (request !== this.rangeRequest) { return; }
            importSourcesByBook.set(bookId, importSources);
          }
          for (const entry of snapshot.entries) {
            if (entry.date >= this.exportStartDate && entry.date <= this.exportEndDate) {
              const source = importSources.get(entry.id);
              if (source !== undefined) {
                entry.sourceProvider = source.provider;
                if (source.sourceId.length > 0) { entry.sourceId = source.sourceId; }
              }
              entries.push(entry);
            }
          }
        }
        const parts = cursor.split('-');
        const next = new Date(Number(parts[0]), Number(parts[1]), 1);
        cursor = `${next.getFullYear()}-${String(next.getMonth() + 1).padStart(2, '0')}`;
      }
      entries.sort((left: SavedLedgerEntry, right: SavedLedgerEntry) =>
        right.occurredAtMs - left.occurredAtMs || right.id.localeCompare(left.id));
      if (request !== this.rangeRequest) { return; }
      this.exportRangeEntries = entries;
      this.exportBookName = bookNames.length === 1 ? bookNames[0] : I18nText.get($r('app.string.export_books_multiple'));
      this.applyExportFilters();
      this.message = '';
      this.error = false;
    } catch (_) {
      if (request === this.rangeRequest) {
        this.exportSnapshot = undefined;
        this.message = I18nText.get($r('app.string.export_3'));
        this.error = true;
      }
    } finally {
      if (request === this.rangeRequest) {
        this.rangeQuerying = false;
        this.consumePendingRefresh();
      }
    }
  }

  private applyExportFilters(): void {
    const entries = this.exportAccountNames.length === 0 ? [] :
      filterLedgerEntries(this.exportRangeEntries, this.exportKind, this.exportAccountNames);
    this.exportSnapshot = { bookId: this.exportBookIds.length > 0 ? this.exportBookIds[0] : '', bookName: this.exportBookName,
      categories: this.snapshot?.categories || [], incomeCategories: this.snapshot?.incomeCategories || [],
      spendingNatures: this.snapshot?.spendingNatures || [], tags: this.snapshot?.tags || [],
      budgetNatureLines: [], accounts: this.snapshot?.accounts || [], entries: entries,
      incomeMinor: '0', expenseMinor: '0', budgetTotalMinor: '0', budgetUsedMinor: '0',
      recentAccountIds: this.snapshot?.recentAccountIds || ({ expense: '', income: '', transferFrom: '', transferTo: '' } as RecentAccountIds) };
  }

  private selectExportKind(kind: string): void {
    if (this.exportKind === kind) { return; }
    this.exportKind = kind;
    this.applyExportFilters();
  }

  private allExportAccountNames(): string[] {
    return (this.snapshot?.accounts || []).map((account: LedgerAccount) => account.name);
  }

  private allExportAccountIds(): string[] {
    return (this.snapshot?.accounts || []).map((account: LedgerAccount) => account.id);
  }

  private reconcileExportAccountSelection(accountIds: string[], allAccountsSelected: boolean): void {
    const selectedIds = !this.accountSelectionInitialized || allAccountsSelected ? accountIds.slice() :
      this.selectedExportAccountIds.filter((id: string) => accountIds.includes(id));
    this.knownExportAccountIds = accountIds;
    this.applyAccountSelection(selectedIds);
    this.accountSelectionInitialized = true;
  }

  /** Keep selections by account id so a rename keeps the account selected and
   * only changes the name used by the existing name-based export filter. */
  private applyAccountSelection(accountIds: string[]): void {
    this.selectedExportAccountIds = accountIds;
    const accounts = this.snapshot?.accounts || [];
    this.exportAccountNames = accounts.filter((account: LedgerAccount) => accountIds.includes(account.id))
      .map((account: LedgerAccount) => account.name);
  }

  private isExportAccountSelected(accountId: string): boolean {
    return this.selectedExportAccountIds.includes(accountId);
  }

  private toggleExportAccount(accountId: string): void {
    const next = this.selectedExportAccountIds.includes(accountId) ?
      this.selectedExportAccountIds.filter((id: string) => id !== accountId) :
      this.selectedExportAccountIds.concat([accountId]);
    this.applyAccountSelection(next);
    this.applyExportFilters();
  }

  private toggleAllExportAccounts(): void {
    const all = this.allExportAccountIds();
    const allSelected = all.length > 0 && all.every((id: string) => this.selectedExportAccountIds.includes(id));
    this.applyAccountSelection(allSelected ? [] : all);
    this.applyExportFilters();
  }

  private invertExportAccountSelection(): void {
    const selected = this.selectedExportAccountIds;
    this.applyAccountSelection(this.allExportAccountIds().filter((id: string) => !selected.includes(id)));
    this.applyExportFilters();
  }

  private exportAccountSummary(): ResourceStr {
    const all = this.allExportAccountIds();
    if (all.length > 0 && all.every((id: string) => this.selectedExportAccountIds.includes(id))) {
      return $r('app.string.export_4');
    }
    if (this.exportAccountNames.length === 1) { return this.exportAccountNames[0]; }
    return I18nText.format($r('app.string.export_accounts_count'), this.exportAccountNames.length);
  }

  private exportAccountProfile(id: string): AccountProfile | undefined {
    return this.accountProfiles.find((item: AccountProfile) => item.id === id);
  }

  private async openAccountSheet(): Promise<void> {
    this.accountBottomInset = await this.sheetBottomInset();
    this.showAccountSheet = true;
  }

  private bookLabel(bookId: string): string {
    const book = this.exportBooks.find((item: LedgerBook) => item.id === bookId);
    return book === undefined ? '' : SeedNames.book(book.id, book.name);
  }

  private exportBookSummary(): ResourceStr {
    if (this.exportBooks.length > 0 && this.exportBookIds.length >= this.exportBooks.length) {
      return $r('app.string.export_books_all');
    }
    if (this.exportBookIds.length === 1) {
      const label = this.bookLabel(this.exportBookIds[0]);
      return label === '' ? this.exportBookName : label;
    }
    return I18nText.format($r('app.string.export_books_count'), this.exportBookIds.length);
  }

  private pendingBookSummary(): ResourceStr {
    if (this.exportBooks.length > 0 && this.pendingBookIds.length >= this.exportBooks.length) {
      return $r('app.string.export_books_all');
    }
    if (this.pendingBookIds.length === 1) { return this.bookLabel(this.pendingBookIds[0]); }
    return I18nText.format($r('app.string.export_books_count'), this.pendingBookIds.length);
  }

  private isPendingBookSelected(bookId: string): boolean {
    return this.pendingBookIds.includes(bookId);
  }

  private togglePendingBook(bookId: string): void {
    if (this.pendingBookIds.includes(bookId)) {
      this.pendingBookIds = this.pendingBookIds.filter((id: string) => id !== bookId);
    } else {
      this.pendingBookIds = this.pendingBookIds.concat([bookId]);
    }
  }

  private allPendingBooksSelected(): boolean {
    return this.exportBooks.length > 0 && this.pendingBookIds.length >= this.exportBooks.length;
  }

  private toggleAllPendingBooks(): void {
    this.pendingBookIds = this.allPendingBooksSelected() ? [] : this.exportBooks.map((book: LedgerBook) => book.id);
  }

  private invertPendingBooks(): void {
    const selected = this.pendingBookIds;
    this.pendingBookIds = this.exportBooks.map((book: LedgerBook) => book.id)
      .filter((id: string) => !selected.includes(id));
  }

  private async applyBookSelection(): Promise<void> {
    this.showBookSheet = false;
    const next = this.pendingBookIds.slice().sort();
    const current = this.exportBookIds.slice().sort();
    if (next.join(',') === current.join(',')) { return; }
    this.exportBookIds = this.pendingBookIds.slice();
    this.exportBookName = '';
    await this.load();
  }

  private async openBookSheet(): Promise<void> {
    this.pendingBookIds = this.exportBookIds.slice();
    this.bookBottomInset = await this.sheetBottomInset();
    let maxHeight: number = 560;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      maxHeight = ui.px2vp(mainWindow.getWindowProperties().windowRect.height) * 0.8;
    } catch (_) {
      // Keep the fixed cap if the window is unavailable.
    }
    const rows = Math.max(1, this.exportBooks.length);
    const contentHeight = 56 + 12 + rows * 64 + (rows - 1) * 8 + 12 + 18 + 12 + 48 + this.bookBottomInset;
    this.bookSheetHeight = Math.min(contentHeight, maxHeight);
    this.showBookSheet = true;
  }

  private bookSheetOptions(): SheetOptions {
    const options: SheetOptions = {
      showClose: false,
      height: this.bookSheetHeight > 0 ? this.bookSheetHeight : 560
    };
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  private async sheetBottomInset(): Promise<number> {
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      return Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (_) {
      // Keep the normal 16 vp list clearance if the window is unavailable.
      return 0;
    }
  }

  @Builder
  private bookSheet() {
    HdsNavigation() {
      Column({ space: 12 }) {
        List({ space: 8, scroller: this.bookSheetScroller }) {
          ForEach(this.exportBooks, (book: LedgerBook) => {
            ListItem() {
              this.bookSheetItemRow(book)
            }
          }, (book: LedgerBook) => book.id + ':' + book.revision + ':' + book.name + ':' + String(book.archived) + ':' +
            (book.coverPalette || '') + ':' + (book.coverIcon || '') + ':' + (book.entryCount || ''))
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false).cachedCount(3, true).contentEndOffset(8)
        Text(this.pendingBookSummary()).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
          .width('100%').textAlign(TextAlign.Center)
        Button($r('app.string.fxfield_1')).width('100%').height(48).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
          .enabled(this.pendingBookIds.length > 0)
          .margin({ bottom: this.bookBottomInset }).id('data-export-books-done')
          .onClick(() => { this.applyBookSelection(); })
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12, bottom: 0 })
        .justifyContent(FlexAlign.Start).alignItems(HorizontalAlign.Start)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.idx_128') },
          menu: {
            value: [{
              content: {
                icon: this.allPendingBooksSelected() ? $r('app.string.export_clear_all') : $r('app.string.export_select_all'),
                label: this.allPendingBooksSelected() ? $r('app.string.export_clear_all') : $r('app.string.export_select_all'),
                type: TextStyleMode.NORMAL, isEnabled: this.exportBooks.length > 0,
                action: (): void => { this.toggleAllPendingBooks(); }
              }
            }, {
              content: {
                icon: $r('app.string.export_invert_selection'), label: $r('app.string.export_invert_selection'),
                type: TextStyleMode.NORMAL, isEnabled: this.pendingBookIds.length > 0,
                action: (): void => { this.invertPendingBooks(); }
              }
            }, {
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showBookSheet = false; }
              }
            }]
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.bookSheetScroller])
  }

  @Builder
  private selectionIndicator(selected: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      Stack({ alignContent: Alignment.Center }) {
        if (selected) {
          Image($r('app.media.lucide_check1')).width(14).height(14).fillColor(Color.White).draggable(false)
        }
      }.width(20).height(20).borderRadius(10)
        .backgroundColor(selected ? $r('app.color.xq_brand') : Color.Transparent)
        .border({ width: 1, color: selected ? Color.Transparent : $r('app.color.xq_icon_secondary') })
    }.width(24).height(40).hitTestBehavior(HitTestMode.None)
  }

  @Builder
  private bookSheetItemRow(book: LedgerBook) {
    Row({ space: 8 }) {
      Row({ space: 10 }) {
        this.selectionIndicator(this.isPendingBookSelected(book.id))
        BookCoverBadge({ paletteKey: book.coverPalette || 'butter', iconKey: book.coverIcon || 'lucide_notebook_text1',
          coverWidth: 36 })
        Column({ space: 2 }) {
          Text(SeedNames.book(book.id, book.name)).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(I18nText.get($r('app.string.idx_111')) + (book.entryCount || '0') + I18nText.get($r('app.string.idx_112')))
            .fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start).hitTestBehavior(HitTestMode.None)
      }.layoutWeight(1).padding(12).constraintSize({ minHeight: 64 }).backgroundColor(Color.Transparent)
        .hitTestBehavior(HitTestMode.None)
    }.width('100%').borderRadius(12).backgroundColor($r('app.color.xq_exchange_currency_card_background'))
      .id('data-export-book-' + book.id)
      .onClick(() => { this.togglePendingBook(book.id); })
  }

  @Builder
  private accountSheet() {
    HdsNavigation() {
      Column({ space: 12 }) {
        List({ space: 8, scroller: this.accountSheetScroller }) {
          ForEach(this.snapshot?.accounts || [], (account: LedgerAccount) => {
            ListItem() {
              this.accountSheetItemRow(account.name, account.id)
            }
          }, (account: LedgerAccount) => account.id + ':' + account.name + ':' + account.currencyId + ':' + (account.kind || ''))
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .clip(false).cachedCount(3, true).contentEndOffset(16)
        Text(this.exportAccountSummary()).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
          .width('100%').textAlign(TextAlign.Center)
        Button($r('app.string.fxfield_1')).width('100%').height(48).fontSize('14fp').fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
          .margin({ bottom: this.accountBottomInset }).id('data-export-accounts-done')
          .onClick(() => { this.showAccountSheet = false; })
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12, bottom: 0 })
        .justifyContent(FlexAlign.Start).alignItems(HorizontalAlign.Start)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.acctedit_1') },
          menu: {
            value: [{
              content: {
                icon: this.allExportAccountIds().length > 0 &&
                  this.allExportAccountIds().every((id: string) => this.selectedExportAccountIds.includes(id)) ?
                  $r('app.string.export_clear_all') : $r('app.string.export_select_all'),
                label: $r('app.string.export_select_all'),
                type: TextStyleMode.NORMAL, isEnabled: this.allExportAccountNames().length > 0,
                action: (): void => { this.toggleAllExportAccounts(); }
              }
            }, {
              content: {
                icon: $r('app.string.export_invert_selection'), label: $r('app.string.export_invert_selection'),
                type: TextStyleMode.NORMAL, isEnabled: this.exportAccountNames.length > 0,
                action: (): void => { this.invertExportAccountSelection(); }
              }
            }, {
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showAccountSheet = false; }
              }
            }]
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.accountSheetScroller])
  }

  @Builder
  private accountSheetItemRow(label: string, accountId: string = '') {
    Row({ space: 8 }) {
      Row({ space: 10 }) {
        this.selectionIndicator(this.isExportAccountSelected(accountId))
        AccountAvatar({ iconKey: this.exportAccountProfile(accountId)?.iconKey || 'bank_card',
          brandColor: this.exportAccountProfile(accountId)?.brandColor || '#5378B8',
          iconVariant: this.exportAccountProfile(accountId)?.iconVariant || 'monochrome', diameter: 36 })
        Text(label).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).copyOption(CopyOptions.None)
          .layoutWeight(1).textAlign(TextAlign.Start).hitTestBehavior(HitTestMode.None)
      }.layoutWeight(1).padding(12).constraintSize({ minHeight: 64 }).backgroundColor(Color.Transparent)
        .hitTestBehavior(HitTestMode.None)
    }.width('100%').borderRadius(12).backgroundColor($r('app.color.xq_exchange_currency_card_background'))
      .onClick(() => { this.toggleExportAccount(accountId); })
  }

  @Builder
  private rangeChip(kind: string, label: ResourceStr) {
    Button(label, { type: ButtonType.Capsule }).height(34).fontSize('12fp').padding({ left: 14, right: 14 })
      .fontColor(this.isQuickRange(kind) ? $r('app.color.xq_font_on_primary') : $r('app.color.xq_font_primary'))
      .backgroundColor(this.isQuickRange(kind) ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_page'))
      .margin({ right: 8, bottom: 8 })
      .onClick(() => { this.applyQuickRange(kind); })
  }

  @Builder
  private rangeSheet() {
    HdsNavigation() {
      Scroll(this.rangeSheetScroller) {
        Column({ space: 16 }) {
          Flex({ wrap: FlexWrap.Wrap }) {
            this.rangeChip('month', $r('app.string.export_range_month'))
            this.rangeChip('lastMonth', $r('app.string.export_range_last_month'))
            this.rangeChip('quarter', $r('app.string.export_range_quarter'))
            this.rangeChip('year', $r('app.string.export_range_year'))
            Button($r('app.string.bill_25'), { type: ButtonType.Capsule }).height(34).fontSize('12fp').padding({ left: 14, right: 14 })
              .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_page'))
              .margin({ right: 8, bottom: 8 })
              .onClick(() => { this.applyQuickRange('all'); })
          }.width('100%')
          DateRangeFields({
            startLabel: I18nText.get($r('app.string.bill_4')),
            endLabel: I18nText.get($r('app.string.bill_5')),
            startText: this.rangeStart,
            endText: this.rangeEnd,
            onPickStart: () => { this.pickRangeDate(true); },
            onPickEnd: () => { this.pickRangeDate(false); }
          })
          Button($r('app.string.fxfield_1')).width('100%').height(48).fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(this.rangeStart.length > 0 && this.rangeEnd.length > 0 && this.rangeStart <= this.rangeEnd)
            .onClick(() => { this.applyRange(this.rangeStart, this.rangeEnd); })
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.accountBottomInset })
          .justifyContent(FlexAlign.Start).alignItems(HorizontalAlign.Start)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }.width('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.acctdetail_22') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showRangeSheet = false; }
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
      .bindToScrollable([this.rangeSheetScroller])
  }

  @Builder
  private fieldSheet() {
    HdsNavigation() {
      Scroll(this.fieldSheetScroller) {
        Column({ space: 12 }) {
          Text($r('app.string.export_15')).fontSize('13fp').lineHeight('20fp')
            .fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          Flex({ wrap: FlexWrap.Wrap }) {
            ForEach(LEDGER_EXPORT_COLUMNS, (column: LedgerExportColumn) => {
              Button(this.exportColumnLabel(column.key), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
                .fontColor(this.selectedExportKeys.includes(column.key) ?
                  Color.White : $r('app.color.xq_font_primary'))
                .backgroundColor(this.selectedExportKeys.includes(column.key) ?
                  $r('app.color.xq_brand') : $r('app.color.xq_exchange_currency_card_background'))
                .margin({ right: 6, bottom: 6 }).id('data-export-field-' + column.key)
                .onClick(() => { this.toggleExportKey(column.key); })
            }, (column: LedgerExportColumn) => column.key)
          }.width('100%')
          Button($r('app.string.fxfield_1')).width('100%').height(48).fontSize('14fp').fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
            .enabled(this.selectedExportKeys.length > 0)
            .onClick(() => { this.showFieldSheet = false; })
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.accountBottomInset })
          .justifyContent(FlexAlign.Start).alignItems(HorizontalAlign.Start)
          .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      }.width('100%').scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.export_14') },
          menu: {
            value: [{
              content: {
                icon: this.selectedExportKeys.length >= LEDGER_EXPORT_COLUMNS.length ?
                  $r('app.string.export_clear_all') : $r('app.string.export_select_all'),
                label: $r('app.string.export_select_all'),
                type: TextStyleMode.NORMAL,
                action: (): void => { this.toggleAllExportKeys(); }
              }
            }, {
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showFieldSheet = false; }
              }
            }]
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.fieldSheetScroller])
  }

  private adaptiveSheetOptions(): SheetOptions {
    // Content-sized sheet: the height follows the form and is capped by the system's largest detent.
    const options: SheetOptions = { showClose: false, height: SheetSize.FIT_CONTENT };
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }

  private async openRangeSheet(): Promise<void> {
    this.rangeStart = this.exportStartDate;
    this.rangeEnd = this.exportEndDate;
    this.accountBottomInset = await this.sheetBottomInset();
    this.showRangeSheet = true;
  }

  private async openFieldSheet(): Promise<void> {
    this.accountBottomInset = await this.sheetBottomInset();
    this.showFieldSheet = true;
  }

  private applyRange(start: string, end: string): void {
    if (start.length === 0 || end.length === 0 || start > end) { return; }
    this.exportStartDate = start;
    this.exportEndDate = end;
    this.message = '';
    this.error = false;
    this.showRangeSheet = false;
    this.loadExportRange();
  }

  private async applyQuickRange(kind: string): Promise<void> {
    const parts = this.monthKey.split('-');
    const year = Number(parts[0]);
    const month = Number(parts[1]);
    if (kind === 'month') {
      this.applyRange(this.monthKey + '-01', this.monthEnd(year, month));
      return;
    }
    if (kind === 'lastMonth') {
      const date = new Date(year, month - 2, 1);
      const lastYear = date.getFullYear();
      const lastMonth = date.getMonth() + 1;
      this.applyRange(`${lastYear}-${String(lastMonth).padStart(2, '0')}-01`, this.monthEnd(lastYear, lastMonth));
      return;
    }
    if (kind === 'quarter') {
      const date = new Date(year, month - 3, 1);
      this.applyRange(`${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-01`, this.monthEnd(year, month));
      return;
    }
    if (kind === 'year') {
      this.applyRange(`${year}-01-01`, `${year}-12-31`);
      return;
    }
    if (this.workspace === undefined) { return; }
    try {
      const usage = await this.workspace.usageSummary();
      this.applyRange(usage.firstEntryDate.length > 0 ? usage.firstEntryDate : this.monthKey + '-01', localDate(new Date()));
    } catch (_) { this.message = I18nText.get($r('app.string.export_1')); this.error = true; }
  }

  private isQuickRange(kind: string): boolean {
    const parts = this.monthKey.split('-');
    const year = Number(parts[0]);
    const month = Number(parts[1]);
    if (kind === 'month') {
      return this.exportStartDate === this.monthKey + '-01' && this.exportEndDate === this.monthEnd(year, month);
    }
    if (kind === 'lastMonth') {
      const date = new Date(year, month - 2, 1);
      return this.exportStartDate === `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-01` &&
        this.exportEndDate === this.monthEnd(date.getFullYear(), date.getMonth() + 1);
    }
    if (kind === 'quarter') {
      const date = new Date(year, month - 3, 1);
      return this.exportStartDate === `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-01` &&
        this.exportEndDate === this.monthEnd(year, month);
    }
    if (kind === 'year') {
      return this.exportStartDate === `${year}-01-01` && this.exportEndDate === `${year}-12-31`;
    }
    return false;
  }

  private pickRangeDate(start: boolean): void {
    const value = parseLocalDate(start ? this.rangeStart : this.rangeEnd);
    this.getUIContext().showDatePickerDialog({ selected: value,
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        if (start) { this.rangeStart = localDate(date); } else { this.rangeEnd = localDate(date); }
      }
    });
  }

  private async exportAttachmentLinks(snapshot: LedgerSnapshot, context: common.Context):
    Promise<Map<string, string> | undefined> {
    if (!this.selectedExportKeys.includes('attachmentLinks')) { return undefined; }
    const hashes: string[] = [];
    for (const entry of snapshot.entries) {
      for (const attachment of entry.attachments || []) { hashes.push(attachment.sha256); }
    }
    try {
      return await new AttachmentCloudService(context).publicLinks(hashes);
    } catch (error) {
      Diag.error('LedgerExportPage.exportAttachmentLinks', error);
      throw error as Error;
    }
  }

  private async exportCsv(): Promise<void> {
    const exportSnapshot = this.exportSnapshot;
    if (this.busy || exportSnapshot === undefined) { return; }
    this.busy = true;
    this.message = '';
    this.error = false;
    try {
      const options = new picker.DocumentSaveOptions();
      const safeBook = (exportSnapshot.bookName || I18nText.get($r('app.string.detail_16'))).replace(/[\\/:*?"<>|]/g, '_');
      options.newFileNames = [`${safeBook}-${this.exportStartDate}-${this.exportEndDate}.csv`];
      const pickerInstance = new picker.DocumentViewPicker(this.getUIContext().getHostContext() as common.UIAbilityContext);
      const destinations = await pickerInstance.save(options);
      if (destinations.length === 0) { return; }
      const context = this.getUIContext().getHostContext() as common.Context;
      const links = await this.exportAttachmentLinks(exportSnapshot, context);
      await BackupFiles.writeText(destinations[0], exportLedgerCsv(exportSnapshot, this.selectedExportKeys, links));
      this.message = I18nText.format($r('app.string.export_done'), exportSnapshot.entries.length);
    } catch (_) {
      this.message = I18nText.get($r('app.string.export_5'));
      this.error = true;
    } finally { this.busy = false; }
  }

  private async exportXlsx(): Promise<void> {
    const exportSnapshot = this.exportSnapshot;
    if (this.busy || exportSnapshot === undefined) { return; }
    this.busy = true;
    this.message = '';
    this.error = false;
    try {
      const options = new picker.DocumentSaveOptions();
      const safeBook = (exportSnapshot.bookName || I18nText.get($r('app.string.detail_16'))).replace(/[\\/:*?"<>|]/g, '_');
      options.newFileNames = [`${safeBook}-${this.exportStartDate}-${this.exportEndDate}.xlsx`];
      const pickerInstance = new picker.DocumentViewPicker(this.getUIContext().getHostContext() as common.UIAbilityContext);
      const destinations = await pickerInstance.save(options);
      if (destinations.length === 0) { return; }
      const context = this.getUIContext().getHostContext() as common.Context;
      const links = await this.exportAttachmentLinks(exportSnapshot, context);
      await LedgerXlsxExport.exportTo(destinations[0], exportSnapshot, context, this.selectedExportKeys, links);
      this.message = I18nText.format($r('app.string.export_done'), exportSnapshot.entries.length);
    } catch (_) {
      this.message = I18nText.get($r('app.string.export_6'));
      this.error = true;
    } finally { this.busy = false; }
  }

  private async exportAttachmentZip(): Promise<void> {
    const exportSnapshot = this.exportSnapshot;
    const workspace = this.workspace;
    if (this.busy || exportSnapshot === undefined || workspace === undefined) { return; }
    this.busy = true;
    this.message = '';
    this.error = false;
    try {
      const options = new picker.DocumentSaveOptions();
      const safeBook = (exportSnapshot.bookName || I18nText.get($r('app.string.detail_16'))).replace(/[\\/:*?"<>|]/g, '_');
      options.newFileNames = [`${safeBook}-${this.exportStartDate}-${this.exportEndDate}-` +
        I18nText.get($r('app.string.export_zip_suffix')) + '.zip'];
      const pickerInstance = new picker.DocumentViewPicker(this.getUIContext().getHostContext() as common.UIAbilityContext);
      const destinations = await pickerInstance.save(options);
      if (destinations.length === 0) { return; }
      const context = this.getUIContext().getHostContext() as common.Context;
      const links = await this.exportAttachmentLinks(exportSnapshot, context);
      await LedgerAttachmentZipExport.exportTo(destinations[0], exportSnapshot,
        exportLedgerCsv(exportSnapshot, this.selectedExportKeys, links), workspace.backup.resources.root, context);
      this.message = I18nText.format($r('app.string.export_done_attachments'), exportSnapshot.entries.length, this.exportAttachmentCount());
    } catch (_) {
      this.message = I18nText.get($r('app.string.export_7'));
      this.error = true;
    } finally { this.busy = false; }
  }

  private exportAttachmentCount(): number {
    return (this.exportSnapshot?.entries || []).reduce((count: number, entry: SavedLedgerEntry) =>
      count + (entry.attachments || []).length, 0);
  }

  private exportColumnLabel(key: string): Resource {
    const labels: Record<string, Resource> = {
      'date': $r('app.string.exportcol_date'), 'time': $r('app.string.exportcol_time'),
      'kind': $r('app.string.exportcol_kind'), 'category': $r('app.string.exportcol_category'),
      'account': $r('app.string.exportcol_account'), 'toAccount': $r('app.string.exportcol_toAccount'),
      'note': $r('app.string.exportcol_note'), 'merchant': $r('app.string.exportcol_merchant'),
      'address': $r('app.string.exportcol_address'), 'includeInBudget': $r('app.string.exportcol_includeInBudget'),
      'spendingNature': $r('app.string.exportcol_spendingNature'), 'spendingNatureColor': $r('app.string.exportcol_spendingNatureColor'),
      'originalEntryId': $r('app.string.exportcol_originalEntryId'), 'reimbursementPending': $r('app.string.exportcol_reimbursementPending'),
      'latitude': $r('app.string.exportcol_latitude'), 'longitude': $r('app.string.exportcol_longitude'),
      'fx': $r('app.string.exportcol_fx'), 'bookPaid': $r('app.string.exportcol_bookPaid'),
      'currency': $r('app.string.exportcol_currency'), 'gross': $r('app.string.exportcol_gross'),
      'discount': $r('app.string.exportcol_discount'), 'paid': $r('app.string.exportcol_paid'),
      'fee': $r('app.string.exportcol_fee'), 'coupon': $r('app.string.exportcol_coupon'),
      'transferPurpose': $r('app.string.exportcol_transferPurpose'), 'feeBudget': $r('app.string.exportcol_feeBudget'),
      'tags': $r('app.string.exportcol_tags'), 'attachments': $r('app.string.exportcol_attachments'),
      'sourcePlatform': $r('app.string.exportcol_sourcePlatform'), 'sourceId': $r('app.string.exportcol_sourceId'),
      'expectedReimbursement': $r('app.string.exportcol_expectedReimbursement'),
      'pendingReimbursement': $r('app.string.exportcol_pendingReimbursement'),
      'voucherType': $r('app.string.exportcol_voucherType'), 'voucherNumber': $r('app.string.exportcol_voucherNumber'),
      'pdfAttachments': $r('app.string.exportcol_pdfCount'),
      'attachmentLinks': $r('app.string.exportcol_attachment_links'),
      'id': $r('app.string.exportcol_id')
    };
    return labels[key] ?? $r('app.string.exportcol_id');
  }

  private toggleExportKey(key: string): void {
    this.selectedExportKeys = this.selectedExportKeys.includes(key) ?
      this.selectedExportKeys.filter((value: string) => value !== key) : [...this.selectedExportKeys, key];
  }

  private toggleAllExportKeys(): void {
    this.selectedExportKeys = this.selectedExportKeys.length >= LEDGER_EXPORT_COLUMNS.length ?
      [] : LEDGER_EXPORT_COLUMNS.map((column: LedgerExportColumn) => column.key);
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          Column({ space: 12 }) {
            Row({ space: 12 }) {
              Text($r('app.string.detail_16')).fontSize('14fp')
                .fontColor($r('app.color.xq_font_secondary'))
              Blank()
              Text(this.exportBookSummary())
                .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '72%' })
              FieldChevron()
            }.width('100%').height(48).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor($r('app.color.xq_app_surface_card'))
              .id('data-export-book').onClick(() => { this.openBookSheet(); })
            Column({ space: 6 }) {
              Row({ space: 12 }) {
                Text($r('app.string.exportcol_date')).fontSize('14fp')
                  .fontColor($r('app.color.xq_font_secondary'))
                Blank()
                Text(this.dateText(this.exportStartDate) + '  –  ' + this.dateText(this.exportEndDate))
                  .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '72%' })
                FieldChevron()
              }.width('100%').height(48).padding({ left: 14, right: 14 }).borderRadius(12)
                .backgroundColor($r('app.color.xq_app_surface_card'))
                .id('data-export-range').onClick(() => { this.openRangeSheet(); })
              Text($r('app.string.export_9')).fontSize('12fp')
                .fontColor($r('app.color.xq_font_tertiary')).width('100%').padding({ left: 16 })
            }.width('100%')
            Row({ space: 12 }) {
              Text($r('app.string.import_56')).fontSize('14fp')
                .fontColor($r('app.color.xq_font_secondary'))
              Blank()
              Row({ space: 8 }) {
                Button($r('app.string.bill_25'), { type: ButtonType.Capsule }).height(34).fontSize('12fp')
                  .fontColor(this.exportKind === 'all' ? Color.White : $r('app.color.xq_font_primary'))
                  .backgroundColor(this.exportKind === 'all' ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_page'))
                  .id('data-export-kind-all').onClick(() => { this.selectExportKind('all'); })
                Button($r('app.string.bill_30'), { type: ButtonType.Capsule }).height(34).fontSize('12fp')
                  .fontColor(this.exportKind === 'income' ? Color.White : $r('app.color.xq_font_primary'))
                  .backgroundColor(this.exportKind === 'income' ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_page'))
                  .id('data-export-kind-income').onClick(() => { this.selectExportKind('income'); })
                Button($r('app.string.bill_29'), { type: ButtonType.Capsule }).height(34).fontSize('12fp')
                  .fontColor(this.exportKind === 'expense' ? Color.White : $r('app.color.xq_font_primary'))
                  .backgroundColor(this.exportKind === 'expense' ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_page'))
                  .id('data-export-kind-expense').onClick(() => { this.selectExportKind('expense'); })
              }
            }.width('100%').constraintSize({ minHeight: 48 }).alignItems(VerticalAlign.Center)
              .padding({ left: 14, right: 14 }).borderRadius(12).backgroundColor($r('app.color.xq_app_surface_card'))
            Row({ space: 12 }) {
              Text($r('app.string.acctedit_1')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              Blank()
              Text(this.exportAccountSummary()).fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '72%' })
              FieldChevron()
            }.width('100%').height(48).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor($r('app.color.xq_app_surface_card'))
              .id('data-export-account').onClick(() => { this.openAccountSheet(); })
            Row({ space: 12 }) {
              Text($r('app.string.export_14')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
              Blank()
              Text(this.selectedExportKeys.length + '/' + LEDGER_EXPORT_COLUMNS.length)
                .fontSize('14fp').fontColor($r('app.color.xq_font_primary'))
              FieldChevron()
            }.width('100%').height(48).padding({ left: 14, right: 14 }).borderRadius(12)
              .backgroundColor($r('app.color.xq_app_surface_card'))
              .id('data-export-fields').onClick(() => { this.openFieldSheet(); })
            if (this.loading || this.rangeQuerying) {
              LedgerLoadingSkeleton({ variant: 'count', label: $r('app.string.export_10') })
            } else {
              Text(I18nText.format($r('app.string.export_total_entries'), this.exportSnapshot?.entries.length || 0))
                .width('100%').textAlign(TextAlign.End).padding({ right: 4 })
                .fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
            }
            Button($r('app.string.export_12'), { type: ButtonType.Capsule }).width('100%').height(48)
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
              .enabled(!this.loading && !this.rangeQuerying && !this.busy && (this.exportSnapshot?.entries.length || 0) > 0 &&
                this.selectedExportKeys.length > 0)
              .id('data-export-csv').onClick(() => { this.exportCsv(); })
            Button($r('app.string.export_13'), { type: ButtonType.Capsule }).width('100%').height(48)
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent)
              .border({ width: 1, color: $r('app.color.xq_app_divider_subtle') })
              .enabled(!this.loading && !this.rangeQuerying && !this.busy && (this.exportSnapshot?.entries.length || 0) > 0 &&
                this.selectedExportKeys.length > 0)
              .id('data-export-xlsx').onClick(() => { this.exportXlsx(); })
            Button(I18nText.format($r('app.string.export_zip_button'), this.exportAttachmentCount()),
              { type: ButtonType.Capsule }).width('100%').height(48)
              .fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_emphasize')).backgroundColor(Color.Transparent)
              .border({ width: 1, color: $r('app.color.xq_app_divider_subtle') })
              .enabled(!this.loading && !this.rangeQuerying && !this.busy && this.exportAttachmentCount() > 0 &&
                this.selectedExportKeys.length > 0)
              .id('data-export-attachment-zip').onClick(() => { this.exportAttachmentZip(); })
            if (this.busy) { LedgerLoadingIndicator({ label: $r('app.string.export_11') }) }
          }.width('100%')
            .bindSheet($$this.showBookSheet, this.bookSheet(), this.bookSheetOptions())
          if (this.message.length > 0) {
            Text(this.message).fontSize('13fp').width('100%').padding({ left: 8, right: 8 })
              .fontColor(this.error ? $r('app.color.xq_warning') : $r('app.color.xq_confirm'))
              .id('data-export-message')
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
          .bindSheet($$this.showFieldSheet, this.fieldSheet(), this.adaptiveSheetOptions())
      }.id('ledger-export-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .bindSheet($$this.showRangeSheet, this.rangeSheet(), this.adaptiveSheetOptions())
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: $r('app.string.export_17') }, divider: { showType: DividerShowType.OFF },
          backIcon: { componentId: 'ledger-export-close', action: () => { if (!this.busy) { this.onClose(); } } } },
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
      .id('ledger-export-page')
      .bindSheet($$this.showAccountSheet, this.accountSheet(), this.accountSheetOptions())
  }

  private accountSheetOptions(): SheetOptions {
    const options: SheetOptions = { height: '80%', showClose: false };
    if (ApiInfo.isLightSenseApiAvailable()) {
      if (this.sheetMaterial !== undefined) { applyPopupMaterial(options, this.sheetMaterial); }
      else { options.backgroundColor = $r('app.color.xq_app_surface_card'); }
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_card');
    }
    return options;
  }
}
