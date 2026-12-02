@Component
export struct AttachmentAddButton {
  @Prop fieldId: string = '';
  @Prop busy: boolean = false;
  @Prop canAdd: boolean = true;
  @Prop label: Resource = $r('app.string.editor_73');
  @Prop icon: Resource = $r('app.media.lucide_camera1');
  onAdd: () => void = () => {};

  build() {
    Button({ type: ButtonType.Normal }) {
      Column({ space: 6 }) {
        if (this.busy) {
          LoadingProgress().width(24).height(24).color($r('app.color.xq_icon_secondary'))
          Text($r('app.string.calib_27')).fontSize('12fp').fontColor($r('app.color.xq_font_secondary'))
        } else {
          Image(this.icon).width(28).height(28).draggable(false)
            .fillColor($r('app.color.xq_icon_tertiary'))
        }
      }.width('100%').height('100%').justifyContent(FlexAlign.Center)
    }.width(84).height(84).padding(0).borderRadius(8)
      .backgroundColor($r('app.color.xq_app_surface_page')).enabled(this.canAdd && !this.busy)
      .accessibilityText(this.busy ? $r('app.string.editor_72') : this.label)
      .id(this.fieldId).onClick(() => { this.onAdd(); })
  }
}
