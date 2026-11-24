import { common } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { BackupFiles } from '../data/backup/BackupFiles';
import { exportLedgerCsv, filterLedgerEntries, LEDGER_EXPORT_COLUMNS,
  LedgerExportColumn } from '../data/exchange/LedgerCsvExport';
import { LedgerXlsxExport } from '../data/exchange/LedgerXlsxExport';
import { LedgerAttachmentZipExport } from '../data/exchange/LedgerAttachmentZipExport';
import { LedgerAccount, LedgerSnapshot, SavedLedgerEntry } from '../domain/model/LedgerSnapshot';
import { localDate, parseLocalDate } from '../presentation/statistics/StatisticsPeriod';
import { I18nText } from '../utils/I18nText';

@Component
export struct LedgerExportPage {
  workspace: LedgerWorkspace | undefined = undefined;
  monthKey: string = '';
  onClose: () => void = () => {};
  @State private snapshot: LedgerSnapshot | undefined = undefined;
  @State private exportSnapshot: LedgerSnapshot | undefined = undefined;
  @State private exportRangeEntries: SavedLedgerEntry[] = [];
  @State private exportBookName: string = '';
  @State private exportKind: string = 'all';
  @State private exportAccountName: string = '';
  @State private exportStartDate: string = '';
  @State private exportEndDate: string = '';
  @State private loading: boolean = true;
  @State private busy: boolean = false;
  @State private message: string = '';
  @State private error: boolean = false;
  @State private selectedExportKeys: string[] = LEDGER_EXPORT_COLUMNS.map((column) => column.key);
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void { this.load(); }

  private dateText(value: string): string {
    return value.replace(/-/g, '.');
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
    this.loading = true;
    this.message = '';
    this.error = false;
    try {
      this.snapshot = await this.workspace.snapshot(this.monthKey);
      if (this.exportStartDate.length === 0) {
        const monthParts = this.monthKey.split('-');
        this.exportStartDate = this.monthKey + '-01';
        this.exportEndDate = this.monthEnd(Number(monthParts[0]), Number(monthParts[1]));
      }
      await this.loadExportRange();
    }
    catch (_) { this.message = I18nText.get($r('app.string.export_1')); this.error = true; }
    finally { this.loading = false; }
  }

  private async loadExportRange(): Promise<void> {
    const workspace = this.workspace;
    if (workspace === undefined || this.exportStartDate.length === 0 || this.exportEndDate.length === 0) { return; }
    this.exportSnapshot = undefined;
    this.exportRangeEntries = [];
    if (this.exportStartDate > this.exportEndDate) {
      this.message = I18nText.get($r('app.string.export_2'));
      this.error = true;
      return;
    }
    try {
      const startMonth = this.exportStartDate.substring(0, 7);
      const endMonth = this.exportEndDate.substring(0, 7);
      const entries: SavedLedgerEntry[] = [];
      let cursor = startMonth;
      let bookName = this.snapshot?.bookName || '';
      while (cursor <= endMonth) {
        const snapshot = await workspace.snapshot(cursor);
        bookName = snapshot.bookName;
        for (const entry of snapshot.entries) {
          if (entry.date >= this.exportStartDate && entry.date <= this.exportEndDate) { entries.push(entry); }
        }
        const parts = cursor.split('-');
        const next = new Date(Number(parts[0]), Number(parts[1]), 1);
        cursor = `${next.getFullYear()}-${String(next.getMonth() + 1).padStart(2, '0')}`;
      }
      entries.sort((left: SavedLedgerEntry, right: SavedLedgerEntry) =>
        right.occurredAtMs - left.occurredAtMs || right.id.localeCompare(left.id));
      this.exportRangeEntries = entries;
      this.exportBookName = bookName;
      this.applyExportFilters();
      this.message = '';
      this.error = false;
    } catch (_) {
      this.exportSnapshot = undefined;
      this.message = I18nText.get($r('app.string.export_3'));
      this.error = true;
    }
  }

  private applyExportFilters(): void {
    const entries = filterLedgerEntries(this.exportRangeEntries, this.exportKind, this.exportAccountName);
    this.exportSnapshot = { bookId: this.snapshot?.bookId || '', bookName: this.exportBookName,
      categories: this.snapshot?.categories || [], incomeCategories: this.snapshot?.incomeCategories || [],
      spendingNatures: this.snapshot?.spendingNatures || [], tags: this.snapshot?.tags || [],
      budgetNatureLines: [], accounts: this.snapshot?.accounts || [], entries: entries,
      incomeMinor: '0', expenseMinor: '0', budgetTotalMinor: '0', budgetUsedMinor: '0' };
  }

  private exportAccountOptions(): SelectOption[] {
    const values: SelectOption[] = [{ value: $r('app.string.export_4') }];
    for (const account of this.snapshot?.accounts || []) { values.push({ value: account.name }); }
    return values;
  }

  private selectedExportAccountIndex(): number {
    if (this.exportAccountName.length === 0) { return 0; }
    return Math.max(0,
      (this.snapshot?.accounts || []).findIndex((account: LedgerAccount) =>
        account.name === this.exportAccountName) + 1);
  }

  private selectExportKind(kind: string): void {
    if (this.exportKind === kind) { return; }
    this.exportKind = kind;
    this.applyExportFilters();
  }

  private selectExportAccount(index: number): void {
    this.exportAccountName = index === 0 ? '' : (this.snapshot?.accounts[index - 1]?.name || '');
    this.applyExportFilters();
  }

  private pickExportDate(start: boolean): void {
    const value = parseLocalDate(start ? this.exportStartDate : this.exportEndDate);
    this.getUIContext().showDatePickerDialog({ selected: value,
      selectedTextStyle: { color: $r('app.color.xq_font_emphasize') },
      acceptButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      cancelButtonStyle: { fontColor: $r('app.color.xq_font_emphasize') },
      onDateAccept: (date: Date) => {
        const valueText = localDate(date);
        if (start) { this.exportStartDate = valueText; } else { this.exportEndDate = valueText; }
        this.message = '';
        this.error = false;
        this.loadExportRange();
      }
    });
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
      await BackupFiles.writeText(destinations[0], exportLedgerCsv(exportSnapshot, this.selectedExportKeys));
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
      await LedgerXlsxExport.exportTo(destinations[0], exportSnapshot,
        this.getUIContext().getHostContext() as common.Context, this.selectedExportKeys);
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
      await LedgerAttachmentZipExport.exportTo(destinations[0], exportSnapshot,
        exportLedgerCsv(exportSnapshot, this.selectedExportKeys), workspace.backup.resources.root,
        this.getUIContext().getHostContext() as common.Context);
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
      'id': $r('app.string.exportcol_id')
    };
    return labels[key] ?? $r('app.string.exportcol_id');
  }

  private toggleExportKey(key: string): void {
    this.selectedExportKeys = this.selectedExportKeys.includes(key) ?
      this.selectedExportKeys.filter((value: string) => value !== key) : [...this.selectedExportKeys, key];
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 16 }) {
          Column({ space: 12 }) {
            Text($r('app.string.export_8')).fontSize('20fp').fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.xq_font_primary')).width('100%')
            Text(I18nText.format($r('app.string.export_range_summary'), this.dateText(this.exportStartDate),
              this.dateText(this.exportEndDate),
              this.exportSnapshot?.bookName || this.snapshot?.bookName || I18nText.get($r('app.string.export_current_book')))).fontSize('14fp')
              .fontColor($r('app.color.xq_font_secondary')).width('100%')
            Row({ space: 12 }) {
              Column({ space: 6 }) {
                Text($r('app.string.bill_4')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                Button(this.dateText(this.exportStartDate), { type: ButtonType.Normal }).width('100%').height(44)
                  .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
                  .backgroundColor($r('app.color.xq_app_surface_page')).id('data-export-start')
                  .onClick(() => { this.pickExportDate(true); })
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
              Column({ space: 6 }) {
                Text($r('app.string.bill_5')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
                Button(this.dateText(this.exportEndDate), { type: ButtonType.Normal }).width('100%').height(44)
                  .fontSize('16fp').fontFamily('XiaoQiaoDINMedium').fontColor($r('app.color.xq_font_primary'))
                  .backgroundColor($r('app.color.xq_app_surface_page')).id('data-export-end')
                  .onClick(() => { this.pickExportDate(false); })
              }.layoutWeight(1).alignItems(HorizontalAlign.Start)
            }.width('100%')
            Text($r('app.string.export_9')).fontSize('12fp')
              .fontColor($r('app.color.xq_font_tertiary')).width('100%')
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
            }.width('100%')
            Row({ space: 12 }) {
              Text($r('app.string.acctedit_1')).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).width(48)
              Select(this.exportAccountOptions()).selected(this.selectedExportAccountIndex())
                .value(this.exportAccountName || $r('app.string.export_4'))
                .font({ size: '13fp' }).fontColor($r('app.color.xq_font_primary'))
                .optionFontColor($r('app.color.xq_font_primary'))
                .selectedOptionFontColor($r('app.color.xq_font_emphasize'))
                .backgroundColor($r('app.color.xq_app_surface_page')).height(40).layoutWeight(1)
                .id('data-export-account').onSelect((index: number) => { this.selectExportAccount(index); })
            }.width('100%')
            Text(this.loading ? $r('app.string.export_10') : I18nText.format($r('app.string.export_total_entries'), this.exportSnapshot?.entries.length || 0))
              .fontSize('14fp').fontColor($r('app.color.xq_font_primary')).width('100%')
            Button(this.busy ? $r('app.string.export_11') : $r('app.string.export_12'), { type: ButtonType.Capsule }).width('100%').height(48)
              .fontSize('16fp').fontColor(Color.White).backgroundColor($r('app.color.xq_brand'))
              .enabled(!this.loading && !this.busy && (this.exportSnapshot?.entries.length || 0) > 0 &&
                this.selectedExportKeys.length > 0)
              .id('data-export-csv').onClick(() => { this.exportCsv(); })
            Button(this.busy ? $r('app.string.export_11') : $r('app.string.export_13'), { type: ButtonType.Capsule }).width('100%').height(46)
              .fontSize('15fp').fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
              .enabled(!this.loading && !this.busy && (this.exportSnapshot?.entries.length || 0) > 0 &&
                this.selectedExportKeys.length > 0)
              .id('data-export-xlsx').onClick(() => { this.exportXlsx(); })
            Button(this.busy ? $r('app.string.export_11') : I18nText.format($r('app.string.export_zip_button'), this.exportAttachmentCount()),
              { type: ButtonType.Capsule }).width('100%').height(46)
              .fontSize('15fp').fontColor($r('app.color.xq_font_emphasize')).backgroundColor($r('app.color.xq_app_surface_page'))
              .enabled(!this.loading && !this.busy && this.exportAttachmentCount() > 0 &&
                this.selectedExportKeys.length > 0)
              .id('data-export-attachment-zip').onClick(() => { this.exportAttachmentZip(); })
          }.padding(20).width('100%').borderRadius(20).backgroundColor($r('app.color.xq_app_surface_card'))
          Column({ space: 8 }) {
            Text($r('app.string.export_14')).fontSize('16fp').fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.xq_font_primary')).width('100%')
            Text($r('app.string.export_15'))
              .fontSize('13fp').lineHeight('20fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
            Text($r('app.string.export_16'))
              .fontSize('12fp').lineHeight('18fp').fontColor($r('app.color.xq_font_tertiary')).width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(LEDGER_EXPORT_COLUMNS, (column: LedgerExportColumn) => {
                Button(this.exportColumnLabel(column.key), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
                  .fontColor(this.selectedExportKeys.includes(column.key) ?
                    Color.White : $r('app.color.xq_font_primary'))
                  .backgroundColor(this.selectedExportKeys.includes(column.key) ?
                    $r('app.color.xq_brand') : $r('app.color.xq_app_surface_page'))
                  .margin({ right: 6, bottom: 6 }).id('data-export-field-' + column.key)
                  .onClick(() => { this.toggleExportKey(column.key); })
              }, (column: LedgerExportColumn) => column.key)
            }.width('100%')
          }.padding(16).width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card'))
          if (this.message.length > 0) {
            Text(this.message).fontSize('13fp').width('100%')
              .fontColor(this.error ? $r('app.color.xq_warning') : $r('app.color.xq_confirm'))
              .id('data-export-message')
          }
        }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 32 })
      }.id('ledger-export-scroll').width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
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
  }
}
