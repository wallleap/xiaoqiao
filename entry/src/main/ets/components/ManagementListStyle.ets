import { MascotIllustration } from './MascotIllustration';

export const MANAGEMENT_ROW_INSET: number = 16;
export const MANAGEMENT_ROW_VERTICAL_INSET: number = 8;
export const MANAGEMENT_ROW_MIN_HEIGHT: number = 56;
export const MANAGEMENT_ROW_COLUMN_GAP: number = 10;
export const MANAGEMENT_ROW_LINE_GAP: number = 2;
export const MANAGEMENT_CARD_RADIUS: number = 16;
export const MANAGEMENT_CAPTION_INSET: number = 8;
export const MANAGEMENT_TITLE_SIZE: string = '15fp';
export const MANAGEMENT_METADATA_SIZE: string = '11fp';

@Component
export struct ManagementListAmount {
  @Prop currency: string = '';
  @Prop amount: string = '';
  @Prop currencyColor: ResourceColor = $r('app.color.xq_font_secondary');
  @Prop amountColor: ResourceColor = $r('app.color.xq_font_primary');

  build() {
    Row({ space: 4 }) {
      Text(this.currency).fontSize(MANAGEMENT_METADATA_SIZE)
        .fontColor(this.currencyColor).margin({ bottom: 1 })
      Text(this.amount).fontFamily('XiaoQiaoDINMedium').fontSize('16fp')
        .minFontSize('12fp').maxFontSize('16fp').maxLines(1).fontColor(this.amountColor)
    }.alignItems(VerticalAlign.Bottom)
  }
}

@Component
export struct ManagementListEmpty {
  @Prop artwork: Resource = $r('app.media.mascot_ledger_empty');
  @Prop title: ResourceStr = '';
  @Prop hint: ResourceStr = '';
  @Prop componentId: string = '';

  build() {
    Column({ space: 8 }) {
      MascotIllustration({ artwork: this.artwork })
      Text(this.title).fontSize(MANAGEMENT_TITLE_SIZE).fontColor($r('app.color.xq_font_primary'))
        .width('100%').textAlign(TextAlign.Center)
      Text(this.hint).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        .width('100%').textAlign(TextAlign.Center)
    }.width('100%').padding({ top: 24, bottom: 32, left: MANAGEMENT_CAPTION_INSET, right: MANAGEMENT_CAPTION_INSET })
      .id(this.componentId)
  }
}

@Component
export struct ManagementListError {
  @Prop message: string = '';
  @Prop label: ResourceStr = $r('app.string.adjhist_8');
  @Prop retryId: string = '';
  onRetry: () => void = () => {};

  build() {
    Column({ space: 12 }) {
      Text(this.message).fontSize('14fp').fontColor($r('app.color.xq_warning')).textAlign(TextAlign.Center)
      Button(this.label, { type: ButtonType.Capsule }).constraintSize({ minHeight: 40 })
        .fontSize('14fp').fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.xq_font_on_primary')).backgroundColor($r('app.color.xq_brand'))
        .id(this.retryId).onClick(() => { this.onRetry(); })
    }.width('100%').padding(24)
  }
}
