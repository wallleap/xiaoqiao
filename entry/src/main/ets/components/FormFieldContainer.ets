import { deviceInfo } from '@kit.BasicServicesKit';

/**
 * 统一的表单字段容器。
 *
 * 把散落在 CurrencyManagerSheet、AccountEditor、ExpenseEditor 等文件里重复的
 * backgroundColor / border / borderRadius / padding 组合收进一处，改视觉只改这里。
 *
 * 使用侧从：
 *   TextInput({...}).backgroundColor(...).border(...).borderRadius(12).padding({ left: 14, right: 14 })
 * 简化为：
 *   FormFieldContainer({ variant: 'sheet', mode: 'edit', focused: this.focused === 'name', fieldHeight: 48 }) {
 *     TextInput({...}).height('100%').padding(0).backgroundColor(Color.Transparent)
 *   }
 *
 * 点击型选择器（取代原生 Select）不需要 Button 包装，直接给 FormFieldContainer 传 onTap：
 *   FormFieldContainer({ ..., onTap: () => this.pickOption() }) {
 *     Row() { Text(...); FieldChevron() }.width('100%')
 *   }
 *
 * 命名注意：prop 不要叫 height/borderColor/borderWidth —— ArkUI CustomComponent 基类已有同名方法，
 * @Prop 签名不兼容会导致编译错误。这里用 fieldHeight / computeBorderColor / computeBorderWidth 规避。
 */
@Component
export struct FormFieldContainer {
  /** sheet = 半透明字段容器（沉浸光感叠在 Sheet 材质上）；page = 实色容器（普通页面卡片内） */
  @Prop variant: 'sheet' | 'page' = 'page'
  /** edit = 可输入；readonly = 业务只读；disabled = 临时不可用 */
  @Prop mode: 'edit' | 'readonly' | 'disabled' = 'edit'
  /** 焦点态 → 边框切品牌色 */
  @Prop focused: boolean = false
  /** 错误态 → 边框切 warning */
  @Prop hasError: boolean = false
  /** 容器高度，默认 48vp；注意不能叫 height（基类已占） */
  @Prop fieldHeight: number = 48
  /** 水平内边距，默认 14vp；紧凑 inline 字段可传 8 */
  @Prop horizontalPadding: number = 14
  /** 可选的无障碍/测试 id */
  @Prop fieldId: string = ''
  /** 子内容：TextInput、选择行 Row、只读展示等 */
  @BuilderParam child: () => void

  private bgColor(): ResourceColor {
    if (this.variant === 'sheet') {
      if (this.mode === 'readonly') { return $r('app.color.xq_exchange_form_readonly_background') }
      return $r('app.color.xq_exchange_form_field_background')
    }
    if (this.mode === 'readonly') { return $r('app.color.xq_app_surface_page') }
    return $r('app.color.xq_app_surface_keyboard')
  }

  private computeBorderColor(): ResourceColor {
    if (this.hasError) { return $r('app.color.xq_warning') }
    if (this.focused && this.mode !== 'readonly') { return $r('app.color.xq_brand') }
    if (this.mode === 'readonly') {
      return this.variant === 'sheet'
        ? $r('app.color.xq_exchange_form_readonly_border')
        : $r('app.color.xq_app_divider_subtle')
    }
    return this.variant === 'sheet'
      ? $r('app.color.xq_exchange_form_border')
      : $r('app.color.xq_app_divider_subtle')
  }

  private computeBorderWidth(): number {
    if (this.hasError) { return 1.5 }
    if (this.focused && this.mode !== 'readonly') { return 1.5 }
    if (this.mode === 'readonly') {
      return this.variant === 'sheet' ? 1 : 0.5
    }
    return 1
  }

  build() {
    Row() {
      this.child()
    }
    .width('100%')
    .height(this.fieldHeight)
    .padding({ left: this.horizontalPadding, right: this.horizontalPadding })
    .borderRadius(12)
    .backgroundColor(this.bgColor())
    .border({ width: this.computeBorderWidth(), color: this.computeBorderColor() })
    .opacity(this.mode === 'disabled' ? 0.5 : 1)
    .enabled(this.mode !== 'disabled')
    .alignItems(VerticalAlign.Center)
  }
}

/**
 * 行内表单左侧的固定宽度标签。
 * 默认 72vp + 省略号，保证不同长度的文案下右侧控件的起点始终对齐；
 * 同一分组内文案较长时统一传更大的 labelWidth，保持组内对齐。
 */
@Component
export struct InlineFieldLabel {
  @Prop label: string = ''
  @Prop labelWidth: number = 72

  build() {
    Text(this.label).fontSize('14fp').fontColor($r('app.color.xq_font_secondary')).width(this.labelWidth)
      .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
  }
}

/** 只读字段的右侧小锁图标。 */
@Component
export struct FieldLock {
  build() {
    Image($r('app.media.lucide_lock1')).width(14).height(14).fillColor($r('app.color.xq_icon_tertiary')).draggable(false)
  }
}

/** 可选择项的右侧下拉箭头。 */
@Component
export struct FieldChevron {
  build() {
    Image($r('app.media.lucide_chevron_down1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
  }
}

/** 向右箭头（跳转子页型选择行）。 */
@Component
export struct FieldRightArrow {
  build() {
    Image($r('app.media.lucide_chevron_right1')).width(18).height(18).fillColor($r('app.color.xq_icon_secondary')).draggable(false)
  }
}

/** 日期范围字段配置：@Builder 传对象字面量，保证状态变化后能刷新。 */
interface DateRangeFieldConfig {
  label: string
  text: string
  fieldId: string
  onTap: () => void
}

/** 统一日期展示格式：2026-01-01 → 2026/01/01。 */
function rangeDateText(value: string): string {
  return value.replace(/-/g, '/')
}

/**
 * 统一的「开始日期 / 结束日期」两列表单。
 * LedgerExportPage、BillDetailsPage、AccountDetailPage、StatisticsPage 共用，
 * 保证标签字号、字段高度、背景描边、箭头与日期格式一致。
 * 调用方传原始 YYYY-MM-DD，格式化在组件内完成。
 */
@Component
export struct DateRangeFields {
  @Prop startLabel: string = ''
  @Prop endLabel: string = ''
  @Prop startText: string = ''
  @Prop endText: string = ''
  @Prop startFieldId: string = ''
  @Prop endFieldId: string = ''
  onPickStart: () => void = () => {}
  onPickEnd: () => void = () => {}

  @Builder
  private field(config: DateRangeFieldConfig) {
    Column({ space: 6 }) {
      Text(config.label).fontSize('14fp').fontColor($r('app.color.xq_font_secondary'))
        .width('100%').maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      Button({ type: ButtonType.Normal, stateEffect: false }) {
        FormFieldContainer({ variant: 'sheet', mode: 'edit', fieldHeight: 48 }) {
          Row() {
            Text(rangeDateText(config.text)).fontSize('14fp').fontFamily('XiaoQiaoDINMedium')
              .fontColor($r('app.color.xq_font_primary')).layoutWeight(1).maxLines(1)
              .textAlign(TextAlign.Start)
            FieldRightArrow()
          }.width('100%').alignItems(VerticalAlign.Center)
        }
      }
      .width('100%').backgroundColor(Color.Transparent).border({ width: 0 })
      .id(config.fieldId).onClick(config.onTap)
    }.layoutWeight(1).alignItems(HorizontalAlign.Start)
  }

  build() {
    Row({ space: 12 }) {
      this.field({ label: this.startLabel, text: this.startText, fieldId: this.startFieldId, onTap: this.onPickStart })
      this.field({ label: this.endLabel, text: this.endText, fieldId: this.endFieldId, onTap: this.onPickEnd })
    }.width('100%')
  }
}

/**
 * 统一搜索框。
 * sheet = 半透明字段底色（Sheet 内）；page = 不透明表面色（普通页面/子页面内）。
 * 高度、圆角、描边、字体、图标和清除按钮统一在这里，避免各页各写一套。
 */
@Component
export struct SearchField {
  @Prop value: string = ''
  @Prop placeholder: string = ''
  @Prop variant: 'sheet' | 'page' = 'sheet'
  @Prop fieldId: string = ''
  @Prop disabled: boolean = false
  material: SystemUiMaterial | undefined = undefined
  onChange: (value: string) => void = () => {}

  @Builder
  private plainSearch() {
    Search({ value: this.value, placeholder: this.placeholder })
      .width('100%').height(44).borderRadius(12)
      .backgroundColor(this.variant === 'sheet' ?
        $r('app.color.xq_exchange_form_field_background') : $r('app.color.xq_app_surface_keyboard'))
      .border({ width: 1, color: this.variant === 'sheet' ?
        $r('app.color.xq_exchange_form_border') : $r('app.color.xq_app_divider_subtle') })
      .textFont({ size: '14fp' }).placeholderFont({ size: '14fp' })
      .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_secondary'))
      .searchIcon({ src: $r('app.media.lucide_search1'), size: 18, color: $r('app.color.xq_icon_secondary') })
      .cancelButton({ style: CancelButtonStyle.INPUT, icon: { src: $r('app.media.lucide_x1'), size: 18, color: $r('app.color.xq_icon_secondary') } })
      .enabled(!this.disabled).id(this.fieldId)
      .onChange((value: string) => { this.onChange(value); })
  }

  build() {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.material !== undefined) {
        Search({ value: this.value, placeholder: this.placeholder })
          .width('100%').height(44).borderRadius(12)
          .backgroundColor(Color.Transparent).systemMaterial(this.material)
          .textFont({ size: '14fp' }).placeholderFont({ size: '14fp' })
          .fontColor($r('app.color.xq_font_primary')).placeholderColor($r('app.color.xq_font_secondary'))
          .searchIcon({ src: $r('app.media.lucide_search1'), size: 18, color: $r('app.color.xq_icon_secondary') })
          .cancelButton({ style: CancelButtonStyle.INPUT, icon: { src: $r('app.media.lucide_x1'), size: 18, color: $r('app.color.xq_icon_secondary') } })
          .enabled(!this.disabled).id(this.fieldId)
          .onChange((value: string) => { this.onChange(value); })
      } else {
        this.plainSearch()
      }
    } else {
      this.plainSearch()
    }
  }
}
