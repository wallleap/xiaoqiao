import { I18nText } from '../utils/I18nText';

@Component
export struct LedgerLoadingSkeleton {
  @Prop variant: 'summary' | 'records' | 'charts' | 'rates' | 'totals' | 'count' = 'records';
  @Prop label: Resource = $r('app.string.idx_105');
  @State private pulseOpacity: number = 0.6;

  @Builder
  private placeholder(width: number, height: number, radius: number = 4) {
    Row().width(width).height(height).borderRadius(radius).flexShrink(1)
      .backgroundColor(this.variant === 'summary' ? $r('app.color.xq_app_summary_track') :
        $r('app.color.xq_comp_background_secondary'))
  }

  @Builder
  private summaryShape() {
    Column({ space: 16 }) {
      Row() {
        this.placeholder(52, 12)
        Blank()
        this.placeholder(80, 12)
      }.width('100%').height(20)
      Row({ space: 12 }) {
        Column({ space: 12 }) {
          this.placeholder(128, 32, 8)
          this.placeholder(84, 10)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        this.placeholder(64, 64, 32)
      }.width('100%').height(64)
      Row() {
        this.placeholder(86, 12)
        Blank()
        this.placeholder(72, 12)
      }.width('100%').height(20)
    }.width('100%').padding(16).opacity(this.pulseOpacity)
      .accessibilityLevel('no-hide-descendants')
  }

  @Builder
  private recordShape(index: number) {
    Row({ space: 12 }) {
      this.placeholder(this.variant === 'rates' ? 32 : 48, this.variant === 'rates' ? 24 : 48,
        this.variant === 'rates' ? 4 : 16)
      Column({ space: 8 }) {
        this.placeholder(index % 2 === 0 ? 66 : 88, 14)
        this.placeholder(index % 2 === 0 ? 48 : 58, 10)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Column({ space: 8 }) {
        this.placeholder(62, 14)
        this.placeholder(44, 10)
      }.alignItems(HorizontalAlign.End)
    }.width('100%').padding({
      top: this.variant === 'rates' ? 16 : 8, bottom: this.variant === 'rates' ? 16 : 8,
      left: this.variant === 'rates' ? 16 : 0, right: this.variant === 'rates' ? 16 : 0
    })
      .borderRadius(16).backgroundColor(this.variant === 'rates' ? $r('app.color.xq_app_surface_card') : Color.Transparent)
  }

  @Builder
  private recordsShape() {
    Column({ space: this.variant === 'rates' ? 12 : 8 }) {
      if (this.variant !== 'rates') {
        Row({ space: 12 }) {
          this.placeholder(52, 12)
          Blank()
          this.placeholder(48, 12)
          this.placeholder(48, 12)
        }.width('100%').padding({ top: 16, bottom: 8 })
      }
      ForEach([0, 1, 2, 3], (index: number) => { this.recordShape(index) }, (index: number) => index.toString())
    }.width('100%').padding({ left: this.variant === 'rates' ? 0 : 12, right: this.variant === 'rates' ? 0 : 16 })
      .opacity(this.pulseOpacity).accessibilityLevel('no-hide-descendants')
  }

  @Builder
  private totalsShape() {
    Row({ space: 16 }) {
      ForEach([0, 1], (index: number) => {
        Column({ space: 6 }) {
          this.placeholder(48, 12)
          this.placeholder(84, 20)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }, (index: number) => index.toString())
    }.width('100%').padding({ left: 16, right: 16, top: 14, bottom: 14 })
      .borderRadius(16).backgroundColor($r('app.color.xq_app_surface_card')).opacity(this.pulseOpacity)
      .accessibilityLevel('no-hide-descendants')
  }

  @Builder
  private chartsShape() {
    Column({ space: 16 }) {
      this.totalsShape()
      Column({ space: 16 }) {
        this.placeholder(72, 14)
        Row({ space: 12 }) {
          ForEach([34, 66, 48, 86, 55, 72], (height: number) => {
            this.placeholder(24, height, 6)
          }, (height: number) => height.toString())
        }.height(112).width('100%').alignItems(VerticalAlign.Bottom).justifyContent(FlexAlign.SpaceAround)
      }.width('100%').alignItems(HorizontalAlign.Start).padding(16).borderRadius(16)
        .backgroundColor($r('app.color.xq_app_surface_card')).opacity(this.pulseOpacity)
    }.width('100%').accessibilityLevel('no-hide-descendants')
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (this.variant === 'summary') {
        this.summaryShape()
      } else if (this.variant === 'charts') {
        this.chartsShape()
      } else if (this.variant === 'totals') {
        this.totalsShape()
      } else if (this.variant === 'count') {
        Row() {
          this.placeholder(112, 12)
        }.width('100%').height(16).justifyContent(FlexAlign.End).padding({ right: 4 })
          .opacity(this.pulseOpacity).accessibilityLevel('no-hide-descendants')
      } else {
        this.recordsShape()
      }
    }.width('100%').borderRadius(this.variant === 'summary' ? 20 : 0)
      .backgroundColor(this.variant === 'summary' ? $r('app.color.xq_app_surface_summary') : Color.Transparent)
      .accessibilityGroup(true)
      .accessibilityLevel(this.variant === 'summary' || this.variant === 'totals' ? 'no-hide-descendants' : 'yes')
      .accessibilityText(I18nText.get(this.label))
      .hitTestBehavior(HitTestMode.None)
      .onAppear(() => {
        this.getUIContext().animateTo({ duration: 900, curve: Curve.EaseInOut, iterations: -1,
          playMode: PlayMode.Alternate }, () => { this.pulseOpacity = 1; });
      })
      .id('ledger-' + this.variant + '-skeleton')
  }
}

@Component
export struct LedgerLoadingIndicator {
  @Prop label: Resource = $r('app.string.bill_38');

  build() {
    Row({ space: 8 }) {
      LoadingProgress().width(16).height(16).color($r('app.color.xq_brand')).accessibilityLevel('no')
      Text(this.label).fontSize('13fp').fontColor($r('app.color.xq_font_secondary')).flexShrink(1)
    }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 12, bottom: 12 })
  }
}
