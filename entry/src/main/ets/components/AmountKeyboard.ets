import { vibrator } from '@kit.SensorServiceKit';
import { Diag } from '../data/Diag';
import { I18nText } from '../utils/I18nText';
@Builder
function emptyKeyboardSlot() {}

function clickVibrate() {
  try {
    vibrator.vibrate(20, () => {})
  } catch (error) {
    Diag.error('AmountKeyboard.vibrate', error as Error);
  }
}

@Component
export struct AmountKeyboard {
  @Prop prefix: string = 'amount';
  @Prop disabled: boolean = false;
  @Prop canSubmit: boolean = true;
  @Prop submitLabel: string = I18nText.get($r('app.string.budget_6'));
  @BuilderParam accessory: () => void = emptyKeyboardSlot;
  @BuilderParam footer: () => void = emptyKeyboardSlot;
  onDismiss: () => void = () => {};
  onKey: (key: string) => void = () => {};
  private readonly keys: string[][] = [['1', '2', '3', '⌫'], ['4', '5', '6', '−'], ['7', '8', '9', '+'], ['清空', '0', '.', '保存']];

  private dismissArrowPath(): string {
    // Path coordinates are in pixels, while the drawing area is measured in vp.
    const scale = this.getUIContext().vp2px(1);
    return `M ${3 * scale} ${4 * scale} C ${8 * scale} ${5.1 * scale} ${12 * scale} ${7.5 * scale} ${16 * scale} ${7.5 * scale} ` +
      `C ${20 * scale} ${7.5 * scale} ${24 * scale} ${5.1 * scale} ${29 * scale} ${4 * scale}`;
  }

  @Builder
  private dismissButton() {
    Button({ type: ButtonType.Capsule }) {
      Path().commands(this.dismissArrowPath()).width(32).height(12)
        .fill(Color.Transparent).stroke($r('app.color.xq_icon_primary')).strokeWidth(4)
        .strokeLineCap(LineCapStyle.Round)
        .opacity(0.82)
    }.width('100%').height(40).padding(0).backgroundColor(Color.Transparent)
      .id(this.prefix + '-hide-keyboard').accessibilityText($r('app.string.keyboard_1'))
      .onClick(() => { clickVibrate(); this.onDismiss(); })
  }

  @Builder
  private keyboard() {
    Column({ space: 6 }) {
      ForEach(this.keys, (row: string[]) => {
        Row({ space: 6 }) {
          ForEach(row, (key: string) => {
            Button({ type: ButtonType.Normal }) {
              if (key === '+' || key === '−' || key === '⌫') {
                Image(key === '+' ? $r('app.media.lucide_plus1') : key === '−' ?
                  $r('app.media.lucide_minus1') : $r('app.media.lucide_delete1'))
                  .width(24).height(24).fillColor($r('app.color.xq_icon_primary')).draggable(false)
              } else {
                Text(key === '保存' ? this.submitLabel : key === '清空' ? I18nText.get($r('app.string.keyboard_5')) : key)
                  .fontSize(key === '保存' || key === '清空' ? '16fp' : '24fp')
                  .fontFamily(key === '保存' || key === '清空' ? '' : 'XiaoQiaoDINMedium')
                  .fontWeight(FontWeight.Medium)
                  .fontColor(key === '保存' ? Color.White : $r('app.color.xq_font_primary'))
              }
            }.id(this.prefix + '-key-' + key).layoutWeight(1).height(48).borderRadius(12)
              .accessibilityText(key === '+' ? I18nText.get($r('app.string.keyboard_2')) : key === '−' ? I18nText.get($r('app.string.keyboard_3')) : key === '⌫' ? I18nText.get($r('app.string.keyboard_4')) : key === '清空' ? I18nText.get($r('app.string.keyboard_5')) : key)
              .backgroundColor(key === '保存' ? $r('app.color.xq_brand') : $r('app.color.xq_app_surface_keyboard'))
              .fontColor(key === '保存' ? Color.White : $r('app.color.xq_font_primary'))
              .enabled(!this.disabled && (key !== '保存' || this.canSubmit))
              .onClick(() => { clickVibrate(); this.onKey(key); })
          }, (key: string) => key)
        }.width('100%')
      }, (row: string[]) => row.join(','))
    }.width('100%').id(this.prefix + '-keyboard')
  }

  build() {
    Column() {
      Column({ space: 6 }) {
        this.dismissButton()
        this.accessory()
        this.keyboard()
        this.footer()
      }.width('100%').padding({ left: 16, right: 16, bottom: 32 })
        .backgroundColor($r('app.color.xq_app_surface_card'))
        .borderRadius({ topLeft: 24, topRight: 24 }).clip(true)
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM]).id(this.prefix + '-keyboard-panel')
    }.width('100%').padding({ top: 4 }).backgroundColor($r('app.color.xq_app_surface_page'))
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM]).id(this.prefix + '-native-keyboard')
  }
}
