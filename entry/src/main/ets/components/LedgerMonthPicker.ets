import { HdsNavigation, HdsNavigationTitleMode, HdsNavigationMenuItemOptions, hdsMaterial, DividerShowType,
  ScrollEffectType, IconStyleMode, TextStyleMode } from '@kit.UIDesignKit';
import { ImmersiveUtil } from '../utils/ImmersiveUtil';
import { I18nText } from '../utils/I18nText';
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { Diag } from '../data/Diag';

const FIRST_PICKER_YEAR = 1900;
const YEAR_SETTLE_MS = 200;
const YEAR_FLING_SPEED = 400;

/** 当年只能选到本月，此后年份不可选；month 为 0 起始。 */
export function ledgerMonthSelectable(year: number, month: number): boolean {
  const now = new Date();
  const last = year < now.getFullYear() ? 11 : year === now.getFullYear() ? now.getMonth() : -1;
  return month >= 0 && month <= last;
}

/** 首页账单月份选择 Sheet 内容：按年翻页的 12 个月网格，支持左右滑动切换年份。 */
@Component
export struct LedgerMonthPicker {
  /** 当前账单月份，格式 YYYY-MM。 */
  @Prop selectedMonth: string = '';
  /** 今天所在的账单月份；与 selectedMonth 不同时显示“本月”快捷项。 */
  @Prop currentMonth: string = '';
  initialYear: number = new Date().getFullYear();
  onPick: (year: number, month: number) => void = () => {};
  onClose: () => void = () => {};
  @State private year: number = new Date().getFullYear();
  @State private bottomInset: number = 0;
  @State private yearOffset: number = 0;
  @State private draggingYear: boolean = false;
  @State private settlingYear: boolean = false;
  private yearGridWidth: number = 0;
  private yearAnimationVersion: number = 0;

  private async measureBottomInset(): Promise<void> {
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) { Diag.error('LedgerMonthPicker.measureBottomInset', error as Error); }
    if (inset !== this.bottomInset) { this.bottomInset = inset; }
  }
  private readonly scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.year = Math.max(FIRST_PICKER_YEAR, Math.min(this.initialYear, new Date().getFullYear()));
    this.yearOffset = 0;
    this.draggingYear = false;
    this.settlingYear = false;
  }

  aboutToDisappear(): void { this.yearAnimationVersion++; }

  private label(month: number): Resource {
    switch (month) {
      case 0: return $r('app.string.acctdetail_26');
      case 1: return $r('app.string.acctdetail_27');
      case 2: return $r('app.string.acctdetail_28');
      case 3: return $r('app.string.acctdetail_29');
      case 4: return $r('app.string.acctdetail_30');
      case 5: return $r('app.string.acctdetail_31');
      case 6: return $r('app.string.acctdetail_32');
      case 7: return $r('app.string.acctdetail_33');
      case 8: return $r('app.string.acctdetail_34');
      case 9: return $r('app.string.acctdetail_35');
      case 10: return $r('app.string.acctdetail_36');
      default: return $r('app.string.acctdetail_37');
    }
  }

  private selected(year: number, month: number): boolean {
    return this.selectedMonth === year.toString() + '-' + (month + 1).toString().padStart(2, '0');
  }

  private canShiftYear(step: number): boolean {
    const next = this.year + step;
    return next >= FIRST_PICKER_YEAR && next <= new Date().getFullYear();
  }

  private shiftYear(step: number): void {
    if (!this.draggingYear && this.canShiftYear(step)) { this.settleYear(step); }
  }

  private updateYearDrag(offsetX: number): void {
    if (!this.draggingYear || this.yearGridWidth <= 0) { return; }
    const fraction = Math.max(-1, Math.min(1, offsetX / this.yearGridWidth));
    this.yearOffset = this.canShiftYear(fraction < 0 ? 1 : -1) ? fraction : fraction * 0.18;
  }

  private endYearDrag(offsetX: number, velocityX: number, cancelled: boolean = false): void {
    if (!this.draggingYear) { return; }
    if (!cancelled) { this.updateYearDrag(offsetX); }
    this.draggingYear = false;
    const direction = offsetX < 0 ? 1 : -1;
    const enoughTravel = this.yearGridWidth > 0 && Math.abs(offsetX) >= this.yearGridWidth * 0.25;
    const fling = Math.abs(velocityX) >= YEAR_FLING_SPEED && velocityX * offsetX > 0;
    const step = !cancelled && this.yearGridWidth > 0 && this.canShiftYear(direction) &&
      (enoughTravel || fling) ? direction : 0;
    this.settleYear(step);
  }

  private settleYear(step: number): void {
    if (this.settlingYear || (step === 0 && this.yearOffset === 0)) { return; }
    this.settlingYear = true;
    const version = ++this.yearAnimationVersion;
    this.getUIContext().animateTo({
      duration: YEAR_SETTLE_MS, curve: Curve.EaseOut, onFinish: () => {
        if (version !== this.yearAnimationVersion) { return; }
        this.year += step;
        this.yearOffset = 0;
        this.settlingYear = false;
      }
    }, () => { this.yearOffset = -step; });
  }

  private yearPageX(step: number): string {
    return ((step + this.yearOffset) * 100).toString() + '%';
  }

  private menu(): HdsNavigationMenuItemOptions[] {
    const items: HdsNavigationMenuItemOptions[] = [];
    if (this.selectedMonth !== this.currentMonth) {
      items.push({
        content: {
          label: $r('app.string.acctdetail_24'), type: TextStyleMode.NORMAL,
          action: (): void => {
            const now = new Date();
            this.onPick(now.getFullYear(), now.getMonth());
          }
        }
      });
    }
    items.push({
      content: {
        icon: $r('sys.symbol.xmark'), type: IconStyleMode.SMALL,
        action: (): void => { this.onClose(); }
      }
    });
    return items;
  }

  @Builder
  private header() {
    Row() {
      Row({ space: 12 }) {
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.lucide_arrow_left1')).width(18).height(18).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
        }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
          .backgroundColor(Color.Transparent)
          .enabled(this.canShiftYear(-1)).opacity(this.canShiftYear(-1) ? 1 : 0.35)
          .accessibilityText($r('app.string.bill_23'))
          .onClick(() => { this.shiftYear(-1); })
        Stack() {
          ForEach([-1, 0, 1], (step: number) => {
            if (this.canShiftYear(step)) {
              Text(I18nText.yearTitle(this.year + step)).width('100%').fontSize('14fp').fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.xq_font_primary')).textAlign(TextAlign.Center)
                .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
                .accessibilityLevel(step === 0 ? 'auto' : 'no')
                .translate({ x: this.yearPageX(step) })
            }
          }, (step: number) => step.toString())
        }.width(92).height(40).clip(true).flexShrink(1)
        Button({ type: ButtonType.Normal }) {
          Image($r('app.media.lucide_arrow_right1')).width(18).height(18).draggable(false)
            .fillColor($r('app.color.xq_icon_secondary'))
        }.width(40).height(40).padding(0).borderRadius(10).flexShrink(0)
          .backgroundColor(Color.Transparent)
          .enabled(this.canShiftYear(1)).opacity(this.canShiftYear(1) ? 1 : 0.35)
          .accessibilityText($r('app.string.bill_24'))
          .onClick(() => { this.shiftYear(1); })
      }.constraintSize({ maxWidth: 320 }).alignItems(VerticalAlign.Center)
    }.width('100%').height(40).justifyContent(FlexAlign.Center)
  }

  @Builder
  private grid(step: number) {
    Column({ space: 4 }) {
      ForEach([0, 1, 2, 3], (rowIndex: number) => {
        Row() {
          ForEach([0, 1, 2], (colIndex: number) => {
            Text(this.label(rowIndex * 3 + colIndex)).fontSize('14fp').layoutWeight(1)
              .textAlign(TextAlign.Center).height(40).borderRadius(12)
              .backgroundColor(this.selected(this.year + step, rowIndex * 3 + colIndex) ?
                $r('app.color.xq_brand') : Color.Transparent)
              .fontColor(this.selected(this.year + step, rowIndex * 3 + colIndex) ?
                $r('app.color.xq_font_on_primary') :
                ledgerMonthSelectable(this.year + step, rowIndex * 3 + colIndex) ?
                  $r('app.color.xq_font_primary') : $r('app.color.xq_font_tertiary'))
              .enabled(ledgerMonthSelectable(this.year + step, rowIndex * 3 + colIndex))
              .onClick(() => {
                if (step === 0 && !this.draggingYear && !this.settlingYear) {
                  this.onPick(this.year, rowIndex * 3 + colIndex);
                }
              })
          }, (colIndex: number) => '' + colIndex)
        }.width('100%').height(44)
      }, (rowIndex: number) => '' + rowIndex)
    }.width('100%')
      .accessibilityLevel(step === 0 ? 'auto' : 'no-hide-descendants')
      .translate({ x: this.yearPageX(step) })
  }

  @Builder
  private yearGrid() {
    Stack() {
      ForEach([-1, 0, 1], (step: number) => {
        if (this.canShiftYear(step)) { this.grid(step) }
      }, (step: number) => step.toString())
    }.width('100%').clip(true)
      .onAreaChange((_oldArea: Area, area: Area) => { this.yearGridWidth = Number(area.width); })
      .gesture(PanGesture({ direction: PanDirection.Horizontal, distance: 12 })
        .onActionStart(() => {
          if (!this.settlingYear && this.yearGridWidth > 0) { this.draggingYear = true; }
        })
        .onActionUpdate((event: GestureEvent) => { this.updateYearDrag(event.offsetX); })
        .onActionEnd((event: GestureEvent) => { this.endYearDrag(event.offsetX, event.velocityX); })
        .onActionCancel(() => { this.endYearDrag(0, 0, true); }))
  }

  build() {
    HdsNavigation() {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          this.header()
          this.yearGrid()
        }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: this.bottomInset }).alignItems(HorizontalAlign.Start)
      }.width('100%').height('100%').align(Alignment.Top).scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true }).clip(false)
    }.width('100%').height('100%').titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        // Sheet 浮层自身已避开状态栏，标题栏再避让窗口布局安全区会重复下移。
        avoidLayoutSafeArea: false,
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.idx_138') },
          menu: {
            value: this.menu()
          },
          divider: { showType: DividerShowType.OFF }
        },
        style: {
          originalStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          scrollEffectStyle: { contentStyle: { titleStyle: { mainTitleColor: $r('app.color.xq_font_primary') }, menuStyle: { iconColor: $r('app.color.xq_icon_primary'), textColor: $r('app.color.xq_font_emphasize') } } },
          systemMaterialEffect: { materialType: ImmersiveUtil.materialType(), materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE },
          scrollEffectOpts: { enableScrollEffect: true, scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR }
        }
      })
      .bindToScrollable([this.scroller])
      .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
      .onSizeChange(() => { this.measureBottomInset(); })
  }
}
