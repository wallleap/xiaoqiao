# HarmonyOS 沉浸光感 Sheet 移植指南

适用于采用 Stage 模型的 ArkUI 工程。目标项目需要使用包含 API 26 材质接口的 SDK 编译，并能使用 `@kit.UIDesignKit`。示例沿用小巧记账当前的兼容策略，支持的设备启用 Sheet 光感，其他设备使用主题表面色。

- [华为半模态沉浸光感指南](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/arkts-immersive-light-sense-component-adaptation/)
- [华为系统材质 API](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-references/arkts-apis-uimaterial/)
- [华为 HdsNavigation](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ui-design-hdsnavigation/)
- [小巧记账表单、Sheet 与子页面规范](forms-sheets-subpages.md)

## 结构和尺寸

| 层级 | 实现 |
| --- | --- |
| 面板外壳 | 原生 `bindSheet`，在 `SheetOptions.systemMaterial` 显式设置沉浸材质 |
| 标题与关闭按钮 | `HdsNavigationTitleMode.MODAL`，由标题栏菜单提供关闭按钮，Sheet 设置 `showClose: false` |
| 标题滚动效果 | `IMMERSIVE_GRADIENT_BLUR`，标题栏和内容滚动区共用同一个 `Scroller` |
| 内容边距 | 左右 16 vp，标题栏下方 12 vp，卡片内部 12 vp，卡片外说明额外内收 8 vp |
| 底部确认区 | 放在滚动区外，留出 16 vp 加实际手势区高度 |
| 纯选择列表 | 在 `List` 上设置 `contentEndOffset(16 + inset)`，列表末尾可滚到手势条上方 |

## 1. 新建材质模块

在示例页面同目录新建 `SheetMaterial.ets`。页面在 API 26 的分支中动态导入此文件。

```ts
import { uiMaterial } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';

export function createSheetMaterial(): SystemUiMaterial | undefined {
  if (deviceInfo.apiAvailable('26.0.0')) {
    if (uiMaterial.isImmersiveMaterialSupported()) {
      return new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.THICK,
        applyShadow: true,
        interactive: true
      });
    }
  }
  return undefined;
}
```

已有多处 Sheet 的项目可以在页面宿主提前准备材质，再向子组件传递。设置了 `systemMaterial` 的分支只交给系统材质处理外壳，`backgroundColor` 留给回退分支。应用级光感开关开启后，仍需给 `bindSheet` 显式设置材质。

## 2. 新建示例页面

把下面的 `SheetDemo.ets` 加到目标工程的页面配置。示例里的确认按钮只关闭面板。接入业务时，将它替换为表单校验和保存操作。

```ts
import { common } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { deviceInfo } from '@kit.BasicServicesKit';
import { HdsNavigation, HdsNavigationTitleMode, DividerShowType,
  IconStyleMode, ScrollEffectType, hdsMaterial } from '@kit.UIDesignKit';

@Entry
@Component
struct SheetDemo {
  @State private showSheet: boolean = false;
  @State private bottomInset: number = 0;
  @State private note: string = '';
  private active: boolean = false;
  private opening: boolean = false;
  private openRequest: number = 0;
  private insetRequest: number = 0;
  private sheetMaterial: SystemUiMaterial | undefined = undefined;
  private readonly scroller: Scroller = new Scroller();
  private readonly noteController: TextInputController = new TextInputController();

  aboutToAppear(): void {
    this.active = true;
  }

  aboutToDisappear(): void {
    this.active = false;
    this.openRequest++;
    this.insetRequest++;
    this.opening = false;
    this.showSheet = false;
  }

  private async openSheet(): Promise<void> {
    if (!this.active || this.showSheet || this.opening) { return; }
    this.opening = true;
    const request = ++this.openRequest;
    try {
      if (deviceInfo.apiAvailable('26.0.0')) {
        if (this.sheetMaterial === undefined) {
          const factory = await import('./SheetMaterial');
          this.sheetMaterial = factory.createSheetMaterial();
        }
      }
    } catch (error) {
      console.error('Sheet material initialization failed: ' + String(error));
    } finally {
      if (request === this.openRequest && this.active) {
        this.bottomInset = 0;
        this.insetRequest++;
        this.showSheet = true;
        this.opening = false;
      }
    }
  }

  private closeSheet(): void {
    this.noteController.stopEditing();
    this.insetRequest++;
    this.showSheet = false;
  }

  private async measureBottomInset(): Promise<void> {
    if (!this.showSheet) { return; }
    const request = ++this.insetRequest;
    let inset = 0;
    try {
      const ui = this.getUIContext();
      const host = ui.getHostContext() as common.UIAbilityContext;
      const mainWindow = await window.getLastWindow(host);
      const area = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      inset = Math.max(0, ui.px2vp(area.bottomRect.height));
    } catch (error) {
      console.error('Sheet navigation inset unavailable: ' + String(error));
    }
    if (this.showSheet && request === this.insetRequest) {
      this.bottomInset = inset;
    }
  }

  private sheetOptions(): SheetOptions {
    const options: SheetOptions = {
      height: '75%',
      showClose: false,
      keyboardAvoidMode: SheetKeyboardAvoidMode.RESIZE_ONLY,
      onAppear: () => { this.measureBottomInset(); },
      shouldDismiss: (action: SheetDismiss) => {
        this.noteController.stopEditing();
        action.dismiss();
      }
    };
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (this.sheetMaterial !== undefined) {
        options.systemMaterial = this.sheetMaterial;
        return options;
      }
    }
    options.backgroundColor = $r('app.color.sheet_surface');
    return options;
  }

  @Builder
  private sheetBody() {
    HdsNavigation() {
      Column() {
        Scroll(this.scroller) {
          Column({ space: 8 }) {
            Text($r('app.string.sheet_hint'))
              .fontSize('13fp').fontColor($r('app.color.sheet_text'))
              .width('100%').padding({ left: 8, right: 8 })
            Column() {
              TextInput({
                text: this.note,
                placeholder: $r('app.string.sheet_note'),
                controller: this.noteController
              })
                .width('100%').height(48).fontSize('14fp')
                .placeholderFont({ size: '14fp' }).borderRadius(12)
                .fontColor($r('app.color.sheet_text'))
                .backgroundColor($r('app.color.sheet_field'))
                .onChange((value: string) => { this.note = value; })
            }.width('100%').padding(12).borderRadius(16)
              .backgroundColor($r('app.color.sheet_panel'))
              .border({ width: 1, color: $r('app.color.sheet_border') })
          }.width('100%').padding({ bottom: 16 })
        }.layoutWeight(1).width('100%').align(Alignment.Top).clip(false)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

        Button($r('app.string.sheet_confirm'), { type: ButtonType.Capsule })
          .width('100%').height(48).fontSize('16fp').fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.sheet_brand')).fontColor($r('app.color.sheet_on_brand'))
          .margin({ top: 12, bottom: 16 + this.bottomInset })
          .onClick(() => { this.closeSheet(); })
      }.width('100%').height('100%').padding({ left: 16, right: 16, top: 12 })
        .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.BOTTOM])
        .onAreaChange((previous: Area, current: Area) => {
          if (previous.width !== current.width || previous.height !== current.height) {
            this.measureBottomInset();
          }
        })
    }.width('100%').height('100%')
      .titleMode(HdsNavigationTitleMode.MODAL)
      .titleBar({
        enableComponentSafeArea: true,
        content: {
          title: { mainTitle: $r('app.string.sheet_title') },
          divider: { showType: DividerShowType.OFF },
          menu: {
            value: [{
              content: {
                icon: $r('sys.symbol.xmark'),
                type: IconStyleMode.SMALL,
                action: (): void => { this.closeSheet(); }
              }
            }]
          }
        },
        style: {
          systemMaterialEffect: {
            materialType: this.sheetMaterial === undefined ?
              hdsMaterial.MaterialType.NONE : hdsMaterial.MaterialType.IMMERSIVE,
            materialLevel: hdsMaterial.MaterialLevel.ADAPTIVE
          },
          scrollEffectOpts: {
            enableScrollEffect: true,
            scrollEffectType: ScrollEffectType.IMMERSIVE_GRADIENT_BLUR
          }
        }
      })
      .bindToScrollable([this.scroller])
  }

  build() {
    Column() {
      Button($r('app.string.sheet_open'), { type: ButtonType.Capsule })
        .backgroundColor($r('app.color.sheet_brand')).fontColor($r('app.color.sheet_on_brand'))
        .onClick(() => { this.openSheet(); })
    }.width('100%').height('100%').justifyContent(FlexAlign.Center)
      .bindSheet($$this.showSheet, this.sheetBody(), this.sheetOptions())
  }
}
```

示例将有材质和无材质的标题栏写成两个分支。小巧记账的生产实现还通过 HDS 自己的材质能力列表选择 `IMMERSIVE` 或 `ADAPTIVE`，并分别配置滚动前后的标题色和图标色。需要复刻项目细节时，可参考 [ImmersiveUtil](../../entry/src/main/ets/utils/ImmersiveUtil.ets) 和 [报销／退款 Sheet](../../entry/src/main/ets/components/ExpenseRecoveryPanel.ets)。

## 3. 配置资源

把示例键合并到目标项目的 `entry/src/main/resources`，或者替换为已有的主题资源名。

| 字符串键 | 中文示例 |
| --- | --- |
| `sheet_open` | 打开面板 |
| `sheet_title` | 编辑备注 |
| `sheet_hint` | 备注仅用于补充说明 |
| `sheet_note` | 输入备注 |
| `sheet_confirm` | 确认 |

| 颜色键 | 浅色示例 | 深色示例 |
| --- | --- | --- |
| `sheet_surface` | `#FFFFFFFF` | `#FF202224` |
| `sheet_panel` | `#B3FFFFFF` | `#B3202224` |
| `sheet_field` | `#99F1F3F5` | `#992E3033` |
| `sheet_border` | `#14000000` | `#24FFFFFF` |
| `sheet_text` | `#FF1F2226` | `#FFF2F3F5` |
| `sheet_brand` | `#FFBD3500` | `#FFBD3500` |
| `sheet_on_brand` | `#FFFFFFFF` | `#FFFFFFFF` |

## 纯选择列表怎么改

- 用 `List({ scroller: this.scroller })` 替换示例里的表单滚动区。
- 去掉固定确认区时，把底部留白放到 `List.contentEndOffset(16 + this.bottomInset)`。有固定确认区时，由确认区负责手势区避让，列表末尾仍留普通内容间距。
- 需要固定搜索框时，放在 `titleBar.content.bottomBuilder`，设置 `BottomBuilderShowType.DIRECTLY_SHOW`。仍把真实列表控制器交给 `bindToScrollable`。
- 短选择按内容设置高度。示例的 75% 只是表单起点，项目中的长回款表单用 85%。

参考 [小巧记账币种选择 Sheet](../../entry/src/main/ets/components/ExpenseEditor.ets)。

## 移植验收

- 在支持光感的 API 26 设备上打开 Sheet，确认外壳半透，向上滚动时标题栏有渐变模糊。
- 在不支持材质的设备上打开同一面板，确认回退背景、文字对比和关闭入口正常。
- 在手势导航、其他导航模式及横竖屏下确认底部按钮可点，最后一项可完整滚到可见范围。
- 聚焦末尾输入框并打开键盘，确认字段可见。再关闭键盘并检查按钮位置和滚动范围。
- 分别用标题栏关闭、系统返回和支持的下拉手势退出。保存中的业务表单应统一处理这些退出入口及忙碌保护。
- 切换浅色和深色后检查卡片、字段、说明文字及边框。

示例根据小巧记账现有实现抽取，接入目标工程后应按目标 SDK 编译并完成上述设备验收。
