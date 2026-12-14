import { BOOK_PALETTES, BookPalette } from '../domain/model/BookCoverCatalog';
import { BOOK_ICON_CHOICES, BookIconChoice, bookCoverColors } from '../presentation/books/BookCoverResources';
import { BookCoverBadge } from './BookCoverBadge';
import { I18nText } from '../utils/I18nText';
import { SearchField } from './FormFieldContainer';

@Component
export struct BookCoverPicker {
  @Link paletteKey: string;
  @Link iconKey: string;
  @Prop disabled: boolean = false;
  @Prop currentBook: boolean = false;
  @State private query: string = '';
  @State private shown: number = 48;

  private paletteName(palette: BookPalette): string {
    const names: Record<string, Resource> = {
      'butter': $r('app.string.bookcover_butter'), 'apricot': $r('app.string.bookcover_apricot'),
      'coral': $r('app.string.bookcover_coral'), 'rose': $r('app.string.bookcover_rose'),
      'lilac': $r('app.string.bookcover_lilac'), 'iris': $r('app.string.bookcover_iris'),
      'mist': $r('app.string.bookcover_mist'), 'lagoon': $r('app.string.bookcover_lagoon'),
      'mint': $r('app.string.bookcover_mint'), 'sage': $r('app.string.bookcover_sage'),
      'oat': $r('app.string.bookcover_oat'), 'graphite': $r('app.string.bookcover_graphite')
    };
    const res: Resource | undefined = names[palette.key];
    return res === undefined ? palette.name : I18nText.get(res);
  }

  private icons(): BookIconChoice[] {
    const query = this.query.trim().toLowerCase().replace(/-/g, '_');
    return BOOK_ICON_CHOICES.filter((item: BookIconChoice) => !query || item.key.includes(query));
  }

  build() {
    Column({ space: 16 }) {
      Row({ space: 20 }) {
        BookCoverBadge({ paletteKey: this.paletteKey, iconKey: this.iconKey, current: this.currentBook, coverWidth: 72 })
        Column({ space: 6 }) {
          Text($r('app.string.coverpick_1')).fontSize('16fp').fontWeight(FontWeight.Medium).fontColor($r('app.color.xq_font_primary'))
          Text($r('app.string.coverpick_2')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%').padding({ top: 4, bottom: 4 })
      Text($r('app.string.coverpick_3')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(BOOK_PALETTES, (palette: BookPalette) => {
          Column({ space: 6 }) {
            Stack({ alignContent: Alignment.Center }) {
              BookCoverBadge({ paletteKey: palette.key, iconKey: this.iconKey,
                current: this.paletteKey === palette.key, coverWidth: 34 })
            }.width(44).height(48)
            Text(this.paletteName(palette)).fontSize('11fp').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
              .fontColor(this.paletteKey === palette.key ? $r('app.color.xq_font_emphasize') : $r('app.color.xq_font_secondary'))
              .height(20).width('100%').textAlign(TextAlign.Center)
          }.width('25%').padding({ top: 8, bottom: 8 }).enabled(!this.disabled)
            .onClick(() => { this.paletteKey = palette.key; })
            .accessibilityText(this.paletteName(palette) + (this.paletteKey === palette.key ? I18nText.get($r('app.string.coverpick_4')) : ''))
            .id('book-palette-' + palette.key)
        }, (palette: BookPalette) => palette.key + ':' + this.paletteKey + ':' + this.iconKey)
      }.width('100%')
      Text($r('app.string.coverpick_5')).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width('100%')
      SearchField({ value: this.query, placeholder: I18nText.get($r('app.string.coverpick_6')), variant: 'page',
        disabled: this.disabled, onChange: (value: string) => { this.query = value; this.shown = 48; } })
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.icons().slice(0, this.shown), (icon: BookIconChoice) => {
          Column() {
            Image(icon.resource).width(24).height(24).objectFit(ImageFit.Contain).draggable(false)
              .fillColor(bookCoverColors(this.paletteKey).ink)
          }.width('16.666%').height(44).borderRadius(10)
            .justifyContent(FlexAlign.Center).alignItems(HorizontalAlign.Center)
            .backgroundColor(icon.key === this.iconKey ? bookCoverColors(this.paletteKey).cover : Color.Transparent)
            .enabled(!this.disabled).onClick(() => { this.iconKey = icon.key; })
            .accessibilityText(icon.key.replace('lucide_', '') + (icon.key === this.iconKey ? I18nText.get($r('app.string.coverpick_4')) : ''))
            .id('book-icon-' + icon.key)
        }, (icon: BookIconChoice) => icon.key + ':' + this.iconKey + ':' + this.paletteKey)
      }.width('100%')
      if (this.icons().length === 0) {
        Text($r('app.string.coverpick_7')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
      } else if (this.shown < this.icons().length) {
        Button($r('app.string.coverpick_8')).height(36).fontSize('13fp').backgroundColor(Color.Transparent)
          .fontColor($r('app.color.xq_font_emphasize')).enabled(!this.disabled)
          .onClick(() => { this.shown = this.icons().length; })
      }
    }.width('100%')
  }
}
