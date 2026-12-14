import { applyPopupMaterial } from '../presentation/materials/MaterialOptions';
import { BookCoverBadge } from './BookCoverBadge';
import { LedgerBook } from '../domain/model/LedgerBook';
import { I18nText } from '../utils/I18nText';
import { SeedNames } from '../utils/SeedNames';

/** 账本列表：首页账本选择 Sheet（management=false）与账本管理页（management=true）共用。 */
@Component
export struct BookList {
  @Prop books: LedgerBook[] = [];
  @Prop currentBookId: string = '';
  @Prop management: boolean = false;
  @Prop busy: boolean = false;
  @Prop editing: boolean = false;
  @Prop preview: boolean = false;
  /** 长按菜单材质；undefined 时使用系统默认菜单背景。 */
  menuMaterial: SystemUiMaterial | undefined = undefined;
  onSelect: (book: LedgerBook) => void = () => {};
  onCreate: () => void = () => {};
  onEdit: (book: LedgerBook) => void = () => {};
  onArchive: (book: LedgerBook) => void = () => {};
  onDelete: (book: LedgerBook) => void = () => {};
  /** 归档区展开状态由调用方持有，避免编辑返回后组件重建丢失。 */
  @Link archivedExpanded: boolean;

  private actionsEnabled(): boolean { return !this.busy && !this.preview && !this.editing; }

  private bookKey(book: LedgerBook): string {
    return book.id + ':' + book.revision + ':' + book.name + ':' + String(book.archived) + ':' +
      (book.coverPalette || '') + ':' + (book.coverIcon || '') + ':' + (book.entryCount || '') + ':' +
      String(!book.archived && book.id === this.currentBookId);
  }

  private contextMenuOptions(): ContextMenuOptions {
    const options: ContextMenuOptions = {
      preview: MenuPreviewMode.IMAGE, previewBorderRadius: 16, borderRadius: 20, mask: true
    };
    if (this.menuMaterial !== undefined) { applyPopupMaterial(options, this.menuMaterial); }
    return options;
  }

  @Builder
  private contextMenu(book: LedgerBook) {
    Menu() {
      MenuItem({ content: $r('app.string.idx_109') }).enabled(this.actionsEnabled())
        .id('ledger-book-edit-' + book.id).onClick(() => { this.onEdit(book); })
      MenuItem({ content: book.archived ? $r('app.string.acctedit_35') : $r('app.string.idx_110') }).enabled(this.actionsEnabled())
        .id('ledger-book-archive-' + book.id).onClick(() => { this.onArchive(book); })
      if (book.archived && this.management) {
        MenuItem({ content: $r('app.string.idx_24') }).contentFontColor($r('app.color.xq_warning')).enabled(this.actionsEnabled())
          .id('ledger-book-delete-' + book.id).onClick(() => { this.onDelete(book); })
      }
    }
  }

  @Builder
  private row(book: LedgerBook) {
    Column({ space: 12 }) {
      Row({ space: 16 }) {
      BookCoverBadge({ paletteKey: book.coverPalette || 'butter', iconKey: book.coverIcon || 'lucide_notebook_text1',
        current: !book.archived && book.id === this.currentBookId, coverWidth: book.archived ? 36 : 46 }).opacity(book.archived ? 0.65 : 1)
      Column({ space: 6 }) {
        Text(SeedNames.book(book.id, book.name)).fontSize(book.archived ? '14fp' : '16fp').fontWeight(FontWeight.Medium).maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).fontColor(book.archived ? $r('app.color.xq_font_secondary') : $r('app.color.xq_font_primary')).width('100%')
        Text(I18nText.get($r('app.string.idx_111')) + (book.entryCount || '0') + I18nText.get($r('app.string.idx_112'))).fontSize('12fp')
          .fontColor($r('app.color.xq_font_secondary')).width('100%')
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      if (book.archived) {
        Text($r('app.string.accounts_3')).fontSize('10fp').fontColor($r('app.color.xq_font_secondary'))
          .padding({ left: 6, right: 6, top: 3, bottom: 3 }).borderRadius(6).backgroundColor($r('app.color.xq_app_surface_card'))
      }
      if (!book.archived && this.currentBookId === book.id) {
        Image($r('app.media.lucide_check1')).width(22).height(22).draggable(false)
          .fillColor($r('app.color.xq_font_emphasize')).accessibilityText($r('app.string.stat_8'))
      }
      }.width('100%')
      if (this.management) {
        Row({ space: 8 }) {
          Blank()
          Button($r('app.string.catmgmt_33'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
            .fontColor($r('app.color.xq_font_emphasize')).backgroundColor(book.archived ? $r('app.color.xq_app_surface_card') : $r('app.color.xq_app_surface_keyboard'))
            .enabled(this.actionsEnabled()).id('ledger-book-edit-button-' + book.id)
            .onClick(() => { this.onEdit(book); })
          Button(book.archived ? $r('app.string.acctedit_35') : $r('app.string.nature_10'), { type: ButtonType.Capsule }).height(32).fontSize('12fp')
            .fontColor($r('app.color.xq_font_secondary')).backgroundColor(book.archived ? $r('app.color.xq_app_surface_card') : $r('app.color.xq_app_surface_keyboard'))
            .enabled(this.actionsEnabled()).id('ledger-book-archive-button-' + book.id)
            .onClick(() => { this.onArchive(book); })
          if (book.archived) {
            Button($r('app.string.catmgmt_13'), { type: ButtonType.Capsule, stateEffect: false }).height(32).fontSize('12fp')
              .fontColor($r('app.color.xq_warning')).backgroundColor($r('app.color.xq_app_surface_card'))
              .enabled(this.actionsEnabled()).id('ledger-book-delete-button-' + book.id)
              .onClick(() => { this.onDelete(book); })
          }
        }.width('100%')
      }
    }.width('100%').padding(this.management ? 16 : 12).borderRadius(this.management ? 16 : 14).backgroundColor(book.archived ? $r('app.color.xq_app_surface_keyboard') : this.management ? $r('app.color.xq_app_surface_card') : $r('app.color.xq_exchange_currency_card_background'))
      .id('ledger-book-row-' + book.id)
      .onClick(() => { if (!book.archived && !this.editing) { this.onSelect(book); } })
      .bindContextMenu(() => { this.contextMenu(book); }, ResponseType.LongPress, this.contextMenuOptions())
  }

  build() {
    Column({ space: this.management ? 12 : 8 }) {
      ForEach(this.books.filter((book: LedgerBook) => !book.archived), (book: LedgerBook) => {
        this.row(book)
      }, (book: LedgerBook) => this.bookKey(book))
      if (!this.management) {
        Button({ type: ButtonType.Normal, stateEffect: false }) {
          Row({ space: 8 }) {
            Image($r('app.media.lucide_plus1')).width(20).height(20).fillColor($r('app.color.xq_font_emphasize')).draggable(false)
            Text($r('app.string.idx_123')).fontSize('15fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
          }.justifyContent(FlexAlign.Center)
        }.width('100%').height(48).borderRadius(14).backgroundColor($r('app.color.xq_exchange_currency_card_background'))
          .enabled(!this.busy && !this.preview).id('ledger-book-new').onClick(() => { this.onCreate(); })
      }
      if (this.management && this.books.some((book: LedgerBook) => book.archived)) {
        Column() {
          Button({ type: ButtonType.Normal, stateEffect: false }) {
            Row({ space: 8 }) {
              Text($r('app.string.accounts_3')).fontSize('15fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary')).layoutWeight(1)
              Text(this.books.filter((book: LedgerBook) => book.archived).length.toString())
                .fontSize('13fp').fontColor($r('app.color.xq_font_secondary'))
              Image($r('app.media.lucide_chevron_down1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
                .rotate({ angle: this.archivedExpanded ? 180 : 0 })
            }.width('100%').padding({ left: 16, right: 16 }).alignItems(VerticalAlign.Center)
          }.width('100%').height(56).backgroundColor(Color.Transparent)
            .id('ledger-book-archive-toggle').accessibilityText(this.archivedExpanded ? $r('app.string.idx_124') : $r('app.string.idx_125'))
            .onClick(() => {
              this.getUIContext().animateTo({ duration: 260, curve: Curve.EaseInOut }, () => {
                this.archivedExpanded = !this.archivedExpanded;
              });
            })
          if (this.archivedExpanded) {
            Column({ space: 8 }) {
              ForEach(this.books.filter((book: LedgerBook) => book.archived), (book: LedgerBook) => { this.row(book) },
                (book: LedgerBook) => this.bookKey(book))
            }.width('100%').padding({ left: 8, right: 8, bottom: 8 })
              .transition(TransitionEffect.OPACITY.combine(TransitionEffect.translate({ y: -8 })))
          }
        }.width('100%').borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).clip(true)
          .id('ledger-book-archive-card')
      }
    }.width('100%')
  }
}
