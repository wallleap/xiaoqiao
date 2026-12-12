# 我的页

底部原“设置”页签更名为“我的”，图标改为用户轮廓，HDS 标题同步为“我的”。保留 LocalBackupPage 组件名及原有管理、导入导出、本地／WebDAV／云空间备份入口，避免改变现有备份状态流程。

## 账号区域

顶部使用 64vp 圆形头像、22fp 昵称与次级说明；未登录显示默认头像、“未登录”和“点击使用华为账号登录”。未登录时点击直接调用 Account Kit 发起华为账号登录，校验返回 state 后连接账号，并请求可选的头像昵称授权；登录期间禁用重复点击并显示“正在登录…”，取消或失败以 Toast 提示，不跳转子页面。已登录时点击仍进入华为账号与云备份页。已连接后显示授权头像昵称；未取得 profile 授权时使用默认头像与“华为账号用户”，图片加载失败同样回退默认头像。

Account Kit 的 profile 授权只用于展示资料；使用 state 和 OpenID 进行账号一致性检查，取消资料授权不影响账号连接或云备份。首次原生登录后可弹出资料授权；已有连接恢复时不强制弹窗，重新登录时可再次请求头像昵称授权。账号标识、头像地址与昵称保存在本地 Preferences（huawei_account_connection），不保存授权码、令牌或客户端密钥，也不记录用户标识到日志。启动时读取缓存，但必须通过 getHuaweiIDState 校验 AUTHORIZED 才恢复已登录展示；暂时校验失败不删除缓存，明确失效或账号变更时清除。退出登录先撤销本应用华为账号授权，再清除内存及本地缓存，关闭本应用同步监听并返回我的页，不退出系统华为账号、不删除云备份。账号与云备份子页面移除顶部账号卡片，底部保留退出登录；从备份入口未登录进入时仍可使用原生登录按钮。头像缓存为 HTTPS 地址，未下载为本地图片。

## 三列汇总

- 记账天数：所有账本第一笔有效账目日期到本机今天的自然天数，包含首日，不是实际有记账的日期数量；最少显示 1 天，无账目或只有未来账目时也显示 1 天。以账目存储的本地日期和当天本地日期计算 UTC 日期差，避免夏令时导致 23／25 小时一天的偏差。
- 记账笔数：v_posted_transactions 中 expense／income／transfer 的记录总数，涵盖所有账本；已删除、未入账和未提交导入批次不计入，报销／退款到账不重复计数，转账一笔记一笔。
- 净资产：直接复用资产页 AccountOverview.netMinor，保留纳入净资产账户的既有资产／负债口径，不取当前月结余。
- 新增 LedgerWorkspace.usageSummary 只读查询和 LedgerUsageSummary（firstEntryDate、entryCount）类型，不涉及数据库结构或迁移。页面激活、账目刷新和从账号页返回时更新；汇总在首页账本加载、保存、恢复、删除及进入我的页时由父页面统一读取后传入；初次读取期间天数／笔数分别显示 1／0 并提示正在读取，失败显示明确重试入口，不再长期显示横线。
- 数字为 22fp DIN，标签为 12fp 次级文字，等宽三列。金额用两位小数与千位分隔，长金额自动缩小。

## 验证边界

已核对 Account Kit 官方授权文档及本地 SDK 返回字段，静态检查只读汇总口径、空数据、跨年／夏令时日期差、账号退出与图片失败回退，执行 git diff --check。按用户要求未运行构建、自动化测试、模拟器或真机，实际登录授权、头像加载、自然天数和大金额布局需手动确认。

官方参考：[华为账号认证与 profile 授权](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/account-api-authentication/)。


修复汇总横线：移除依赖 LocalBackupPage 激活／ready 状态触发的子页面只读查询，Index 统一加载并响应式传入汇总数据；读数失败单独记录错误并允许重试，不影响账本和账户读取。自然天数最低为 1；记账笔数无账目为 0。按用户要求未构建或运行测试，git diff --check 通过，实际数据加载待用户手动确认。


## 我的页快捷入口

个人汇总下使用白色圆角容器，四列两行，顺序为：账本管理、资产账户、分类设置、预算分类／修改预算、图表统计、账单明细、自定义标签。对应资源由用户提供的 mine-icon-*.png 原样重命名为 mine_icon_*.png（所有连字符转下划线），不改像素内容。

原图 120×120，含发光留白；采用 40vp 图片框保留约 24–28vp 主体视觉尺寸，文字 13fp，每格高度 92vp，整格可点击。图标不重新染色。导入导出、云备份、本地备份和 WebDAV 入口继续保留在后方。

账本管理调用已有账本 Sheet；将唯一 showSelection Sheet 绑定从首页导航移到公共 HdsTabs 容器，支持在“我的”页打开及返回原页面。资产账户、图表统计、账单明细分别切换到已有资产／统计／账目页签；分类、预算分类、自定义标签进入已有管理页，修改预算进入已有月预算页面，保留当前账本和周期。

静态核对八个入口的资源名和回调，git diff --check 通过；按用户要求未构建或运行界面测试，实际图标尺寸、Sheet 遮罩与返回、入口点击效果待手动确认。


## 分组 Cell 与备份子页面

八个快捷入口下方展示“账目导入”“账目导出”“备份与恢复”三行 Cell（2026-11 原“导入与导出”拆分为账目导入、账目导出两个独立页面）。使用现有 HdsListItemCard 原生 PrefixIcon、textItem.primaryText 与 SuffixArrow 槽位，系统规格图标与单行主标题采用标准 Cell 排列；每行 60vp，合并为一个 20vp 圆角卡片，分割线从标题处缩进。

“我的”页不再展开本地备份操作、WebDAV 面板、云备份按钮或恢复预览。“备份与恢复”进入 BackupRestorePage，集中保留本地导出／导入、恢复前副本、WebDAV、华为账号与云备份入口、预览确认及反馈；账户头部仍可进入账号页。云备份页关闭后返回备份子页，从子页返回我的页。备份忙碌时继续阻止返回和其它操作，校验、确认、恢复与回滚逻辑沿用原实现；离开备份页丢弃未执行的恢复预览。

本轮修改 LocalBackupPage、Index，新增 BackupRestorePage，未修改数据库和备份包格式。git diff --check 通过；按用户要求未构建或运行界面测试，需手动确认两条 Cell 点击、子页返回、WebDAV 预览及恢复流程。


Cell 布局反馈修复：原 PrefixCustomBuilder 同时放置图标与标题、且未提供 textItem，导致原生文本区布局不匹配。改为 PrefixIcon 只负责图标，textItem.primaryText 提供完整标题并明确左对齐，SuffixArrow 提供右箭头；删除两个自定义区域 Builder，保留行高、分组圆角和点击行为。核对本地 SDK 选项声明，git diff --check 通过；未构建或设备复验。


Cell 第二次布局修正：用户截图显示使用原生槽位后标题仍未显示，继续排查内部宽度与通用属性冲突。按[HdsListItemCard 官方属性说明](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/ui-design-hdslistitemcard/)，移除组件外层 width／enabled／onClick，统一通过 cardWidth／enable／onClick 选项设置。cardWidth 不再传百分比，改为分组容器 onAreaChange 实测 vp 宽度，取得有效宽度后才创建卡片，保留首帧高度占位；原生标题、图标和箭头配置不变。git diff --check 通过，实际布局仍待用户设备确认，未执行构建或界面测试。


我的页尺寸收紧：按用户要求仅调整大小。头像直径 64→56vp（占位图标 32→28vp），昵称和汇总数字 22→20fp；快捷图标框 40→36vp，标签 13→12fp，每格高 92→76vp；Cell 行高 60→52vp，图标用 SMALL_ICON，主标题 TextModifier 设置 14fp，首帧占位同步为两行共 104vp。原布局、间距、颜色、字重和交互保持不变。SDK 注释对 TextModifier 支持范围有限定，实际 Cell 标题字号是否生效需设备确认；本轮未构建或界面测试，git diff --check 通过。


Cell 最终改为自定义实现：按用户要求移除我的页两行 Cell 的 HdsListItemCard、原生前后槽位、TextModifier 和实测宽度状态。使用 Button 包裹 Row，整行 52vp，左右内边距 16vp；图标 20vp，标题 14fp 常规字重并占据剩余宽度，右箭头 16vp，元素间距 12vp，垂直居中。两行共用原 20vp 圆角卡片，分割线从标题起点 48vp 缩进。保留点击反馈、禁用状态、无障碍名称与跳转；头像和快捷网格不变。git diff --check 通过，按用户要求未构建或运行界面测试。此节替代上文 HDS Cell 方案。

数据与支持两组入口共用内缩反馈。列表行仍是整行可点的 52vp Button，原生反馈的四周由 4vp 的主题卡片色遮住，留下内缩的圆角灰底。遮边只参与绘制，边缘仍可点击。

设置页的「深色模式」「收支转账颜色」「应用语言」沿用相同的内缩按压反馈。深色模式和应用语言的弹出菜单继续使用原生菜单项反馈。此后「周起始日」、存储分区三行与附件云存储页的「存储位置」「自定义 S3 配置」也已对齐同一套内缩反馈；新增整行可点的卡片行默认沿用 cellFeedbackEdge 结构，不再裸用按压反馈顶到卡片边的写法。


## 头像与汇总卡片背景

头像、登录占位／昵称及三项汇总合成一张圆角卡片，内边距 20vp、圆角 20vp，沿用已有头像和文字尺寸。普通版及未登录使用银灰至深灰渐变，付费版使用金棕至深色渐变，两者有低对比扇形细线纹理；只参考用户提供图片的背景风格，不包含其中的文字、商标、服务图标或钻石装饰。

新增手写矢量资源 my_profile_standard_bg.svg、my_profile_paid_bg.svg，以背景图片 Cover 填充，卡片统一使用浅色正文与次级说明，适配浅／深页面背景。LocalBackupPage.paidEdition 为默认 false 的纯视觉预留参数；只有已连接华为账号且参数为 true 时显示金色卡片。未登录始终使用普通背景，无购买入口、不校验真实会员资格、不改变数据与功能权限，后续由支付／权益模块提供状态。

git diff --check 通过并静态核对两张 SVG 结构；按用户要求未构建或设备测试，实际背景比例、纹理、头像与文字可读性仍需手动确认。

退出登录授权规则：用户已选择退出时撤销授权。HuaweiCloudPage 调用 Account Kit createCancelAuthorizationRequest，使用随机 state 校验响应；成功后清除本地缓存与内存连接、关闭同步监听并返回。撤销失败时提示重试，不提前清除本地连接；下次登录由华为系统重新请求授权。不退出设备系统账号，不删除账本或备份。未运行实际撤销授权或设备验证。

“我的”页新增“预付款与核销”入口，位于导入导出上方；口径、V8 升级与操作说明见 [预付款与核销](prepaid.md)。

预付款主要从“记一笔 → 支出”的“预付款／待核销”开关直接录入；我的页入口用于后续核销、退款与项目管理，首页资产记录可直接进入项目，见 [预付款说明](prepaid.md)。

预付款管理入口已从“我的”页移至账目页概览卡片下方。按当前账本全部预付款项目计数（含已结清、不受月份筛选影响）；项目数为零时隐藏。入口展示总笔数，并在有余额的项目存在时显示待核销数量，点击打开项目管理。首次创建仍在支出记一笔开启预付款。

“账单明细”快捷入口打开独立 BillDetailsPage，不再切回账目 Tab。页面按月读取当前账本，支持月份切换、全部/支出/收入筛选、分类/备注/账户/标签关键词搜索，按日期分组并展示当日筛选结果合计。普通账目打开已有详情，返回保留明细页状态；预付款记录进入对应项目。


## 账单日历

账单明细顶部提供周一开始、完整五/六周的月历。首尾补齐相邻月份日期，降低透明度，仅显示公历日号；点击补位日期切换月份。当前月每日最多两行金额，收入绿色在上、支出橙色在下，不加收支文字、币种符号或千位分隔符，不显示零金额。金额按账本折算口径汇总，预付款原始流转不计收支；核销、退款报销等沿用现有账单日汇总规则。

金额先去掉末尾零，再以实际格宽和最小 9fp 字号测量；超宽使用万/亿紧凑格式并递减小数位，显示字号为 9–11fp。紧凑格式仅作概览，完整精确金额仍在下方当日汇总和账目行显示，不对存储金额进行取整。无收支显示常用节日，其他日期显示系统农历；农历初一显示月份名称。节日仅是名称，不代表法定放假或调休：首版包含固定公历节日和常用农历节日，暂无节气与年度班休数据。

系统农历使用 LocalizationKit 的 i18n.getCalendar('zh-Hans-CN', 'chinese')，读取 month/date/is_leap_month，避免闰月误标传统节日；失败时保留公历节日或空副标题，不影响查看账单。无新增依赖、权限或网络请求。

进入页面默认打开当前自然月，日期不选中，显示整月账单；左右切换月份也默认显示该月整月，不自动选中 1 日。点击日期筛选下方列表，再次点击已选日期取消选择并恢复整月列表；搜索/收支筛选只影响列表，日历始终反映当前月全部账目的日收支。数据读取失败时显示重试，不显示陈旧金额。

月历翻月为跟手滑动：网格随手指横向移动，超阈值或快甩收尾成翻页，不足则回弹；箭头与补位日期点选复用同一动画。翻页期间目标月份先显示日期与农历，金额在读取到账后出现。细节见 [账单明细闭环](bill-details-flow.md) 2026-12-11 一节。

手动验证项：周一/周日起始月份、闰年二月、六周月份和跨年补位；同日双向收支/仅收/仅支/无收支；农历初一、春节/端午/中秋及闰月；大金额和系统大字体；点击日期、再次点击取消、搜索及返回详情后的状态保留。未自动运行构建或设备验证。

账单明细页改为单个 List 统一滚动：月份、完整月历、搜索和筛选构成首个 ListItem，日期分组明细紧随其后；顶部区域不再固定挤占列表高度。HDS 标题栏继续绑定同一个 Scroller，保持返回按钮与沉浸滚动效果。

日历下方不再单独展示选中日期/整月控制行，日期范围由日历选中态表示；重复点击选中日期恢复整月，其他筛选保持。

账单明细搜索使用原生 Search，左侧搜索图标、44vp 高度与胶囊圆角，提示为“搜索备注、收支分类、账户或标签”；背景继续使用 xq_app_surface_card，保留浅深色适配。


## 共用账单搜索页

首页搜索图标与账单明细页胶囊搜索入口统一打开 LedgerSearchPage。搜索范围为当前账本全部月份，不继承来源页的月份、单日或收支筛选。不额外展示范围/已显示笔数文案，通过只读分页接口匹配分类/备注/账户/标签，不增加数据库结构、权限或网络请求。

来源页面不再内联编辑关键词；账单明细搜索入口为可点击按钮，避免先弹键盘再跳转。搜索页 Search 显示后延迟请求焦点并允许自动弹出键盘；离开时清理焦点定时器。输入实时筛选，支持清空、无结果、读取失败重试及进入账目详情或预付款项目。查看普通账目详情时保持搜索页挂载，保留关键词和结果滚动位置；返回搜索来源页面优先退出搜索而非关闭来源页。

手动验证：两个入口进入后自动聚焦、键盘避让；输入/清空/提交；详情往返；物理返回和标题栏返回；跨月份匹配准确；输入中离开不会延迟抢焦点。未运行构建或设备测试。


跨月份搜索接口 `LedgerWorkspace.searchEntries(keyword, cursor?, pageSize=50)` 返回条目、hasMore 和 nextCursor，单页上限 100。RdbLedgerSearch 在共享只读会话内合并已发布普通账目、有效回款和预付款付款/退款，按时间、ID 降序使用游标分页。不逐月读取快照，不加载全部匹配结果；读取历史分类/账户，排除未发布、软删除和已撤销记录。关键词通过参数绑定和 instr/lower 字面子串匹配，% 与 _ 不作通配符。

预付款标签存于既有 JSON 文本，先做候选匹配，再解析元数据核验，仅允许项目名称、流水备注、分类/账户/标签命中，排除 JSON 中 ID、金额等字段误匹配。按小批候选扫描填充分页，不依赖额外 JSON SQL 扩展。结果保留原币金额、回款/预付款标记；分类其他收入与转账图标沿用统一映射。

搜索输入有 250ms 防抖及请求序号，关键词改变即作废旧结果，避免后返回的旧请求覆盖新关键词；清空立即移除结果。更多结果在列表触底时自动读取，不显示“加载更多”按钮；翻页失败保留已有结果并允许重试，页销毁取消待执行计时。提交搜索立即读取首屏。手动回归补充：跨年同关键词、50 条以上翻页、相同时间记录、特殊字符、已归档分类/账户、删除及回款/预付款撤销、快速换词和翻页失败重试。

搜索页使用 HDS `titleBar.content.stackBuilder` 将 Search 放在导航栏原标题位置，移除文字标题与正文重复输入框；自定义行左侧预留 64vp 给系统返回按钮，右侧 16vp。标题区保持可见，正文只显示结果列表，输入框仍通过首次显示时请求焦点自动弹出键盘。


搜索顶部使用 HDS 标题栏 `stackBuilder` 放置 Search，`bottomBuilder` 放置 48vp 账户筛选栏。标题栏启用沉浸材质与安全区避让，Search 和筛选按钮使用现有 chip 材质，下拉 Menu 使用 menu 材质；不支持材质时沿用卡片背景回退。账户列表复用已读取的 AccountProfile，不额外触发净资产计算或网络汇率请求。

账户默认全部，可选择具体账户（含已归档账户），选中按 ID 筛选而非名称。`searchEntries` 与底层只读方法增加可选第四参数 accountId，合并查询在分页前匹配账户 ID；转账任一侧命中即可，回款匹配到账账户，预付款匹配付款/退回账户。切换账户清空游标、取消待执行搜索并重新读取第一页，保留关键词。三类查询统一追加转入账户 ID 列供过滤，原字段顺序不变。

结果卡片间距为 12vp，卡片内边距 16vp。List.onReachEnd 自动加载下一页，loading/hasMore 防重复，发生错误时停止自动重试并保留手动重试入口。手动验证补充：顶栏搜索/返回/筛选的避让及光感，账户切换下的分页、转账两侧和同名不同币种账户、触底请求防重、浅深色及键盘显示时菜单位置。


搜索页标题栏布局按华为《设置自定义区域》《标题栏动态显隐》示例整理：HdsNavigation 直接承载绑定的 List，标题栏设置 enableComponentSafeArea，由组件安全区处理标题与 bottomBuilder 的正文避让；筛选栏设置 DIRECTLY_SHOW。移除额外 avoidLayoutSafeArea 和 ignoreLayoutSafeArea/expandSafeArea 叠加配置，不通过固定标题高度占位补偿遮挡。List 使用 clip(false)、cachedCount(3, true)，使预加载内容可随滚动进入标题栏下方参与动态模糊；contentStartOffset(12) 仅保留筛选栏下方的阅读间距，不承担标题栏占位。

官方参考：[自定义区域](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ui-design-navigation-customized-area/)、[标题栏动态显隐](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ui-design-navigation-dynamic-display-and-hiding/)。此次仅核对 SDK 定义和差异格式，未构建或运行设备；顶部留白、筛选栏与首卡避让、滚动光感和键盘弹出后的布局仍待设备确认。


搜索标题控件材质：Search 与账户筛选按钮共用 searchControl 专用材质，ULTRA_THIN、不设置 materialColor，移除原 chip 材质的额外染色，以接近原生返回按钮的通透观感；保留透明背景、交互形变与光感反馈，文字和图标不降低 opacity。返回按钮继续由 HDS 原生材质管理，其内部参数没有在公开接口中提供，因此三者实际通透程度仍需设备视觉核对。其他页面 chip/action/segment/menu 配置保持原样。不支持材质时继续使用原有卡片背景。

搜索页放大镜明确使用已有 lucide_search1，清除按钮使用 lucide_x1，两端均为 18vp、次级图标色，与 14fp 输入文字和 44vp 输入框配合；账单明细搜索入口的放大镜同步为 18vp，首页独立搜索按钮仍为 22vp。只调整图标资源和尺寸，不改搜索行为。

账单明细的日期导航由标题栏 bottomBuilder 承载，高 56vp，左右内收 32vp。日期和箭头按内容宽度整体居中，最大宽度 320vp，左右按钮各与日期留 12vp 间距。日期文字为 14fp，过长时最多显示两行。日历切月和流水切周期共用 18vp 的左右直箭头，按钮透明底、点击区域 40×40vp，保留原生按压反馈；页面返回使用 HDS 圆形光感按钮。日期栏固定，日历、搜索入口、筛选与账单仍在同一个 List 整体滚动。日期分组标题上方间距 24vp、下方与卡片间距 12vp（原 16/8vp），卡片内部不变。未构建或设备验证。

账单明细标题右侧增加原生「流水 / 日历」分段控件，默认日历（索引 1），13fp 文字、148vp 宽，透明背板与主色选中态，沿用统计页材质配置。现已接入真实流水视图，范围规则见下文；视图与范围选择仅在本次页面会话保留，不持久化。左侧预留标题与返回按钮空间。

账单明细内的搜索栏完整滚出列表顶部后，标题栏最右侧改为 40vp 沉浸搜索按钮（20vp Lucide 图标），点击进入共用搜索页；滚回搜索栏时恢复「流水 / 日历」分段控件并保留其选中态。以搜索栏 onAreaChange 实测位置与 Scroller.currentOffset 比较，不硬编码五/六周日历高度。正文、筛选和加载逻辑不变；需手动核对五/六周、往返滚动和月份切换时的显隐时机。

账单明细列表有结果且加载成功时，末尾显示居中次级提示「没有更多了」（12fp，上留白 24vp、下留白 16vp）；加载中、错误和空结果时不显示，避免误报完成。

首页账目与共用搜索页同步增加「没有更多了」末尾提示，统一 12fp 次级文字与上下 24/16vp 留白。首页在当前月份/筛选有结果的正常展示分支显示；搜索页仅在有搜索结果、非加载/错误状态且 hasMore=false 时显示，不影响触底分页。空结果继续使用原有提示。

账单明细与搜索页 List 的 scrollBar 设为 BarState.Off，与首页一致；仅隐藏滚动条，保留滑动、回弹、触底分页及标题栏滚动联动。


## 流水与日历范围

账单明细默认仍为日历，且日历只支持月：完整月历、点击日期筛选、重复点击恢复整月的行为保留。切换为流水后隐藏月历，首次默认全部时间，提供「全部 / 年 / 月 / 周 / 自定义」。年/月/周初选当前自然周期，周从周一开始，左右按钮按对应周期移动；全部和自定义禁用周期移动。周、自定义标题完整显示 YYYY/MM/DD 起止日期，自定义在 Sheet 中分别选择开始、结束日期后确定，取消不改变现有范围；逆序起止按时间先后归一化，结束日包含当天。

两种视图的期间独立保留：流水范围不会改写日历月份。切换视图清除单日选择并回到列表顶部；收支筛选继续有效。流水范围、收支条件变化会清空游标重新读取，旧异步响应通过请求序号作废。搜索仍进入独立搜索页，搜索范围沿用当前账本全部月份，不继承流水范围。

新增只读 `LedgerWorkspace.flowEntries(query, cursor?)`，query 为 LedgerFlowQuery（startDate、endDateExclusive、kind），空日期边界表示不限；kind 与 LedgerKind 一致（0 全部、1 支出、2 收入）。返回 LedgerFlowPage（entries、hasMore、nextCursor、days，首屏另带 totalCount）。RdbLedgerSearch.flow 复用搜索的三类已发布记录投影，使用参数绑定、日期范围及收支条件在分页前筛选，每页 50 笔，通过额外读取第 51 笔确定 hasMore，按发生时间与 ID 降序游标翻页。不做数据库迁移、写入或历史金额修订。

每页返回涉及日期的完整日汇总：再次查询这些日期的全部匹配记录，不应用分页游标；金额逐笔 BigInt 累加为字符串，避免浮点误差和 SQL SUM 整数溢出。转账本金、预付款原始付款/退款不计日收支，转账支出手续费计支出，退款与报销到账按既有口径冲减支出；支出/收入条件同时约束流水和日汇总。分页跨同一天时合并该日条目并更新完整合计，不重复日期标题。

流水保留分类备注标题、原币金额、预付款状态与账目详情入口。笔数显示当前账本、日期范围和收支筛选下的准确总数。首屏不超过 50 笔时直接取返回数量；超过 50 笔时执行一次同条件的只读 COUNT(*)，后续页沿用首屏总数。切换条件时重新计数，等首屏返回后再显示笔数。触底自动加载，失败保留已加载内容并提供末尾重试，最后一页完成后显示「没有更多了」。首屏空结果、首屏失败、翻页失败分别处理。

日期分组的日期与当日收支汇总相对卡片边缘左右内收 8vp。筛选栏右端的笔数也向内收 8vp，复用当前语言的笔数单位。日历和流水共用这套布局。

本轮验证：git diff --check；本地导入存在性、四个相关源码的括号结构、SDK DatePickerDialog/onDateAccept/Sheet 接口及参数绑定顺序静态核对。未运行构建、自动化测试、SQL 执行或设备测试；未操作设备数据库。待手动验证：全部/跨年年/月/周、自定义含结束日与取消、范围快速切换、50 笔以上及同日跨页、收支过滤与退款/报销/转账手续费、翻页失败重试、日历往返与详情返回保留状态。

账单明细（日历/流水共用 List）开启 edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })：内容不足一屏或空结果时仍可上下拖动并回弹，不人为增加空白账目或额外分页。隐藏滚动条与既有触底加载逻辑保持。

流水范围按钮移至 HDS 标题栏 bottomBuilder，位于周期导航下方固定显示；流水 bottomBuilder 为 104vp（周期 56vp + 范围 48vp），日历仍为 56vp。通过 enableComponentSafeArea 统一预留正文空间，范围控件不再出现在滚动列表中，复用现有导航沉浸背景；搜索、收支筛选和账目继续滚动。

流水固定区域顺序调整为范围按钮在上、周期导航在下，总高度仍为 104vp。五个范围按钮接入已有 rangeMaterial（API 能力回退沿用原逻辑），未选中背景在有材质时透明，选中仍用主色强调；日历的单行月份导航不变。

流水范围选中态修正：选中按钮单独使用主色背景与 on-primary 文字，不显式套用 rangeMaterial，避免透明沉浸材质覆盖品牌选中底色。未选中按钮继续透明背景加 rangeMaterial；固定区域导航沉浸背景保留。


## 顶部浅色弥散与会员徽标

按用户决定去掉“我的”标题文字，头像、昵称与三项汇总不再用深色卡片兜底，直接铺在页面顶部的浅色弥散渐变上；会员不再用金色卡片背景区分，改为昵称右侧的小徽标。此节替代上文“头像与汇总卡片背景”的卡片方案。

页面根节点改为 Stack：底层为页面底色 xq_app_surface_page，第二层为 340vp 高的 headerBackdrop，最上层为背景透明的 HdsNavigation。Stack 与 HdsNavigation 均声明 ignoreLayoutSafeArea，Stack 另加 expandSafeArea，使渐变铺入状态栏。渐变由三层叠加：180° 线性渐变 xq_profile_header_gradient_top → mid（50%）→ bottom（86%），右上暖光 xq_profile_header_glow_warm（中心 100%/0%，半径 260），左上冷光 xq_profile_header_glow_cool（中心 0%/8%，半径 220）。渐变底部与页面底色一致，不产生硬边。Scroll.onDidScroll 读取 currentOffset 并限制在 0–340，通过 translate 让渐变随内容上移，滚出首屏后不残留顶部色带。

HdsNavigation 保留 MINI 标题栏、enableComponentSafeArea、avoidLayoutSafeArea、IMMERSIVE/ADAPTIVE 材质与 IMMERSIVE_GRADIENT_BLUR，仅把 mainTitle 置空、背景改为透明，页面底色由 Stack 提供。状态栏文字继续使用 xq_font_primary：浅色暖渐变上用深色图标，深色暖渐变上用浅色图标。

头部文字改为主题色：昵称 20fp Medium xq_font_primary，说明 12fp xq_font_secondary，右侧箭头 xq_icon_tertiary；头像 56vp，白卡底 xq_app_surface_card 加 1vp xq_app_divider_subtle 细边，占位图标 xq_icon_secondary。三项汇总之间增加 1vp × 28vp 竖分隔线建立结构，数字与标签改用 xq_font_primary／xq_font_secondary，不再使用卡片内的浅色文字。

会员徽标仅在已连接华为账号且 paidEdition 为 true 时显示，位于昵称右侧：lucide_crown1 11vp + “会员” 10fp Medium，高 18vp、圆角 9vp、左右内边距 5/6vp，前景 xq_font_emphasize，背景 xq_comp_emphasize_tertiary，无障碍文本“会员”。paidEdition 仍无业务来源，正式环境不显示，视觉验收可临时传 true。my_profile_paid_bg.svg 与 my_profile_standard_bg.svg 不再被引用，保留资源文件以便回退。

深色模式使用独立暖渐变（top #FF201813、mid #FF100C0A、bottom #FF000000，暖光 #2EFF956D、冷光 #146E8FB8），不沿用浅色渐变。

本轮验证：git diff --check、颜色 Token JSON 结构与引用名核对、SDK linearGradient/radialGradient/onDidScroll 签名静态核对。按项目约定未运行原生构建或设备测试；渐变是否铺入状态栏、标题栏材质在渐变上的观感、滚动跟手程度与深浅色对比仍需真机确认。

头部整块左右在页面 16vp 基础上再内收 4vp（合计 20vp），头像、昵称与三项汇总同步对齐。标题栏右侧通过 HDS `menu` 增加 `lucide_settings1` 设置图标（无障碍名称“设置”），图标色使用 xq_icon_primary，滚动前后保持一致。

新增设置子页面 SettingsPage：按子页规范使用 HdsNavigation + Scroll、MINI 标题“设置”、原生返回、IMMERSIVE/ADAPTIVE 材质与 IMMERSIVE_GRADIENT_BLUR，绑定自身 Scroller，页面背景 xq_app_surface_page。Index 新增 showSettings 状态、routedPage 分支与 onBackPress 返回处理，LocalBackupPage 新增 onOpenSettings 回调。新增页面的标题／返回、首屏与返回流程需真机确认。

设置页首屏先提供“外观”模块：分组标题“外观”，下方单张实色卡片 xq_app_surface_card、圆角 20vp，只有一行“深色模式”——左侧 14fp xq_font_primary 标签，右侧显示当前值（13fp xq_font_emphasize）与 12vp 下拉箭头（xq_icon_secondary），整行 52vp、左右 16vp 内边距，点击整行用 bindMenu 弹出“跟随系统／浅色／深色”菜单。菜单参考首页账目卡片长按菜单：`Menu` 宽 224vp、圆角 20vp，纯文字项，不加勾选标记，当前项仅用 xq_font_emphasize 区分。菜单通过 MenuOptions.systemMaterial 接入 Index 传入的 HDS menuMaterial（沉浸光感）；材质不可用时回退为普通实色菜单，不手绘模糊或高光。外观选择通过 AppearanceSettings 持久化到 preferences（键 color_mode：system/light/dark），调用 ApplicationContext.setColorMode 立即切换全局颜色模式；EntryAbility.onCreate 读取已保存值，onWindowStageCreate 在 loadContent 前应用，避免启动闪烁。跟随系统使用 COLOR_MODE_NOT_SET。该模块只改颜色模式，不改语言、字号或其它系统配置。

本轮验证：git diff --check、颜色 Token 引用核对、preferences getPreferencesSync/getSync/putSync/flushSync 与 ConfigurationConstant.ColorMode 签名静态核对。未运行原生构建或设备测试；切换后全 App 资源与 HDS 材质是否同步刷新、重启后是否保持、深色下设置页与“我的”页对比度仍需真机确认。

## 2026-11-22：未开通会员的显示

已连接账号后，昵称下方显示会员标识，替代“华为账号已连接”辅助文案；箭头保持在账号行最右侧，已登录和未登录一致。未登录不显示会员标识。

会员标识按用户最终参考采用双区结构：左侧为 V 图标＋VIP 字标，右侧为异形标签。未开通显示“VIP｜开通会员”，整组采用银灰色（石墨灰底、浅银字标和标签、深灰标签文字）；已开通显示“VIP｜会员中心”，整组采用棕金色（深棕底、浅金字标和标签、深棕标签文字）。不使用参考图中的“7天无忧退”权益文案。右侧中文使用 YouSheBiaoTiHei.ttf，10 fp、16 fp 行高；左侧不再放“会员”文字，改用用户提供的 vip(7).svg，复制为 vip_wordmark.svg，26×11.6 vp，按状态单色着色。

昵称下方的会员底条最小高度为 19 vp，内边距左 17 vp、右 4 vp、上下各 1.5 vp；字标与标签间距 2.5 vp。右侧标签水平留白各 7 vp。背景与标签使用独立的同族异形 Path，带斜切左下边和弧形收口，不用普通矩形／胶囊替代。两块底形分别随实际内容宽高测量，vp 转 px 绘制，跟随字体和状态变化。

滚动折叠后的顶栏徽标共用同一套异形标签和银灰／金色配色，按紧凑字号和留白独立测量标签宽高，保证标签文字与底色有足够反差。

前方破框图标改用用户最新提供的 vip(6).svg，原样复制为 vip_emblem.svg，保留立体切面和原金色；tools/generate-vip-marks.py 按亮度生成银灰副本 vip_emblem_silver.svg，保留各切面的明暗和全部路径，不做单色填充压平。已开通使用原金色，未开通使用银灰副本。独立以 21×21 vp 叠加在底条左上方，位置 x=-4、y=-4 vp；不参与内容 Row 排列，外层不裁切，使图标破框，但不侵入头像或昵称。原 vip.svg／vip_disabled.svg 及旧派生资源已按清理请求移除。此节替代前一版“图标和文字共用单条底形”的方案。

目前仍是 UI 展示参数，未接入真实会员资格、开通页面或购买操作，不改变任何功能权限。“开通会员”本轮作为文字标识展示，不新增无目标的购买按钮。个人汇总主机验证及差异检查通过；未进行原生构建、支付或真机视觉验收。

## 2026-11-22：废弃资源清理

按用户请求，清理无运行时引用的 vip.svg、vip_disabled.svg、vip_mark.svg、vip_disabled_mark.svg 以及 my_profile_standard_bg.svg、my_profile_paid_bg.svg；此规则替代此前“保留旧背景以便回退”的约定。当前使用 vip_emblem.svg、vip_emblem_silver.svg、vip_wordmark.svg 和 YouSheBiaoTiHei.ttf。生成脚本仅生成现用的银灰图标，不再依赖或生成旧素材。lucide_crown1 仍在账本封面资源目录与选项中使用，保留。

删除前的资源副本已留存在工作区外的临时目录；仓库中原已跟踪的旧背景仍可通过 Git 历史恢复。代码资源引用、图标与字体有效性、个人汇总和账本封面主机验证、暂存差异检查用于提交前验证；未执行原生构建、账号登录、付费或真机验收。

## 帮助、反馈与关于入口

新增独立服务卡片，放在导入导出／备份恢复卡片下，三行分别打开帮助中心、意见反馈、关于我们子页面。未登录和账本未就绪时可用，备份恢复忙碌时仍阻止跳转。反馈邮箱为用户提供的 vonnelu@163.com，通过系统邮件草稿提交；细节、返回保护与验证边界见 [帮助、反馈与关于页面](support-pages.md)。

## 2026-11-23：多语言基础设施与设置页语言切换

新增多语言资源体系：`resources/base/element/string.json` 保留中文默认值，新增 `resources/en_US/element/string.json` 提供 English 翻译，页面通过 `$r('app.string.*')` 引用，跟随系统语言自动匹配。应用内切换通过 `i18n.System.setAppPreferredLanguage`（'zh-Hans'／'en-US'／'default'）实现：新增 `data/settings/LanguageSettings.ets` 持久化选择（preferences 键 preferred_language：system／zh-Hans／en-US），模式与 AppearanceSettings 一致；EntryAbility.onCreate 初始化并应用。选择"跟随系统"（default）后需重启应用生效，中文／English 切换立即生效。

设置页新增"语言"模块：分组标题"语言"、单行"应用语言"卡片行，布局、bindMenu 菜单与"外观"模块完全一致（Menu 宽 224vp、当前项 xq_font_emphasize 区分、复用 menuMaterial 沉浸光感），三项为跟随系统／简体中文／English。

本轮迁移完成 SettingsPage 与 LocalBackupPage 全部用户可见字符串（标题、外观、语言、快捷入口、导航 Cell、登录提示、会员标识、汇总标签、错误重试按钮、无障碍文案）；带占位符的文案使用资源格式化参数（如 my_usage_error_retry "%1$s，点击重试"）。`shortcut`／`navigationCell` 的 label 参数类型由 string 改为 Resource。Index 注入的 usageError／netError 等动态错误文本暂保持原文，随后续批次迁移。

后续分批计划：Index.ets（182 处）→ LedgerImportPage／LedgerExportPage／ExpenseEditor／PrepaidPage → 数据层（BankAccountStyles、LedgerCsvImport、AccountTypes 等）→ 其余页面。应用名 EntryAbility_label 在 English 语言下暂保留"小巧记账"，英文名待用户确定。

## 2026-11-24：全量文案资源迁移与英文翻译

全部含中文 UI 文案的 ets 文件迁移到 `$r('app.string.*')` 资源引用（44 文件、1222 个 key），`en_US/element/string.json` 提供对齐的英文翻译（1280 条，与 base 一一对应）。跨行拼接、模板串包裹 `I18nText.get()`；`.id()` 等需 string 的位置使用固定英文标识。`string + $r()` 类型合法但运行时显示 [object Object] 的隐患已在 BillCalendar（农历月/数字/金额缩写）修复：英文金额缩写改为 k/M 除数，新增 `calendar_digit_1..9` 解耦周几标签与农历数字。

## 2026-11-24：数据库种子名称显示时本地化

数据库存储保持中文原文，展示层按种子写入的中文原文匹配并映射为资源；用户改名或自建数据不匹配时原样显示。新增 `utils/SeedNames.ets` 集中映射：默认支出/收入分类及子分类（餐饮→Food 等 29 条）、消费属性（生存保障→Essentials 等 4 条）、默认账本（日常账本→Daily Book）、转账用途与固定生成文案（转账手续费/未分配/不使用账户/预付款系列）。

应用位置：`LedgerWorkspace.snapshot()/entryDetail()`、`RdbStatisticsRepository`、`RdbLedgerSearch`、`RdbRecoveryRepository` 在构建 UI 读模型时转换；`CategoryManagementPage`、`SpendingNaturePage`、账本列表在渲染处转换（重命名表单预填保持原文，避免把本地化名写回数据库）。`TransferRecord.transferPurposeLabel` 与 `AccountTypes` 新增 `accountTypeName()/accountTypeGroupName()`（43 种账户类型 + 4 分组）改为资源引用，AccountEditor 类型宫格、分组标题、建议名称随之本地化。新增资源 89 条（seed_*／accttype_*，base 与 en_US 对齐，各 1369 条）。

已知边界：用户把分类改名为与种子相同的名称时会显示资源译文（语义一致）；币种中文名、银行表、CSV 头等纯数据层文案仍保持中文，属后续手工批次。

## 2026-11-24：汇率、预算、记一笔流程残留中文清理

键盘"清空"键与无障碍标签改用资源 `keyboard_5`（Clear）；AmountKeyboard 提交键默认值改为资源解析。内置币种名（人民币等 30 种）新增 `currency_*` 资源并在 `SeedNames.currency(code, name)` 按显示时映射：ISO 代码未改名时显示本地化名，用户改名或自建币种原样返回；接入记一笔记账币种选择器与汇率卡片、汇率页基准选择/列表行、币种管理列表、账户编辑币种选择器、首页账本币种行与预算弹窗（Index/ExpenseEditor/ExchangeRatesPage/ExchangeRateQuery/CurrencyManagerSheet/AccountEditor 共 14 处显示点）。

退款/报销面板 4 处模板串拆为 8 条 `recovery_*` 资源（退/报销分支各半，%1$s 占位）；新增 `I18nText.format()` 做确定性占位符替换供字符串状态位使用，属性位仍用 `$r` 原生格式化。计数类文案（分类"N 个"、附件"N 张"、标签"N 笔"）转为带参资源；AmountText 无障碍文本去掉硬编码"人民币/元"，改用实际币种符号。资源 base/en_US 各增至 1411 条，构建通过。

## 2026-11-24：跟随系统语言切换立即生效修复

用户反馈从具体语言选回"跟随系统"后界面无变化。根因是平台规定 `setAppPreferredLanguage('default')` 仅在应用重启后生效，而具体语言标签立即生效。修复：`LanguageSettings.languageTag()` 在跟随系统模式下解析 `i18n.getSystemLanguage()`，中文系统直接设置 'zh-Hans'、英文系统设置 'en-US'，使切换立即生效；系统语言为其它语言时才回退 'default'。每次启动 `initialize` 重新解析，冷启动与运行中修改系统语言后的下次启动均跟随系统。文档中"跟随系统需重启生效"的说明由本节替代。

## 2026-11-24：新增繁體中文（台湾）语言

新增 `resources/zh_TW/element/string.json` 全量 1412 条繁体资源，由 base 简体经 OpenCC `s2twp`（台湾用语：搜尋／網路／匯入／資料／設定／儲存／點選）转换，`賬`统一替换为台湾通用的`帳`（小巧記帳／帳戶／帳本）；占位符 `%1$s`／`%1$d` 与键序校验完整。

语言菜单新增第四项"繁體中文"（`settings_language_traditional`，各语言显示母语名）。`LanguageSettings` 新增 `TRADITIONAL` 模式，持久化值 `zh-Hant-TW`，偏好语言标签 `zh-Hant-TW`（设备不支持完整标签时回退 `zh-Hant`）；"跟随系统"解析 `getSystemLanguage()`，含 Hant 或 TW/HK/MO 地区的系统直接切繁体。`EntryAbility_label` 繁体显示"小巧記帳"。构建通过；真机上 `zh-Hant-TW` 标签与 `zh_TW` 目录的匹配未做设备验收。

## 2026-11-24：导入导出与备份流程接入多语言、新增繁體中文（香港）

**残留硬编码中文清理**：LedgerImportPage（读取/表头切换/模板应用/预览映射等 35 条模板串）、LedgerExportPage（导出结果/区间摘要/含图片 ZIP，含 29 个导出字段名 `exportcol_*`）、Index（归档恢复/删除确认弹窗、账本选择无障碍、账户行、未接入提示）、WebDavPanel/BackupRestorePage/HuaweiCloudPage（连接与汇总行"N 个账本 · N 笔账目…"、备份文件名前缀）、TagManagementPage（删除确认与计数）、BookCoverPicker（12 个封面色名 `bookcover_*`）。新增 `I18nText.format` 调用点 40+ 处；资源 base/en_US 各增至 1507 条。

**年月标题 locale 化**：原 `selectedMonth.replace('-', bill_8) + bill_9` 组合在英文下产出 "2026Year11Month"。新增 `I18nText.monthTitle/yearTitle/monthOnlyTitle/monthDayTitle`（Intl.DateTimeFormat，month:'short'，语言标签取 getAppPreferredLanguage 兜底 getSystemLanguage），接入 Index 月份标题/年月选择器/日期分组头、StatisticsPeriod rangeTitle、BillDetailsPage periodLabel。中文保持"2026年11月/11月22日"样式，英文为 "Nov 2026/Nov 22"。

**顺带修复的运行时缺陷**：LedgerImportPage headerRowLabel/mappedPreview 多处 `字符串 + $r()` 拼接（英文下显示 [object Object]）；AccountBankPicker 三处 `letter === '常用'` 与资源化分组名比较（英文环境常用分组失效），改为与 `bankpick_8` 资源值比较。

**繁體中文（香港）**：新增 `resources/zh_HK/element/string.json`（1507 条，s2twp 转换后 網路→網絡、軟體→軟件、賬→帳）。`LanguageSettings` 新增 `HONGKONG` 模式（标签 `zh-Hant-HK`，回退 `zh-Hant`）；跟随系统解析含 -hk/-mo 的系统语言切香港繁体。语言菜单第 5 项"繁體中文（香港）"。zh_TW 同步重新生成（1507 条）。

构建通过。`zh-Hant-HK` 与 `zh_HK` 目录的真机匹配未验收；`Intl.DateTimeFormat` 依赖运行时 Intl 支持，已做 try/catch 数值兜底。CSV 导出表头保持中文（导入按中文表头匹配，属数据层约定）。

## 2026-11-24：新增日语与韩语语言

新增 `resources/ja_JP/element/string.json` 与 `resources/ko_KR/element/string.json` 全量 1509 条人工翻译资源，键序与占位符 `%1$s`/`%1$d` 同 base 完全对齐。翻译约定：品牌名"小巧记账"与 en_US 保持一致暂不本地化（英/日/韩文名待用户确定）；语言菜单各语言显示母语名（日本語／한국어）；日韩数量级沿用万/亿 分组（`calendar_40/41`：日 万/億、韩 만/억），`compactBillAmount` 非 English 分支直接兼容；币种、银行、种子分类、账户类型、农历节日/月份、封面色名等全部本地化，中国特有金融产品（花呗/借呗/网商贷/京东白条等）日文保留汉字形（花唄/借唄/京東白条），韩文用音译（후아베이/제베이/징둥 바이타오）。

`LanguageSettings` 新增 `JAPANESE=5`、`KOREAN=6` 模式，持久化值 `ja-JP`、`ko-KR`；跟随系统解析 `getSystemLanguage()` 时 `ja*`/`ko*` 前缀分别切日语/韩语；两标签为 HarmonyOS 标准区域目录，无需回退标签。语言菜单在 English 后新增"日本語""한국어"两项（`settings_language_japanese/korean`，六个语言目录均为母语名）。

base/en_US/zh_TW/zh_HK 同步追加两条语言名资源（各 1509 条）；`I18nText` 年月标题 Intl 换算自动产出 "2026年11月"/"2026년 11월" 样式，无需改动。arkts_check 与 devecocli build 通过。未验收项：真机上 `ja-JP`/`ko-KR` 标签与 `ja_JP`/`ko_KR` 目录的匹配、日韩文案在设备上的实际显示效果。

## 2026-11-24：收支转账颜色页颜色名多语言

补漏：TransactionColorsPage 颜色选项文字此前为 `TransactionColors.options()` 内硬编码中文（蓝色/黑色/红色/绿色/橙色），未随语言切换。新增 `tcolor_red/orange/green/blue/black` 资源（六语言各 1514 条，base：红色/橙色/绿色/蓝色/黑色；ja：赤/オレンジ/緑/青/黒；ko：빨강/주황/초록/파랑/검정），`TransactionColors` 移除 `name` 字段并新增 `label(id)` 资源映射，页面文字与无障碍文案改用资源。arkts_check 与 devecocli build 通过。

## 2026-11-24：全部图标禁用拖拽

全部 116 处 `Image` 组件（含图标、头像、附件缩略图、国旗）追加 `.draggable(false)`，避免长按图标触发系统拖拽行为。覆盖 components/pages 下 26 个文件；AmountKeyboard 多行三元链在链尾追加，PrepaidPage 行内 ForEach 内联 Image 单独处理。arkts_check 仅既有误报（`$xxx` 双向绑定、AppScope `app_name`），devecocli build 通过。

## 2026-11-25：周起始日设置

设置页在外观与语言之间新增「周期」分组，单张卡片一行「周起始日」，右侧显示当前值（周一…周日）与下拉箭头，整行用 bindMenu 弹出七项原生菜单，当前项以 `xq_font_emphasize` 区分；沿用外观／语言的 52vp 行高、20vp 圆角与菜单材质。

新增 `data/settings/WeekStartSettings.ets`，preferences 存储 `week_start_day`（1=周一 … 7=周日，默认 1），`EntryAbility.onCreate` 初始化，设置页打开时重新读取并支持即时修改；Index 通过 `@State weekStartDay` 传给统计页（`@Prop` + Watch 重新计算区间）和账户详情页，设置页通过 `onWeekStartChanged` 回传。`currentRange` 增加可选 `weekStartDay` 参数，周区间起始日按设置偏移；统计页、账单明细的周流水、账户详情周历与星期表头均跟随设置。月份、年份与自定义区间不受影响。

## 2026-11-25：多语言 Resource 拼接与标点硬编码清理

审计"多语言仍以 Resource 数组/对象参与字符串逻辑"的缺陷并全部修复：8 处 Resource 直接拼接字符串（ExpenseRecoveryPanel 标题、StatisticsPage 标签统计、EntryDetailPage 汇率来源、AccountsPage 净资产说明、Index 账本币种无障碍文案、CurrencyManagerSheet 汇率说明、AccountEditor 发卡行、ExchangeRatesPage 反馈消息，运行时会显示 [object Object]）统一包 `I18nText.get()`；ExpenseRecoveryPanel `options()` 首项"不使用账户"由 Resource 改为具体字符串（修复未选账户时行值与选择器首行误显"到账账户"）；BillDetailsPage 三处 `ForEach([$r(...)], (label: string))`（周标题/流水区间/收支种类）数组改为 `I18nText.get()` 字符串，键生成器拿到真实字符串；Index 账本币种选择器补 `SeedNames.currency` 映射（此前英文界面显示中文币种名）。

标点硬编码接入资源：新增 `common_1`（分句分隔符：中'；'/en'; '/ja'。'/ko'. '）、`common_2`（逗号：中'，'/en', '/ja'。'/ko', '）、`common_3`（枚举分隔符：中'、'/en', '/ja'・/ko', '）六语言各 1562 条键序对齐，替换 LedgerImportPage 导入结果 '；'、ExchangeRatesPage '，'、AccountsPage 与 Index 的 join('、')。arkts_check 仅既有 `$xxx` 双向绑定误报（新提交后共 23 处），devecocli build 通过。

## 2026-11-25：账户级流水特殊行支持点击、左滑与长按

账户详情页的期初余额、余额调整（手动校准）、预付款（充值/退款）行此前只读无交互，现与普通账目行一致支持点击、左滑、长按。`AccountStatementItem` 新增 `projectId` 字段（`RdbAccountStatement` 五段 UNION 各补 `project_id` 列，仅预付款段取 `e.project_id`，其余空串）。`LedgerSwipeActions` 新增 `viewOnly` 模式：左滑出单个"查看"品牌色按钮（`swipe_5`），长按菜单单项"余额调整记录"（`adjhist_11`），适配已入账调整不可变（库层 `adjustment_immutable`/`adjustment_no_delete`）只能查看的约束。

AccountDetailPage 行渲染按 kind 三分支：预付款行走 `prepaid: true` 模式（左滑核销/查看、长按消费/退款/追加付款/编辑项目/查看流水，行为与主账目列表预付行一致），调整行=viewOnly，普通行维持编辑/删除；行点击分流到交易详情、预付款页（带 projectId 与 initialAction）或余额调整记录页。

Index 在账户详情 Stack 内新增两个覆盖层（与既有 detail/accountEditor 层叠模式一致，账户详情保持挂载不丢状态）：`showDetailPrepaid` 渲染 PrepaidPage（`detailPrepaidProjectId` + initialAction，onChanged 后 `loadLedger` 触发 `ledgerVersion++` 使账户详情经 `refreshToken` Watch 自动刷新），`showDetailAdjustments` 渲染 AccountAdjustmentHistoryPage；`onBackPress` 在账户详情之前优先消费两层返回，`closeAccountDetail` 统一重置新增状态。预付款操作改数据后余额卡与流水随 `loadLedger` 同步。未新增用户可见文案（复用 swipe_4/5、adjhist_11 资源）。arkts_check 仅既有 `$xxx` 双向绑定误报（新增 2 处 `$activeSwipeId` 共 25 处），devecocli build 通过。

## 2026-11-27：小鸟默认头像

「我的」页的 56 vp 头部头像和滚动后 28 vp 的吸顶头像共用圆形裁切。未登录、未授权提供头像或授权头像加载失败时，显示 `mascot_profile_avatar.png`。已取得且能正常加载的华为账号头像优先显示。浅色和深色共用暖杏色背景的小鸟头像。


## 账务操作与数据入口

多人分摊、周期记账、分期计划、待报销和预付款共用一个操作卡片。账目导入、账目导出、备份与恢复在下方共用一张数据卡片，三行分别进入原有页面。

前四个入口采用两列横排，窄屏或大字号时切为单列。预付款行与上方入口用细线隔开，左侧是项目入口和待核销角标，右侧是透明底的「核销」「退款」文字按钮，中间加细竖线。每个文字按钮至少有 44 × 44 vp 的点击区域。单列时两个按钮排在预付款入口下方。图标沿用 26 vp 圆角底、16 vp Lucide 线性图标和主题配色。

核销和退款先列出当前账本有余额的预付款项目，选择后直接打开对应表单。预付款入口打开项目管理，默认显示待核销视图，可切换到已结清或全部。操作沿用已有表单校验和提交逻辑。

待报销打开当前账本的跨月列表，只显示已标记待报销且待报金额大于零的支出。金额使用原币。点开一笔账进入账目详情，可使用现有报销操作；保存后刷新列表及角标。角标与列表使用同一个筛选。

操作入口右侧只显示当前账本待处理或进行中的数量。多人分摊统计待收账目，周期记账统计启用中或有待确认、失败期次的规则，每条规则只计一次。分期计划统计还款中的计划，包含尚未到还款日的计划。预付款只统计有余额的项目。零项隐藏角标，超过 99 项显示为 99+。账本切换时清除旧计数，读取成功后显示新计数。

## 多语言资源与动态文案

预付款详情和流水、汇率历史、首页标签兜底文案，以及分摊、报销、币种、封面、帮助中心和收支配色的读屏文案，都先通过 `I18nText.get()` 解析字符串资源，再拼接业务数据或状态。直接传给支持 `ResourceStr` 的组件属性时继续使用资源。主机检查 `node tools/verify-localized-string-resources.mjs` 可定位字符串拼接、模板和 `String()` 中的内联资源对象。

## 会员中心与永久会员展示

会员中心首屏使用斜切异形卡，卡面带金属拉丝、弧形刻纹和窄边高光。未开通显示银色卡面和银色小鸟，开通后显示香槟金卡面和戴冠小鸟。两张 IP 使用原生成图的透明 WebP 副本。会员权益以暖金图标突出，基础权益沿用主题表面色。

未开通时在卡面展示永久会员定价 ¥19.9（人民币）。卡外提供「体验开通」，开通后在金色卡面展示当前状态。开通和关闭沿用本地会员记录，支付提示紧邻卡面与操作区。该价格是页面展示，当前版本的开通操作只更新本机状态。会员标题、价格与支付提示均使用六语言资源。
