/** Optically aligns a system-font currency symbol with a vertically centered DIN amount. */
@Component
export struct AmountInputSymbol {
  @Prop symbol: string = '';
  symbolSize: number = 14;
  amountFontSize: string = '38fp';
  color: ResourceColor = $r('app.color.xq_font_tertiary');

  private verticalOffset(): string {
    const sizeDifference = Math.max(0, parseFloat(this.amountFontSize) - this.symbolSize);
    return `${Math.min(4, sizeDifference * 0.2)}fp`;
  }

  build() {
    Text(this.symbol).fontSize(`${this.symbolSize}fp`).fontWeight(FontWeight.Regular).fontColor(this.color)
      .maxLines(1).flexShrink(0)
      .translate({ y: this.verticalOffset() })
  }
}
