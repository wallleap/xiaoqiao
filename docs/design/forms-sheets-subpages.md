# 表单、Sheet 与子页面开发规范

2026-11-21。本文整理用户已确认的开发约定，适用于后续新增页面及本轮明确要求修改的页面。历史 Figma 稿和阶段开发记录存在差异时，以本文及用户后续明确要求为准。本次只落文档，不表示所有旧页面已经迁移或真机验收。

## 页面与 Sheet 的选择

| 场景 | 默认承载方式 |
| --- | --- |
| 独立管理、可持续浏览、多字段编辑、需要完整滚动空间 | HDS 子页面，如账本管理、汇率转换 |
| 当前任务内的选择、筛选、简短编辑 | Sheet，如选账本、选币种、手动汇率 |
| 删除等不可逆动作 | 确认对话框，明确对象、范围、后果 |
| 完成或失败的即时反馈 | 消息提示，不替代字段错误或页面错误 |

同一任务内的 Sheet 可以有内部层级；从父页直接打开编辑时不显示无意义的“返回”。已有明确承载方式的功能沿用用户决定，不为套用默认规则擅自改成另一种方式。

## 表单项的共同规则

- 标签独立显示，输入值／占位内容位于有边界的字段区域。占位文字不替代标签。标明选填、单位及必要格式，帮助文字放字段下方。
- 可输入项使用可辨识背景、浅色 1 vp 描边、12 vp 圆角；焦点描边及光标使用品牌色。不得用全透明无边框文字冒充输入框。
- 可选择项沿用同样的字段容器，右侧放 Lucide 下拉／向右箭头，整个有效行可点击。只读项无箭头、无点击反馈，用专用背景和更弱的描边，并给出锁定原因；不要仅降低整个容器透明度导致内容不可读。
- 临时禁用与业务只读语义分开：提交中防止重复操作；永久锁定的字段能看清值和锁定原因。禁用后拦截输入和选择事件，不能只改颜色。
- 默认字段最小高度 48 vp、水平内边距 14 vp；汇率等突出数字可用 56 vp；多行或大字号允许增高，不裁切文字。标签与字段间距 8 vp，同组字段间距默认 16 vp，组间 24 vp；辅助／错误信息距字段 8 vp。
- 错误贴近对应字段显示，保留已填内容；成功完成后结束忙碌态。首次无值显示“计算中…”，刷新保留旧值并显示“更新中”，失败显示原因，完成自动替换。
- 金额复用 MoneyAmountField 和自定义数字键盘；汇率复用 ExchangeRateField，不能按货币金额强制两位小数。MoneyAmountField 自身为透明输入核心，调用者应提供可辨识的字段容器；不要全局改核心破坏既有金额卡片。
- 字体使用现有 fp 规范，尺寸使用 vp；资源使用 AARRGGBB。背景透明度只作用于背景层，文字、旗帜、图标保持可读。
- 表单字段的标签、值、占位文字统一 14 fp；搜索框同为 14 fp、高 44 vp；金额（MoneyAmountField）和汇率（ExchangeRateField）沿用各自专用字号。记一笔主卡片内字段沿用同一字号体系。
- 输入框、文本域及搜索框的占位文字与输入值共用字号、字体、字重和字形。使用 `placeholderFont` 对齐已设置的输入样式，自定义金额字体从字段配置传递给两者。占位颜色使用对应主题的次级文本色。
- 独立显示在金额输入框前的货币符号沿用系统字体，与 DIN 数字在同一行居中，再按字号差轻微下移，最多 4 fp。记一笔和带前缀的金额字段共用 `AmountInputSymbol`，校验提示排在输入行下方。
- 多选行采用一个切换入口；右侧“编辑”独立命中。复选图标只呈现状态，避免父子同时处理造成一次点击切换两次。选中不靠长按，不依赖无效的 ClickEvent.stopPropagation。延迟保存回写不可取消用户之后的选择。

## 按钮样式（含空态、错误态和重试）

页面、Sheet、空态、错误态及加载失败后的按钮都按同一套角色设置；不能只写 Button('文字') 和字号，任由系统默认蓝色进入品牌页面。优先使用项目内匹配的既有组件，新增按钮显式指定类型、字体、文字色和背景色。

| 角色 | 文字／背景 | 形态与尺寸 |
| --- | --- | --- |
| 保存、完成、确认、刷新／重试等当前主要操作 | xq_font_on_primary ／ xq_brand | Capsule，14 fp、Medium；短操作默认最小高 40 vp，整行表单操作沿现有 44／48 vp，按场景统一 |
| 取消、返回、普通次要操作 | xq_font_primary 或 xq_font_secondary ／ 当前层级适用的主题次级表面色 | Capsule，与同组主操作协调，不使用原生默认蓝底 |
| 右侧管理、地图选点等文字操作 | xq_font_emphasize ／ Transparent | 本页既定 12 fp、Medium、高 28 vp，不额外画主按钮底色 |
| 删除等危险操作 | xq_warning ／ 主题次级表面色或 Transparent | 不用普通主操作橙色代替危险语义；确认框显式指定取消与删除文字色 |

- xq_brand 与 xq_font_emphasize 是不同角色，不能把强调文字色拿来当所有按钮底色。浅深色均使用已有主题资源，不硬编码蓝色或强制所有背景纯白。
- 错误说明使用 xq_warning；其下“刷新分类”等恢复操作是主操作按钮，使用品牌色与主按钮文字色，不能随系统强调色变蓝。
- 背景为品牌色时使用 xq_font_on_primary；透明／浅底文字操作使用对应文字色，保持文字和底色反差。不对整个按钮随意设置 opacity 来代替禁用态。
- 忙碌时禁止重复触发；disabled、loading、success 和 error 均有明确结束路径。默认保留正常点击反馈，只有已确认的长按冲突场景才局部关闭。
- 单独图标按钮提供语义名称；扩大点击热区时不要求图标本身同比放大。长文和大字号允许增高，避免把文字裁在固定行高中。
- 新增或修改按钮时检查正常、空、错、忙碌和浅深色分支；列表正常态统一不代表错误态已统一。主机检查只证明属性和逻辑，不能代替真机视觉验收。

## 提示文案与标点

- 提示类文字（卡片说明、页脚脚注、空态/错误态辅助说明、确认弹窗正文、恢复引导等辅助性文案）不使用句号：中文（简体/繁体）文案中不出现“。”，多句内容合并为逗号衔接的单一流水句，句末不落句号。
- 英、日、韩文按同一风格处理：句末不落尾点；语言自身的语法标点（如英文句中句号、日文顿号）保留自然写法，不机械照搬中文规则。
- 按钮、标题、状态短语等本来就不是完整句子的文案不涉及此规则；错误码、路径等引用内容保持原样。
- 该规则自华为云空间同步与备份页面起实施（2026-12，用户明确要求）；既有其它页面的提示文案未按此规则回改，新增或改动文案时按本规则书写。

## 普通页面中的表单

- 页面使用 xq_app_surface_page；普通卡片使用不透明 xq_app_surface_card，不沿用 Sheet 的半透明整块面板。
- 手机页面内容左右 16 vp，卡片圆角 16 vp、内部默认 16 vp；避免外层卡片、内层表单反复叠加边距。
- 分组卡片中的紧凑选择行可由卡片、分割线、当前值和箭头共同表达点击区域，不必逐行再套输入框；商户／地址／备注等直接输入项仍用独立浅底描边和焦点态。历史记账币种隐藏箭头，显示“只读”和锁定原因。
- 页面中的字段背景使用现有适用的不透明表面色，保留浅描边和明确焦点。不能为了复用汇率 Sheet 色而把整个页面卡片改成半透明。
- 记一笔页面卡片的外层上下 padding 统一为 12 vp，左右维持各卡片已有布局；多行信息卡只在整卡顶部／底部加一次，内部行距不叠加。分类网格保留自身左右布局和折叠高度，单行卡用最小高度容纳内容，不能新增 padding 后仍用旧固定高度挤压内容。
- 视觉留白必须同时检查内容行高度：记一笔币种、用途、手续费预算、预算／资产等单行卡片统一最小 56 vp（上下各 12 vp，内部内容行 32 vp），内容垂直居中；预付款／待报销等多行开关卡片的每行也采用最小 32 vp。不能仅写相同 padding 却让不同控件撑出不同视觉高度。大字号允许自然增高。整页卡片的首行标签／区块标题统一最小 32 vp 并垂直居中，包括分类、预算分类、转账账户、备注与图片附件；多行信息中的账户／时间选择行同样对齐。分类网格、输入框、多行信息及备注卡片按内容增长，不强制总高 56 vp；金额展示区保留金额所需字号和高度。
- 记一笔卡片内左侧字段／区块标签统一为 14 fp、FontWeight.Regular、xq_font_secondary，参照付款账户；字段值、金额、选中分类名称和右侧品牌色操作不套用标签样式。
- 记一笔卡片右侧橙色文字操作以“管理分类”为基准：12 fp、FontWeight.Medium、xq_font_emphasize，透明背景，按钮高 28 vp；分类管理、预算分类管理及地图选点保持一致。该规则不套用底部主操作、金额或选中项文字。
- 卡片外标题、日期及说明相对卡片边缘额外内收 8 vp；卡片宽度不缩小。详见 [布局规范](layout-tokens/README.md)。
- 大字号、窄屏及宽屏根据可用宽度布局；内容列可限宽，不能把整页强制居中成弹窗。

### 账务管理列表

多人分摊、周期记账与分期计划共用 `ManagementListStyle.ets`。列表行左右留 16 vp、上下留 8 vp，最小高度 56 vp，主文字 15 fp、辅助文字 11 fp，行内文字间距 2 vp。多行说明、到期日或操作按钮可以自然撑高列表行。卡片圆角 16 vp，分隔线与行内容对齐，卡片外说明和分组标题额外内收 8 vp，分组标题与卡片相隔 8 vp。

金额统一通过 `ManagementListAmount` 显示，沿用 DIN 字体、币种对齐和窄宽度下的字号适配。各页传入需要强调的金额颜色。空态传入各自的插画与多语言文案，加载失败使用统一的品牌色胶囊重试按钮。

## Sheet 中的表单

- **标题栏**统一使用 `HdsNavigation`，标题模式设为 `HdsNavigationTitleMode.MODAL`。标题、菜单和关闭入口通过 `titleBar` 配置。关闭使用 `menu` 中的 `sys.symbol.xmark`（`IconStyleMode.SMALL`），`bindSheet` 设置 `showClose: false`。从父页面直接打开时以关闭作为退出入口，Sheet 内部下钻时用 `backIcon` 返回上一级并切换标题。参考 `CurrencyManagerSheet.sheetTitleBarContent`。
- **顶部渐变模糊**使用 `ScrollEffectType.IMMERSIVE_GRADIENT_BLUR`，搭配 `IMMERSIVE`／`ADAPTIVE` 标题材质。可滚动的 Sheet 启用滚动效果，通过 `bindToScrollable` 绑定实际滚动容器的 `Scroller`。滚动容器使用 `clip(false)`，`List` 和 `Grid` 同时显示适量缓存项，让内容滚入标题栏背后的模糊区。多分支 Sheet 可一并绑定各分支的 `Scroller`。固定尺寸的附件预览用 `enableScrollEffect: false` 直接启用渐变模糊。
- **搜索栏**放在 `titleBar` 的 `content`（`TitleBarContentOptions`）中的 `bottomBuilder`，设置 `height: 60` 和 `BottomBuilderShowType.DIRECTLY_SHOW`，使搜索栏固定显示。容器左右内边距 16 vp，上下 8 vp。搜索框使用 12 vp 圆角，支持的设备使用原生沉浸光感材质，兼容场景回退到半透明底色和 1 vp 浅描边。按模式出现的搜索栏在对应的标题栏内容配置中挂载。
- **滚动内容**沿垂直滚动轴的起点对齐，从标题栏下方顶部开始排列。内容不足一屏时，剩余空间留在底部。`Scroll` 使用 `Alignment.Top`，需要同时靠左时用 `Alignment.TopStart`，`List` 和 `Grid` 的首项保持从顶部排列。短表单按内容选择合适的 Sheet 高度，并保留滚动以适应键盘弹出后的可用空间。
- 内容区左右内边距为 16 vp，标题栏安全区下方留 12 vp。表单面板内部再留 12 vp，字段距 Sheet 左右边缘通常为 28 vp。底部按手势区规范处理。
- 标题栏右侧动作统一收进 menu，不再在标题栏下方手画 Row{Blank + 文字按钮}。图标动作（新增、管理等）用图标项；纯文字动作（全选／反选等）用文字项：content.type 取 TextStyleMode.NORMAL、icon 传文字资源，menuStyle 用 textColor 着色，普通显示不加沉浸光感底。文字项排在 xmark 左侧，连同 xmark 不超过 menu maxCount（默认 3）。参考 LedgerExportPage.bookSheet。
- 图标动作需要圆形沉浸光感底时，menuStyle.backgroundColor 取 ImmersiveUtil.iconBackground()；仅文字项与纯关闭图标的 Sheet 不加。参考 ExpenseEditor.optionSheet。
- 系统 Sheet 提供外层形态。项目当前 Sheet 顶部两个圆角为 32 vp，底部贴屏为 0。标题栏安全区和关闭入口由 HDS 标题栏统一处理。
- 外层优先使用系统沉浸材质（THICK、applyShadow: true），先准备材质再打开。仅在支持的 API／设备动态加载，不支持时使用主题表面色回退。默认保留系统交互弹性，不把现有 ExchangeSheetMaterial 的历史 interactive: false 写法作为新 Sheet 模板。
- Sheet 默认保留系统弹性及正常点击反馈，不统一禁用 interactive 或 stateEffect。仅存在长按操作且确认与形变／手势冲突时，才在对应面板或操作区域局部关闭，记录原因。面板形变、拖拽高度与列表边缘回弹是独立行为：列表／Scroll 保留 EdgeEffect.Spring；detents 与 dragBar 按业务高度和拖拽需求决定，不为了取消弹性而一律锁死。
- 底部手势区：Sheet 根内容向底部系统安全区延伸，背景连续覆盖手势条区域；移除根容器固定 bottom padding。底部留白（含固定底部操作条的内边距、Sheet 内按钮 margin、滚动列表末尾留白）统一为 0 固定间距，只保留系统手势区实际高度（px 转 vp），不再叠加 16 vp 等任何固定值：底部操作条用 `padding({ bottom: inset })`，滚动列表末尾留白用 `List.contentEndOffset(inset)`，与记一笔浮动按钮的做法一致（按钮底边即手势条顶边）。每次打开读取当前窗口 TYPE_NAVIGATION_INDICATOR，读取失败回退为 0；不要叠加原来的固定底部 padding。列表保留弹性，最后一项须能滚到手势条上方。非 List 的滚动容器采用等价末尾留白，不能直接套用 List API；旋转／窗口变化时重新读取，避免使用旧尺寸。参考 ExpenseEditor.currencyPicker／measureCurrencyBottomInset；该做法已由用户查看设备效果确认，推广到其它 Sheet 时仍检查各自键盘与安全区。子页面与子页固定底部按钮组同样适用：忽略底部布局安全区（避免 inset 双重计入），底条只留系统手势区高度。
- 键盘使用既有避让机制（当前汇率 Sheet 为 TRANSLATE_AND_RESIZE），保证正在输入的字段和操作能滚动到可见范围。
- 普通表单字段使用半透明背景和浅描边。外层面板与字段背景分层，透明度只应用于背景层。

以下为当前已实现的 Sheet 色资源，供复用；新增通用 Token 属于另行确认的实现工作，本规范不新增资源配置。

| 语义／资源 | 浅色 | 深色 |
| --- | --- | --- |
| 表单面板 xq_exchange_form_panel_background | #B3FFFFFF | #B3202224 |
| 可编辑字段 xq_exchange_form_field_background | #99F1F3F5 | #992E3033 |
| 普通描边 xq_exchange_form_border | #14000000 | #24FFFFFF |
| 只读字段 xq_exchange_form_readonly_background | #B3E5E7EB | #B3232528 |
| 只读描边 xq_exchange_form_readonly_border | #0A000000 | #10FFFFFF |

## HDS 子页面的固定做法

1. 新建子页面先复制现有匹配的导航结构：分类管理 CategoryManagementPage，或 Index.bookManagementPage／ExchangeRatesPage；不是只复制截图外观。
2. 使用 HdsNavigation、Stack 模式和 MINI 标题。返回、标题、菜单走 titleBar；不手画一条固定高度标题去模拟 HDS。originalStyle 和 scrollEffectStyle 均指定适配主题的标题／图标色，divider 关闭。
3. 标题材质采用 IMMERSIVE + ADAPTIVE，滚动效果为 IMMERSIVE_GRADIENT_BLUR、enableScrollEffect: true；bindToScrollable 绑定**实际可滚动内容的同一个 Scroller**。不能只写枚举而不绑定，也不能用线性渐变假装背景模糊。
4. 沿用参考页面安全区配对：标题 enableComponentSafeArea，根视图处理顶部系统布局安全区和上下系统安全区。检查内容不会顶进状态栏，也不重复加状态栏高度或制造巨大顶部空白；不要盲目照搬固定坐标。
5. 标题栏不要随意覆盖 backgroundColor、mask 或 blurRadius，避免盖住沉浸渐变模糊。页面自身仍使用不透明页面背景，内容卡片使用实色。
6. 系统返回与左上角返回调用同一业务处理：编辑 → 列表 → 来源页；忙碌态保护、草稿保留、键盘和 Sheet 层级需同时考虑。当前项目不少子页由 Index 状态显示，并非独立路由，必须同步接入 Index.onBackPress，不能只画一个返回箭头。
7. HdsSnackBar 显示时接 pressBackCallback，关闭提示后转交当前页面返回逻辑；根页面只关闭提示，不能由提示直接退出应用。参考 Index.notify。图标区是组件固定结构，不传图标会留下空白；存在底部页签时，keyboardDownAvoidHeight 应覆盖页签高度、页签底部间距和规范要求的 16 vp 间距。
8. 新增子页面不新增底部主 Tab；是否显示底部操作区沿现有匹配页面规则。主要操作可固定，滚动区必须留足操作区、导航和键盘空间。固定底部按钮组的外层容器保持透明，按钮本身按主次角色使用各自的主题背景色。

## ArkTS 类型错误备忘

| 已遇到的错误 | 写法与检查 |
| --- | --- |
| 项目兼容 API 24，构建对 API 26 的 `systemMaterial`、沉浸材质或原生取色器报兼容性警告。 | Sheet、菜单和分段按钮用 [MaterialOptions.ets](../../entry/src/main/ets/presentation/materials/MaterialOptions.ets) 给已有选项按需添加材质。直接在 ArkUI 声明中使用 API 26 属性时，把调用放在 `if (deviceInfo.apiAvailable('26.0.0'))` 的分支内，并保留低版本样式。编译器需要在调用处识别版本判断，封装成布尔方法时只提供运行时保护。 |
| 分摊详情把 `ExpenseShareSettlementView.direction` 传给参数为 `ShareSettlementDirection` 的颜色方法，报 `string is not assignable to ShareSettlementDirection`。 | 先追到调用方字段的声明。只负责显示、且有明确兜底的颜色方法可接收实际的 `string` 并作比较，写入命令继续使用领域联合类型。调用确实只接受枚举成员时，先逐项判断并缩小类型，避免用 `as` 强行通过。 |
| 分摊入口给 `accessibilityText()` 传了 `string \| Resource`，报 `No overload matches this call`。 | 按本地 SDK 声明检查重载。条件表达式的各分支统一为一种参数类型，例如通过 `I18nText.get()` 把多语言资源解析为 `string`。显示文案和读屏文案一致时共用一个返回 `string` 的方法。做字符串拼接前也先取出资源文字，避免出现 `[object Object]`。 |

处理 `10505001` 时先读报错行和具体类型，再检查调用方字段的声明以及 SDK 的参数类型。改动新增的函数参数、组件属性或重载调用时，用项目相同的类型签名进行针对性检查。`transpileModule` 只转换语法，主机行为测试也无法覆盖 ArkTS 编译器的全部规则。需要确认 HAP 编译时，按项目授权约定运行原生构建，并以 `CompileArkTS` 的结果为准。

## 实现参照与验收边界

- 表单及 Sheet：CurrencyManagerSheet（含 Sheet 内下钻 backIcon 范例）、ExchangeRateField、ExchangeRatesPage.baseSheetOptions、presentation/exchange/ExchangeSheetMaterial、Index.bookSheet（HdsNavigation MODAL 模板）。
- 子页导航：CategoryManagementPage、Index.bookManagementPage；系统返回／提示：Index.onBackPress、Index.notify。
- 新页面或明确要求的改版按本规范直接实现，无需每页再次询问“是否用 HDS／是否加模糊／是否做只读态”。未授权的数据结构、公共接口、依赖、权限或配置修改仍遵守根目录 AGENTS.md 的确认要求。
- 改动后按范围执行项目现有验证。检查浅深色、字段焦点／只读／错误、键盘、列表滚动、打开关闭、标题／系统返回及异步完成；未运行设备时明确写“未进行真机视觉与交互验收”，不能用字符串检查宣称原生交互已验证。
- 不为推广规范批量重做无关页面；发现旧页面不一致先记录，待用户明确要求改动。
