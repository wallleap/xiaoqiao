@Component
export struct MascotIllustration {
  @Prop artwork: Resource = $r('app.media.mascot_ledger_empty');
  @Prop displayWidth: number = 136;

  build() {
    Image(this.artwork)
      .width(this.displayWidth)
      .height(this.displayWidth * 5 / 6)
      .objectFit(ImageFit.Contain)
      .draggable(false)
      .hitTestBehavior(HitTestMode.None)
      .accessibilityLevel('no')
  }
}
