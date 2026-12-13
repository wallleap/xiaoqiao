import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { window } from '@kit.ArkUI';
import { HdsNavigation, HdsNavigationTitleMode, hdsMaterial, DividerShowType, ScrollEffectType, IconStyleMode,
  BottomBuilderShowType } from '@kit.UIDesignKit';
import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { CurrencyFlagBadge } from './CurrencyFlagBadge';
import { BookCoverPicker } from './BookCoverPicker';
import { BookList } from './BookList';
import { SearchField } from './FormFieldContainer';
import { enabledCurrencies } from '../core/money/CurrencySettings';
import { currencyDefinition, CurrencyDefinition } from '../core/money/Currencies';
import { LedgerBook } from '../domain/model/LedgerBook';
import { LedgerWorkspace } from '../data/rdb/LedgerWorkspace';
import { ApiInfo } from '../utils/ApiInfo';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';
import { Diag } from '../data/Diag';

/** 归档／恢复账本：确认后执行并返回最新账本列表；取消返回 undefined，失败抛出可直接展示的提示。忙碌状态由调用方持有到列表更新与账本刷新完成。 */
export async function confirmArchiveBook(ui: UIContext, workspace: LedgerWorkspace, book: LedgerBook): Promise<LedgerBook[] | undefined> {
  const archive = !book.archived;
  try {
    const result = await ui.getPromptAction().showDialog({
      title: archive ? $r('app.string.idx_30') : $r('app.string.idx_31'),
      message: I18nText.format(archive ? $r('app.string.idx_archive_confirm') : $r('app.string.idx_restore_confirm'), book.name),
      buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') },
        { text: archive ? $r('app.string.nature_10') : $r('app.string.nature_11'), color: $r('app.color.xq_font_emphasize') }]
    });
    if (result.index !== 1) { return undefined; }
  } catch (error) {
    // 对话框被系统关闭等情况视为取消，与原先 showDialog().catch 的处理一致。
    Diag.error('BookManagementPage.confirmArchiveBook.dialog', error as Error);
    return undefined;
  }
  try {
    await workspace.archiveBook(book.id, book.revision, archive);
    return await workspace.books();
  } catch (error) {
    Diag.error('BookManagementPage.confirmArchiveBook', error as Error);
    throw new Error((error as Error).message === 'LAST_ACTIVE_LEDGER_BOOK' ? I18nText.get($r('app.string.idx_33')) : I18nText.get($r('app.string.idx_34')));
  }
}

/** 账本管理子页面：账本列表、新建／编辑表单、归档与删除。由首页按路由显示。 */
@Component
export struct BookManagementPage {
  workspace: LedgerWorkspace | undefined = undefined;
  @Prop preview: boolean = false;
  @Prop currentBookId: string = '';
  @Link books: LedgerBook[];
  @Link busy: boolean;
  /** 打开时直接进入编辑：startCreate 新建，或编辑 startBook。 */
  startCreate: boolean = false;
  startBook: LedgerBook | undefined = undefined;
  menuMaterial: SystemUiMaterial | undefined = undefined;
  searchMaterial: SystemUiMaterial | undefined = undefined;
  currencySheetMaterial: SystemUiMaterial | undefined = undefined;
  @Prop statusBarColor: string = '';
  onClose: () => void = () => {};
  onSelect: (book: LedgerBook) => Promise<boolean> = async () => true;
  onChanged: () => Promise<void> = async () => {};
  /** 保存成功后回调；editedCurrent 表示修改的是当前账本，需要按新的月起始日重新定位月份。 */
  onSaved: (editedCurrent: boolean, monthStartDay: number) => Promise<void> = async () => {};
  notify: (message: string) => void = () => {};
  onRegisterBack: (handler: () => boolean) => void = () => {};
  @State private editing: boolean = false;
  @State private archivedExpanded: boolean = false;
  @State private editingBook: LedgerBook | undefined = undefined;
  @State private name: string = '';
  @State private nameFocused: boolean = false;
  @State private currencyId: string = 'CNY';
  @State private monthStartDay: number = 1;
  @State private palette: string = 'butter';
  @State private icon: string = 'lucide_notebook_text1';
  @State private error: string = '';
  @State private currencySearch: string = '';
  @State private showCurrencySheet: boolean = false;
  @State private bottomInset: number = 0;
  private readonly scroller: Scroller = new Scroller();
  private readonly currencyScroller: Scroller = new Scroller();
  private listScrollY: number = 0;

  aboutToAppear(): void {
    if (this.startBook !== undefined) { this.beginEdit(this.startBook, false); }
    else if (this.startCreate) { this.beginCreate(false); }
    this.onRegisterBack((): boolean => { this.back(); return true; });
    this.measureBottomInset();
  }

  aboutToDisappear(): void { this.onRegisterBack((): boolean => false); }

  private async measureBottomInset(): Promise<void> {
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      this.bottomInset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (_) { /* Keep the normal 16 vp list clearance if the window is unavailable. */ }
  }

  /** scrollTop 为 false 时页面尚未挂载滚动容器（首次打开），无需回到顶部。 */
  private beginCreate(scrollTop: boolean = true): void {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_11'))); return; }
    if (scrollTop) { this.listScrollY = this.scroller.currentOffset().yOffset; }
    this.editing = true;
    this.editingBook = undefined;
    this.name = '';
    this.currencyId = 'CNY'; this.monthStartDay = 1;
    this.palette = 'butter'; this.icon = 'lucide_notebook_text1';
    this.error = '';
  }

  private beginEdit(book: LedgerBook, scrollTop: boolean = true): void {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_11'))); return; }
    if (scrollTop) { this.listScrollY = this.scroller.currentOffset().yOffset; }
    this.editing = true;
    this.editingBook = book;
    this.name = book.name;
    this.currencyId = book.currencyId || 'CNY'; this.monthStartDay = book.monthStartDay || 1;
    this.palette = book.coverPalette || 'butter'; this.icon = book.coverIcon || 'lucide_notebook_text1';
    this.error = '';
  }

  private back(): void {
    if (this.busy) { return; }
    this.getUIContext().getFocusController().clearFocus();
    if (this.editing) {
      this.editing = false; this.editingBook = undefined; this.error = '';
      this.restoreListScroll();
    }
    else { this.onClose(); }
  }

  /** 列表 Scroll 重新挂载需要一帧，延迟恢复进入编辑前的滚动位置。 */
  private restoreListScroll(): void {
    const offset = this.listScrollY;
    setTimeout(() => { this.scroller.scrollTo({ xOffset: 0, yOffset: offset }); }, 32);
  }

  private pickSetting(currency: boolean): void {
    if (this.busy || (currency && this.editingBook?.currencyLocked)) { return; }
    if (currency) { this.currencySearch = ''; this.showCurrencySheet = true; return; }
    const days: string[] = []; for (let day = 1; day <= 31; day++) { days.push(I18nText.get($r('app.string.idx_12')) + day.toString() + I18nText.get($r('app.string.idx_13'))); }
    this.getUIContext().showTextPickerDialog({ range: days,
      selected: this.monthStartDay - 1,
      selectedTextStyle: { color: $r('app.color.xq_brand') }, acceptButtonStyle: { fontColor: $r('app.color.xq_brand') },
      onAccept: (result: TextPickerResult) => {
        const index = typeof result.index === 'number' ? result.index : result.index[0];
        if (index >= 0 && index < 31) { this.monthStartDay = index + 1; }
      } });
  }

  private currencyChoices(): CurrencyDefinition[] {
    const keyword = this.currencySearch.trim().toLowerCase();
    return enabledCurrencies(this.currencyId).filter((item: CurrencyDefinition) => !keyword || (item.code + ' ' + item.name).toLowerCase().includes(keyword));
  }

  private currencySheetOptions(): SheetOptions {
    const options: SheetOptions = { height: '75%', showClose: false, dragBar: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE };
    if (ApiInfo.isLightSenseApiAvailable() && this.currencySheetMaterial !== undefined) {
      applyPopupMaterial(options, this.currencySheetMaterial);
    } else {
      options.backgroundColor = $r('app.color.xq_app_surface_page');
    }
    return options;
  }

  private applyCurrency(currency: CurrencyDefinition): void {
    if (this.busy || this.editingBook?.currencyLocked) { return; }
    this.currencyId = currency.code;
    this.error = '';
    this.showCurrencySheet = false;
  }

  private async select(book: LedgerBook): Promise<void> {
    if (!await this.onSelect(book)) { this.error = I18nText.get($r('app.string.idx_14')); }
  }

  private async save(): Promise<void> {
    const workspace = this.workspace;
    if (this.busy || workspace === undefined) { return; }
    const name = this.name.trim();
    if (name.length === 0) { this.error = I18nText.get($r('app.string.idx_15')); return; }
    if (name.length > 40) { this.error = I18nText.get($r('app.string.idx_16')); return; }
    this.busy = true;
    this.error = '';
    try {
      if (this.editingBook === undefined) {
        await workspace.createBook(name, util.generateRandomUUID(), { coverPalette: this.palette, coverIcon: this.icon, currencyId: this.currencyId, monthStartDay: this.monthStartDay });
      } else {
        await workspace.updateBook(this.editingBook.id, name, this.editingBook.revision, { coverPalette: this.palette, coverIcon: this.icon, currencyId: this.currencyId, monthStartDay: this.monthStartDay });
      }
      await this.onSaved(this.editingBook !== undefined && this.editingBook.id === this.currentBookId, this.monthStartDay);
      this.editing = false;
      this.editingBook = undefined;
      this.name = '';
      this.restoreListScroll();
    } catch (error) {
      Diag.error('BookManagementPage.save', error as Error);
      const code = (error as Error).message;
      this.error = code === 'LEDGER_BOOK_NAME_EXISTS' ? I18nText.get($r('app.string.idx_17')) :
        code.includes('book currency is in use') ? I18nText.get($r('app.string.idx_18')) :
        code === 'LEDGER_BOOK_CHANGED' ? I18nText.get($r('app.string.idx_19')) : I18nText.get($r('app.string.idx_20'));
    } finally { this.busy = false; }
  }

  private async deleteBook(book: LedgerBook): Promise<void> {
    const workspace = this.workspace;
    if (!book.archived || this.busy || this.preview || workspace === undefined) { return; }
    this.busy = true; this.error = '';
    try {
      const answer = await this.getUIContext().getPromptAction().showDialog({ title: $r('app.string.idx_21'),
        message: '“' + book.name + I18nText.get($r('app.string.idx_22')) + (book.entryCount || '0') + I18nText.get($r('app.string.idx_23')),
        buttons: [{ text: $r('app.string.calib_9'), color: $r('app.color.xq_font_primary') }, { text: $r('app.string.idx_24'), color: $r('app.color.xq_warning') }] });
      if (answer.index !== 1) { return; }
      const result = await workspace.deleteArchivedBook(book.id, book.revision);
      this.books = await workspace.books();
      await this.onChanged();
      this.notify(result.cleanupPending ? I18nText.get($r('app.string.idx_25')) : I18nText.get($r('app.string.idx_26')));
    } catch (error) {
      Diag.error('BookManagementPage.deleteBook', error as Error);
      const code = (error as Error).message;
      this.error = code.includes('BOOK_DELETE_PREPAID_OPEN') ? I18nText.get($r('app.string.idx_27')) :
        code.includes('BOOK_DELETE_CHANGED') || code.includes('BOOK_DELETE_UNAVAILABLE') ? I18nText.get($r('app.string.idx_28')) :
        I18nText.get($r('app.string.idx_29'));
    } finally { this.busy = false; }
  }

  private async archiveBook(book: LedgerBook): Promise<void> {
    if (this.preview) { this.notify(I18nText.get($r('app.string.idx_11'))); return; }
    const workspace = this.workspace;
    if (this.busy || workspace === undefined) { return; }
    this.error = '';
    this.busy = true;
    try {
      const books = await confirmArchiveBook(this.getUIContext(), workspace, book);
      if (books === undefined) { return; }
      this.books = books;
      if (!book.archived && this.currentBookId === book.id) { await this.onChanged(); }
      this.notify(!book.archived ? I18nText.get($r('app.string.idx_32')) : I18nText.get($r('app.string.backup_16')));
    } catch (error) { this.error = (error as Error).message; }
    finally { this.busy = false; }
  }

  @Builder
  private editorForm() {
    Column({ space: 20 }) {
      Column({ space: 8 }) {
        Text($r('app.string.idx_113')).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
        TextInput({ text: this.name, placeholder: $r('app.string.idx_114') }).height(48).fontSize('14fp').placeholderFont({ size: '14fp' })
          .maxLength(40).fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_tertiary'))
          .caretColor($r('app.color.xq_brand')).backgroundColor($r('app.color.xq_app_surface_card'))
          .padding({ left: 14, right: 14 })
          .border({ width: 1, color: this.nameFocused ? $r('app.color.xq_brand') : $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .enabled(!this.busy).id('ledger-book-name').onChange((value: string) => { this.name = value; this.error = ''; })
          .onFocus(() => { this.nameFocused = true; }).onBlur(() => { this.nameFocused = false; })
          .onSubmit(() => { this.save(); })
      }.width('100%')
      Column({ space: 8 }) {
        Text($r('app.string.idx_115')).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
        Row({ space: 10 }) {
          CurrencyFlagBadge({ currencyCode: this.currencyId, flagWidth: 28 })
          Text(this.currencyId + ' · ' + SeedNames.currency(this.currencyId, currencyDefinition(this.currencyId).name)).fontSize('14fp')
            .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Image(this.editingBook?.currencyLocked ? $r('app.media.lucide_lock_keyhole1') : $r('app.media.lucide_chevron_down1')).draggable(false)
            .width(18).height(18).fillColor($r('app.color.xq_icon_secondary'))
        }.width('100%').constraintSize({ minHeight: 48 }).padding({ left: 14, right: 14, top: 10, bottom: 10 })
          .backgroundColor(this.editingBook?.currencyLocked ? $r('app.color.xq_app_surface_keyboard') : $r('app.color.xq_app_surface_card'))
          .border({ width: 1, color: this.editingBook?.currencyLocked ? $r('app.color.xq_exchange_form_readonly_border') : $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .enabled(!this.busy).onClick(() => { this.pickSetting(true); }).id('book-currency-setting')
          .accessibilityText(I18nText.get($r('app.string.idx_116')) + this.currencyId + I18nText.get(this.editingBook?.currencyLocked ? $r('app.string.idx_117') : $r('app.string.idx_118')))
        Text(this.editingBook?.currencyLocked ? $r('app.string.idx_119') : $r('app.string.idx_120'))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      }.width('100%')
      Column({ space: 8 }) {
        Text($r('app.string.idx_121')).fontSize('14fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).width('100%')
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row({ space: 10 }) {
            Text(I18nText.get($r('app.string.idx_12')) + this.monthStartDay.toString() + I18nText.get($r('app.string.idx_13'))).fontSize('14fp').fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
            Image($r('app.media.lucide_chevron_down1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
          }.width('100%')
        }.width('100%').constraintSize({ minHeight: 48 }).padding(14)
          .backgroundColor($r('app.color.xq_app_surface_card'))
          .border({ width: 1, color: $r('app.color.xq_exchange_form_border') }).borderRadius(12)
          .enabled(!this.busy).onClick(() => { this.pickSetting(false); }).id('book-month-start-setting')
        Text($r('app.string.idx_122'))
          .fontSize('12fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      }.width('100%')
      BookCoverPicker({ paletteKey: $palette, iconKey: $icon, disabled: this.busy,
        currentBook: this.editingBook !== undefined && this.editingBook.id === this.currentBookId })
    }.width('100%').alignItems(HorizontalAlign.Start).id('ledger-book-editor-form')
  }

  @Builder
  private editorFooter() {
    Row({ space: 12 }) {
      Button($r('app.string.calib_9'), { type: ButtonType.Capsule, stateEffect: false }).layoutWeight(1).height(44).fontSize('14fp')
        .fontColor($r('app.color.xq_font_primary')).backgroundColor($r('app.color.xq_app_surface_keyboard'))
        .enabled(!this.busy).onClick(() => { this.back(); })
      Button(this.busy ? $r('app.string.acctedit_37') : $r('app.string.budget_6'), { type: ButtonType.Capsule, stateEffect: false }).layoutWeight(1).height(44).fontSize('14fp')
        .fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand')).enabled(!this.busy)
        .id('ledger-book-save').onClick(() => { this.save(); })
    }.width('100%').constraintSize({ maxWidth: 640 })
      .padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
      .zIndex(1)
  }

  @Builder
  private listFooter() {
    Row() {
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        Row({ space: 8 }) {
          Image($r('app.media.lucide_plus1')).width(20).height(20).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
          Text($r('app.string.idx_123')).fontSize('15fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
        }.justifyContent(FlexAlign.Center)
      }.width('100%').height(48).borderRadius(14).backgroundColor($r('app.color.xq_app_surface_card'))
        .enabled(!this.busy && !this.preview).id('ledger-book-management-new').onClick(() => { this.beginCreate(); })
    }.width('100%').constraintSize({ maxWidth: 640 })
      .padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset })
      .zIndex(1)
  }

  @Builder
  private currencySearchBar() {
    Row() {
      SearchField({ value: this.currencySearch, placeholder: I18nText.get($r('app.string.curr_17')),
        material: this.searchMaterial,
        fieldId: 'book-currency-search', onChange: (value: string) => { this.currencySearch = value; } })
    }.width('100%').height(60).padding({ left: 16, right: 16, top: 8, bottom: 8 })
  }

  @Builder
  private currencySheet() {
    HdsNavigation() {
      List({ space: 8, scroller: this.currencyScroller }) {
        if (this.currencyChoices().length === 0) {
          ListItem() {
            Text($r('app.string.fx_11')).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).width('100%').padding({ left: 8, right: 8 })
          }
        }
        ForEach(this.currencyChoices(), (currency: CurrencyDefinition) => {
          ListItem() {
            Button({ type: ButtonType.Normal, stateEffect: true }) {
              Row({ space: 12 }) {
                CurrencyFlagBadge({ currencyCode: currency.code, flagWidth: 32 })
                Column({ space: 4 }) {
                  Text(SeedNames.currency(currency.code, currency.name)).fontSize('15fp')
                    .fontWeight(this.currencyId === currency.code ? FontWeight.Medium : FontWeight.Regular)
                    .fontColor($r('app.color.xq_font_primary')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(currency.code).fontSize('11fp').fontColor($r('app.color.xq_font_secondary'))
                }.layoutWeight(1).alignItems(HorizontalAlign.Start)
                if (this.currencyId === currency.code) {
                  Image($r('app.media.lucide_check1')).width(20).height(20).fillColor($r('app.color.xq_brand')).draggable(false)
                }
              }.width('100%').constraintSize({ minHeight: 40 })
            }.width('100%').padding({ left: 14, right: 14, top: 10, bottom: 10 })
              .backgroundColor($r('app.color.xq_exchange_currency_card_background')).borderRadius(14)
              .enabled(!this.busy).accessibilityText(SeedNames.currency(currency.code, currency.name) + ' ' + currency.code +
                (this.currencyId === currency.code ? I18nText.get($r('app.string.editor_26')) : ''))
              .id('book-currency-' + currency.code).onClick(() => { this.applyCurrency(currency); })
          }
        }, (currency: CurrencyDefinition) => currency.code)
      }.width('100%').height('100%').padding({ left: 16, right: 16 })
        .clip(false).cachedCount(3, true)
        .contentStartOffset(12).contentEndOffset(this.bottomInset)
        .scrollBar(BarState.Off).edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .nestedScroll({ scrollForward: NestedScrollMode.SELF_ONLY, scrollBackward: NestedScrollMode.SELF_ONLY })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.editor_25') },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
                action: (): void => { this.showCurrencySheet = false; }
              }
            }]
          },
          bottomBuilder: { builder: (): void => { this.currencySearchBar(); }, height: 60, showType: BottomBuilderShowType.DIRECTLY_SHOW },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.currencyScroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
  }

  build() {
    HdsNavigation() {
      Column() {
        Stack() {
          if (!this.editing) {
            Scroll(this.scroller) {
              Column({ space: 16 }) {
                BookList({ books: this.books, currentBookId: this.currentBookId, management: true, busy: this.busy,
                  editing: this.editing, preview: this.preview, menuMaterial: this.menuMaterial, archivedExpanded: $archivedExpanded,
                  onSelect: (book: LedgerBook) => { this.select(book); },
                  onCreate: () => { this.beginCreate(); },
                  onEdit: (book: LedgerBook) => { this.beginEdit(book); },
                  onArchive: (book: LedgerBook) => { this.archiveBook(book); },
                  onDelete: (book: LedgerBook) => { this.deleteBook(book); } })
              }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 88 })
            }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
              .backgroundColor($r('app.color.xq_app_surface_page'))
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '-25%' }), TransitionEffect.translate({ x: '-25%' }))
                .animation({ duration: 250, curve: Curve.EaseInOut }))
          }
          if (this.editing) {
            Scroll(this.scroller) {
              Column({ space: 16 }) {
                this.editorForm()
              }.width('100%').constraintSize({ maxWidth: 640 }).padding({ left: 16, right: 16, top: 12, bottom: 88 })
            }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off).clip(false)
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
              .backgroundColor($r('app.color.xq_app_surface_page'))
              .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
                .animation({ duration: 250, curve: Curve.EaseInOut }))
          }
        }.width('100%').layoutWeight(1)
        if (this.error.length > 0) {
          Text(this.error).fontSize('12fp').fontColor($r('app.color.xq_warning')).width('100%').constraintSize({ maxWidth: 640 })
            .padding({ left: 16, right: 16, bottom: 8 }).id('ledger-book-error')
        }
        if (this.editing) {
          Column() { this.editorFooter() }.width('100%')
            .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '100%' }), TransitionEffect.translate({ x: '100%' }))
              .animation({ duration: 250, curve: Curve.EaseInOut }))
        } else {
          Column() { this.listFooter() }.width('100%')
            .transition(TransitionEffect.asymmetric(TransitionEffect.translate({ x: '-25%' }), TransitionEffect.translate({ x: '-25%' }))
              .animation({ duration: 250, curve: Curve.EaseInOut }))
        }
      }.width('100%').height('100%')
    }.mode(NavigationMode.Stack).titleMode(HdsNavigationTitleMode.MINI)
      .titleBar({ enableComponentSafeArea: true,
        avoidLayoutSafeArea: true,
        content: { title: { mainTitle: this.editing ? (this.editingBook === undefined ? $r('app.string.idx_126') : $r('app.string.idx_109')) : $r('app.string.idx_127') },
          backIcon: { action: () => { this.back(); } }, divider: { showType: DividerShowType.OFF } },
        style: { originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, backIconStyle: { backgroundColor: ImmersiveUtil.iconBackground(), iconColor: $r('app.color.xq_icon_primary') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR } } })
      .bindToScrollable([this.scroller]).systemBarStyle({ statusBarContentColor: this.statusBarColor }, { statusBarContentColor: this.statusBarColor })
      .backgroundColor($r('app.color.xq_app_surface_page'))
      .ignoreLayoutSafeArea([LayoutSafeAreaType.SYSTEM], [LayoutSafeAreaEdge.TOP, LayoutSafeAreaEdge.BOTTOM])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM]).id('book-management-page')
      .bindSheet($$this.showCurrencySheet, this.currencySheet(), this.currencySheetOptions())
  }
}
